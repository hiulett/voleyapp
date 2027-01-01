using System.Security.Claims;
using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using VoleyApp.Api.Http;
using VoleyApp.Api.Services;
using VoleyApp.Application.Abstractions;
using VoleyApp.Domain;
using VoleyApp.Infrastructure.Fees;
using VoleyApp.Infrastructure.Persistence;

namespace VoleyApp.Api.Endpoints;

public sealed record CreateFeeRequest(
    Guid? TeamId, string Name, string Purpose, decimal Amount, string Frequency, DateOnly StartsOn, DateOnly? EndsOn,
    decimal? GoalAmount, string? GoalDescription, string RulesText, string? DeliveryMethod, decimal? BallPrice);

public sealed record UpdateFeeRequest(
    string Name, string Purpose, decimal Amount, string Frequency, DateOnly StartsOn, DateOnly? EndsOn,
    decimal? GoalAmount, string? GoalDescription, string? RulesText, string? DeliveryMethod, decimal? BallPrice);

public sealed record AddFeeParticipantsRequest(Guid[]? PlayerIds, Guid? TeamId, string? StartMode);

public sealed record ChangeRulesRequest(string RulesText);

public sealed record ChangeDeliveryMethodRequest(string DeliveryMethod);

public sealed record AcceptFeeRulesRequest(int RuleVersion, string RulesTextHash, string? EvidenceJson);

public sealed record RecordPaymentRequest(Guid PlayerId, decimal Amount, DateOnly? PaidOn, string Method, string? Reference, string? Notes);

public sealed record CorrectPaymentRequest(decimal Amount, DateOnly? PaidOn, string Method, string? Reference, string? Notes, string Reason);

public sealed record ExemptParticipantRequest(string Reason);

public sealed record DeliveryDrawRequest(int RoundNo);

public sealed record RecordDeliveryRequest(Guid PlayerId, int? RoundNo, decimal? UnitCost, DateOnly? DeliveredOn, string? Notes);

public sealed record WithdrawParticipantRequest(DateOnly? WithdrawnOn, string Decision, string Reason);

public sealed record FeeSummaryDto(
    Guid Id, Guid? TeamId, string Name, string Purpose, decimal Amount, string Frequency, DateOnly StartsOn, DateOnly? EndsOn,
    decimal? GoalAmount, string? GoalDescription, string Status, string DeliveryMethod, decimal? BallPrice,
    int RuleVersion, int ParticipantsActive, int ParticipantsPending, decimal PotBalance, decimal Collected, decimal Spent, string RulesText);

public sealed record FeeParticipantDto(Guid Id, Guid PlayerId, string PlayerName, string Status, string StartMode, DateOnly JoinedOn, bool RulesAccepted);

public sealed record ChargeStateDto(Guid ChargeId, string PeriodKey, DateOnly PeriodStart, DateOnly DueDate, decimal Amount, decimal ExemptApplied, decimal PaidApplied, decimal Outstanding, string Status);

public sealed record ParticipantAccountDto(
    Guid ParticipantId, Guid PlayerId, string PlayerName, string ParticipantStatus, bool RulesAccepted, string StartMode,
    decimal Outstanding, decimal CreditBalance, decimal TotalPaid, ChargeStateDto[] Charges);

public sealed record FeeDetailDto(FeeSummaryDto Fee, FeeParticipantDto[] Participants, ParticipantAccountDto[] Accounts, PaymentDto[] Payments);

public sealed record PaymentDto(Guid Id, Guid FeeId, Guid PlayerId, decimal Amount, DateOnly PaidOn, string Method, string? Reference, string? Notes, bool Reversed, Guid? CorrectsPaymentId, DateTimeOffset CreatedAt);

public sealed record DeliveryDto(Guid Id, Guid FeeId, Guid PlayerId, string PlayerName, int RoundNo, decimal UnitCost, DateOnly DeliveredOn, bool GuardianConfirmed, DateTimeOffset? GuardianConfirmedAt, string? Notes);

public sealed record WithdrawalDto(Guid Id, Guid FeeId, Guid ParticipantId, Guid PlayerId, DateOnly WithdrawnOn, bool HasReceivedBall, string Decision, decimal Amount, decimal DifferenceShown, string Reason);

public sealed record MyFeeItemDto(Guid FeeId, string Name, string Purpose, Guid PlayerId, string PlayerName, string ParticipantStatus, bool RulesAccepted, decimal Outstanding, bool HasDeliveries);

public sealed record MyFeeDto(
    Guid FeeId, string Name, string Purpose, string Status, decimal Amount, string Frequency, DateOnly StartsOn, DateOnly? EndsOn,
    decimal? GoalAmount, string? GoalDescription, decimal Collected, decimal? GoalProgressPct, string RulesText, int RuleVersion,
    string DeliveryMethod, decimal? BallPrice, MyParticipationDto[] MyParticipations);

public sealed record MyParticipationDto(
    Guid ParticipantId, Guid PlayerId, string PlayerName, string Status, string StartMode, DateOnly JoinedOn,
    bool RulesAccepted, int? AcceptedRuleVersion, ChargeStateDto[] Charges, decimal Outstanding, decimal TotalPaid,
    PaymentDto[] Payments, DeliveryDto[] Deliveries);

public static class FeeEndpoints
{
    private static readonly JsonSerializerOptions JsonOpts = new(JsonSerializerDefaults.Web);

    public static void MapFeeEndpoints(this IEndpointRouteBuilder app)
    {
        var group = app.MapGroup("/api/v1/fees").WithTags("Fees").RequireAuthorization();
        group.MapPost("", Create);
        group.MapGet("", List);
        group.MapGet("/mine", ListMine);
        group.MapGet("/{id:guid}", Detail);
        group.MapPatch("/{id:guid}", UpdateFee);
        group.MapDelete("/{id:guid}", DeleteFee);
        group.MapPost("/{id:guid}/close", CloseFee);
        group.MapGet("/{id:guid}/my", MyView);
        group.MapPost("/{id:guid}/participants", AddParticipants);
        group.MapPost("/{id:guid}/activate", Activate);
        group.MapPost("/{id:guid}/rules", ChangeRules);
        group.MapPost("/{id:guid}/delivery-method", ChangeDeliveryMethod);
        group.MapPost("/{id:guid}/participants/{participantId:guid}/accept-rules", AcceptRules);
        group.MapPost("/{id:guid}/payments", RecordPayment);
        group.MapPost("/{id:guid}/payments/{paymentId:guid}/correct", CorrectPayment);
        group.MapPost("/{id:guid}/participants/{participantId:guid}/exempt", ExemptParticipant);
        group.MapPost("/{id:guid}/deliveries/draw", DrawLottery);
        group.MapPost("/{id:guid}/deliveries", RecordDelivery);
        group.MapPost("/{id:guid}/deliveries/{deliveryId:guid}/confirm", ConfirmDelivery);
        group.MapGet("/{id:guid}/deliveries", ListDeliveries);
        group.MapPost("/{id:guid}/participants/{participantId:guid}/withdraw", WithdrawParticipant);
        group.MapGet("/{id:guid}/audit", ListFeeEvents);
    }

    private static T ParseEnum<T>(string? value, string field) where T : struct, Enum
    {
        if (!Enum.TryParse<T>(value, ignoreCase: true, out var parsed))
        {
            throw new ApiException(400, $"{field} inválido. Valores: {string.Join(", ", Enum.GetNames<T>())}.");
        }

        return parsed;
    }

    private static async Task<Fee> LoadFeeAsync(VoleyDbContext db, Guid feeId, CancellationToken ct)
    {
        var fee = await db.Fees.FirstOrDefaultAsync(f => f.Id == feeId && f.DeletedAt == null, ct)
            ?? throw new ApiException(404, "Cuota no encontrada.");
        return fee;
    }

    private static async Task RequireFeeManagerAsync(VoleyDbContext db, AcademyContext ac, Fee fee, CancellationToken ct)
    {
        if (ac.IsAdmin)
        {
            return;
        }

        if (ac.IsCoach && fee.TeamId is not null && await ac.IsStaffOfTeamAsync(fee.TeamId.Value, ct))
        {
            return;
        }

        throw new ApiException(403, "Solo el administrador o el entrenador del equipo de la cuota pueden gestionar pagos y entregas.");
    }

    private static async Task LockFeeAsync(VoleyDbContext db, Guid feeId, CancellationToken ct) =>
        await db.Database.ExecuteSqlInterpolatedAsync($"SELECT 1 FROM public.fees WHERE id = {feeId} FOR UPDATE", ct);

    private static FeeSummaryDto ToSummary(Fee fee, int active, int pending, decimal pot, decimal collected) => new(
        fee.Id, fee.TeamId, fee.Name, fee.Purpose, fee.Amount, fee.Frequency.ToString(), fee.StartsOn, fee.EndsOn,
        fee.GoalAmount, fee.GoalDescription, fee.Status.ToString(), fee.DeliveryMethod.ToString(), fee.BallPrice,
        fee.RuleVersion, active, pending, pot, collected, collected - pot, fee.RulesText);

    private static async Task<FeeSummaryDto> BuildSummaryAsync(VoleyDbContext db, FeeService feeService, Fee fee, CancellationToken ct)
    {
        var participants = await db.FeeParticipants.AsNoTracking().Where(p => p.FeeId == fee.Id).Select(p => p.Status).ToListAsync(ct);
        var pot = await db.LedgerEntries.AsNoTracking().Where(l => l.FeeId == fee.Id).SumAsync(l => (decimal?)l.PotAmount, ct) ?? 0m;
        var collected = -await db.LedgerEntries.AsNoTracking()
            .Where(l => l.FeeId == fee.Id && (l.EntryType == LedgerEntryType.Payment || l.EntryType == LedgerEntryType.PaymentReversal))
            .SumAsync(l => (decimal?)l.Amount, ct) ?? 0m;
        return ToSummary(fee, participants.Count(s => s == FeeParticipantStatus.Active), participants.Count(s => s == FeeParticipantStatus.PendingAcceptance), pot, collected);
    }

    private static PaymentDto ToPayment(Payment p, bool reversed) => new(
        p.Id, p.FeeId, p.PlayerId, p.Amount, p.PaidOn, p.Method, p.Reference, p.Notes, reversed, p.CorrectsPaymentId, p.CreatedAt);

    private static DeliveryDto ToDelivery(FeeDelivery d, string playerName) => new(
        d.Id, d.FeeId, d.PlayerId, playerName, d.RoundNo, d.UnitCost, d.DeliveredOn, d.GuardianConfirmedAt != null, d.GuardianConfirmedAt, d.Notes);

    // ------------------------------------------------------------------ creación y configuración

    private static async Task<IResult> Create(
        CreateFeeRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        FeeService feeService, IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);

        if (req.TeamId is not null)
        {
            if (!await db.Teams.AnyAsync(t => t.Id == req.TeamId, ct))
            {
                throw new ApiException(400, "Equipo no encontrado en la academia.");
            }
        }

        if (!ac.IsAdmin)
        {
            var isCoachOfTeam = ac.IsCoach && req.TeamId is not null && await ac.IsStaffOfTeamAsync(req.TeamId.Value, ct);
            if (!isCoachOfTeam)
            {
                throw new ApiException(403, "Solo el administrador o el entrenador de un equipo pueden crear cuotas (el entrenador debe indicar su equipo).");
            }
        }

        var frequency = ParseEnum<FeeFrequency>(req.Frequency, "frequency");
        var method = string.IsNullOrWhiteSpace(req.DeliveryMethod) ? DeliveryMethod.Manual : ParseEnum<DeliveryMethod>(req.DeliveryMethod, "deliveryMethod");

        Fee fee;
        try
        {
            fee = Fee.Create(
                ac.AcademyId, req.TeamId, req.Name, req.Purpose, req.Amount, frequency, req.StartsOn, req.EndsOn,
                req.GoalAmount, req.GoalDescription, req.RulesText, method, req.BallPrice, ac.UserId, clock.UtcNow);
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, "Datos de la cuota inválidos.", ex.Message);
        }

        db.Fees.Add(fee);
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "fee.created", "fee", fee.Id.ToString(),
            after: new { fee.Name, fee.Purpose, fee.Amount, Frequency = fee.Frequency.ToString(), fee.StartsOn },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);

        return Results.Created($"/api/v1/fees/{fee.Id}", await BuildSummaryAsync(db, feeService, fee, ct));
    }

    // ------------------------------------------------------------------ edición, cierre y eliminación

    private static async Task<IResult> UpdateFee(
        Guid id,
        UpdateFeeRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        FeeService feeService, IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var fee = await LoadFeeAsync(db, id, ct);
        await RequireFeeManagerAsync(db, ac, fee, ct);
        if (fee.Status == FeeStatus.Closed)
        {
            throw new ApiException(409, "La cuota está cerrada: ya no se puede editar.");
        }

        var frequency = ParseEnum<FeeFrequency>(req.Frequency, "frequency");
        // El método de entrega y el precio del balón son opcionales: si no se envían, quedan en sus valores neutros.
        var method = string.IsNullOrWhiteSpace(req.DeliveryMethod) ? DeliveryMethod.Manual : ParseEnum<DeliveryMethod>(req.DeliveryMethod, "deliveryMethod");
        var now = clock.UtcNow;
        // El monto, la frecuencia y el inicio solo se pueden cambiar mientras no haya cargos generados.
        var allowFinancial = !await db.FeeCharges.AnyAsync(c => c.FeeId == fee.Id, ct);
        var before = new
        {
            fee.Name, fee.Purpose, fee.Amount, Frequency = fee.Frequency.ToString(), fee.StartsOn, fee.EndsOn,
            fee.GoalAmount, fee.GoalDescription, Method = fee.DeliveryMethod.ToString(), fee.BallPrice, RuleVersion = fee.RuleVersion
        };

        try
        {
            fee.UpdateDetails(req.Name, req.Purpose, req.Amount, frequency, req.StartsOn, req.EndsOn,
                req.GoalAmount, req.GoalDescription, method, req.BallPrice, allowFinancial, now);
            if (!string.IsNullOrWhiteSpace(req.RulesText) && !string.Equals(req.RulesText.Trim(), fee.RulesText, StringComparison.Ordinal))
            {
                fee.ChangeRules(req.RulesText, now);
            }
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, "Datos de la cuota inválidos.", ex.Message);
        }
        catch (InvalidOperationException ex)
        {
            throw new ApiException(409, ex.Message);
        }

        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "fee.updated", "fee", fee.Id.ToString(),
            before: before,
            after: new
            {
                fee.Name, fee.Purpose, fee.Amount, Frequency = fee.Frequency.ToString(), fee.StartsOn, fee.EndsOn,
                fee.GoalAmount, fee.GoalDescription, Method = fee.DeliveryMethod.ToString(), fee.BallPrice, RuleVersion = fee.RuleVersion
            },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        return Results.Ok(await BuildSummaryAsync(db, feeService, fee, ct));
    }

    private static async Task<IResult> CloseFee(
        Guid id,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        FeeService feeService, IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var fee = await LoadFeeAsync(db, id, ct);
        await RequireFeeManagerAsync(db, ac, fee, ct);
        if (fee.Status != FeeStatus.Active)
        {
            throw new ApiException(409, "Solo una cuota activa puede cerrarse.");
        }

        var now = clock.UtcNow;
        fee.Close(now);
        db.FeeEvents.Add(FeeEvent.Create(ac.AcademyId, fee.Id, "closed", "{}", ac.UserId, now));
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "fee.closed", "fee", fee.Id.ToString(),
            after: new { fee.Name }, ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        return Results.Ok(await BuildSummaryAsync(db, feeService, fee, ct));
    }

    private static async Task<IResult> DeleteFee(
        Guid id,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var fee = await LoadFeeAsync(db, id, ct);
        await RequireFeeManagerAsync(db, ac, fee, ct);

        // Eliminación lógica: la cuota desaparece de las listas, pero el libro mayor (cargos, pagos,
        // entregas y eventos) es append-only y se conserva para auditoría.
        var hasMovements = await db.LedgerEntries.AnyAsync(l => l.FeeId == fee.Id, ct)
            || await db.FeeCharges.AnyAsync(c => c.FeeId == fee.Id, ct)
            || await db.Payments.AnyAsync(p => p.FeeId == fee.Id, ct)
            || await db.FeeDeliveries.AnyAsync(d => d.FeeId == fee.Id, ct)
            || await db.FeeWithdrawals.AnyAsync(w => w.FeeId == fee.Id, ct);

        fee.Delete(ac.UserId, clock.UtcNow);
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "fee.deleted", "fee", fee.Id.ToString(),
            after: new { fee.Name, fee.Purpose, fee.Amount, Status = fee.Status.ToString(), HasMovements = hasMovements },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        return Results.NoContent();
    }

    private static async Task<IResult> List(
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        FeeService feeService, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);

        IQueryable<Fee> query = db.Fees.AsNoTracking().Where(f => f.DeletedAt == null);
        if (!ac.IsAdmin)
        {
            var teamIds = await ac.GetStaffTeamIdsAsync(ct);
            query = query.Where(f => f.TeamId != null && teamIds.Contains(f.TeamId.Value));
        }

        var fees = await query.OrderByDescending(f => f.CreatedAt).ToListAsync(ct);
        var result = new List<FeeSummaryDto>(fees.Count);
        foreach (var fee in fees)
        {
            result.Add(await BuildSummaryAsync(db, feeService, fee, ct));
        }

        return Results.Ok(result);
    }

    private static async Task<IResult> Detail(
        Guid id,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        FeeService feeService, FeeAccounting accounting, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var fee = await LoadFeeAsync(db, id, ct);
        await RequireFeeManagerAsync(db, ac, fee, ct);

        var participants = await (
            from p in db.FeeParticipants.AsNoTracking()
            join pl in db.Players.AsNoTracking() on p.PlayerId equals pl.Id
            where p.FeeId == fee.Id
            orderby pl.FullName
            select new { p, pl.FullName }).ToListAsync(ct);

        var accepted = await db.FeeRuleAcceptances.AsNoTracking()
            .Where(a => a.AcademyId == fee.AcademyId)
            .Select(a => new { a.FeeParticipantId, a.RuleVersion })
            .ToListAsync(ct);
        var acceptedSet = accepted.Where(a => a.RuleVersion == fee.RuleVersion).Select(a => a.FeeParticipantId).ToHashSet();

        var today = DateOnly.FromDateTime(clock.UtcNow.UtcDateTime);
        var accounts = await accounting.GetAccountsAsync(fee.Id, today, ct);
        var names = participants.ToDictionary(p => p.p.PlayerId, p => p.FullName);

        var participantDtos = participants
            .Select(x => new FeeParticipantDto(x.p.Id, x.p.PlayerId, x.FullName, x.p.Status.ToString(), x.p.StartMode.ToString(), x.p.JoinedOn, acceptedSet.Contains(x.p.Id)))
            .ToArray();

        var accountDtos = participants
            .Where(x => accounts.ContainsKey(x.p.PlayerId))
            .Select(x =>
            {
                var acc = accounts[x.p.PlayerId];
                return new ParticipantAccountDto(
                    x.p.Id, x.p.PlayerId, x.FullName, x.p.Status.ToString(), acceptedSet.Contains(x.p.Id), x.p.StartMode.ToString(),
                    acc.Outstanding, acc.CreditBalance, acc.TotalPaid,
                    acc.Charges.Select(c => new ChargeStateDto(c.Charge.Id, c.Charge.PeriodKey, c.Charge.PeriodStart, c.Charge.DueDate, c.Charge.Amount, c.ExemptApplied, c.PaidApplied, c.Outstanding, c.Status)).ToArray());
            })
            .ToArray();

        // Pagos registrados (incluye los reversados: nunca se borran) para corregir desde la interfaz.
        var payments = await db.Payments.AsNoTracking().Where(p => p.FeeId == fee.Id).OrderByDescending(p => p.CreatedAt).ToListAsync(ct);
        var paymentIds = payments.Select(p => p.Id).ToList();
        var reversedSet = (await db.PaymentReversals.AsNoTracking().Where(r => paymentIds.Contains(r.PaymentId)).Select(r => r.PaymentId).ToListAsync(ct)).ToHashSet();
        var paymentDtos = payments.Select(p => ToPayment(p, reversedSet.Contains(p.Id))).ToArray();

        return Results.Ok(new FeeDetailDto(await BuildSummaryAsync(db, feeService, fee, ct), participantDtos, accountDtos, paymentDtos));
    }

    private static async Task<IResult> AddParticipants(
        Guid id,
        AddFeeParticipantsRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var fee = await LoadFeeAsync(db, id, ct);
        await RequireFeeManagerAsync(db, ac, fee, ct);
        if (fee.Status == FeeStatus.Closed)
        {
            throw new ApiException(409, "La cuota está cerrada.");
        }

        var startMode = string.IsNullOrWhiteSpace(req.StartMode) ? LateJoinMode.FromJoin : ParseEnum<LateJoinMode>(req.StartMode, "startMode");
        var playerIds = new HashSet<Guid>();
        if (req.PlayerIds is not null)
        {
            foreach (var pid in req.PlayerIds)
            {
                playerIds.Add(pid);
            }
        }

        if (req.TeamId is not null)
        {
            foreach (var pid in await db.TeamPlayers.Where(tp => tp.TeamId == req.TeamId && tp.LeftOn == null).Select(tp => tp.PlayerId).ToListAsync(ct))
            {
                playerIds.Add(pid);
            }
        }

        if (playerIds.Count == 0)
        {
            throw new ApiException(400, "Indica jugadoras (playerIds) o un equipo (teamId).");
        }

        var players = await db.Players.Where(p => playerIds.Contains(p.Id)).ToListAsync(ct);
        if (players.Count != playerIds.Count)
        {
            throw new ApiException(400, "Alguna de las jugadoras no existe en la academia.");
        }

        if (players.Any(p => p.Status != PlayerStatus.Active))
        {
            throw new ApiException(409, "Solo jugadoras activas (con consentimiento registrado) pueden participar en una cuota.");
        }

        var existing = await db.FeeParticipants.Where(p => p.FeeId == fee.Id).Select(p => p.PlayerId).ToListAsync(ct);
        var now = clock.UtcNow;
        var today = DateOnly.FromDateTime(now.UtcDateTime);
        var added = 0;
        foreach (var player in players.Where(p => !existing.Contains(p.Id)))
        {
            var participant = FeeParticipant.Create(ac.AcademyId, fee.Id, player.Id, today, startMode, now);
            db.FeeParticipants.Add(participant);
            db.FeeEvents.Add(FeeEvent.Create(ac.AcademyId, fee.Id, "participant_joined", JsonSerializer.Serialize(new { player.Id, StartMode = startMode.ToString() }, JsonOpts), ac.UserId, now));
            added++;
        }

        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "fee.participants_added", "fee", fee.Id.ToString(),
            after: new { added, startMode = startMode.ToString() }, ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);

        return Results.Ok(new { added, skipped = playerIds.Count - added, total = existing.Count + added });
    }

    private static async Task<IResult> Activate(
        Guid id,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        FeeService feeService, IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var fee = await LoadFeeAsync(db, id, ct);
        await RequireFeeManagerAsync(db, ac, fee, ct);
        if (fee.Status != FeeStatus.Draft)
        {
            throw new ApiException(409, "La cuota ya fue activada o cerrada.");
        }

        if (!await db.FeeParticipants.AnyAsync(p => p.FeeId == fee.Id, ct))
        {
            throw new ApiException(409, "Agrega participantes antes de activar la cuota.");
        }

        fee.Activate(clock.UtcNow);
        db.FeeEvents.Add(FeeEvent.Create(ac.AcademyId, fee.Id, "activated", "{}", ac.UserId, clock.UtcNow));
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "fee.activated", "fee", fee.Id.ToString(),
            after: new { fee.Name }, ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        return Results.Ok(await BuildSummaryAsync(db, feeService, fee, ct));
    }

    private static async Task<IResult> ChangeRules(
        Guid id,
        ChangeRulesRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var fee = await LoadFeeAsync(db, id, ct);
        await RequireFeeManagerAsync(db, ac, fee, ct);
        var before = fee.RuleVersion;
        try
        {
            fee.ChangeRules(req.RulesText, clock.UtcNow);
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, "Reglas inválidas.", ex.Message);
        }

        db.FeeEvents.Add(FeeEvent.Create(ac.AcademyId, fee.Id, "rules_changed", JsonSerializer.Serialize(new { from = before, to = fee.RuleVersion }, JsonOpts), ac.UserId, clock.UtcNow));
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "fee.rules_changed", "fee", fee.Id.ToString(),
            before: new { RuleVersion = before }, after: new { fee.RuleVersion }, ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        return Results.Ok(new { fee.Id, fee.RuleVersion, fee.RulesText });
    }

    private static async Task<IResult> ChangeDeliveryMethod(
        Guid id,
        ChangeDeliveryMethodRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        INotificationService notifications, IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var fee = await LoadFeeAsync(db, id, ct);
        await RequireFeeManagerAsync(db, ac, fee, ct);
        if (fee.Status != FeeStatus.Active)
        {
            throw new ApiException(409, "Solo una cuota activa puede cambiar el método de entrega.");
        }

        var method = ParseEnum<DeliveryMethod>(req.DeliveryMethod, "deliveryMethod");
        var before = fee.DeliveryMethod.ToString();
        if (fee.DeliveryMethod == method)
        {
            return Results.Ok(new { fee.Id, deliveryMethod = before, changed = false });
        }

        fee.ChangeDeliveryMethod(method, clock.UtcNow);
        db.FeeEvents.Add(FeeEvent.Create(ac.AcademyId, fee.Id, "method_changed", JsonSerializer.Serialize(new { from = before, to = method.ToString() }, JsonOpts), ac.UserId, clock.UtcNow));
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "fee.method_changed", "fee", fee.Id.ToString(),
            before: new { DeliveryMethod = before }, after: new { DeliveryMethod = method.ToString() }, ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);

        var playerIds = await db.FeeParticipants.Where(p => p.FeeId == fee.Id && p.Status == FeeParticipantStatus.Active).Select(p => p.PlayerId).ToListAsync(ct);
        foreach (var playerId in playerIds)
        {
            await notifications.NotifyPlayerAsync(
                ac.AcademyId, playerId, "fee_method_changed", "Cambió el método de entrega de la cuota",
                $"La cuota «{fee.Name}» ahora usa el método {method}. Revisa las reglas con tu acudiente.",
                JsonSerializer.Serialize(new { feeId = fee.Id, method = method.ToString() }, JsonOpts),
                dedupeKey: $"fee-method:{fee.Id}:{fee.Version}", cancellationToken: ct);
        }

        return Results.Ok(new { fee.Id, deliveryMethod = method.ToString(), changed = true });
    }

    // ------------------------------------------------------------------ vista del acudiente / jugadora

    private static async Task<List<Guid>> LinkedPlayerIdsAsync(VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        var ids = new HashSet<Guid>();
        if (ac.IsGuardian)
        {
            foreach (var id in await db.PlayerGuardians.Where(g => g.GuardianMembershipId == ac.MembershipId && g.UnlinkedAt == null).Select(g => g.PlayerId).ToListAsync(ct))
            {
                ids.Add(id);
            }
        }

        if (ac.IsPlayer)
        {
            foreach (var id in await db.Players.Where(p => p.UserId == ac.UserId).Select(p => p.Id).ToListAsync(ct))
            {
                ids.Add(id);
            }
        }

        return ids.ToList();
    }

    private static async Task<IResult> ListMine(
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var playerIds = await LinkedPlayerIdsAsync(db, ac, ct);
        if (playerIds.Count == 0)
        {
            return Results.Ok(Array.Empty<MyFeeItemDto>());
        }

        var rows = await (
            from p in db.FeeParticipants.AsNoTracking()
            join f in db.Fees.AsNoTracking() on p.FeeId equals f.Id
            join pl in db.Players.AsNoTracking() on p.PlayerId equals pl.Id
            where playerIds.Contains(p.PlayerId) && f.DeletedAt == null
            orderby f.CreatedAt descending
            select new { Fee = f, Participant = p, PlayerName = pl.FullName }).ToListAsync(ct);

        var result = new List<MyFeeItemDto>();
        foreach (var row in rows)
        {
            var accepted = await db.FeeRuleAcceptances.AnyAsync(a => a.FeeParticipantId == row.Participant.Id && a.RuleVersion == row.Fee.RuleVersion, ct);
            var hasDeliveries = await db.FeeDeliveries.AnyAsync(d => d.FeeId == row.Fee.Id && d.PlayerId == row.Participant.PlayerId, ct);
            var myPayments = await db.LedgerEntries.AsNoTracking()
                .Where(l => l.FeeId == row.Fee.Id && l.PlayerId == row.Participant.PlayerId && (l.EntryType == LedgerEntryType.Payment || l.EntryType == LedgerEntryType.PaymentReversal) && l.PotAmount != 0)
                .SumAsync(l => (decimal?)l.Amount, ct) ?? 0m;
            var outstanding = Math.Max(0m, -myPayments - row.Fee.Amount); // aproximación solo para el listado; el detalle usa FIFO
            result.Add(new MyFeeItemDto(row.Fee.Id, row.Fee.Name, row.Fee.Purpose, row.Participant.PlayerId, row.PlayerName, row.Participant.Status.ToString(), accepted, outstanding, hasDeliveries));
        }

        return Results.Ok(result);
    }

    private static async Task<IResult> MyView(
        Guid id,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        FeeAccounting accounting, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var fee = await LoadFeeAsync(db, id, ct);
        var playerIds = await LinkedPlayerIdsAsync(db, ac, ct);
        var participantRows = await db.FeeParticipants.AsNoTracking().Where(p => p.FeeId == fee.Id).ToListAsync(ct);
        var mine = participantRows.Where(p => playerIds.Contains(p.PlayerId)).ToList();
        if (mine.Count == 0)
        {
            throw new ApiException(404, "Cuota no encontrada para tus jugadoras.");
        }

        var today = DateOnly.FromDateTime(clock.UtcNow.UtcDateTime);
        var accounts = await accounting.GetAccountsAsync(fee.Id, today, ct);
        var playerNames = await db.Players.AsNoTracking().Where(p => mine.Select(m => m.PlayerId).Contains(p.Id)).ToDictionaryAsync(p => p.Id, p => p.FullName, ct);

        var payments = await db.Payments.AsNoTracking().Where(p => p.FeeId == fee.Id && mine.Select(m => m.PlayerId).Contains(p.PlayerId)).OrderByDescending(p => p.CreatedAt).ToListAsync(ct);
        var reversedIds = await db.PaymentReversals.AsNoTracking().Where(r => payments.Select(p => p.Id).Contains(r.PaymentId)).Select(r => r.PaymentId).ToListAsync(ct);
        var deliveries = await db.FeeDeliveries.AsNoTracking().Where(d => d.FeeId == fee.Id && mine.Select(m => m.PlayerId).Contains(d.PlayerId)).OrderBy(d => d.DeliveredOn).ToListAsync(ct);
        var acceptances = await db.FeeRuleAcceptances.AsNoTracking().Where(a => mine.Select(m => m.Id).Contains(a.FeeParticipantId)).ToListAsync(ct);

        var participations = new List<MyParticipationDto>();
        foreach (var p in mine)
        {
            var acc = accounts[p.PlayerId];
            var acceptedVersion = acceptances.Where(a => a.FeeParticipantId == p.Id).OrderByDescending(a => a.AcceptedAt).Select(a => (int?)a.RuleVersion).FirstOrDefault();
            var playerPayments = payments.Where(pay => pay.PlayerId == p.PlayerId).Select(pay => ToPayment(pay, reversedIds.Contains(pay.Id))).ToArray();
            var playerDeliveries = deliveries.Where(d => d.PlayerId == p.PlayerId).Select(d => ToDelivery(d, playerNames.TryGetValue(p.PlayerId, out var n) ? n : string.Empty)).ToArray();
            participations.Add(new MyParticipationDto(
                p.Id, p.PlayerId, playerNames.TryGetValue(p.PlayerId, out var name) ? name : string.Empty, p.Status.ToString(), p.StartMode.ToString(), p.JoinedOn,
                acceptedVersion == fee.RuleVersion, acceptedVersion,
                acc.Charges.Select(c => new ChargeStateDto(c.Charge.Id, c.Charge.PeriodKey, c.Charge.PeriodStart, c.Charge.DueDate, c.Charge.Amount, c.ExemptApplied, c.PaidApplied, c.Outstanding, c.Status)).ToArray(),
                acc.Outstanding, acc.TotalPaid, playerPayments, playerDeliveries));
        }

        var collected = await accounting.CollectedAsync(fee.Id, ct);
        decimal? goalProgress = fee.GoalAmount is > 0 ? Math.Round(Math.Min(collected / fee.GoalAmount.Value, 1m) * 100m, 1) : null;

        return Results.Ok(new MyFeeDto(
            fee.Id, fee.Name, fee.Purpose, fee.Status.ToString(), fee.Amount, fee.Frequency.ToString(), fee.StartsOn, fee.EndsOn,
            fee.GoalAmount, fee.GoalDescription, collected, goalProgress, fee.RulesText, fee.RuleVersion,
            fee.DeliveryMethod.ToString(), fee.BallPrice, participations.ToArray()));
    }

    private static async Task<IResult> AcceptRules(
        Guid id,
        Guid participantId,
        AcceptFeeRulesRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        FeeService feeService, INotificationService notifications, IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var fee = await LoadFeeAsync(db, id, ct);
        var participant = await db.FeeParticipants.FirstOrDefaultAsync(p => p.Id == participantId && p.FeeId == fee.Id, ct)
            ?? throw new ApiException(404, "Participación no encontrada.");

        if (!await ac.IsGuardianOfAsync(participant.PlayerId, ct))
        {
            throw new ApiException(403, "Solo el acudiente vinculado puede aceptar las reglas de la cuota.");
        }

        if (fee.Status != FeeStatus.Active)
        {
            throw new ApiException(409, "La cuota no está activa.");
        }

        if (participant.Status != FeeParticipantStatus.PendingAcceptance)
        {
            throw new ApiException(409, "Las reglas ya fueron aceptadas o la participación no está pendiente.");
        }

        if (req.RuleVersion != fee.RuleVersion)
        {
            throw new ApiException(409, "Las reglas cambiaron de versión; recarga la cuota y acepta la versión vigente.");
        }

        var now = clock.UtcNow;
        await using var tx = await db.Database.BeginTransactionAsync(ct);
        await LockFeeAsync(db, fee.Id, ct);

        db.FeeRuleAcceptances.Add(FeeRuleAcceptance.Create(ac.AcademyId, participant.Id, ac.UserId, req.RuleVersion, req.RulesTextHash, req.EvidenceJson, now));
        participant.Accept(now);
        var created = await feeService.GenerateChargesUpToAsync(fee, participant, DateOnly.FromDateTime(now.UtcDateTime), ac.UserId, ct);
        db.FeeEvents.Add(FeeEvent.Create(ac.AcademyId, fee.Id, "rules_accepted", JsonSerializer.Serialize(new { participant.PlayerId, req.RuleVersion, charges = created }, JsonOpts), ac.UserId, now));
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "fee.rules_accepted", "fee_participant", participant.Id.ToString(),
            after: new { participant.PlayerId, req.RuleVersion, chargesCreated = created }, ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        await tx.CommitAsync(ct);

        // Aviso al instante al personal del equipo de la cuota: el acudiente aceptó las reglas.
        if (fee.TeamId is not null)
        {
            var playerName = await db.Players.AsNoTracking().Where(p => p.Id == participant.PlayerId).Select(p => p.FullName).FirstOrDefaultAsync(ct) ?? "Una jugadora";
            await notifications.NotifyTeamStaffAsync(
                ac.AcademyId, fee.TeamId.Value, "fee_rules_accepted", "Reglas de cuota aceptadas",
                $"{playerName} aceptó las reglas de «{fee.Name}» (cargos generados: {created}).",
                JsonSerializer.Serialize(new { feeId = fee.Id, participantId = participant.Id, playerId = participant.PlayerId }, JsonOpts),
                dedupeKey: $"fee-accepted:{participant.Id}:{fee.RuleVersion}", cancellationToken: ct);
        }

        return Results.Ok(new { participantId = participant.Id, status = participant.Status.ToString(), chargesCreated = created, fee.RuleVersion });
    }

    // ------------------------------------------------------------------ pagos

    private static async Task<IResult> RecordPayment(
        Guid id,
        RecordPaymentRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        FeeService feeService, INotificationService notifications, IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var fee = await LoadFeeAsync(db, id, ct);
        await RequireFeeManagerAsync(db, ac, fee, ct);
        if (fee.Status != FeeStatus.Active)
        {
            throw new ApiException(409, "Solo se pueden registrar pagos en una cuota activa.");
        }

        var participant = await db.FeeParticipants.FirstOrDefaultAsync(p => p.FeeId == fee.Id && p.PlayerId == req.PlayerId, ct)
            ?? throw new ApiException(404, "La jugadora no participa en la cuota.");
        if (participant.Status == FeeParticipantStatus.PendingAcceptance)
        {
            throw new ApiException(409, "Las reglas de la cuota aún no han sido aceptadas por el acudiente.");
        }

        if (participant.Status == FeeParticipantStatus.Withdrawn)
        {
            throw new ApiException(409, "La participante está retirada de la cuota.");
        }

        var now = clock.UtcNow;
        var paidOn = req.PaidOn ?? DateOnly.FromDateTime(now.UtcDateTime);
        Payment payment;
        try
        {
            await using var tx = await db.Database.BeginTransactionAsync(ct);
            await LockFeeAsync(db, fee.Id, ct);
            payment = feeService.AddPayment(fee, req.PlayerId, req.Amount, paidOn, req.Method, req.Reference, req.Notes, null, ac.UserId, ac.MembershipId, now);
            db.FeeEvents.Add(FeeEvent.Create(ac.AcademyId, fee.Id, "payment_registered", JsonSerializer.Serialize(new { paymentId = payment.Id, req.PlayerId, req.Amount, paidOn }, JsonOpts), ac.UserId, now));
            await audit.LogAsync(
                ac.AcademyId, ac.UserId, ac.MembershipId, "payment.recorded", "payment", payment.Id.ToString(),
                after: new { payment.PlayerId, payment.Amount, payment.PaidOn, payment.Method, payment.Reference },
                ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
            await db.SaveChangesAsync(ct);
            await tx.CommitAsync(ct);
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, "Datos del pago inválidos.", ex.Message);
        }

        await notifications.NotifyPlayerAsync(
            ac.AcademyId, req.PlayerId, "payment_registered", "Pago registrado",
            $"Se registró un pago de B/. {payment.Amount:0.00} en la cuota «{fee.Name}».",
            JsonSerializer.Serialize(new { feeId = fee.Id, paymentId = payment.Id, amount = payment.Amount }, JsonOpts),
            dedupeKey: $"payment:{payment.Id}", cancellationToken: ct);

        return Results.Created($"/api/v1/fees/{fee.Id}/payments/{payment.Id}", ToPayment(payment, false));
    }

    private static async Task<IResult> CorrectPayment(
        Guid id,
        Guid paymentId,
        CorrectPaymentRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        FeeService feeService, IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var fee = await LoadFeeAsync(db, id, ct);
        await RequireFeeManagerAsync(db, ac, fee, ct);

        var original = await db.Payments.FirstOrDefaultAsync(p => p.Id == paymentId && p.FeeId == fee.Id, ct)
            ?? throw new ApiException(404, "Pago no encontrado.");
        if (await db.PaymentReversals.AnyAsync(r => r.PaymentId == original.Id, ct))
        {
            throw new ApiException(409, "El pago ya fue reversado/corregido.");
        }

        var now = clock.UtcNow;
        var paidOn = req.PaidOn ?? original.PaidOn;
        try
        {
            await using var tx = await db.Database.BeginTransactionAsync(ct);
            await LockFeeAsync(db, fee.Id, ct);
            await feeService.ReversePaymentAsync(fee, original, req.Reason, ac.UserId, ac.MembershipId, now, ct);
            // La reversa se aplica primero para que la caja nunca quede negativa por el orden de inserción.
            await db.SaveChangesAsync(ct);
            var replacement = feeService.AddPayment(fee, original.PlayerId, req.Amount, paidOn, req.Method, req.Reference, req.Notes, original.Id, ac.UserId, ac.MembershipId, now);
            db.FeeEvents.Add(FeeEvent.Create(ac.AcademyId, fee.Id, "payment_corrected", JsonSerializer.Serialize(new { originalPaymentId = original.Id, newPaymentId = replacement.Id, req.Reason }, JsonOpts), ac.UserId, now));
            await audit.LogAsync(
                ac.AcademyId, ac.UserId, ac.MembershipId, "payment.corrected", "payment", original.Id.ToString(),
                before: new { original.Amount, original.PaidOn, original.Method },
                after: new { replacement.Id, replacement.Amount, replacement.PaidOn, replacement.Method, req.Reason },
                ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
            await db.SaveChangesAsync(ct);
            await tx.CommitAsync(ct);

            return Results.Created($"/api/v1/fees/{fee.Id}/payments/{replacement.Id}", new { reversalOf = original.Id, payment = ToPayment(replacement, false) });
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, "Datos de la corrección inválidos.", ex.Message);
        }
        catch (InvalidOperationException ex)
        {
            throw new ApiException(409, ex.Message);
        }
    }

    // ------------------------------------------------------------------ exoneración y retiro

    private static async Task<IResult> ExemptParticipant(
        Guid id,
        Guid participantId,
        ExemptParticipantRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        FeeService feeService, FeeAccounting accounting, IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var fee = await LoadFeeAsync(db, id, ct);
        await RequireFeeManagerAsync(db, ac, fee, ct);
        var participant = await db.FeeParticipants.FirstOrDefaultAsync(p => p.Id == participantId && p.FeeId == fee.Id, ct)
            ?? throw new ApiException(404, "Participación no encontrada.");
        if (participant.Status != FeeParticipantStatus.Active)
        {
            throw new ApiException(409, "Solo una participante activa puede exonerarse.");
        }

        var now = clock.UtcNow;
        await using var tx = await db.Database.BeginTransactionAsync(ct);
        await LockFeeAsync(db, fee.Id, ct);
        var accounts = await accounting.GetAccountsAsync(fee.Id, DateOnly.FromDateTime(now.UtcDateTime), ct);
        var account = accounts[participant.PlayerId];
        if (account.Outstanding <= 0m)
        {
            throw new ApiException(409, "La participante no tiene saldo pendiente por exonerar.");
        }

        feeService.AddExemption(fee, participant.PlayerId, account.Outstanding, $"Exoneración: {req.Reason}", ac.UserId, now);
        db.FeeEvents.Add(FeeEvent.Create(ac.AcademyId, fee.Id, "participant_exempted", JsonSerializer.Serialize(new { participant.PlayerId, amount = account.Outstanding, req.Reason }, JsonOpts), ac.UserId, now));
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "fee.exempted", "fee_participant", participant.Id.ToString(),
            after: new { participant.PlayerId, amount = account.Outstanding, req.Reason },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        await tx.CommitAsync(ct);

        return Results.Ok(new { participantId = participant.Id, exempted = account.Outstanding });
    }

    private static async Task<IResult> WithdrawParticipant(
        Guid id,
        Guid participantId,
        WithdrawParticipantRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        FeeService feeService, IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var fee = await LoadFeeAsync(db, id, ct);
        await RequireFeeManagerAsync(db, ac, fee, ct);
        if (fee.Status != FeeStatus.Active)
        {
            throw new ApiException(409, "Solo se puede retirar de una cuota activa.");
        }

        var participant = await db.FeeParticipants.FirstOrDefaultAsync(p => p.Id == participantId && p.FeeId == fee.Id, ct)
            ?? throw new ApiException(404, "Participación no encontrada.");
        var decision = ParseEnum<WithdrawalDecision>(req.Decision, "decision");
        var now = clock.UtcNow;
        var withdrawnOn = req.WithdrawnOn ?? DateOnly.FromDateTime(now.UtcDateTime);

        try
        {
            await using var tx = await db.Database.BeginTransactionAsync(ct);
            await LockFeeAsync(db, fee.Id, ct);
            var withdrawal = await feeService.WithdrawAsync(fee, participant, withdrawnOn, decision, req.Reason, ac.UserId, now, ct);
            await audit.LogAsync(
                ac.AcademyId, ac.UserId, ac.MembershipId, "fee.participant_withdrawn", "fee_participant", participant.Id.ToString(),
                after: new { participant.PlayerId, decision = decision.ToString(), withdrawal.Amount, withdrawal.DifferenceShown },
                ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
            await db.SaveChangesAsync(ct);
            await tx.CommitAsync(ct);

            return Results.Ok(new WithdrawalDto(withdrawal.Id, withdrawal.FeeId, withdrawal.FeeParticipantId, withdrawal.PlayerId, withdrawal.WithdrawnOn, withdrawal.HasReceivedBall, withdrawal.Decision.ToString(), withdrawal.Amount, withdrawal.DifferenceShown, withdrawal.Reason));
        }
        catch (InvalidOperationException ex)
        {
            throw new ApiException(409, ex.Message);
        }
    }

    // ------------------------------------------------------------------ entregas de balón

    private static async Task<IResult> DrawLottery(
        Guid id,
        DeliveryDrawRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        FeeService feeService, IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var fee = await LoadFeeAsync(db, id, ct);
        await RequireFeeManagerAsync(db, ac, fee, ct);

        try
        {
            await using var tx = await db.Database.BeginTransactionAsync(ct);
            await LockFeeAsync(db, fee.Id, ct);
            var draw = await feeService.DrawLotteryAsync(fee, req.RoundNo, ac.UserId, clock.UtcNow, ct);
            await audit.LogAsync(
                ac.AcademyId, ac.UserId, ac.MembershipId, "fee.lottery_drawn", "fee_lottery_draw", draw.Id.ToString(),
                after: new { draw.RoundNo, draw.Seed, draw.Algorithm }, ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
            await db.SaveChangesAsync(ct);
            await tx.CommitAsync(ct);
            return Results.Ok(new { draw.Id, draw.RoundNo, draw.Seed, draw.Algorithm, order = JsonSerializer.Deserialize<List<Guid>>(draw.ResultJson) });
        }
        catch (InvalidOperationException ex)
        {
            throw new ApiException(409, ex.Message);
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, "Datos del sorteo inválidos.", ex.Message);
        }
    }

    private static async Task<IResult> RecordDelivery(
        Guid id,
        RecordDeliveryRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        FeeService feeService, FeeAccounting accounting, INotificationService notifications, IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var fee = await LoadFeeAsync(db, id, ct);
        await RequireFeeManagerAsync(db, ac, fee, ct);
        var now = clock.UtcNow;
        var deliveredOn = req.DeliveredOn ?? DateOnly.FromDateTime(now.UtcDateTime);

        try
        {
            await using var tx = await db.Database.BeginTransactionAsync(ct);
            await LockFeeAsync(db, fee.Id, ct);
            var maxRound = await db.FeeDeliveries.Where(d => d.FeeId == fee.Id && d.PlayerId == req.PlayerId).MaxAsync(d => (int?)d.RoundNo, ct) ?? 0;
            var round = req.RoundNo ?? maxRound + 1;
            var delivery = await feeService.RegisterDeliveryAsync(fee, req.PlayerId, round, req.UnitCost, deliveredOn, req.Notes, ac.UserId, now, ct);
            await audit.LogAsync(
                ac.AcademyId, ac.UserId, ac.MembershipId, "fee.delivery_registered", "fee_delivery", delivery.Id.ToString(),
                after: new { delivery.PlayerId, delivery.RoundNo, delivery.UnitCost, delivery.DeliveredOn },
                ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
            await db.SaveChangesAsync(ct);
            var pot = await accounting.PotBalanceAsync(fee.Id, ct);
            await tx.CommitAsync(ct);

            var playerName = await db.Players.Where(p => p.Id == req.PlayerId).Select(p => p.FullName).FirstOrDefaultAsync(ct) ?? string.Empty;
            await notifications.NotifyPlayerAsync(
                ac.AcademyId, req.PlayerId, "ball_delivery", "Entrega de balón registrada",
                $"Se registró la entrega del balón (ronda {round}) de la cuota «{fee.Name}». El acudiente debe confirmarla.",
                JsonSerializer.Serialize(new { feeId = fee.Id, deliveryId = delivery.Id, round }, JsonOpts),
                dedupeKey: $"delivery:{delivery.Id}", cancellationToken: ct);

            return Results.Created($"/api/v1/fees/{fee.Id}/deliveries/{delivery.Id}", new { delivery = ToDelivery(delivery, playerName), potBalance = pot });
        }
        catch (InvalidOperationException ex)
        {
            throw new ApiException(409, ex.Message);
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, "Datos de la entrega inválidos.", ex.Message);
        }
    }

    private static async Task<IResult> ConfirmDelivery(
        Guid id,
        Guid deliveryId,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var fee = await LoadFeeAsync(db, id, ct);
        var delivery = await db.FeeDeliveries.FirstOrDefaultAsync(d => d.Id == deliveryId && d.FeeId == fee.Id, ct)
            ?? throw new ApiException(404, "Entrega no encontrada.");
        if (!await ac.IsGuardianOfAsync(delivery.PlayerId, ct))
        {
            throw new ApiException(403, "Solo el acudiente vinculado a la jugadora puede confirmar la entrega.");
        }

        if (delivery.GuardianConfirmedAt is null)
        {
            delivery.ConfirmByGuardian(ac.UserId, clock.UtcNow);
            await audit.LogAsync(
                ac.AcademyId, ac.UserId, ac.MembershipId, "fee.delivery_confirmed", "fee_delivery", delivery.Id.ToString(),
                after: new { delivery.PlayerId, delivery.RoundNo }, ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
            await db.SaveChangesAsync(ct);
        }

        var playerName = await db.Players.Where(p => p.Id == delivery.PlayerId).Select(p => p.FullName).FirstOrDefaultAsync(ct) ?? string.Empty;
        return Results.Ok(ToDelivery(delivery, playerName));
    }

    private static async Task<IResult> ListDeliveries(
        Guid id,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var fee = await LoadFeeAsync(db, id, ct);
        var linked = await LinkedPlayerIdsAsync(db, ac, ct);
        var isManager = ac.IsAdmin || (ac.IsCoach && fee.TeamId is not null && await ac.IsStaffOfTeamAsync(fee.TeamId.Value, ct));
        if (!isManager && linked.Count == 0)
        {
            await RequireFeeManagerAsync(db, ac, fee, ct);
        }

        var query = db.FeeDeliveries.AsNoTracking().Where(d => d.FeeId == fee.Id);
        if (!isManager)
        {
            query = query.Where(d => linked.Contains(d.PlayerId));
        }

        var names = await db.Players.AsNoTracking().ToDictionaryAsync(p => p.Id, p => p.FullName, ct);
        var deliveries = await query.OrderBy(d => d.RoundNo).ThenBy(d => d.DeliveredOn).ToListAsync(ct);
        var draws = await db.FeeLotteryDraws.AsNoTracking().Where(d => d.FeeId == fee.Id).OrderBy(d => d.RoundNo)
            .Select(d => new { d.RoundNo, d.Seed, d.Algorithm, d.DrawnAt, d.ResultJson }).ToListAsync(ct);

        return Results.Ok(new
        {
            deliveries = deliveries.Select(d => ToDelivery(d, names.TryGetValue(d.PlayerId, out var n) ? n : string.Empty)),
            potBalance = await db.LedgerEntries.AsNoTracking().Where(l => l.FeeId == fee.Id).SumAsync(l => (decimal?)l.PotAmount, ct) ?? 0m,
            draws = draws.Select(d => new { d.RoundNo, d.Seed, d.Algorithm, d.DrawnAt, order = JsonSerializer.Deserialize<List<Guid>>(d.ResultJson) })
        });
    }

    private static async Task<IResult> ListFeeEvents(
        Guid id,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var fee = await LoadFeeAsync(db, id, ct);
        await RequireFeeManagerAsync(db, ac, fee, ct);
        var events = await db.FeeEvents.AsNoTracking().Where(e => e.FeeId == fee.Id).OrderBy(e => e.CreatedAt)
            .Select(e => new { e.Id, e.Type, e.PayloadJson, e.ActorUserId, e.CreatedAt }).ToListAsync(ct);
        return Results.Ok(events);
    }
}
