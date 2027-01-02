using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using VoleyApp.Api.Http;
using VoleyApp.Api.Services;
using VoleyApp.Application.Abstractions;
using VoleyApp.Domain;
using VoleyApp.Infrastructure.Persistence;

namespace VoleyApp.Api.Endpoints;

public sealed record CreateMatchRequest(
    Guid TeamId,
    string Opponent,
    string? Location,
    DateTimeOffset? ScheduledStart,
    DateTimeOffset? ScheduledEnd,
    bool StartNow,
    string? Notes,
    int? RepeatWeeks);

public sealed record UpdateMatchRequest(
    string Opponent,
    string? Location,
    DateTimeOffset ScheduledStart,
    DateTimeOffset ScheduledEnd,
    string? Notes,
    string? SetsJson,
    int? TeamScore,
    int? OpponentScore);

public sealed record MatchListItemDto(
    Guid Id,
    Guid TeamId,
    string TeamName,
    string Opponent,
    string? Location,
    string Status,
    DateTimeOffset ScheduledStart,
    DateTimeOffset ScheduledEnd,
    DateTimeOffset? StartedAt,
    DateTimeOffset? EndedAt,
    int? TeamScore,
    int? OpponentScore,
    string? SetsJson,
    string? Notes,
    long Version);

public sealed record MatchSummaryDto(
    Guid Id,
    Guid TeamId,
    string TeamName,
    string Opponent,
    string? Location,
    string Status,
    DateTimeOffset ScheduledStart,
    DateTimeOffset ScheduledEnd,
    DateTimeOffset? StartedAt,
    DateTimeOffset? EndedAt,
    int? TeamScore,
    int? OpponentScore,
    string? SetsJson,
    string? Notes,
    long Version,
    SessionSummaryPlayerDto[] Players);

public sealed record MatchCreatedDto(Guid Id, Guid TeamId, string Opponent, string Status, DateTimeOffset ScheduledStart, DateTimeOffset ScheduledEnd, int PlayersCalledUp);

/// <summary>
/// Partidos del equipo: entidad propia (no es una sesión). Se crean en el momento o programados con
/// fecha, hora de inicio y fin (opcionalmente repitiendo cada semana N semanas). Llevan asistencia y anotación.
/// </summary>
public static class MatchEndpoints
{
    public static void MapMatchEndpoints(this IEndpointRouteBuilder app)
    {
        var group = app.MapGroup("/api/v1/matches").WithTags("Matches").RequireAuthorization();
        group.MapGet("", List);
        group.MapPost("", Create);
        group.MapGet("/{id:guid}", GetSummary);
        group.MapPatch("/{id:guid}", Update);
        group.MapPost("/{id:guid}/start", Start);
        group.MapPost("/{id:guid}/close", Close);
        group.MapPost("/{id:guid}/reopen", Reopen);
        group.MapDelete("/{id:guid}", Cancel);
    }

    private static MatchListItemDto ToListItem(Match m, string teamName) => new(
        m.Id, m.TeamId, teamName, m.Opponent, m.Location, m.Status.ToString(), m.ScheduledStart, m.ScheduledEnd,
        m.StartedAt, m.EndedAt, m.TeamScore, m.OpponentScore, m.SetsJson, m.Notes, m.Version);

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
            throw new ApiException(403, "Solo el personal de cancha puede ver los partidos.");
        }

        var fromValue = from ?? clock.UtcNow.AddDays(-30);
        var toValue = to ?? clock.UtcNow.AddDays(60);
        var query = db.Matches.AsNoTracking()
            .Where(m => m.ScheduledStart >= fromValue && m.ScheduledStart <= toValue);

        if (!ac.IsAdmin)
        {
            var teamIds = await ac.GetStaffTeamIdsAsync(ct);
            query = query.Where(m => teamIds.Contains(m.TeamId));
        }

        if (!string.IsNullOrWhiteSpace(status))
        {
            if (!Enum.TryParse<MatchStatus>(status, ignoreCase: true, out var parsed) || !Enum.IsDefined(parsed))
            {
                throw new ApiException(400, "Estado inválido. Use Planned, InProgress, Played o Cancelled.");
            }

            query = query.Where(m => m.Status == parsed);
        }

        var rows = await query.OrderBy(m => m.ScheduledStart).ToListAsync(ct);
        var teamNames = await db.Teams.AsNoTracking().ToDictionaryAsync(t => t.Id, t => t.Name, ct);
        return Results.Ok(rows.Select(m => ToListItem(m, teamNames.GetValueOrDefault(m.TeamId, string.Empty))).ToArray());
    }

    private static async Task<IResult> Create(
        CreateMatchRequest req,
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
            throw new ApiException(400, "Indica la fecha y hora de inicio, o crea el partido para ahora.");
        }

        var now = clock.UtcNow;
        var (start, end) = ActivityHelpers.ResolveWindow(req.ScheduledStart, req.ScheduledEnd, req.StartNow, now);

        var created = new List<Match>();
        await using var tx = await db.Database.BeginTransactionAsync(ct);
        for (var week = 0; week < repeat; week++)
        {
            Match match;
            try
            {
                match = Match.Create(
                    ac.AcademyId, req.TeamId, req.Opponent, req.Location, start.AddDays(7 * week), end.AddDays(7 * week),
                    req.StartNow && week == 0, req.Notes, ac.UserId, now);
            }
            catch (ArgumentException ex)
            {
                throw new ApiException(400, "Datos del partido inválidos.", ex.Message);
            }

            db.Matches.Add(match);
            created.Add(match);
            var today = DateOnly.FromDateTime(match.ScheduledStart.UtcDateTime);
            await ActivityHelpers.AddRosterAsync(db, ac.AcademyId, req.TeamId, null, match.Id, today, now, ct);
        }

        var first = created[0];
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "match.created", "match", first.Id.ToString(),
            after: new { first.TeamId, first.Opponent, Status = first.Status.ToString(), first.ScheduledStart, first.ScheduledEnd, Matches = created.Count },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        await tx.CommitAsync(ct);

        var playersCalledUp = await db.SessionPlayers.CountAsync(sp => sp.MatchId == first.Id, ct);
        return Results.Created(
            $"/api/v1/matches/{first.Id}",
            new MatchCreatedDto(first.Id, first.TeamId, first.Opponent, first.Status.ToString(), first.ScheduledStart, first.ScheduledEnd, playersCalledUp));
    }

    private static async Task<IResult> Update(
        Guid id,
        UpdateMatchRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var match = await db.Matches.FirstOrDefaultAsync(m => m.Id == id, ct)
            ?? throw new ApiException(404, "Partido no encontrado.");
        if (!await ac.IsStaffOfTeamAsync(match.TeamId, ct))
        {
            throw new ApiException(403, "No tienes permisos sobre este equipo.");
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

        try
        {
            match.UpdateDetails(req.Opponent, req.Location, req.ScheduledStart, req.ScheduledEnd, req.Notes, req.SetsJson, req.TeamScore, req.OpponentScore, clock.UtcNow);
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, "Datos del partido inválidos.", ex.Message);
        }
        catch (InvalidOperationException ex)
        {
            throw new ApiException(409, ex.Message);
        }

        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "match.updated", "match", match.Id.ToString(),
            after: new { match.Opponent, match.TeamScore, match.OpponentScore, match.ScheduledStart, match.ScheduledEnd },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        return Results.Ok(ToListItem(match, string.Empty));
    }

    private static async Task<IResult> Start(
        Guid id,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var match = await db.Matches.FirstOrDefaultAsync(m => m.Id == id, ct)
            ?? throw new ApiException(404, "Partido no encontrado.");
        if (!await ac.IsStaffOfTeamAsync(match.TeamId, ct))
        {
            throw new ApiException(403, "No tienes permisos sobre este equipo.");
        }

        try
        {
            match.Start(clock.UtcNow);
        }
        catch (InvalidOperationException ex)
        {
            throw new ApiException(409, ex.Message);
        }

        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "match.started", "match", match.Id.ToString(),
            after: new { match.Status, match.StartedAt },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        return Results.Ok(new { match.Id, Status = match.Status.ToString(), match.StartedAt, match.Version });
    }

    private static async Task<IResult> GetSummary(
        Guid id,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var match = await db.Matches.AsNoTracking().FirstOrDefaultAsync(m => m.Id == id, ct)
            ?? throw new ApiException(404, "Partido no encontrado.");
        if (!await ac.IsStaffOfTeamAsync(match.TeamId, ct))
        {
            throw new ApiException(403, "No tienes permisos sobre este equipo.");
        }

        return Results.Ok(await BuildSummaryAsync(db, match, ct));
    }

    private static async Task<IResult> Close(
        Guid id,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var match = await db.Matches.FirstOrDefaultAsync(m => m.Id == id, ct)
            ?? throw new ApiException(404, "Partido no encontrado.");
        if (!await ac.IsStaffOfTeamAsync(match.TeamId, ct))
        {
            throw new ApiException(403, "No tienes permisos sobre este equipo.");
        }

        try
        {
            match.Close(ac.UserId, clock.UtcNow);
        }
        catch (InvalidOperationException ex)
        {
            throw new ApiException(409, ex.Message);
        }

        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "match.closed", "match", match.Id.ToString(),
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        return Results.Ok(await BuildSummaryAsync(db, match, ct));
    }

    private static async Task<IResult> Reopen(
        Guid id,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var match = await db.Matches.FirstOrDefaultAsync(m => m.Id == id, ct)
            ?? throw new ApiException(404, "Partido no encontrado.");
        var isCoachOfTeam = ac.IsCoach && await db.TeamStaff.AnyAsync(s => s.TeamId == match.TeamId && s.MembershipId == ac.MembershipId && s.RemovedAt == null, ct);
        if (!ac.IsAdmin && !isCoachOfTeam)
        {
            throw new ApiException(403, "Solo el entrenador o el administrador pueden reabrir un partido finalizado.");
        }

        try
        {
            match.Reopen(clock.UtcNow);
        }
        catch (InvalidOperationException ex)
        {
            throw new ApiException(409, ex.Message);
        }

        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "match.reopened", "match", match.Id.ToString(),
            after: new { Status = match.Status.ToString() },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        return Results.Ok(new { match.Id, Status = match.Status.ToString(), match.Version });
    }

    private static async Task<IResult> Cancel(
        Guid id,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var match = await db.Matches.FirstOrDefaultAsync(m => m.Id == id, ct)
            ?? throw new ApiException(404, "Partido no encontrado.");
        if (!await ac.IsStaffOfTeamAsync(match.TeamId, ct))
        {
            throw new ApiException(403, "No tienes permisos sobre este equipo.");
        }

        try
        {
            match.Cancel(clock.UtcNow);
        }
        catch (InvalidOperationException ex)
        {
            throw new ApiException(409, ex.Message);
        }

        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "match.cancelled", "match", match.Id.ToString(),
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        return Results.NoContent();
    }

    internal static async Task<MatchSummaryDto> BuildSummaryAsync(VoleyDbContext db, Match match, CancellationToken ct)
    {
        var teamName = await db.Teams.AsNoTracking().Where(t => t.Id == match.TeamId).Select(t => t.Name).FirstOrDefaultAsync(ct) ?? string.Empty;
        var players = await (
            from sp in db.SessionPlayers.AsNoTracking()
            join p in db.Players.AsNoTracking() on sp.PlayerId equals p.Id
            where sp.MatchId == match.Id
            orderby p.FullName
            select new { sp.PlayerId, p.FullName, sp.CalledUp }).ToListAsync(ct);

        var playerIds = players.Select(p => p.PlayerId).ToList();
        var attendance = await db.Attendance.AsNoTracking()
            .Where(a => a.MatchId == match.Id)
            .ToDictionaryAsync(a => a.PlayerId, ct);
        var efforts = await db.EffortEntries.AsNoTracking()
            .Where(e => e.MatchId == match.Id)
            .ToDictionaryAsync(e => e.PlayerId, e => e.Effort, ct);
        var actions = await db.ActionEntries.AsNoTracking()
            .Where(a => a.MatchId == match.Id && a.VoidedAt == null && playerIds.Contains(a.PlayerId))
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

        return new MatchSummaryDto(
            match.Id, match.TeamId, teamName, match.Opponent, match.Location, match.Status.ToString(),
            match.ScheduledStart, match.ScheduledEnd, match.StartedAt, match.EndedAt, match.TeamScore, match.OpponentScore,
            match.SetsJson, match.Notes, match.Version, result.ToArray());
    }
}
