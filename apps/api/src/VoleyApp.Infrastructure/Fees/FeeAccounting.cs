using Microsoft.EntityFrameworkCore;
using VoleyApp.Domain;
using VoleyApp.Infrastructure.Persistence;

namespace VoleyApp.Infrastructure.Fees;

public sealed record ChargeState(FeeCharge Charge, decimal ExemptApplied, decimal PaidApplied, string Status, decimal Outstanding);

public sealed record ParticipantAccount(
    FeeParticipant Participant,
    IReadOnlyList<ChargeState> Charges,
    decimal Outstanding,
    decimal CreditBalance,
    decimal TotalPaid,
    decimal Exempted);

/// <summary>
/// Lectura derivada de la contabilidad de una cuota a partir del libro mayor (append-only):
///  - saldo de la cuota (caja) = SUM(PotAmount) = pagos − compras/entregas − devoluciones.
///  - estado de cada cargo por asignación FIFO: primero exoneraciones y luego pagos/ajustes, por fecha de vencimiento.
/// No modifica datos: los estados (pendiente, pagado, atrasado, exonerado) siempre se derivan.
/// </summary>
public sealed class FeeAccounting(VoleyDbContext db)
{
    public async Task<decimal> PotBalanceAsync(Guid feeId, CancellationToken ct) =>
        await db.LedgerEntries.Where(l => l.FeeId == feeId).SumAsync(l => (decimal?)l.PotAmount, ct) ?? 0m;

    /// <summary>Recaudado neto = pagos − reversas de pago (no descuenta compras ni devoluciones).</summary>
    public async Task<decimal> CollectedAsync(Guid feeId, CancellationToken ct)
    {
        var amounts = await db.LedgerEntries.AsNoTracking()
            .Where(l => l.FeeId == feeId && (l.EntryType == LedgerEntryType.Payment || l.EntryType == LedgerEntryType.PaymentReversal))
            .Select(l => l.Amount)
            .ToListAsync(ct);
        return -amounts.Sum();
    }

    public async Task<Dictionary<Guid, ParticipantAccount>> GetAccountsAsync(Guid feeId, DateOnly today, CancellationToken ct)
    {
        var participants = await db.FeeParticipants.AsNoTracking()
            .Where(p => p.FeeId == feeId)
            .OrderBy(p => p.CreatedAt)
            .ToListAsync(ct);

        var charges = await db.FeeCharges.AsNoTracking()
            .Where(c => c.FeeId == feeId)
            .OrderBy(c => c.DueDate).ThenBy(c => c.PeriodStart).ThenBy(c => c.PeriodKey)
            .ToListAsync(ct);

        var ledger = await db.LedgerEntries.AsNoTracking()
            .Where(l => l.FeeId == feeId && l.PlayerId != null)
            .Select(l => new { PlayerId = l.PlayerId!.Value, l.EntryType, l.Amount })
            .ToListAsync(ct);

        var result = new Dictionary<Guid, ParticipantAccount>();
        foreach (var participant in participants)
        {
            var playerCharges = charges.Where(c => c.PlayerId == participant.PlayerId).ToList();
            var playerLedger = ledger.Where(l => l.PlayerId == participant.PlayerId).ToList();

            var exemptPool = Math.Max(0m, -playerLedger.Where(l => l.EntryType == LedgerEntryType.Exemption).Sum(l => l.Amount));
            var payPool = Math.Max(0m, -playerLedger
                .Where(l => l.EntryType is LedgerEntryType.Payment or LedgerEntryType.PaymentReversal or LedgerEntryType.Adjustment)
                .Sum(l => l.Amount));
            var totalPaid = -playerLedger
                .Where(l => l.EntryType is LedgerEntryType.Payment or LedgerEntryType.PaymentReversal)
                .Sum(l => l.Amount);

            var exemptRemaining = exemptPool;
            var payRemaining = payPool;
            decimal outstanding = 0m;
            decimal exempted = 0m;
            var states = new List<ChargeState>(playerCharges.Count);

            foreach (var charge in playerCharges)
            {
                var exemptApplied = Math.Min(exemptRemaining, charge.Amount);
                exemptRemaining -= exemptApplied;
                var paidApplied = Math.Min(payRemaining, charge.Amount - exemptApplied);
                payRemaining -= paidApplied;
                var outstandingAmount = charge.Amount - exemptApplied - paidApplied;

                string status;
                if (outstandingAmount <= 0m)
                {
                    status = exemptApplied >= charge.Amount ? "Exempted" : "Paid";
                }
                else
                {
                    status = charge.DueDate < today ? "Overdue" : "Pending";
                }

                outstanding += outstandingAmount;
                exempted += exemptApplied;
                states.Add(new ChargeState(charge, exemptApplied, paidApplied, status, outstandingAmount));
            }

            result[participant.PlayerId] = new ParticipantAccount(participant, states, outstanding, payRemaining, totalPaid, exempted);
        }

        return result;
    }
}
