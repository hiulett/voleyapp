using System.Security.Claims;
using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using VoleyApp.Api.Http;
using VoleyApp.Api.Services;
using VoleyApp.Application.Abstractions;
using VoleyApp.Domain;
using VoleyApp.Infrastructure.Persistence;

namespace VoleyApp.Api.Endpoints;

public sealed record SyncMutationDto(Guid MutationId, string Entity, Guid EntityId, string Op, long? BaseVersion, JsonElement Payload, DateTimeOffset? ClientRecordedAt);

public sealed record SyncPushRequest(string DeviceId, SyncMutationDto[] Mutations);

public sealed record SyncMutationResult(Guid MutationId, string Status, Guid EntityId, long? ServerVersion, Guid? ConflictId, string? Error);

public sealed record SyncPushResponse(SyncMutationResult[] Results, int Applied, int Duplicates, int Conflicts, int Rejected);

public sealed record SyncChange(Guid Id, string Entity, long ServerSeq, JsonElement Data);

public sealed record SyncPullResponse(SyncChange[] Changes, long NextCursor, bool HasMore);

public sealed record SyncBootstrapResponse(long Cursor, JsonElement Data);

public sealed record ResolveConflictRequest(string Resolution);

public sealed record TeamSyncDto(Guid Id, Guid CategoryId, string Name, string SeasonLabel);

public sealed record CategorySyncDto(Guid Id, string Name, int SortOrder);

public sealed record TeamPlayerSyncDto(Guid Id, Guid TeamId, Guid PlayerId, DateOnly JoinedOn, DateOnly? LeftOn);

public sealed record PlayerRosterSyncDto(Guid Id, string FullName, int? JerseyNumber, DateOnly BirthDate, string? Position);

public sealed record EventSyncDto(Guid Id, Guid TeamId, string Type, string Title, string? Location, DateTimeOffset StartsAt, DateTimeOffset EndsAt, string RecurrenceType, string? RecurrenceDays, DateOnly? RecurrenceUntil, string Status, long Version, Guid? PlanId);

public sealed record OccurrenceSyncDto(Guid Id, Guid EventId, Guid TeamId, DateTimeOffset OriginallyStartsAt, DateTimeOffset StartsAt, DateTimeOffset EndsAt, string? Location, string Status, string? ChangeReason, long Version);

public sealed record SessionSyncDto(Guid Id, Guid TeamId, string Status, DateTimeOffset ScheduledStart, DateTimeOffset ScheduledEnd, DateTimeOffset? StartedAt, DateTimeOffset? EndedAt, Guid? PlanTemplateId, string? Notes, long Version);

public sealed record MatchSyncDto(Guid Id, Guid TeamId, string Opponent, string? Location, string Status, DateTimeOffset ScheduledStart, DateTimeOffset ScheduledEnd, DateTimeOffset? StartedAt, DateTimeOffset? EndedAt, int? TeamScore, int? OpponentScore, string? SetsJson, string? Notes, long Version);

public sealed record SessionPlayerSyncDto(Guid Id, Guid? SessionId, Guid? MatchId, Guid PlayerId, bool CalledUp, long Version);

public sealed record AttendanceSyncDto(Guid Id, Guid? SessionId, Guid? MatchId, Guid PlayerId, string Status, string? Note, string Source, long Version);

public sealed record ActionSyncDto(Guid Id, Guid? SessionId, Guid? MatchId, Guid? SessionPlanItemId, Guid PlayerId, string Fundamental, int Rating, string? Zone, DateTimeOffset ClientCreatedAt, DateTimeOffset? VoidedAt);

public sealed record EffortSyncDto(Guid Id, Guid? SessionId, Guid? MatchId, Guid PlayerId, int Effort, long Version);

public sealed record ChallengeSyncDto(Guid Id, string Name, string? Description, string? Fundamental, int Attempts, string Protocol, string? Unit, bool IsActive);

public sealed record PhysicalTestSyncDto(Guid Id, string Name, string Protocol, string Unit, int? FrequencyMonths, bool IsActive);

public sealed record CommentSyncDto(Guid Id, Guid PlayerId, Guid? SessionId, string Body, DateTimeOffset CreatedAt, DateTimeOffset? DeletedAt, long Version);

public sealed record AbsenceNoticeSyncDto(Guid Id, Guid OccurrenceId, Guid PlayerId, string? Reason, DateTimeOffset CreatedAt);

public static class SyncEndpoints
{
    private static readonly JsonSerializerOptions JsonOpts = new(JsonSerializerDefaults.Web);

    private sealed record AttendancePayload(Guid? SessionId, Guid? MatchId, Guid PlayerId, string Status, string? Note, string? Source);

    private sealed record ActionPayload(Guid? SessionId, Guid? MatchId, Guid? SessionPlanItemId, Guid PlayerId, string Fundamental, int Rating, string? Zone, DateTimeOffset? ClientCreatedAt);

    private sealed record SessionCreatePayload(Guid TeamId, DateTimeOffset? ScheduledStart, DateTimeOffset? ScheduledEnd, bool StartNow, string? Notes);

    private sealed record MatchCreatePayload(Guid TeamId, string Opponent, string? Location, DateTimeOffset? ScheduledStart, DateTimeOffset? ScheduledEnd, bool StartNow, string? Notes);

    private sealed record MatchDetailsPayload(string? Opponent, string? Location, DateTimeOffset? ScheduledStart, DateTimeOffset? ScheduledEnd, string? Notes, string? SetsJson, int? TeamScore, int? OpponentScore);

    private sealed record VoidPayload(string? Reason);

    private sealed record SessionPlayerPayload(Guid? SessionId, Guid? MatchId, Guid PlayerId, bool CalledUp);

    private sealed record EffortPayload(Guid? SessionId, Guid? MatchId, Guid PlayerId, int Effort);

    private sealed record ActivityRef(Guid Id, bool IsMatch, Guid TeamId, bool IsOpen);

    public static void MapSyncEndpoints(this IEndpointRouteBuilder app)
    {
        var group = app.MapGroup("/api/v1/sync").WithTags("Sync").RequireAuthorization();
        group.MapPost("/push", Push);
        group.MapGet("/pull", Pull);
        group.MapGet("/bootstrap", Bootstrap);
        group.MapGet("/conflicts", ListConflicts);
        group.MapPost("/conflicts/{id:guid}/resolve", ResolveConflict);
    }

    // ------------------------------------------------------------------ PUSH

    private static async Task<IResult> Push(
        SyncPushRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, VoleyApp.Infrastructure.Fees.FeeService feeService, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        if (!ac.IsAdmin && !ac.IsStaff)
        {
            throw new ApiException(403, "Solo el personal de cancha puede sincronizar datos.");
        }

        if (req.Mutations is null || req.Mutations.Length == 0)
        {
            throw new ApiException(400, "El lote no contiene mutaciones.");
        }

        if (req.Mutations.Length > 500)
        {
            throw new ApiException(400, "Máximo 500 mutaciones por lote.");
        }

        var deviceId = string.IsNullOrWhiteSpace(req.DeviceId) ? "unknown" : req.DeviceId.Trim();
        if (deviceId.Length > 128)
        {
            deviceId = deviceId[..128];
        }

        var now = clock.UtcNow;
        var teamIds = (await ac.GetStaffTeamIdsAsync(ct)).ToHashSet();
        var results = new List<SyncMutationResult>(req.Mutations.Length);

        foreach (var mutation in req.Mutations)
        {
            var processed = await db.ProcessedMutations.AsNoTracking()
                .FirstOrDefaultAsync(p => p.MutationId == mutation.MutationId, ct);
            if (processed is not null)
            {
                var stored = JsonSerializer.Deserialize<SyncMutationResult>(processed.ResultJson, JsonOpts);
                results.Add(stored is null
                    ? new SyncMutationResult(mutation.MutationId, "duplicate", mutation.EntityId, null, null, null)
                    : stored with { Status = "duplicate" });
                continue;
            }

            var entity = (mutation.Entity ?? string.Empty).Trim().ToLowerInvariant();
            var op = (mutation.Op ?? string.Empty).Trim().ToLowerInvariant();
            SyncMutationResult result;
            var persisted = false;

            try
            {
                // Cada mutación es atómica (entidad + registro de idempotencia) y puede bloquear filas para
                // serializar anotaciones concurrentes de varias personas sobre la misma práctica.
                await using var tx = await db.Database.BeginTransactionAsync(ct);
                result = await ApplyOneAsync(ac, db, audit, feeService, mutation, entity, op, deviceId, teamIds, now, ct);
                db.ProcessedMutations.Add(ProcessedMutation.Create(
                    mutation.MutationId, ac.AcademyId, deviceId, ac.UserId, entity, JsonSerializer.Serialize(result, JsonOpts), now));
                await db.SaveChangesAsync(ct);
                await tx.CommitAsync(ct);
                persisted = true;
            }
            catch (ApiException ex)
            {
                db.ChangeTracker.Clear();
                result = new SyncMutationResult(mutation.MutationId, "rejected", mutation.EntityId, null, null, ex.Detail ?? ex.Title);
            }
            catch (Exception ex) when (ex is ArgumentException or InvalidOperationException or DbUpdateException)
            {
                db.ChangeTracker.Clear();
                result = new SyncMutationResult(mutation.MutationId, "rejected", mutation.EntityId, null, null, ex.Message);
            }

            if (!persisted)
            {
                db.ProcessedMutations.Add(ProcessedMutation.Create(
                    mutation.MutationId, ac.AcademyId, deviceId, ac.UserId, entity, JsonSerializer.Serialize(result, JsonOpts), now));
                await db.SaveChangesAsync(ct);
            }

            results.Add(result);
        }

        return Results.Ok(new SyncPushResponse(
            results.ToArray(),
            results.Count(r => r.Status == "applied"),
            results.Count(r => r.Status == "duplicate"),
            results.Count(r => r.Status == "conflict"),
            results.Count(r => r.Status == "rejected")));
    }

    private static async Task<SyncMutationResult> ApplyOneAsync(
        AcademyContext ac, VoleyDbContext db, IAuditService audit, VoleyApp.Infrastructure.Fees.FeeService feeService,
        SyncMutationDto m, string entity, string op,
        string deviceId, HashSet<Guid> teamIds, DateTimeOffset now, CancellationToken ct)
    {
        void RequireTeam(Guid teamId)
        {
            if (!teamIds.Contains(teamId))
            {
                throw new ApiException(403, "No tienes permisos sobre el equipo de este registro.");
            }
        }

        async Task<ActivityRef> ResolveActivityAsync(Guid? sessionId, Guid? matchId)
        {
            if ((sessionId is null) == (matchId is null))
            {
                throw new ApiException(400, "El registro debe indicar una sesión o un partido (exactamente uno).");
            }

            if (sessionId is not null)
            {
                var session = await db.Sessions.AsNoTracking().FirstOrDefaultAsync(s => s.Id == sessionId.Value, ct)
                    ?? throw new ApiException(404, "Sesión no encontrada.");
                RequireTeam(session.TeamId);
                return new ActivityRef(session.Id, false, session.TeamId, session.Status == SessionStatus.InProgress);
            }

            var match = await db.Matches.AsNoTracking().FirstOrDefaultAsync(x => x.Id == matchId!.Value, ct)
                ?? throw new ApiException(404, "Partido no encontrado.");
            RequireTeam(match.TeamId);
            return new ActivityRef(match.Id, true, match.TeamId, match.Status == MatchStatus.InProgress);
        }

        async Task<Session> SessionOf(Guid sessionId)
        {
            var session = await db.Sessions.FirstOrDefaultAsync(s => s.Id == sessionId, ct)
                ?? throw new ApiException(404, "Sesión no encontrada.");
            RequireTeam(session.TeamId);
            return session;
        }

        async Task<Match> MatchOf(Guid matchId)
        {
            var match = await db.Matches.FirstOrDefaultAsync(x => x.Id == matchId, ct)
                ?? throw new ApiException(404, "Partido no encontrado.");
            RequireTeam(match.TeamId);
            return match;
        }

        async Task<bool> IsRosteredAsync(ActivityRef activity, Guid playerId) => activity.IsMatch
            ? await db.SessionPlayers.AnyAsync(sp => sp.MatchId == activity.Id && sp.PlayerId == playerId, ct)
            : await db.SessionPlayers.AnyAsync(sp => sp.SessionId == activity.Id && sp.PlayerId == playerId, ct);

        switch (entity)
        {
            case "session":
            {
                if (op == "create")
                {
                    var existing = await db.Sessions.FirstOrDefaultAsync(s => s.Id == m.EntityId, ct);
                    if (existing is not null)
                    {
                        return new SyncMutationResult(m.MutationId, "duplicate", existing.Id, existing.Version, null, null);
                    }

                    var p = m.Payload.Deserialize<SessionCreatePayload>(JsonOpts) ?? throw new ApiException(400, "Payload de sesión inválido.");
                    RequireTeam(p.TeamId);
                    if (!await db.Teams.AnyAsync(t => t.Id == p.TeamId, ct))
                    {
                        throw new ApiException(404, "Equipo no encontrado.");
                    }

                    var (start, end) = ActivityHelpers.ResolveWindow(p.ScheduledStart, p.ScheduledEnd, p.StartNow, now);
                    var session = Session.Create(
                        ac.AcademyId, p.TeamId, start, end, p.StartNow, p.Notes, null, ac.UserId, now, m.EntityId);
                    db.Sessions.Add(session);
                    await ActivityHelpers.AddRosterAsync(db, ac.AcademyId, p.TeamId, session.Id, null, DateOnly.FromDateTime(start.UtcDateTime), now, ct);

                    await audit.LogAsync(
                        ac.AcademyId, ac.UserId, ac.MembershipId, "session.created", "session", session.Id.ToString(),
                        after: new { session.TeamId, Status = session.Status.ToString(), session.ScheduledStart, Source = "sync" },
                        ip: null, userAgent: null, cancellationToken: ct);
                    return new SyncMutationResult(m.MutationId, "applied", session.Id, session.Version, null, null);
                }

                if (op == "start")
                {
                    var session = await SessionOf(m.EntityId);
                    if (session.Status == SessionStatus.InProgress)
                    {
                        return new SyncMutationResult(m.MutationId, "duplicate", session.Id, session.Version, null, null);
                    }

                    session.Start(now);
                    await audit.LogAsync(
                        ac.AcademyId, ac.UserId, ac.MembershipId, "session.started", "session", session.Id.ToString(),
                        after: new { session.Status, session.StartedAt, Source = "sync" }, ip: null, userAgent: null, cancellationToken: ct);
                    return new SyncMutationResult(m.MutationId, "applied", session.Id, session.Version, null, null);
                }

                if (op == "close")
                {
                    var session = await SessionOf(m.EntityId);
                    if (m.BaseVersion is not null && m.BaseVersion != session.Version)
                    {
                        return await ConflictAsync(ac, db, "session", m, session.Version, JsonSerializer.Serialize(new VoidPayload(null), JsonOpts), deviceId, now, ct);
                    }

                    if (session.Status == SessionStatus.Completed)
                    {
                        return new SyncMutationResult(m.MutationId, "duplicate", session.Id, session.Version, null, null);
                    }

                    session.Close(ac.UserId, now);
                    await audit.LogAsync(
                        ac.AcademyId, ac.UserId, ac.MembershipId, "session.closed", "session", session.Id.ToString(),
                        after: new { Source = "sync" }, ip: null, userAgent: null, cancellationToken: ct);
                    // Cuotas por práctica: genera los cargos de las asistentes al cerrar la sesión (idempotente).
                    await feeService.GenerateForSessionAsync(session, ct);
                    return new SyncMutationResult(m.MutationId, "applied", session.Id, session.Version, null, null);
                }

                if (op == "reopen")
                {
                    var session = await SessionOf(m.EntityId);

                    // Misma regla que el endpoint online: solo entrenador del equipo o administrador, con auditoría.
                    var isCoachOfTeam = ac.IsCoach && await db.TeamStaff.AnyAsync(
                        s => s.TeamId == session.TeamId && s.MembershipId == ac.MembershipId && s.RemovedAt == null, ct);
                    if (!ac.IsAdmin && !isCoachOfTeam)
                    {
                        throw new ApiException(403, "Solo el entrenador o el administrador pueden reabrir una sesión finalizada.");
                    }

                    if (session.Status == SessionStatus.InProgress)
                    {
                        return new SyncMutationResult(m.MutationId, "duplicate", session.Id, session.Version, null, null);
                    }

                    session.Reopen(now);
                    await audit.LogAsync(
                        ac.AcademyId, ac.UserId, ac.MembershipId, "session.reopened", "session", session.Id.ToString(),
                        after: new { Status = session.Status.ToString(), Source = "sync" }, ip: null, userAgent: null, cancellationToken: ct);
                    return new SyncMutationResult(m.MutationId, "applied", session.Id, session.Version, null, null);
                }

                if (op == "cancel")
                {
                    var session = await SessionOf(m.EntityId);
                    session.Cancel(now);
                    await audit.LogAsync(
                        ac.AcademyId, ac.UserId, ac.MembershipId, "session.cancelled", "session", session.Id.ToString(),
                        after: new { Source = "sync" }, ip: null, userAgent: null, cancellationToken: ct);
                    return new SyncMutationResult(m.MutationId, "applied", session.Id, session.Version, null, null);
                }

                throw new ApiException(400, "Operación no soportada para session. Use create, start, close, reopen o cancel.");
            }

            case "match":
            {
                if (op == "create")
                {
                    var existing = await db.Matches.FirstOrDefaultAsync(x => x.Id == m.EntityId, ct);
                    if (existing is not null)
                    {
                        return new SyncMutationResult(m.MutationId, "duplicate", existing.Id, existing.Version, null, null);
                    }

                    var p = m.Payload.Deserialize<MatchCreatePayload>(JsonOpts) ?? throw new ApiException(400, "Payload de partido inválido.");
                    RequireTeam(p.TeamId);
                    if (!await db.Teams.AnyAsync(t => t.Id == p.TeamId, ct))
                    {
                        throw new ApiException(404, "Equipo no encontrado.");
                    }

                    var (start, end) = ActivityHelpers.ResolveWindow(p.ScheduledStart, p.ScheduledEnd, p.StartNow, now);
                    var match = Match.Create(
                        ac.AcademyId, p.TeamId, p.Opponent, p.Location, start, end, p.StartNow, p.Notes, ac.UserId, now, m.EntityId);
                    db.Matches.Add(match);
                    await ActivityHelpers.AddRosterAsync(db, ac.AcademyId, p.TeamId, null, match.Id, DateOnly.FromDateTime(start.UtcDateTime), now, ct);

                    await audit.LogAsync(
                        ac.AcademyId, ac.UserId, ac.MembershipId, "match.created", "match", match.Id.ToString(),
                        after: new { match.TeamId, match.Opponent, Status = match.Status.ToString(), Source = "sync" },
                        ip: null, userAgent: null, cancellationToken: ct);
                    return new SyncMutationResult(m.MutationId, "applied", match.Id, match.Version, null, null);
                }

                if (op == "start")
                {
                    var match = await MatchOf(m.EntityId);
                    if (match.Status == MatchStatus.InProgress)
                    {
                        return new SyncMutationResult(m.MutationId, "duplicate", match.Id, match.Version, null, null);
                    }

                    match.Start(now);
                    await audit.LogAsync(
                        ac.AcademyId, ac.UserId, ac.MembershipId, "match.started", "match", match.Id.ToString(),
                        after: new { match.Status, match.StartedAt, Source = "sync" }, ip: null, userAgent: null, cancellationToken: ct);
                    return new SyncMutationResult(m.MutationId, "applied", match.Id, match.Version, null, null);
                }

                if (op == "close")
                {
                    var match = await MatchOf(m.EntityId);
                    if (match.Status == MatchStatus.Played)
                    {
                        return new SyncMutationResult(m.MutationId, "duplicate", match.Id, match.Version, null, null);
                    }

                    match.Close(ac.UserId, now);
                    await audit.LogAsync(
                        ac.AcademyId, ac.UserId, ac.MembershipId, "match.closed", "match", match.Id.ToString(),
                        after: new { Source = "sync" }, ip: null, userAgent: null, cancellationToken: ct);
                    return new SyncMutationResult(m.MutationId, "applied", match.Id, match.Version, null, null);
                }

                if (op == "reopen")
                {
                    var match = await MatchOf(m.EntityId);
                    var isCoachOfTeam = ac.IsCoach && await db.TeamStaff.AnyAsync(
                        s => s.TeamId == match.TeamId && s.MembershipId == ac.MembershipId && s.RemovedAt == null, ct);
                    if (!ac.IsAdmin && !isCoachOfTeam)
                    {
                        throw new ApiException(403, "Solo el entrenador o el administrador pueden reabrir un partido finalizado.");
                    }

                    if (match.Status == MatchStatus.InProgress)
                    {
                        return new SyncMutationResult(m.MutationId, "duplicate", match.Id, match.Version, null, null);
                    }

                    match.Reopen(now);
                    return new SyncMutationResult(m.MutationId, "applied", match.Id, match.Version, null, null);
                }

                if (op == "upsert")
                {
                    var match = await MatchOf(m.EntityId);
                    var p = m.Payload.Deserialize<MatchDetailsPayload>(JsonOpts) ?? throw new ApiException(400, "Payload de partido inválido.");
                    match.UpdateDetails(
                        string.IsNullOrWhiteSpace(p.Opponent) ? match.Opponent : p.Opponent,
                        p.Location ?? match.Location,
                        p.ScheduledStart ?? match.ScheduledStart,
                        p.ScheduledEnd ?? match.ScheduledEnd,
                        p.Notes ?? match.Notes,
                        p.SetsJson ?? match.SetsJson,
                        p.TeamScore ?? match.TeamScore,
                        p.OpponentScore ?? match.OpponentScore,
                        now);
                    return new SyncMutationResult(m.MutationId, "applied", match.Id, match.Version, null, null);
                }

                if (op == "cancel")
                {
                    var match = await MatchOf(m.EntityId);
                    match.Cancel(now);
                    return new SyncMutationResult(m.MutationId, "applied", match.Id, match.Version, null, null);
                }

                throw new ApiException(400, "Operación no soportada para match. Use create, start, close, reopen, upsert o cancel.");
            }

            case "attendance":
            {
                var p = m.Payload.Deserialize<AttendancePayload>(JsonOpts) ?? throw new ApiException(400, "Payload de asistencia inválido.");
                if (!Enum.TryParse<AttendanceStatus>(p.Status, ignoreCase: true, out var status))
                {
                    throw new ApiException(400, "Estado de asistencia inválido. Use Present, Late, Absent o Excused.");
                }

                var source = string.IsNullOrWhiteSpace(p.Source) || !Enum.TryParse<AttendanceSource>(p.Source, ignoreCase: true, out var parsedSource)
                    ? AttendanceSource.Staff
                    : parsedSource;

                var activity = await ResolveActivityAsync(p.SessionId, p.MatchId);
                if (!activity.IsOpen)
                {
                    return new SyncMutationResult(m.MutationId, "rejected", m.EntityId, null, null, "session_closed: la actividad no está en curso.");
                }

                var row = await db.Attendance.FirstOrDefaultAsync(a => a.Id == m.EntityId, ct);
                if (row is null)
                {
                    // ¿Otro dispositivo ya creó la asistencia de esta jugadora para la misma actividad (con otro id)?
                    var other = activity.IsMatch
                        ? await db.Attendance.FirstOrDefaultAsync(a => a.MatchId == activity.Id && a.PlayerId == p.PlayerId, ct)
                        : await db.Attendance.FirstOrDefaultAsync(a => a.SessionId == activity.Id && a.PlayerId == p.PlayerId, ct);
                    if (other is not null)
                    {
                        var sameValue = other.Status == status
                            && string.Equals(other.Note ?? string.Empty, p.Note?.Trim() ?? string.Empty, StringComparison.Ordinal);
                        if (sameValue)
                        {
                            return new SyncMutationResult(m.MutationId, "duplicate", other.Id, other.Version, null, null);
                        }

                        // keep_client actualizará la fila existente (el conflicto apunta al id del servidor).
                        return await ConflictAsync(
                            ac, db, "attendance", m with { EntityId = other.Id }, other.Version,
                            JsonSerializer.Serialize(new AttendancePayload(other.SessionId, other.MatchId, other.PlayerId, other.Status.ToString(), other.Note, other.Source.ToString()), JsonOpts),
                            deviceId, now, ct);
                    }

                    if (!await IsRosteredAsync(activity, p.PlayerId))
                    {
                        throw new ApiException(400, activity.IsMatch ? "La jugadora no está convocada al partido." : "La jugadora no está convocada a la sesión.");
                    }

                    row = Attendance.Create(ac.AcademyId, p.SessionId, p.MatchId, p.PlayerId, status, source, ac.UserId, now, p.Note, m.EntityId);
                    db.Attendance.Add(row);
                    await audit.LogAsync(
                        ac.AcademyId, ac.UserId, ac.MembershipId, "attendance.recorded", "attendance", row.Id.ToString(),
                        after: new { row.SessionId, row.MatchId, row.PlayerId, Status = status.ToString() },
                        ip: null, userAgent: null, cancellationToken: ct);
                    return new SyncMutationResult(m.MutationId, "applied", row.Id, row.Version, null, null);
                }

                if (m.BaseVersion != row.Version)
                {
                    return await ConflictAsync(
                        ac, db, "attendance", m, row.Version,
                        JsonSerializer.Serialize(new AttendancePayload(row.SessionId, row.MatchId, row.PlayerId, row.Status.ToString(), row.Note, row.Source.ToString()), JsonOpts),
                        deviceId, now, ct);
                }

                row.Update(status, p.Note, source, ac.UserId, now);
                await audit.LogAsync(
                    ac.AcademyId, ac.UserId, ac.MembershipId, "attendance.updated", "attendance", row.Id.ToString(),
                    after: new { row.SessionId, row.MatchId, row.PlayerId, Status = status.ToString() },
                    ip: null, userAgent: null, cancellationToken: ct);
                return new SyncMutationResult(m.MutationId, "applied", row.Id, row.Version, null, null);
            }

            case "action_entry":
            {
                if (op == "void")
                {
                    var action = await db.ActionEntries.FirstOrDefaultAsync(a => a.Id == m.EntityId, ct)
                        ?? throw new ApiException(404, "Acción no encontrada.");
                    var actionTeamId = action.SessionId is not null
                        ? (await db.Sessions.AsNoTracking().Where(s => s.Id == action.SessionId).Select(s => s.TeamId).FirstOrDefaultAsync(ct))
                        : await db.Matches.AsNoTracking().Where(x => x.Id == action.MatchId).Select(x => x.TeamId).FirstOrDefaultAsync(ct);
                    RequireTeam(actionTeamId);
                    var closed = action.SessionId is not null
                        ? await db.Sessions.AsNoTracking().AnyAsync(s => s.Id == action.SessionId && s.Status == SessionStatus.Completed, ct)
                        : await db.Matches.AsNoTracking().AnyAsync(x => x.Id == action.MatchId && x.Status == MatchStatus.Played, ct);
                    if (closed)
                    {
                        var isCoachOfTeam = ac.IsCoach && await db.TeamStaff.AnyAsync(
                            s => s.TeamId == actionTeamId && s.MembershipId == ac.MembershipId && s.RemovedAt == null, ct);
                        if (!ac.IsAdmin && !isCoachOfTeam)
                        {
                            throw new ApiException(403, "Sesión cerrada: solo el entrenador o el administrador pueden anular acciones.");
                        }
                    }

                    if (action.VoidedAt is not null)
                    {
                        return new SyncMutationResult(m.MutationId, "duplicate", action.Id, null, null, null);
                    }

                    var reason = m.Payload.ValueKind == JsonValueKind.Object ? m.Payload.Deserialize<VoidPayload>(JsonOpts)?.Reason : null;
                    action.Void(ac.UserId, reason, now);
                    await audit.LogAsync(
                        ac.AcademyId, ac.UserId, ac.MembershipId, "action.voided", "action_entry", action.Id.ToString(),
                        after: new { action.SessionId, action.MatchId, action.PlayerId, Source = "sync" },
                        ip: null, userAgent: null, cancellationToken: ct);
                    return new SyncMutationResult(m.MutationId, "applied", action.Id, null, null, null);
                }

                if (op is not ("create" or "upsert"))
                {
                    throw new ApiException(400, "Operación no soportada para action_entry. Use create o void.");
                }

                // Idempotencia por identificador de cliente (la acción es inmutable).
                var existing = await db.ActionEntries.FirstOrDefaultAsync(a => a.Id == m.EntityId, ct);
                if (existing is not null)
                {
                    return new SyncMutationResult(m.MutationId, "duplicate", existing.Id, null, null, null);
                }

                var p = m.Payload.Deserialize<ActionPayload>(JsonOpts) ?? throw new ApiException(400, "Payload de acción inválido.");
                if (!Enum.TryParse<Fundamental>(p.Fundamental, ignoreCase: true, out var fundamental))
                {
                    throw new ApiException(400, "Fundamento inválido.");
                }

                var activity = await ResolveActivityAsync(p.SessionId, p.MatchId);
                if (!activity.IsOpen)
                {
                    return new SyncMutationResult(m.MutationId, "rejected", m.EntityId, null, null, "session_closed: la actividad no está en curso; reábrela para anular o registrar acciones.");
                }

                if (!activity.IsMatch)
                {
                    // Bloquea la fila de la sesión: serializa anotaciones concurrentes de varias personas y
                    // garantiza que el tope de intentos de un reto no se exceda entre dos dispositivos.
                    await db.Database.ExecuteSqlInterpolatedAsync(
                        $"SELECT 1 FROM public.sessions WHERE id = {activity.Id} FOR UPDATE", ct);
                }

                if (!await IsRosteredAsync(activity, p.PlayerId))
                {
                    throw new ApiException(400, activity.IsMatch ? "La jugadora no está convocada al partido." : "La jugadora no está convocada a la sesión.");
                }

                if (p.SessionPlanItemId is not null)
                {
                    if (activity.IsMatch)
                    {
                        throw new ApiException(400, "Los retos solo aplican a las prácticas.");
                    }

                    var challengeItem = await db.SessionPlanItems.AsNoTracking().FirstOrDefaultAsync(i => i.Id == p.SessionPlanItemId.Value && i.SessionId == activity.Id, ct)
                        ?? throw new ApiException(400, "El bloque de reto no pertenece a esta práctica.");
                    if (challengeItem.Kind != PlanItemKind.Challenge || challengeItem.ChallengeDefinitionId is null)
                    {
                        throw new ApiException(400, "El bloque indicado no es un reto medible.");
                    }

                    var restricted = await db.SessionPlanItemPlayers.AsNoTracking()
                        .Where(x => x.SessionPlanItemId == challengeItem.Id)
                        .Select(x => x.PlayerId).ToListAsync(ct);
                    if (restricted.Count > 0 && !restricted.Contains(p.PlayerId))
                    {
                        return new SyncMutationResult(m.MutationId, "rejected", m.EntityId, null, null, "challenge_not_assigned: el reto está limitado a otras jugadoras.");
                    }

                    var definition = await db.ChallengeDefinitions.AsNoTracking().FirstOrDefaultAsync(d => d.Id == challengeItem.ChallengeDefinitionId.Value, ct);
                    if (definition is not null)
                    {
                        var count = await db.ActionEntries.CountAsync(a => a.SessionId == activity.Id && a.SessionPlanItemId == challengeItem.Id && a.PlayerId == p.PlayerId && a.VoidedAt == null, ct);
                        if (count >= definition.Attempts)
                        {
                            return new SyncMutationResult(m.MutationId, "rejected", m.EntityId, null, null, $"challenge_complete: la jugadora ya completó los {definition.Attempts} intentos del reto.");
                        }
                    }
                }

                var entry = ActionEntry.Create(
                    m.EntityId, ac.AcademyId, activity.IsMatch ? null : activity.Id, activity.IsMatch ? activity.Id : null,
                    p.SessionPlanItemId, p.PlayerId, fundamental, p.Rating, p.Zone,
                    p.ClientCreatedAt ?? m.ClientRecordedAt ?? now, ac.UserId, now, m.MutationId);
                db.ActionEntries.Add(entry);
                return new SyncMutationResult(m.MutationId, "applied", entry.Id, null, null, null);
            }

            case "effort":
            {
                var p = m.Payload.Deserialize<EffortPayload>(JsonOpts) ?? throw new ApiException(400, "Payload de esfuerzo inválido.");
                var activity = await ResolveActivityAsync(p.SessionId, p.MatchId);
                if (!activity.IsOpen)
                {
                    return new SyncMutationResult(m.MutationId, "rejected", m.EntityId, null, null, "session_closed: la actividad no está en curso.");
                }

                var row = activity.IsMatch
                    ? await db.EffortEntries.FirstOrDefaultAsync(e => e.MatchId == activity.Id && e.PlayerId == p.PlayerId, ct)
                    : await db.EffortEntries.FirstOrDefaultAsync(e => e.SessionId == activity.Id && e.PlayerId == p.PlayerId, ct);
                if (row is null)
                {
                    row = EffortEntry.Create(ac.AcademyId, p.SessionId, p.MatchId, p.PlayerId, p.Effort, ac.UserId, now, m.EntityId == Guid.Empty ? null : m.EntityId);
                    db.EffortEntries.Add(row);
                    return new SyncMutationResult(m.MutationId, "applied", row.Id, row.Version, null, null);
                }

                if (m.BaseVersion is not null && m.BaseVersion != row.Version)
                {
                    return await ConflictAsync(
                        ac, db, "effort", m, row.Version,
                        JsonSerializer.Serialize(new EffortPayload(row.SessionId, row.MatchId, row.PlayerId, row.Effort), JsonOpts),
                        deviceId, now, ct);
                }

                row.Update(p.Effort, ac.UserId, now);
                return new SyncMutationResult(m.MutationId, "applied", row.Id, row.Version, null, null);
            }

            case "session_player":
            {
                var p = m.Payload.Deserialize<SessionPlayerPayload>(JsonOpts) ?? throw new ApiException(400, "Payload de convocatoria inválido.");
                var activity = await ResolveActivityAsync(p.SessionId, p.MatchId);
                if (!activity.IsOpen)
                {
                    return new SyncMutationResult(m.MutationId, "rejected", m.EntityId, null, null, "session_closed: la actividad no está en curso.");
                }

                var row = activity.IsMatch
                    ? await db.SessionPlayers.FirstOrDefaultAsync(sp => sp.MatchId == activity.Id && sp.PlayerId == p.PlayerId, ct)
                    : await db.SessionPlayers.FirstOrDefaultAsync(sp => sp.SessionId == activity.Id && sp.PlayerId == p.PlayerId, ct);
                if (row is null)
                {
                    row = activity.IsMatch
                        ? SessionPlayer.CreateForMatch(ac.AcademyId, activity.Id, p.PlayerId, p.CalledUp, m.EntityId == Guid.Empty ? null : m.EntityId)
                        : SessionPlayer.CreateForSession(ac.AcademyId, activity.Id, p.PlayerId, p.CalledUp, m.EntityId == Guid.Empty ? null : m.EntityId);
                    db.SessionPlayers.Add(row);
                    return new SyncMutationResult(m.MutationId, "applied", row.Id, row.Version, null, null);
                }

                if (m.BaseVersion is not null && m.BaseVersion != row.Version)
                {
                    return await ConflictAsync(
                        ac, db, "session_player", m, row.Version,
                        JsonSerializer.Serialize(new SessionPlayerPayload(row.SessionId, row.MatchId, row.PlayerId, row.CalledUp), JsonOpts),
                        deviceId, now, ct);
                }

                row.SetCalledUp(p.CalledUp);
                return new SyncMutationResult(m.MutationId, "applied", row.Id, row.Version, null, null);
            }

            default:
                throw new ApiException(400, $"Entidad de sincronización no soportada: '{entity}'. Use attendance, action_entry, session, match, session_player o effort.");
        }
    }

    private static Task<SyncMutationResult> ConflictAsync(
        AcademyContext ac, VoleyDbContext db, string entityType, SyncMutationDto m, long serverVersion,
        string serverPayloadJson, string deviceId, DateTimeOffset now, CancellationToken ct)
    {
        var clientJson = m.Payload.ValueKind == JsonValueKind.Undefined ? "{}" : m.Payload.GetRawText();
        var conflict = SyncConflict.Create(
            ac.AcademyId, entityType, m.EntityId, m.BaseVersion, serverVersion, clientJson, serverPayloadJson,
            m.MutationId, deviceId, ac.UserId, now);
        db.SyncConflicts.Add(conflict);
        return Task.FromResult(new SyncMutationResult(m.MutationId, "conflict", m.EntityId, serverVersion, conflict.Id, "version_conflict: otra persona modificó este registro. Resuelve el conflicto."));
    }

    // ------------------------------------------------------------------ PULL

    private static async Task<IResult> Pull(
        long? cursor, int? limit,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        if (!ac.IsAdmin && !ac.IsStaff)
        {
            throw new ApiException(403, "Solo el personal de cancha puede sincronizar datos.");
        }

        var teamIds = (await ac.GetStaffTeamIdsAsync(ct)).ToHashSet();
        var cur = Math.Max(0, cursor ?? 0);
        var take = Math.Clamp(limit ?? 200, 1, 500);
        var changes = new List<SyncChange>();

        var teams = await db.Teams.AsNoTracking().Where(t => teamIds.Contains(t.Id) && t.ServerSeq > cur).OrderBy(t => t.ServerSeq).Take(take).ToListAsync(ct);
        changes.AddRange(teams.Select(t => Change("team", t.Id, t.ServerSeq, new TeamSyncDto(t.Id, t.CategoryId, t.Name, t.SeasonLabel))));

        var categories = await db.Categories.AsNoTracking().Where(c => c.ServerSeq > cur).OrderBy(c => c.ServerSeq).Take(take).ToListAsync(ct);
        changes.AddRange(categories.Select(c => Change("category", c.Id, c.ServerSeq, new CategorySyncDto(c.Id, c.Name, c.SortOrder))));

        var teamPlayers = await db.TeamPlayers.AsNoTracking().Where(tp => teamIds.Contains(tp.TeamId) && tp.ServerSeq > cur).OrderBy(tp => tp.ServerSeq).Take(take).ToListAsync(ct);
        changes.AddRange(teamPlayers.Select(tp => Change("team_player", tp.Id, tp.ServerSeq, new TeamPlayerSyncDto(tp.Id, tp.TeamId, tp.PlayerId, tp.JoinedOn, tp.LeftOn))));

        var rosterPlayerIds = await db.TeamPlayers.AsNoTracking().Where(tp => teamIds.Contains(tp.TeamId)).Select(tp => tp.PlayerId).Distinct().ToListAsync(ct);
        var players = await db.Players.AsNoTracking().Where(p => rosterPlayerIds.Contains(p.Id) && p.ServerSeq > cur).OrderBy(p => p.ServerSeq).Take(take).ToListAsync(ct);
        changes.AddRange(players.Select(p => Change("player", p.Id, p.ServerSeq, new PlayerRosterSyncDto(p.Id, p.FullName, p.JerseyNumber, p.BirthDate, p.Position))));

        var events = await db.Events.AsNoTracking().Where(e => teamIds.Contains(e.TeamId) && e.ServerSeq > cur).OrderBy(e => e.ServerSeq).Take(take).ToListAsync(ct);
        changes.AddRange(events.Select(e => Change("event", e.Id, e.ServerSeq, new EventSyncDto(e.Id, e.TeamId, e.Type.ToString(), e.Title, e.Location, e.StartsAt, e.EndsAt, e.RecurrenceType.ToString(), e.RecurrenceDays, e.RecurrenceUntil, e.Status.ToString(), e.Version, e.PlanId))));

        var occs = await db.EventOccurrences.AsNoTracking().Where(o => teamIds.Contains(o.TeamId) && o.ServerSeq > cur).OrderBy(o => o.ServerSeq).Take(take).ToListAsync(ct);
        changes.AddRange(occs.Select(o => Change("event_occurrence", o.Id, o.ServerSeq, new OccurrenceSyncDto(o.Id, o.EventId, o.TeamId, o.OriginallyStartsAt, o.StartsAt, o.EndsAt, o.Location, o.Status.ToString(), o.ChangeReason, o.Version))));

        var notices = await (
            from n in db.AbsenceNotices.AsNoTracking()
            join o in db.EventOccurrences.AsNoTracking() on n.OccurrenceId equals o.Id
            where teamIds.Contains(o.TeamId) && n.ServerSeq > cur
            orderby n.ServerSeq
            select n).Take(take).ToListAsync(ct);
        changes.AddRange(notices.Select(n => Change("absence_notice", n.Id, n.ServerSeq, new AbsenceNoticeSyncDto(n.Id, n.OccurrenceId, n.PlayerId, n.Reason, n.CreatedAt))));

        var challenges = await db.ChallengeDefinitions.AsNoTracking().Where(c => c.ServerSeq > cur).OrderBy(c => c.ServerSeq).Take(take).ToListAsync(ct);
        changes.AddRange(challenges.Select(c => Change("challenge_definition", c.Id, c.ServerSeq, new ChallengeSyncDto(c.Id, c.Name, c.Description, c.Fundamental?.ToString(), c.Attempts, c.Protocol, c.Unit, c.IsActive))));

        var physicalDefs = await db.PhysicalTestDefinitions.AsNoTracking().Where(d => d.ServerSeq > cur).OrderBy(d => d.ServerSeq).Take(take).ToListAsync(ct);
        changes.AddRange(physicalDefs.Select(d => Change("physical_test_definition", d.Id, d.ServerSeq, new PhysicalTestSyncDto(d.Id, d.Name, d.Protocol, d.Unit, d.FrequencyMonths, d.IsActive))));

        var sessions = await db.Sessions.AsNoTracking().Where(s => teamIds.Contains(s.TeamId) && s.ServerSeq > cur).OrderBy(s => s.ServerSeq).Take(take).ToListAsync(ct);
        changes.AddRange(sessions.Select(s => Change("session", s.Id, s.ServerSeq, SessionDto(s))));

        var matches = await db.Matches.AsNoTracking().Where(x => teamIds.Contains(x.TeamId) && x.ServerSeq > cur).OrderBy(x => x.ServerSeq).Take(take).ToListAsync(ct);
        changes.AddRange(matches.Select(x => Change("match", x.Id, x.ServerSeq, MatchDto(x))));

        var teamSessionIds = db.Sessions.AsNoTracking().Where(s => teamIds.Contains(s.TeamId)).Select(s => s.Id);
        var teamMatchIds = db.Matches.AsNoTracking().Where(x => teamIds.Contains(x.TeamId)).Select(x => x.Id);

        var sessionPlayers = await db.SessionPlayers.AsNoTracking()
            .Where(sp => sp.ServerSeq > cur && ((sp.SessionId != null && teamSessionIds.Contains(sp.SessionId.Value)) || (sp.MatchId != null && teamMatchIds.Contains(sp.MatchId.Value))))
            .OrderBy(sp => sp.ServerSeq).Take(take).ToListAsync(ct);
        changes.AddRange(sessionPlayers.Select(sp => Change("session_player", sp.Id, sp.ServerSeq, new SessionPlayerSyncDto(sp.Id, sp.SessionId, sp.MatchId, sp.PlayerId, sp.CalledUp, sp.Version))));

        var attendance = await db.Attendance.AsNoTracking()
            .Where(a => a.ServerSeq > cur && ((a.SessionId != null && teamSessionIds.Contains(a.SessionId.Value)) || (a.MatchId != null && teamMatchIds.Contains(a.MatchId.Value))))
            .OrderBy(a => a.ServerSeq).Take(take).ToListAsync(ct);
        changes.AddRange(attendance.Select(a => Change("attendance", a.Id, a.ServerSeq, new AttendanceSyncDto(a.Id, a.SessionId, a.MatchId, a.PlayerId, a.Status.ToString(), a.Note, a.Source.ToString(), a.Version))));

        var actions = await db.ActionEntries.AsNoTracking()
            .Where(a => a.ServerSeq > cur && ((a.SessionId != null && teamSessionIds.Contains(a.SessionId.Value)) || (a.MatchId != null && teamMatchIds.Contains(a.MatchId.Value))))
            .OrderBy(a => a.ServerSeq).Take(take).ToListAsync(ct);
        changes.AddRange(actions.Select(a => Change("action_entry", a.Id, a.ServerSeq, new ActionSyncDto(a.Id, a.SessionId, a.MatchId, a.SessionPlanItemId, a.PlayerId, a.Fundamental.ToString(), a.Rating, a.Zone, a.ClientCreatedAt, a.VoidedAt))));

        var efforts = await db.EffortEntries.AsNoTracking()
            .Where(e => e.ServerSeq > cur && ((e.SessionId != null && teamSessionIds.Contains(e.SessionId.Value)) || (e.MatchId != null && teamMatchIds.Contains(e.MatchId.Value))))
            .OrderBy(e => e.ServerSeq).Take(take).ToListAsync(ct);
        changes.AddRange(efforts.Select(e => Change("effort", e.Id, e.ServerSeq, new EffortSyncDto(e.Id, e.SessionId, e.MatchId, e.PlayerId, e.Effort, e.Version))));

        var comments = await db.CoachComments.AsNoTracking().Where(c => rosterPlayerIds.Contains(c.PlayerId) && c.ServerSeq > cur).OrderBy(c => c.ServerSeq).Take(take).ToListAsync(ct);
        changes.AddRange(comments.Select(c => Change("coach_comment", c.Id, c.ServerSeq, new CommentSyncDto(c.Id, c.PlayerId, c.SessionId, c.Body, c.CreatedAt, c.DeletedAt, c.Version))));

        var ordered = changes.OrderBy(c => c.ServerSeq).Take(take + 1).ToList();
        var hasMore = ordered.Count > take;
        var page = ordered.Take(take).ToArray();
        var next = page.Length > 0 ? page[^1].ServerSeq : cur;
        await Task.CompletedTask;
        return Results.Ok(new SyncPullResponse(page, next, hasMore));
    }

    // ------------------------------------------------------------------ BOOTSTRAP

    private static async Task<IResult> Bootstrap(
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        if (!ac.IsAdmin && !ac.IsStaff)
        {
            throw new ApiException(403, "Solo el personal de cancha puede inicializar la sincronización.");
        }

        var teamIds = (await ac.GetStaffTeamIdsAsync(ct)).ToHashSet();
        var rosterPlayerIds = await db.TeamPlayers.AsNoTracking().Where(tp => teamIds.Contains(tp.TeamId)).Select(tp => tp.PlayerId).Distinct().ToListAsync(ct);

        var teams = await db.Teams.AsNoTracking().Where(t => teamIds.Contains(t.Id)).Select(t => new TeamSyncDto(t.Id, t.CategoryId, t.Name, t.SeasonLabel)).ToListAsync(ct);
        var categories = await db.Categories.AsNoTracking().Select(c => new CategorySyncDto(c.Id, c.Name, c.SortOrder)).ToListAsync(ct);
        var teamPlayers = await db.TeamPlayers.AsNoTracking().Where(tp => teamIds.Contains(tp.TeamId)).Select(tp => new TeamPlayerSyncDto(tp.Id, tp.TeamId, tp.PlayerId, tp.JoinedOn, tp.LeftOn)).ToListAsync(ct);
        var players = await db.Players.AsNoTracking().Where(p => rosterPlayerIds.Contains(p.Id)).Select(p => new PlayerRosterSyncDto(p.Id, p.FullName, p.JerseyNumber, p.BirthDate, p.Position)).ToListAsync(ct);
        var events = await db.Events.AsNoTracking().Where(e => teamIds.Contains(e.TeamId)).ToListAsync(ct);
        var occurrences = await db.EventOccurrences.AsNoTracking().Where(o => teamIds.Contains(o.TeamId)).ToListAsync(ct);
        var challenges = await db.ChallengeDefinitions.AsNoTracking().Where(c => c.IsActive).Select(c => new ChallengeSyncDto(c.Id, c.Name, c.Description, c.Fundamental != null ? c.Fundamental.ToString() : null, c.Attempts, c.Protocol, c.Unit, c.IsActive)).ToListAsync(ct);
        var physicalDefs = await db.PhysicalTestDefinitions.AsNoTracking().Where(d => d.IsActive).Select(d => new PhysicalTestSyncDto(d.Id, d.Name, d.Protocol, d.Unit, d.FrequencyMonths, d.IsActive)).ToListAsync(ct);

        // Prácticas y partidos en curso (para retomar en un dispositivo nuevo) con sus datos de cancha.
        var openSessions = await db.Sessions.AsNoTracking().Where(s => teamIds.Contains(s.TeamId) && s.Status == SessionStatus.InProgress).ToListAsync(ct);
        var openMatches = await db.Matches.AsNoTracking().Where(x => teamIds.Contains(x.TeamId) && x.Status == MatchStatus.InProgress).ToListAsync(ct);
        var openSessionIds = openSessions.Select(s => s.Id).ToList();
        var openMatchIds = openMatches.Select(x => x.Id).ToList();
        var sessionPlayers = await db.SessionPlayers.AsNoTracking()
            .Where(sp => (sp.SessionId != null && openSessionIds.Contains(sp.SessionId.Value)) || (sp.MatchId != null && openMatchIds.Contains(sp.MatchId.Value)))
            .Select(sp => new SessionPlayerSyncDto(sp.Id, sp.SessionId, sp.MatchId, sp.PlayerId, sp.CalledUp, sp.Version)).ToListAsync(ct);
        var attendance = await db.Attendance.AsNoTracking()
            .Where(a => (a.SessionId != null && openSessionIds.Contains(a.SessionId.Value)) || (a.MatchId != null && openMatchIds.Contains(a.MatchId.Value)))
            .Select(a => new AttendanceSyncDto(a.Id, a.SessionId, a.MatchId, a.PlayerId, a.Status.ToString(), a.Note, a.Source.ToString(), a.Version)).ToListAsync(ct);
        var actions = await db.ActionEntries.AsNoTracking()
            .Where(a => (a.SessionId != null && openSessionIds.Contains(a.SessionId.Value)) || (a.MatchId != null && openMatchIds.Contains(a.MatchId.Value)))
            .Select(a => new ActionSyncDto(a.Id, a.SessionId, a.MatchId, a.SessionPlanItemId, a.PlayerId, a.Fundamental.ToString(), a.Rating, a.Zone, a.ClientCreatedAt, a.VoidedAt)).ToListAsync(ct);
        var efforts = await db.EffortEntries.AsNoTracking()
            .Where(e => (e.SessionId != null && openSessionIds.Contains(e.SessionId.Value)) || (e.MatchId != null && openMatchIds.Contains(e.MatchId.Value)))
            .Select(e => new EffortSyncDto(e.Id, e.SessionId, e.MatchId, e.PlayerId, e.Effort, e.Version)).ToListAsync(ct);

        var maxSeq = await db.Database.SqlQueryRaw<long>(
            """
            SELECT GREATEST(
              (SELECT COALESCE(MAX(server_seq), 0) FROM categories),
              (SELECT COALESCE(MAX(server_seq), 0) FROM teams),
              (SELECT COALESCE(MAX(server_seq), 0) FROM team_players),
              (SELECT COALESCE(MAX(server_seq), 0) FROM players),
              (SELECT COALESCE(MAX(server_seq), 0) FROM events),
              (SELECT COALESCE(MAX(server_seq), 0) FROM event_occurrences),
              (SELECT COALESCE(MAX(server_seq), 0) FROM absence_notices),
              (SELECT COALESCE(MAX(server_seq), 0) FROM sessions),
              (SELECT COALESCE(MAX(server_seq), 0) FROM matches),
              (SELECT COALESCE(MAX(server_seq), 0) FROM session_players),
              (SELECT COALESCE(MAX(server_seq), 0) FROM attendance),
              (SELECT COALESCE(MAX(server_seq), 0) FROM challenge_definitions),
              (SELECT COALESCE(MAX(server_seq), 0) FROM action_entries),
              (SELECT COALESCE(MAX(server_seq), 0) FROM effort_entries),
              (SELECT COALESCE(MAX(server_seq), 0) FROM physical_test_definitions),
              (SELECT COALESCE(MAX(server_seq), 0) FROM physical_test_results),
              (SELECT COALESCE(MAX(server_seq), 0) FROM coach_comments)) AS "Value"
            """).SingleAsync(ct);

        var data = new
        {
            Teams = teams,
            Categories = categories,
            TeamPlayers = teamPlayers,
            Players = players,
            ChallengeDefinitions = challenges,
            PhysicalTestDefinitions = physicalDefs,
            Events = events.Select(e => new EventSyncDto(e.Id, e.TeamId, e.Type.ToString(), e.Title, e.Location, e.StartsAt, e.EndsAt, e.RecurrenceType.ToString(), e.RecurrenceDays, e.RecurrenceUntil, e.Status.ToString(), e.Version, e.PlanId)),
            Occurrences = occurrences.Select(o => new OccurrenceSyncDto(o.Id, o.EventId, o.TeamId, o.OriginallyStartsAt, o.StartsAt, o.EndsAt, o.Location, o.Status.ToString(), o.ChangeReason, o.Version)),
            Sessions = openSessions.Select(SessionDto),
            Matches = openMatches.Select(MatchDto),
            SessionPlayers = sessionPlayers,
            Attendance = attendance,
            Actions = actions,
            Efforts = efforts,
            ServerTime = clock.UtcNow
        };

        return Results.Ok(new SyncBootstrapResponse(maxSeq, JsonSerializer.SerializeToElement(data, JsonOpts)));
    }

    // ------------------------------------------------------------------ CONFLICTS

    private static async Task<IResult> ListConflicts(
        bool? includeResolved,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        if (!ac.IsAdmin && !ac.IsStaff)
        {
            throw new ApiException(403, "Solo el personal de cancha puede ver conflictos de sincronización.");
        }

        var query = db.SyncConflicts.AsNoTracking();
        if (includeResolved != true)
        {
            query = query.Where(c => c.ResolvedAt == null);
        }

        var rows = await query.OrderByDescending(c => c.CreatedAt).Take(100).ToListAsync(ct);
        var items = rows.Select(c => new
        {
            c.Id,
            c.EntityType,
            c.EntityId,
            c.BaseVersion,
            c.ServerVersion,
            ClientPayload = JsonSerializer.Deserialize<JsonElement>(c.ClientPayloadJson),
            ServerPayload = JsonSerializer.Deserialize<JsonElement>(c.ServerPayloadJson),
            c.DeviceId,
            c.CreatedByUserId,
            c.CreatedAt,
            c.ResolvedAt,
            c.Resolution
        });
        return Results.Ok(items);
    }

    private static async Task<IResult> ResolveConflict(
        Guid id,
        ResolveConflictRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        if (!ac.IsAdmin && !ac.IsStaff)
        {
            throw new ApiException(403, "Solo el personal de cancha puede resolver conflictos.");
        }

        var conflict = await db.SyncConflicts.FirstOrDefaultAsync(c => c.Id == id, ct)
            ?? throw new ApiException(404, "Conflicto no encontrado.");
        if (conflict.ResolvedAt is not null)
        {
            throw new ApiException(409, "El conflicto ya fue resuelto.");
        }

        var resolution = (req.Resolution ?? string.Empty).Trim().ToLowerInvariant();
        if (resolution is not ("keep_client" or "keep_server"))
        {
            throw new ApiException(400, "Resolución inválida. Use keep_client o keep_server.");
        }

        var now = clock.UtcNow;
        var resolvedPayload = conflict.ServerPayloadJson;

        if (resolution == "keep_client")
        {
            switch (conflict.EntityType)
            {
                case "attendance":
                {
                    var row = await db.Attendance.FirstOrDefaultAsync(a => a.Id == conflict.EntityId, ct)
                        ?? throw new ApiException(404, "El registro de asistencia ya no existe.");
                    var p = JsonSerializer.Deserialize<AttendancePayload>(conflict.ClientPayloadJson, JsonOpts)
                        ?? throw new ApiException(400, "Payload del cliente inválido.");
                    if (!Enum.TryParse<AttendanceStatus>(p.Status, ignoreCase: true, out var status))
                    {
                        throw new ApiException(400, "Estado de asistencia inválido.");
                    }

                    row.Update(status, p.Note, AttendanceSource.Staff, ac.UserId, now);
                    resolvedPayload = JsonSerializer.Serialize(new AttendancePayload(row.SessionId, row.MatchId, row.PlayerId, row.Status.ToString(), row.Note, row.Source.ToString()), JsonOpts);
                    break;
                }

                case "effort":
                {
                    var p = JsonSerializer.Deserialize<EffortPayload>(conflict.ClientPayloadJson, JsonOpts)
                        ?? throw new ApiException(400, "Payload del cliente inválido.");
                    var row = p.MatchId is not null
                        ? await db.EffortEntries.FirstOrDefaultAsync(e => e.MatchId == p.MatchId && e.PlayerId == p.PlayerId, ct)
                        : await db.EffortEntries.FirstOrDefaultAsync(e => e.SessionId == p.SessionId && e.PlayerId == p.PlayerId, ct);
                    if (row is null)
                    {
                        throw new ApiException(404, "El registro de esfuerzo ya no existe.");
                    }

                    row.Update(p.Effort, ac.UserId, now);
                    resolvedPayload = JsonSerializer.Serialize(new EffortPayload(row.SessionId, row.MatchId, row.PlayerId, row.Effort), JsonOpts);
                    break;
                }

                case "session_player":
                {
                    var p = JsonSerializer.Deserialize<SessionPlayerPayload>(conflict.ClientPayloadJson, JsonOpts)
                        ?? throw new ApiException(400, "Payload del cliente inválido.");
                    var row = p.MatchId is not null
                        ? await db.SessionPlayers.FirstOrDefaultAsync(sp => sp.MatchId == p.MatchId && sp.PlayerId == p.PlayerId, ct)
                        : await db.SessionPlayers.FirstOrDefaultAsync(sp => sp.SessionId == p.SessionId && sp.PlayerId == p.PlayerId, ct);
                    if (row is null)
                    {
                        throw new ApiException(404, "El registro de convocatoria ya no existe.");
                    }

                    row.SetCalledUp(p.CalledUp);
                    resolvedPayload = JsonSerializer.Serialize(new SessionPlayerPayload(row.SessionId, row.MatchId, row.PlayerId, row.CalledUp), JsonOpts);
                    break;
                }

                case "session":
                {
                    var session = await db.Sessions.FirstOrDefaultAsync(s => s.Id == conflict.EntityId, ct)
                        ?? throw new ApiException(404, "La sesión ya no existe.");
                    if (session.Status == SessionStatus.InProgress)
                    {
                        session.Close(ac.UserId, now);
                    }

                    resolvedPayload = JsonSerializer.Serialize(new VoidPayload(null), JsonOpts);
                    break;
                }

                default:
                    throw new ApiException(400, "Tipo de conflicto no soportado para keep_client.");
            }
        }

        conflict.Resolve(resolution, resolvedPayload, ac.UserId, now);
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "sync.conflict_resolved", "sync_conflict", conflict.Id.ToString(),
            after: new { conflict.EntityType, conflict.EntityId, resolution },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);

        return Results.Ok(new { conflict.Id, conflict.EntityType, conflict.EntityId, conflict.Resolution, conflict.ResolvedAt });
    }

    private static SessionSyncDto SessionDto(Session s) => new(
        s.Id, s.TeamId, s.Status.ToString(), s.ScheduledStart, s.ScheduledEnd, s.StartedAt, s.EndedAt,
        s.PlanTemplateId, s.Notes, s.Version);

    private static MatchSyncDto MatchDto(Match x) => new(
        x.Id, x.TeamId, x.Opponent, x.Location, x.Status.ToString(), x.ScheduledStart, x.ScheduledEnd,
        x.StartedAt, x.EndedAt, x.TeamScore, x.OpponentScore, x.SetsJson, x.Notes, x.Version);

    private static SyncChange Change(string entity, Guid id, long serverSeq, object data) =>
        new(id, entity, serverSeq, JsonSerializer.SerializeToElement(data, JsonOpts));
}
