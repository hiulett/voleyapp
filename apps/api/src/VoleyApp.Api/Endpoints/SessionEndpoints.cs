using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using VoleyApp.Api.Http;
using VoleyApp.Api.Services;
using VoleyApp.Application.Abstractions;
using VoleyApp.Domain;
using VoleyApp.Infrastructure.Persistence;

namespace VoleyApp.Api.Endpoints;

public sealed record CreateSessionRequest(
    Guid TeamId,
    Guid? OccurrenceId,
    string SessionType,
    DateTimeOffset? StartedAt,
    Guid? ChallengeDefinitionId,
    string? Opponent,
    string? Notes);

public sealed record SetMatchDetailsRequest(string? Opponent, string? SetsJson, int? TeamScore, int? OpponentScore);

public sealed record SessionSummaryDto(
    Guid Id,
    Guid TeamId,
    Guid? OccurrenceId,
    string SessionType,
    string Status,
    DateTimeOffset StartedAt,
    DateTimeOffset? EndedAt,
    string? Opponent,
    string? SetsJson,
    int? TeamScore,
    int? OpponentScore,
    string? Notes,
    long Version,
    SessionSummaryPlayerDto[] Players);

public sealed record SessionSummaryPlayerDto(
    Guid PlayerId,
    string FullName,
    bool CalledUp,
    string? AttendanceStatus,
    string? AttendanceSource,
    string? AttendanceNote,
    int? Effort,
    int ActionsTotal,
    ActionAggregate Counts,
    StatIndicators Indicators);

public sealed record SessionCreatedDto(Guid Id, Guid TeamId, Guid? OccurrenceId, string SessionType, string Status, DateTimeOffset StartedAt, int PlayersCalledUp);

public static class SessionEndpoints
{
    public static void MapSessionEndpoints(this IEndpointRouteBuilder app)
    {
        var group = app.MapGroup("/api/v1/sessions").WithTags("Sessions").RequireAuthorization();
        group.MapPost("", Create);
        group.MapGet("/{id:guid}", GetSummary);
        group.MapPost("/{id:guid}/close", Close);
        group.MapPost("/{id:guid}/reopen", Reopen);
        group.MapPatch("/{id:guid}/match", SetMatchDetails);
    }

    private static async Task<IResult> Create(
        CreateSessionRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        if (!await ac.IsStaffOfTeamAsync(req.TeamId, ct))
        {
            throw new ApiException(403, "No tienes permisos sobre este equipo.");
        }

        if (!await db.Teams.AnyAsync(t => t.Id == req.TeamId, ct))
        {
            throw new ApiException(404, "Equipo no encontrado.");
        }

        if (!Enum.TryParse<SessionType>(req.SessionType, ignoreCase: true, out var sessionType))
        {
            throw new ApiException(400, "Tipo de sesión inválido. Use PracticeFree, MeasurableChallenge o Match.");
        }

        var now = clock.UtcNow;
        EventOccurrence? occurrence = null;
        DateTimeOffset startedAt;

        if (req.OccurrenceId is not null)
        {
            occurrence = await db.EventOccurrences.FirstOrDefaultAsync(o => o.Id == req.OccurrenceId, ct)
                ?? throw new ApiException(404, "Ocurrencia no encontrada.");
            if (occurrence.TeamId != req.TeamId)
            {
                throw new ApiException(400, "La ocurrencia no pertenece al equipo indicado.");
            }

            if (occurrence.Status == OccurrenceStatus.Cancelled)
            {
                throw new ApiException(409, "La ocurrencia está cancelada.");
            }

            if (await db.Sessions.AnyAsync(s => s.OccurrenceId == occurrence.Id, ct))
            {
                throw new ApiException(409, "La ocurrencia ya tiene una sesión creada.");
            }

            startedAt = req.StartedAt ?? occurrence.StartsAt;
        }
        else
        {
            startedAt = req.StartedAt ?? now;
        }

        if (sessionType == SessionType.MeasurableChallenge
            && (req.ChallengeDefinitionId is null || !await db.ChallengeDefinitions.AnyAsync(c => c.Id == req.ChallengeDefinitionId && c.IsActive, ct)))
        {
            throw new ApiException(400, "El reto medible requiere una definición de reto activa de la academia.");
        }

        Session session;
        try
        {
            session = Session.Create(
                ac.AcademyId, req.TeamId, occurrence?.Id, sessionType, startedAt, ac.UserId, now,
                sessionType == SessionType.MeasurableChallenge ? req.ChallengeDefinitionId : null,
                req.Opponent, req.Notes);
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, "Datos de la sesión inválidos.", ex.Message);
        }

        db.Sessions.Add(session);

        // Convocatoria: jugadoras activas del equipo a la fecha de la sesión.
        var today = DateOnly.FromDateTime(startedAt.UtcDateTime);
        var roster = await (
            from tp in db.TeamPlayers
            join p in db.Players on tp.PlayerId equals p.Id
            where tp.TeamId == req.TeamId && tp.LeftOn == null && tp.JoinedOn <= today && p.Status == PlayerStatus.Active
            select tp.PlayerId).ToListAsync(ct);
        foreach (var playerId in roster)
        {
            db.SessionPlayers.Add(SessionPlayer.Create(ac.AcademyId, session.Id, playerId));
        }

        // Avisos de ausencia del acudiente para esta ocurrencia: asistencia prefijada como Excused.
        if (occurrence is not null)
        {
            var notices = await db.AbsenceNotices
                .Where(n => n.OccurrenceId == occurrence.Id)
                .ToListAsync(ct);
            foreach (var notice in notices.Where(n => roster.Contains(n.PlayerId)))
            {
                db.Attendance.Add(Attendance.Create(
                    ac.AcademyId, session.Id, notice.PlayerId, AttendanceStatus.Excused, AttendanceSource.GuardianNotice,
                    ac.UserId, now, notice.Reason));
            }
        }

        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "session.created", "session", session.Id.ToString(),
            after: new { session.TeamId, Type = sessionType.ToString(), session.StartedAt, Players = roster.Count },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);

        return Results.Created(
            $"/api/v1/sessions/{session.Id}",
            new SessionCreatedDto(session.Id, session.TeamId, session.OccurrenceId, session.SessionType.ToString(), session.Status.ToString(), session.StartedAt, roster.Count));
    }

    private static async Task<IResult> GetSummary(
        Guid id,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var session = await db.Sessions.AsNoTracking().FirstOrDefaultAsync(s => s.Id == id, ct)
            ?? throw new ApiException(404, "Sesión no encontrada.");
        if (!await ac.IsStaffOfTeamAsync(session.TeamId, ct))
        {
            throw new ApiException(403, "No tienes permisos sobre este equipo.");
        }

        return Results.Ok(await BuildSummaryAsync(db, session, ct));
    }

    private static async Task<IResult> Close(
        Guid id,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, VoleyApp.Infrastructure.Fees.FeeService feeService, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var session = await db.Sessions.FirstOrDefaultAsync(s => s.Id == id, ct)
            ?? throw new ApiException(404, "Sesión no encontrada.");
        if (!await ac.IsStaffOfTeamAsync(session.TeamId, ct))
        {
            throw new ApiException(403, "No tienes permisos sobre este equipo.");
        }

        if (session.Status == SessionStatus.Closed)
        {
            throw new ApiException(409, "La sesión ya está cerrada.");
        }

        session.Close(ac.UserId, clock.UtcNow);
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "session.closed", "session", session.Id.ToString(),
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);

        // Cuotas por práctica: las asistentes (presente o tarde) reciben el cargo de esta sesión.
        await feeService.GenerateForSessionAsync(session, ct);

        return Results.Ok(await BuildSummaryAsync(db, session, ct));
    }

    private static async Task<IResult> Reopen(
        Guid id,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var session = await db.Sessions.FirstOrDefaultAsync(s => s.Id == id, ct)
            ?? throw new ApiException(404, "Sesión no encontrada.");

        // Reabrir una sesión cerrada es una corrección: solo entrenador (Coach) o administrador, con auditoría.
        var isCoachOfTeam = ac.IsCoach && await db.TeamStaff.AnyAsync(s => s.TeamId == session.TeamId && s.MembershipId == ac.MembershipId && s.RemovedAt == null, ct);
        if (!ac.IsAdmin && !isCoachOfTeam)
        {
            throw new ApiException(403, "Solo el entrenador o el administrador pueden reabrir una sesión cerrada.");
        }

        if (session.Status == SessionStatus.Open)
        {
            throw new ApiException(409, "La sesión ya está abierta.");
        }

        session.Reopen(clock.UtcNow);
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "session.reopened", "session", session.Id.ToString(),
            after: new { Status = session.Status.ToString() },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        return Results.Ok(new { session.Id, Status = session.Status.ToString(), session.Version });
    }

    private static async Task<IResult> SetMatchDetails(
        Guid id,
        SetMatchDetailsRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var session = await db.Sessions.FirstOrDefaultAsync(s => s.Id == id, ct)
            ?? throw new ApiException(404, "Sesión no encontrada.");
        if (!await ac.IsStaffOfTeamAsync(session.TeamId, ct))
        {
            throw new ApiException(403, "No tienes permisos sobre este equipo.");
        }

        if (session.SessionType != SessionType.Match)
        {
            throw new ApiException(409, "Solo un partido admite rival y marcador.");
        }

        if (!string.IsNullOrWhiteSpace(req.SetsJson))
        {
            try
            {
                using var _ = System.Text.Json.JsonDocument.Parse(req.SetsJson);
            }
            catch (System.Text.Json.JsonException)
            {
                throw new ApiException(400, "setsJson debe ser JSON válido (por ejemplo [[25,20],[25,18]]).");
            }
        }

        session.SetMatchDetails(req.Opponent, req.SetsJson, req.TeamScore, req.OpponentScore, clock.UtcNow);
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "session.match_updated", "session", session.Id.ToString(),
            after: new { session.Opponent, session.TeamScore, session.OpponentScore },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        return Results.Ok(new { session.Id, session.Opponent, session.TeamScore, session.OpponentScore, session.Version });
    }

    internal static async Task<SessionSummaryDto> BuildSummaryAsync(VoleyDbContext db, Session session, CancellationToken ct)
    {
        var players = await (
            from sp in db.SessionPlayers.AsNoTracking()
            join p in db.Players.AsNoTracking() on sp.PlayerId equals p.Id
            where sp.SessionId == session.Id
            orderby p.FullName
            select new { sp.PlayerId, p.FullName, sp.CalledUp }).ToListAsync(ct);

        var playerIds = players.Select(p => p.PlayerId).ToList();
        var attendance = await db.Attendance.AsNoTracking()
            .Where(a => a.SessionId == session.Id)
            .ToDictionaryAsync(a => a.PlayerId, ct);
        var efforts = await db.EffortEntries.AsNoTracking()
            .Where(e => e.SessionId == session.Id)
            .ToDictionaryAsync(e => e.PlayerId, e => e.Effort, ct);
        var actions = await db.ActionEntries.AsNoTracking()
            .Where(a => a.SessionId == session.Id && a.VoidedAt == null && playerIds.Contains(a.PlayerId))
            .Select(a => new { a.PlayerId, a.Fundamental, a.Rating })
            .ToListAsync(ct);

        var result = new List<SessionSummaryPlayerDto>(players.Count);
        foreach (var player in players)
        {
            var playerActions = actions.Where(a => a.PlayerId == player.PlayerId).Select(a => (a.Fundamental, a.Rating)).ToList();
            var aggregate = ActionAggregate.FromActions(playerActions);
            attendance.TryGetValue(player.PlayerId, out var att);
            int? effort = efforts.TryGetValue(player.PlayerId, out var e) ? e : null;
            result.Add(new SessionSummaryPlayerDto(
                player.PlayerId,
                player.FullName,
                player.CalledUp,
                att?.Status.ToString(),
                att?.Source.ToString(),
                att?.Note,
                effort,
                playerActions.Count,
                aggregate,
                StatsCalculator.Compute(aggregate)));
        }

        return new SessionSummaryDto(
            session.Id, session.TeamId, session.OccurrenceId, session.SessionType.ToString(), session.Status.ToString(),
            session.StartedAt, session.EndedAt, session.Opponent, session.SetsJson, session.TeamScore, session.OpponentScore,
            session.Notes, session.Version, result.ToArray());
    }
}
