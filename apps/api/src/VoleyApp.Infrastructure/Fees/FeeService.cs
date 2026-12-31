using System.Globalization;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using VoleyApp.Application.Abstractions;
using VoleyApp.Domain;
using VoleyApp.Infrastructure.Persistence;
using VoleyApp.Infrastructure.Progress;

namespace VoleyApp.Infrastructure.Fees;

/// <summary>
/// Operaciones de dinero de una cuota. Cada operación agrega asientos al libro mayor (append-only);
/// los endpoints las ejecutan dentro de una transacción con bloqueo de la fila de la cuota.
/// </summary>
public sealed class FeeService(
    VoleyDbContext db,
    FeeAccounting accounting,
    PlayerMetrics metrics,
    IDateTimeProvider clock)
{
    private static readonly JsonSerializerOptions JsonOpts = new(JsonSerializerDefaults.Web);

    // ------------------------------------------------------------------ cargos

    public async Task<bool> AddChargeIfMissingAsync(
        Fee fee, FeeParticipant participant, string periodKey, DateOnly periodStart, DateOnly dueDate, decimal amount,
        Guid? userId, DateTimeOffset now, CancellationToken ct)
    {
        if (await db.FeeCharges.AnyAsync(c => c.FeeId == fee.Id && c.PlayerId == participant.PlayerId && c.PeriodKey == periodKey, ct))
        {
            return false;
        }

        var charge = FeeCharge.Create(fee.AcademyId, fee.Id, participant.PlayerId, periodKey, periodStart, dueDate, amount, userId, now);
        db.FeeCharges.Add(charge);
        db.LedgerEntries.Add(LedgerEntry.Create(
            fee.AcademyId, fee.Id, participant.PlayerId, LedgerEntryType.Charge, charge.Amount, 0m, dueDate,
            charge.Id, null, null, null, $"Cargo {periodKey}", userId, now));
        return true;
    }

    /// <summary>Genera los cargos que falten desde el inicio (según modo de ingreso) hasta <paramref name="upTo"/> inclusive.</summary>
    public async Task<int> GenerateChargesUpToAsync(Fee fee, FeeParticipant participant, DateOnly upTo, Guid? userId, CancellationToken ct)
    {
        if (participant.Status != FeeParticipantStatus.Active)
        {
            return 0;
        }

        var now = clock.UtcNow;
        var created = 0;
        var start = fee.StartsOn;

        // "Desde su ingreso" solo aplica a quien entra cuando la cuota ya estaba corriendo (ya existían cargos).
        // Las participantes inscritas antes de que la cuota arranque se cobran desde la fecha de inicio de la cuota.
        if (participant.StartMode == LateJoinMode.FromJoin && participant.JoinedOn > start)
        {
            var firstChargeCreatedAt = await db.FeeCharges
                .Where(c => c.FeeId == fee.Id)
                .MinAsync(c => (DateTimeOffset?)c.CreatedAt, ct);
            if (firstChargeCreatedAt is not null && participant.CreatedAt > firstChargeCreatedAt.Value)
            {
                start = participant.JoinedOn;
            }
        }

        switch (fee.Frequency)
        {
            case FeeFrequency.Unique:
                if (await AddChargeIfMissingAsync(fee, participant, "once", fee.StartsOn, fee.StartsOn, fee.Amount, userId, now, ct))
                {
                    created++;
                }

                break;

            case FeeFrequency.Weekly:
            {
                var week = StartOfWeek(start);
                var limit = StartOfWeek(upTo);
                for (var w = week; w <= limit; w = w.AddDays(7))
                {
                    if (fee.EndsOn is not null && w > fee.EndsOn.Value)
                    {
                        break;
                    }

                    var date = w.ToDateTime(TimeOnly.MinValue);
                    var key = $"{ISOWeek.GetYear(date):0000}-W{ISOWeek.GetWeekOfYear(date):00}";
                    if (await AddChargeIfMissingAsync(fee, participant, key, w, w, fee.Amount, userId, now, ct))
                    {
                        created++;
                    }
                }

                break;
            }

            case FeeFrequency.Monthly:
            {
                var month = new DateOnly(start.Year, start.Month, 1);
                var limit = new DateOnly(upTo.Year, upTo.Month, 1);
                for (var m = month; m <= limit; m = m.AddMonths(1))
                {
                    if (fee.EndsOn is not null && m > fee.EndsOn.Value)
                    {
                        break;
                    }

                    var key = $"{m.Year:0000}-{m.Month:00}";
                    if (await AddChargeIfMissingAsync(fee, participant, key, m, m, fee.Amount, userId, now, ct))
                    {
                        created++;
                    }
                }

                break;
            }

            case FeeFrequency.PerPractice:
                break;
        }

        return created;
    }

    private static DateOnly StartOfWeek(DateOnly date) => date.AddDays(-(((int)date.DayOfWeek + 6) % 7));

    /// <summary>Cuotas por práctica: al cerrar una sesión, las asistentes (presente o tarde) reciben su cargo (idempotente).</summary>
    public async Task<int> GenerateForSessionAsync(Session session, CancellationToken ct)
    {
        var fees = await db.Fees
            .Where(f => f.AcademyId == session.AcademyId && f.TeamId == session.TeamId && f.Status == FeeStatus.Active && f.Frequency == FeeFrequency.PerPractice)
            .ToListAsync(ct);
        if (fees.Count == 0)
        {
            return 0;
        }

        var attended = await db.Attendance
            .Where(a => a.SessionId == session.Id && (a.Status == AttendanceStatus.Present || a.Status == AttendanceStatus.Late))
            .Select(a => a.PlayerId)
            .ToListAsync(ct);
        if (attended.Count == 0)
        {
            return 0;
        }

        var now = clock.UtcNow;
        var date = DateOnly.FromDateTime(session.StartedAt.UtcDateTime);
        var key = session.OccurrenceId != null ? $"occ:{session.OccurrenceId}" : $"sess:{session.Id}";
        var created = 0;

        foreach (var fee in fees)
        {
            var participants = await db.FeeParticipants
                .Where(p => p.FeeId == fee.Id && p.Status == FeeParticipantStatus.Active && attended.Contains(p.PlayerId))
                .ToListAsync(ct);
            foreach (var participant in participants)
            {
                if (await AddChargeIfMissingAsync(fee, participant, key, date, date, fee.Amount, session.ClosedByUserId, now, ct))
                {
                    created++;
                }
            }
        }

        if (created > 0)
        {
            await db.SaveChangesAsync(ct);
        }

        return created;
    }

    // ------------------------------------------------------------------ pagos, exoneraciones, ajustes y devoluciones

    public Payment AddPayment(
        Fee fee, Guid playerId, decimal amount, DateOnly paidOn, string method, string? reference, string? notes,
        Guid? correctsPaymentId, Guid userId, Guid membershipId, DateTimeOffset now)
    {
        var payment = Payment.Create(fee.AcademyId, fee.Id, playerId, amount, paidOn, method, reference, notes, correctsPaymentId, membershipId, now);
        db.Payments.Add(payment);
        db.LedgerEntries.Add(LedgerEntry.Create(
            fee.AcademyId, fee.Id, playerId, LedgerEntryType.Payment, -payment.Amount, payment.Amount, paidOn,
            null, payment.Id, null, null, $"Pago ({payment.Method})", userId, now));
        return payment;
    }

    /// <summary>Reversa un pago (sin borrarlo). El llamador agrega luego el pago corregido si aplica.</summary>
    public async Task ReversePaymentAsync(Fee fee, Payment payment, string reason, Guid userId, Guid membershipId, DateTimeOffset now, CancellationToken ct)
    {
        if (await db.PaymentReversals.AnyAsync(r => r.PaymentId == payment.Id, ct))
        {
            throw new InvalidOperationException("El pago ya fue reversado.");
        }

        var original = await db.LedgerEntries.FirstOrDefaultAsync(l => l.PaymentId == payment.Id && l.EntryType == LedgerEntryType.Payment, ct);
        db.PaymentReversals.Add(PaymentReversal.Create(fee.AcademyId, payment.Id, reason, membershipId, now));
        db.LedgerEntries.Add(LedgerEntry.Create(
            fee.AcademyId, fee.Id, payment.PlayerId, LedgerEntryType.PaymentReversal, payment.Amount, -payment.Amount,
            DateOnly.FromDateTime(now.UtcDateTime), null, payment.Id, null, original?.Id, $"Reversa: {reason}", userId, now));
    }

    public void AddExemption(Fee fee, Guid playerId, decimal amount, string memo, Guid userId, DateTimeOffset now)
    {
        db.LedgerEntries.Add(LedgerEntry.Create(
            fee.AcademyId, fee.Id, playerId, LedgerEntryType.Exemption, -amount, 0m, DateOnly.FromDateTime(now.UtcDateTime),
            null, null, null, null, memo, userId, now));
    }

    public void AddAdjustmentWaiver(Fee fee, Guid playerId, decimal amount, string memo, Guid userId, DateTimeOffset now)
    {
        if (amount <= 0m)
        {
            return;
        }

        db.LedgerEntries.Add(LedgerEntry.Create(
            fee.AcademyId, fee.Id, playerId, LedgerEntryType.Adjustment, -amount, 0m, DateOnly.FromDateTime(now.UtcDateTime),
            null, null, null, null, memo, userId, now));
    }

    public void AddRefund(Fee fee, Guid playerId, decimal amount, string memo, Guid userId, DateTimeOffset now)
    {
        if (amount <= 0m)
        {
            return;
        }

        db.LedgerEntries.Add(LedgerEntry.Create(
            fee.AcademyId, fee.Id, playerId, LedgerEntryType.Refund, 0m, -amount, DateOnly.FromDateTime(now.UtcDateTime),
            null, null, null, null, memo, userId, now));
    }

    // ------------------------------------------------------------------ entregas de balón

    public async Task<FeeLotteryDraw> DrawLotteryAsync(Fee fee, int roundNo, Guid userId, DateTimeOffset now, CancellationToken ct)
    {
        if (fee.DeliveryMethod != DeliveryMethod.Lottery)
        {
            throw new InvalidOperationException("La cuota no usa el método de sorteo.");
        }

        if (roundNo <= 0)
        {
            throw new ArgumentException("La ronda debe ser mayor que cero.", nameof(roundNo));
        }

        if (await db.FeeLotteryDraws.AnyAsync(d => d.FeeId == fee.Id && d.RoundNo == roundNo, ct))
        {
            throw new InvalidOperationException("El sorteo de esa ronda ya fue realizado.");
        }

        var active = await db.FeeParticipants
            .Where(p => p.FeeId == fee.Id && p.Status == FeeParticipantStatus.Active)
            .Select(p => p.PlayerId)
            .ToListAsync(ct);
        if (active.Count == 0)
        {
            throw new InvalidOperationException("La cuota no tiene participantes activas.");
        }

        await EnsureRoundOpenAsync(fee, roundNo, active, ct);

        var delivered = await db.FeeDeliveries
            .Where(d => d.FeeId == fee.Id && d.RoundNo == roundNo)
            .Select(d => d.PlayerId)
            .ToListAsync(ct);
        var eligible = active.Where(id => !delivered.Contains(id)).ToList();
        if (eligible.Count == 0)
        {
            throw new InvalidOperationException("No hay participantes pendientes de entrega en esa ronda.");
        }

        var seed = Convert.ToHexString(RandomNumberGenerator.GetBytes(16)).ToLowerInvariant();
        var order = ShuffleDeterministic(eligible, seed);
        var draw = FeeLotteryDraw.Create(
            fee.AcademyId, fee.Id, roundNo, seed, "fisher-yates-sha256", JsonSerializer.Serialize(order), userId, now);
        db.FeeLotteryDraws.Add(draw);
        db.FeeEvents.Add(FeeEvent.Create(
            fee.AcademyId, fee.Id, "lottery_drawn",
            JsonSerializer.Serialize(new { roundNo, drawId = draw.Id, order }, JsonOpts), userId, now));
        await db.SaveChangesAsync(ct);
        return draw;
    }

    private async Task EnsureRoundOpenAsync(Fee fee, int roundNo, List<Guid> activePlayerIds, CancellationToken ct)
    {
        if (roundNo <= 1)
        {
            return;
        }

        var previous = await db.FeeDeliveries
            .Where(d => d.FeeId == fee.Id && d.RoundNo == roundNo - 1)
            .Select(d => d.PlayerId)
            .Distinct()
            .ToListAsync(ct);
        if (activePlayerIds.Any(id => !previous.Contains(id)))
        {
            throw new InvalidOperationException(
                $"Ninguna jugadora puede recibir la ronda {roundNo} antes de que todas las participantes activas tengan el balón de la ronda {roundNo - 1}.");
        }
    }

    private static List<Guid> ShuffleDeterministic(List<Guid> ids, string seed)
    {
        // Orden base estable por identificador: el resultado depende solo del conjunto de participantes y de la semilla registrada.
        var order = ids.OrderBy(i => i.ToString(), StringComparer.Ordinal).ToList();
        var rng = new Random(BitConverter.ToInt32(SHA256.HashData(Encoding.UTF8.GetBytes(seed)), 0));
        for (var i = order.Count - 1; i > 0; i--)
        {
            var j = rng.Next(i + 1);
            (order[i], order[j]) = (order[j], order[i]);
        }

        return order;
    }

    /// <summary>
    /// Registra la entrega de un balón: valida fondos (caja ≥ costo), regla de rondas y orden del método,
    /// y agrega el asiento DeliveryCost (salida de caja). Debe llamarse dentro de una transacción con la fila de la cuota bloqueada.
    /// </summary>
    public async Task<FeeDelivery> RegisterDeliveryAsync(
        Fee fee, Guid playerId, int roundNo, decimal? unitCostOverride, DateOnly deliveredOn, string? notes,
        Guid userId, DateTimeOffset now, CancellationToken ct)
    {
        if (fee.Status != FeeStatus.Active)
        {
            throw new InvalidOperationException("La cuota no está activa.");
        }

        var unitCost = unitCostOverride ?? fee.BallPrice
            ?? throw new InvalidOperationException("La cuota no tiene precio de balón configurado; indica unitCost.");
        if (unitCost <= 0m)
        {
            throw new InvalidOperationException("El costo del balón debe ser mayor que cero.");
        }

        if (roundNo <= 0)
        {
            throw new InvalidOperationException("La ronda debe ser mayor que cero.");
        }

        var active = await db.FeeParticipants
            .Where(p => p.FeeId == fee.Id && p.Status == FeeParticipantStatus.Active)
            .ToListAsync(ct);
        if (active.All(p => p.PlayerId != playerId))
        {
            throw new InvalidOperationException("La jugadora no es una participante activa de la cuota.");
        }

        if (await db.FeeDeliveries.AnyAsync(d => d.FeeId == fee.Id && d.PlayerId == playerId && d.RoundNo == roundNo, ct))
        {
            throw new InvalidOperationException("La jugadora ya tiene registrada la entrega de esa ronda.");
        }

        var activeIds = active.Select(p => p.PlayerId).ToList();
        await EnsureRoundOpenAsync(fee, roundNo, activeIds, ct);

        var delivered = await db.FeeDeliveries
            .Where(d => d.FeeId == fee.Id && d.RoundNo == roundNo)
            .Select(d => d.PlayerId)
            .ToListAsync(ct);
        var eligible = activeIds.Where(id => !delivered.Contains(id)).ToList();

        switch (fee.DeliveryMethod)
        {
            case DeliveryMethod.Lottery:
            {
                var draw = await db.FeeLotteryDraws.AsNoTracking().FirstOrDefaultAsync(d => d.FeeId == fee.Id && d.RoundNo == roundNo, ct)
                    ?? throw new InvalidOperationException("Primero realiza el sorteo de la ronda.");
                var order = JsonSerializer.Deserialize<List<Guid>>(draw.ResultJson) ?? [];
                var next = order.FirstOrDefault(id => eligible.Contains(id));
                if (next == Guid.Empty)
                {
                    throw new InvalidOperationException("No quedan entregas pendientes de la ronda según el sorteo.");
                }

                if (next != playerId)
                {
                    throw new InvalidOperationException("Según el sorteo, la siguiente entrega de la ronda corresponde a otra jugadora.");
                }

                break;
            }

            case DeliveryMethod.AttendancePaid:
            {
                var accounts = await accounting.GetAccountsAsync(fee.Id, DateOnly.FromDateTime(now.UtcDateTime), ct);
                var from = new DateTimeOffset(fee.StartsOn.ToDateTime(TimeOnly.MinValue), TimeSpan.Zero);
                var to = now.AddDays(1);
                var ranking = new List<(Guid PlayerId, decimal Attendance, decimal Paid)>();
                foreach (var id in eligible)
                {
                    var attendance = await metrics.AttendanceAsync(id, from, to, ct);
                    ranking.Add((id, attendance.Percent ?? -1m, accounts.TryGetValue(id, out var acc) ? acc.TotalPaid : 0m));
                }

                var top = ranking.OrderByDescending(r => r.Attendance).ThenByDescending(r => r.Paid).ThenBy(r => r.PlayerId).First();
                if (top.PlayerId != playerId)
                {
                    throw new InvalidOperationException("Según el método de asistencia y pago, la siguiente entrega corresponde a otra jugadora.");
                }

                break;
            }

            case DeliveryMethod.Manual:
                break;
        }

        var pot = await accounting.PotBalanceAsync(fee.Id, ct);
        if (pot < unitCost)
        {
            throw new InvalidOperationException(
                $"Fondos insuficientes: la caja de la cuota tiene {pot:0.00} y el balón cuesta {unitCost:0.00} (faltante {unitCost - pot:0.00}).");
        }

        var delivery = FeeDelivery.Create(fee.AcademyId, fee.Id, playerId, roundNo, unitCost, deliveredOn, userId, notes, now);
        db.FeeDeliveries.Add(delivery);
        db.LedgerEntries.Add(LedgerEntry.Create(
            fee.AcademyId, fee.Id, playerId, LedgerEntryType.DeliveryCost, 0m, -unitCost, deliveredOn,
            null, null, delivery.Id, null, $"Entrega de balón (ronda {roundNo})", userId, now));
        db.FeeEvents.Add(FeeEvent.Create(
            fee.AcademyId, fee.Id, "delivery_registered",
            JsonSerializer.Serialize(new { deliveryId = delivery.Id, playerId, roundNo, unitCost }, JsonOpts), userId, now));
        await db.SaveChangesAsync(ct);
        return delivery;
    }

    // ------------------------------------------------------------------ retiros

    public async Task<FeeWithdrawal> WithdrawAsync(
        Fee fee, FeeParticipant participant, DateOnly withdrawnOn, WithdrawalDecision decision, string reason,
        Guid userId, DateTimeOffset now, CancellationToken ct)
    {
        if (participant.Status != FeeParticipantStatus.Active)
        {
            throw new InvalidOperationException("Solo una participante activa puede retirarse.");
        }

        var today = DateOnly.FromDateTime(now.UtcDateTime);
        var accounts = await accounting.GetAccountsAsync(fee.Id, today, ct);
        var account = accounts.TryGetValue(participant.PlayerId, out var acc)
            ? acc
            : throw new InvalidOperationException("No se encontró la cuenta de la participante.");

        var deliveries = await db.FeeDeliveries
            .Where(d => d.FeeId == fee.Id && d.PlayerId == participant.PlayerId)
            .ToListAsync(ct);
        var hasBall = deliveries.Count > 0;
        var ballValue = deliveries.Sum(d => d.UnitCost);
        var contributed = account.TotalPaid;
        var pot = await accounting.PotBalanceAsync(fee.Id, ct);

        decimal refund = 0m;
        decimal difference = 0m;

        if (!hasBall)
        {
            if (decision == WithdrawalDecision.Refund)
            {
                refund = contributed;
                if (refund > pot)
                {
                    throw new InvalidOperationException($"La caja de la cuota no tiene fondos suficientes para devolver {refund:0.00} (saldo {pot:0.00}).");
                }
            }
        }
        else
        {
            difference = contributed - ballValue;
            if (decision == WithdrawalDecision.Refund && difference > 0m)
            {
                if (difference > pot)
                {
                    throw new InvalidOperationException($"La caja de la cuota no tiene fondos suficientes para devolver la diferencia de {difference:0.00} (saldo {pot:0.00}).");
                }

                refund = difference;
            }
        }

        AddAdjustmentWaiver(fee, participant.PlayerId, account.Outstanding, "Retiro: condonación de saldo pendiente", userId, now);
        if (refund > 0m)
        {
            AddRefund(fee, participant.PlayerId, refund, $"Devolución por retiro: {reason}", userId, now);
        }

        var withdrawal = FeeWithdrawal.Create(
            fee.AcademyId, fee.Id, participant.Id, participant.PlayerId, withdrawnOn, hasBall, decision,
            refund, difference, reason, userId, now);
        db.FeeWithdrawals.Add(withdrawal);
        participant.Withdraw(withdrawnOn, now);
        db.FeeEvents.Add(FeeEvent.Create(
            fee.AcademyId, fee.Id, "participant_withdrawn",
            JsonSerializer.Serialize(new { participant.PlayerId, decision = decision.ToString(), refund, difference, hasBall }, JsonOpts), userId, now));
        await db.SaveChangesAsync(ct);
        return withdrawal;
    }
}
