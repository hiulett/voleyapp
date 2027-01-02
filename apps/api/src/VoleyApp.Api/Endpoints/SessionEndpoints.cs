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
    DateTimeOffset? ScheduledStart,
    DateTimeOffset? ScheduledEnd,
    bool StartNow,
    string? Notes,
    Guid? PlanId,
    int? RepeatWeeks);

public sealed record UpdateSessionRequest(DateTimeOffset ScheduledStart, DateTimeOffset ScheduledEnd, string? Notes);

public sealed record SessionSummaryDto(
    Guid Id,
    Guid TeamId,
    string TeamName,
    string Status,
    DateTimeOffset ScheduledStart,
    DateTimeOffset ScheduledEnd,
    DateTimeOffset? StartedAt,
    DateTimeOffset? EndedAt,
    Guid? PlanTemplateId,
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

public sealed record SessionCreatedDto(Guid Id, Guid TeamId, string Status, DateTimeOffset ScheduledStart, DateTimeOffset ScheduledEnd, int PlayersCalledUp);

public sealed record SessionListItemDto(
    Guid Id,
    Guid TeamId,
    string TeamName,
    string Status,
    DateTimeOffset ScheduledStart,
    DateTimeOffset ScheduledEnd,
    DateTimeOffset? StartedAt,
    DateTimeOffset? EndedAt,
    Guid? PlanTemplateId,
    string? Notes,
    long Version);

/// <summary>
/// Sesiones = prácticas de un equipo. Se crean en el momento («ahora») o programadas para una fecha
/// con hora de inicio y fin (opcionalmente repitiendo cada semana N semanas).
/// </summary>
public static class SessionEndpoints
{
    public static void MapSessionEndpoints(this IEndpointRouteBuilder app)
    {
        var group = app.MapGroup("/api/v1/sessions").WithTags("Sessions").RequireAuthorization();
        group.MapGet("", List);
        group.MapPost("", Create);
        group.MapGet("/{id:guid}", GetSummary);
        group.MapPatch("/{id:guid}", UpdateSchedule);
        group.MapPost("/{id:guid}/start", Start);
        group.MapPost("/{id:guid}/close", Close);
        group.MapPost("/{id:guid}/reopen", Reopen);
        group.MapDelete("/{id:guid}", Cancel);
    }

    private static SessionListItemDto ToListItem(Session s, string teamName) => new(
        s.Id, s.TeamId, teamName, s.Status.ToString(), s.ScheduledStart, s.ScheduledEnd, s.StartedAt, s.EndedAt,
        s.PlanTemplateId, s.Notes, s.Version);

    private static async Task<IResult> List(
        DateTimeOffset? from,
        DateTimeOffset? to,
        string? status,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        if (!ac.IsAdmin && !ac.IsStaff)
        {
            throw new ApiException(403, "Solo el personal de cancha puede ver las sesiones.");
        }

        var fromValue = from ?? clock.UtcNow.AddDays(-30);
        var toValue = to ?? clock.UtcNow.AddDays(60);
        var query = db.Sessions.AsNoTracking()
            .Where(s => s.ScheduledStart >= fromValue && s.ScheduledStart <= toValue);

        if (!ac.IsAdmin)
        {
            var teamIds = await ac.GetStaffTeamIdsAsync(ct);
            query = query.Where(s => teamIds.Contains(s.TeamId));
        }

        if (!string.IsNullOrWhiteSpace(status))
        {
            if (!Enum.TryParse<SessionStatus>(status, ignoreCase: true, out var parsed) || !Enum.IsDefined(parsed))
            {
                throw new ApiException(400, "Estado inválido. Use Planned, InProgress, Completed o Cancelled.");
            }

            query = query.Where(s => s.Status == parsed);
        }

        var rows = await query.OrderBy(s => s.ScheduledStart).ToListAsync(ct);
        var teamNames = await db.Teams.AsNoTracking().ToDictionaryAsync(t => t.Id, t => t.Name, ct);
        return Results.Ok(rows.Select(s => ToListItem(s, teamNames.GetValueOrDefault(s.TeamId, string.Empty))).ToArray());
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

        var repeat = req.RepeatWeeks ?? 1;
        if (repeat is < 1 or > 52)
        {
            throw new ApiException(400, "La repetición semanal debe estar entre 1 y 52 semanas.");
        }

        if (!req.StartNow && req.ScheduledStart is null)
        {
            throw new ApiException(400, "Indica la fecha y hora de inicio, o crea la sesión para ahora.");
        }

        var now = clock.UtcNow;
        var (start, end) = ActivityHelpers.ResolveWindow(req.ScheduledStart, req.ScheduledEnd, req.StartNow, now);
        if (req.PlanId is not null)
        {
            await ActivityHelpers.LoadActivePlanAsync(db, ac.AcademyId, req.PlanId.Value, req.TeamId, ct);
        }

        var created = new List<Session>();
        await using var tx = await db.Database.BeginTransactionAsync(ct);
        for (var week = 0; week < repeat; week++)
        {
            var weekStart = start.AddDays(7 * week);
            var weekEnd = end.AddDays(7 * week);
            Session session;
            try
            {
                session = Session.Create(
                    ac.AcademyId, req.TeamId, weekStart, weekEnd, req.StartNow && week == 0, req.Notes,
                    req.PlanId, ac.UserId, now);
            }
            catch (ArgumentException ex)
            {
                throw new ApiException(400, "Datos de la sesión inválidos.", ex.Message);
            }

            db.Sessions.Add(session);
            created.Add(session);

            // Convocatoria: jugadoras activas del equipo a la fecha de cada sesión.
            var today = DateOnly.FromDateTime(weekStart.UtcDateTime);
            await ActivityHelpers.AddRosterAsync(db, ac.AcademyId, req.TeamId, session.Id, null, today, now, ct);

            if (req.PlanId is not null)
            {
                var planItems = await ActivityHelpers.CopyPlanToSessionAsync(db, ac.AcademyId, session.Id, req.PlanId.Value, now, ct);
                db.SessionPlanItems.AddRange(planItems);
            }
        }

        var first = created[0];
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "session.created", "session", first.Id.ToString(),
            after: new { first.TeamId, Status = first.Status.ToString(), first.ScheduledStart, first.ScheduledEnd, Sessions = created.Count },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        await tx.CommitAsync(ct);

        var playersCalledUp = await db.SessionPlayers.CountAsync(sp => sp.SessionId == first.Id, ct);
        return Results.Created(
            $"/api/v1/sessions/{first.Id}",
            new SessionCreatedDto(first.Id, first.TeamId, first.Status.ToString(), first.ScheduledStart, first.ScheduledEnd, playersCalledUp));
    }

    private static async Task<IResult> UpdateSchedule(
        Guid id,
        UpdateSessionRequest req,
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

        try
        {
            session.UpdateSchedule(req.ScheduledStart, req.ScheduledEnd, req.Notes, null, clock.UtcNow);
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, "Datos de la sesión inválidos.", ex.Message);
        }
        catch (InvalidOperationException ex)
        {
            throw new ApiException(409, ex.Message);
        }

        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "session.updated", "session", session.Id.ToString(),
            after: new { session.ScheduledStart, session.ScheduledEnd },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        return Results.Ok(ToListItem(session, string.Empty));
    }

    private static async Task<IResult> Start(
        Guid id,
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

        try
        {
            session.Start(clock.UtcNow);
        }
        catch (InvalidOperationException ex)
        {
            throw new ApiException(409, ex.Message);
        }

        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "session.started", "session", session.Id.ToString(),
            after: new { session.Status, session.StartedAt },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        return Results.Ok(new { session.Id, Status = session.Status.ToString(), session.StartedAt, session.Version });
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

        if (session.Status == SessionStatus.Completed)
        {
            throw new ApiException(409, "La sesión ya está finalizada.");
        }

        try
        {
            session.Close(ac.UserId, clock.UtcNow);
        }
        catch (InvalidOperationException ex)
        {
            throw new ApiException(409, ex.Message);
        }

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

        // Reabrir una sesión finalizada es una corrección: solo entrenador (Coach) o administrador, con auditoría.
        var isCoachOfTeam = ac.IsCoach && await db.TeamStaff.AnyAsync(s => s.TeamId == session.TeamId && s.MembershipId == ac.MembershipId && s.RemovedAt == null, ct);
        if (!ac.IsAdmin && !isCoachOfTeam)
        {
            throw new ApiException(403, "Solo el entrenador o el administrador pueden reabrir una sesión finalizada.");
        }

        try
        {
            session.Reopen(clock.UtcNow);
        }
        catch (InvalidOperationException ex)
        {
            throw new ApiException(409, ex.Message);
        }

        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "session.reopened", "session", session.Id.ToString(),
            after: new { Status = session.Status.ToString() },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        return Results.Ok(new { session.Id, Status = session.Status.ToString(), session.Version });
    }

    private static async Task<IResult> Cancel(
        Guid id,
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

        try
        {
            session.Cancel(clock.UtcNow);
        }
        catch (InvalidOperationException ex)
        {
            throw new ApiException(409, ex.Message);
        }

        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "session.cancelled", "session", session.Id.ToString(),
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        return Results.NoContent();
    }

    internal static async Task<SessionSummaryDto> BuildSummaryAsync(VoleyDbContext db, Session session, CancellationToken ct)
    {
        var teamName = await db.Teams.AsNoTracking().Where(t => t.Id == session.TeamId).Select(t => t.Name).FirstOrDefaultAsync(ct) ?? string.Empty;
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
            session.Id, session.TeamId, teamName, session.Status.ToString(), session.ScheduledStart, session.ScheduledEnd,
            session.StartedAt, session.EndedAt, session.PlanTemplateId, session.Notes, session.Version, result.ToArray());
    }
}
