using System.Security.Claims;
using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using VoleyApp.Api.Http;
using VoleyApp.Api.Services;
using VoleyApp.Application.Abstractions;
using VoleyApp.Domain;
using VoleyApp.Infrastructure.Persistence;
using VoleyApp.Infrastructure.Progress;

namespace VoleyApp.Api.Endpoints;

public sealed record SelectPotwRequest(DateOnly? WeekStart, Guid PlayerId, string Reason);

public sealed record PotwDto(Guid Id, Guid TeamId, DateOnly WeekStart, Guid PlayerId, string PlayerName, string Reason, DateTimeOffset PublishedAt);

public sealed record PotwHistoryDto(Guid PlayerId, string FullName, int TimesSelected, DateOnly? LastWeekStart);

public sealed record AttitudeRequest(int Score, string? Note);

public sealed record AttitudeDto(Guid SessionId, Guid PlayerId, int Score, string? Note, long Version);

public static class PlayerOfWeekEndpoints
{
    private static readonly JsonSerializerOptions JsonOpts = new(JsonSerializerDefaults.Web);

    public static void MapPlayerOfWeekEndpoints(this IEndpointRouteBuilder app)
    {
        app.MapGet("/api/v1/teams/{teamId:guid}/player-of-week/suggestions", Suggestions).WithTags("PlayerOfWeek").RequireAuthorization();
        app.MapGet("/api/v1/teams/{teamId:guid}/player-of-week", List).WithTags("PlayerOfWeek").RequireAuthorization();
        app.MapGet("/api/v1/teams/{teamId:guid}/player-of-week/history", History).WithTags("PlayerOfWeek").RequireAuthorization();
        app.MapPost("/api/v1/teams/{teamId:guid}/player-of-week", Select).WithTags("PlayerOfWeek").RequireAuthorization();

        app.MapPut("/api/v1/sessions/{sessionId:guid}/attitude/{playerId:guid}", UpsertAttitude).WithTags("Sessions").RequireAuthorization();
        app.MapGet("/api/v1/sessions/{sessionId:guid}/attitude", ListAttitude).WithTags("Sessions").RequireAuthorization();
    }

    private static DateOnly ToMonday(DateOnly date) => date.AddDays(-(((int)date.DayOfWeek + 6) % 7));

    private static async Task<bool> CanReadTeamAsync(VoleyDbContext db, AcademyContext ac, Guid teamId, CancellationToken ct)
    {
        if (await ac.IsStaffOfTeamAsync(teamId, ct))
        {
            return true;
        }

        if (ac.IsGuardian)
        {
            var linkedPlayerIds = await db.PlayerGuardians
                .Where(g => g.GuardianMembershipId == ac.MembershipId && g.UnlinkedAt == null)
                .Select(g => g.PlayerId).ToListAsync(ct);
            if (await db.TeamPlayers.AnyAsync(tp => tp.TeamId == teamId && tp.LeftOn == null && linkedPlayerIds.Contains(tp.PlayerId), ct))
            {
                return true;
            }
        }

        if (ac.IsPlayer)
        {
            var selfIds = await db.Players.Where(p => p.UserId == ac.UserId).Select(p => p.Id).ToListAsync(ct);
            if (await db.TeamPlayers.AnyAsync(tp => tp.TeamId == teamId && tp.LeftOn == null && selfIds.Contains(tp.PlayerId), ct))
            {
                return true;
            }
        }

        return false;
    }

    private static async Task RequireCoachOfTeamAsync(VoleyDbContext db, AcademyContext ac, Guid teamId, CancellationToken ct)
    {
        if (!await db.Teams.AnyAsync(t => t.Id == teamId, ct))
        {
            throw new ApiException(404, "Equipo no encontrado.");
        }

        var isCoachOfTeam = ac.IsCoach && await db.TeamStaff.AnyAsync(s => s.TeamId == teamId && s.MembershipId == ac.MembershipId && s.RemovedAt == null, ct);
        if (!ac.IsAdmin && !isCoachOfTeam)
        {
            throw new ApiException(403, "Solo el entrenador del equipo o el administrador pueden elegir la jugadora de la semana.");
        }
    }

    private static async Task<IResult> Suggestions(
        Guid teamId,
        DateOnly? weekStart,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        PlayerOfWeekSuggester suggester, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        if (!await ac.IsStaffOfTeamAsync(teamId, ct))
        {
            throw new ApiException(403, "No tienes acceso a este equipo.");
        }

        var monday = ToMonday(weekStart ?? DateOnly.FromDateTime(clock.UtcNow.UtcDateTime));
        var suggestions = await suggester.SuggestAsync(teamId, monday, ct);
        return Results.Ok(new { weekStart = monday, suggestions });
    }

    private static async Task<IResult> Select(
        Guid teamId,
        SelectPotwRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        PlayerOfWeekSuggester suggester, INotificationService notifications, IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        await RequireCoachOfTeamAsync(db, ac, teamId, ct);

        var monday = ToMonday(req.WeekStart ?? DateOnly.FromDateTime(clock.UtcNow.UtcDateTime));
        if (!await db.TeamPlayers.AnyAsync(tp => tp.TeamId == teamId && tp.PlayerId == req.PlayerId && tp.LeftOn == null, ct))
        {
            throw new ApiException(400, "La jugadora no pertenece al equipo.");
        }

        if (await db.PlayersOfWeek.AnyAsync(p => p.TeamId == teamId && p.WeekStart == monday, ct))
        {
            throw new ApiException(409, "Ya hay una jugadora de la semana elegida para ese equipo y esa semana.");
        }

        var player = await db.Players.AsNoTracking().FirstOrDefaultAsync(p => p.Id == req.PlayerId, ct)
            ?? throw new ApiException(404, "Jugadora no encontrada.");
        var teamName = await db.Teams.Where(t => t.Id == teamId).Select(t => t.Name).FirstOrDefaultAsync(ct) ?? "Equipo";

        // Snapshot de la sugerencia (si existe) para trazabilidad de la decisión.
        var suggestions = await suggester.SuggestAsync(teamId, monday, ct);
        var chosen = suggestions.FirstOrDefault(s => s.PlayerId == req.PlayerId);
        var snapshot = chosen is null ? null : JsonSerializer.Serialize(chosen, JsonOpts);

        PlayerOfWeek potw;
        try
        {
            potw = PlayerOfWeek.Create(ac.AcademyId, teamId, monday, req.PlayerId, req.Reason, ac.MembershipId, snapshot, clock.UtcNow);
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, "Datos inválidos.", ex.Message);
        }

        db.PlayersOfWeek.Add(potw);
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "player_of_week.selected", "player_of_week", potw.Id.ToString(),
            after: new { potw.TeamId, potw.WeekStart, potw.PlayerId, potw.Reason },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);

        await notifications.NotifyTeamAsync(
            ac.AcademyId, teamId, "player_of_week",
            $"Jugadora de la semana · {teamName}",
            $"{player.FullName} fue elegida jugadora de la semana. {potw.Reason}",
            JsonSerializer.Serialize(new { potw.Id, potw.WeekStart, potw.PlayerId }, JsonOpts),
            dedupeKey: $"potw:{teamId}:{monday:yyyy-MM-dd}", cancellationToken: ct);

        return Results.Created(
            $"/api/v1/teams/{teamId}/player-of-week/{potw.Id}",
            new PotwDto(potw.Id, potw.TeamId, potw.WeekStart, potw.PlayerId, player.FullName, potw.Reason, potw.PublishedAt));
    }

    private static async Task<IResult> List(
        Guid teamId,
        int? limit,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        if (!await db.Teams.AnyAsync(t => t.Id == teamId, ct) || !await CanReadTeamAsync(db, ac, teamId, ct))
        {
            throw new ApiException(404, "Equipo no encontrado.");
        }

        var take = Math.Clamp(limit ?? 20, 1, 100);
        var items = await (
            from p in db.PlayersOfWeek.AsNoTracking()
            join pl in db.Players.AsNoTracking() on p.PlayerId equals pl.Id
            where p.TeamId == teamId
            orderby p.WeekStart descending
            select new PotwDto(p.Id, p.TeamId, p.WeekStart, p.PlayerId, pl.FullName, p.Reason, p.PublishedAt)).Take(take).ToListAsync(ct);
        return Results.Ok(items);
    }

    private static async Task<IResult> History(
        Guid teamId,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        if (!await db.Teams.AnyAsync(t => t.Id == teamId, ct) || !await CanReadTeamAsync(db, ac, teamId, ct))
        {
            throw new ApiException(404, "Equipo no encontrado.");
        }

        var rows = await (
            from p in db.PlayersOfWeek.AsNoTracking()
            join pl in db.Players.AsNoTracking() on p.PlayerId equals pl.Id
            where p.TeamId == teamId
            select new { p.PlayerId, pl.FullName, p.WeekStart }).ToListAsync(ct);

        var history = rows
            .GroupBy(r => new { r.PlayerId, r.FullName })
            .Select(g => new PotwHistoryDto(g.Key.PlayerId, g.Key.FullName, g.Count(), g.Max(x => x.WeekStart)))
            .OrderByDescending(h => h.TimesSelected).ThenBy(h => h.FullName)
            .ToList();
        return Results.Ok(history);
    }

    private static async Task<IResult> UpsertAttitude(
        Guid sessionId,
        Guid playerId,
        AttitudeRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);

        var session = await db.Sessions.FirstOrDefaultAsync(s => s.Id == sessionId, ct)
            ?? throw new ApiException(404, "Sesión no encontrada.");
        if (!await ac.IsStaffOfTeamAsync(session.TeamId, ct))
        {
            throw new ApiException(403, "No tienes permisos sobre este equipo.");
        }

        if (!await db.SessionPlayers.AnyAsync(sp => sp.SessionId == sessionId && sp.PlayerId == playerId, ct))
        {
            throw new ApiException(400, "La jugadora no está convocada a la sesión.");
        }

        var row = await db.AttitudeEntries.FirstOrDefaultAsync(a => a.SessionId == sessionId && a.PlayerId == playerId, ct);
        try
        {
            if (row is null)
            {
                row = AttitudeEntry.Create(ac.AcademyId, sessionId, playerId, req.Score, req.Note, ac.UserId, clock.UtcNow);
                db.AttitudeEntries.Add(row);
            }
            else
            {
                row.Update(req.Score, req.Note, ac.UserId, clock.UtcNow);
            }
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, "Datos inválidos.", ex.Message);
        }

        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "attitude.recorded", "attitude", $"{sessionId}:{playerId}",
            after: new { sessionId, playerId, req.Score },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        return Results.Ok(new AttitudeDto(row.SessionId, row.PlayerId, row.Score, row.Note, row.Version));
    }

    private static async Task<IResult> ListAttitude(
        Guid sessionId,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var session = await db.Sessions.AsNoTracking().FirstOrDefaultAsync(s => s.Id == sessionId, ct)
            ?? throw new ApiException(404, "Sesión no encontrada.");
        if (!await ac.IsStaffOfTeamAsync(session.TeamId, ct))
        {
            throw new ApiException(403, "No tienes permisos sobre este equipo.");
        }

        var items = await db.AttitudeEntries.AsNoTracking()
            .Where(a => a.SessionId == sessionId)
            .Select(a => new AttitudeDto(a.SessionId, a.PlayerId, a.Score, a.Note, a.Version))
            .ToListAsync(ct);
        return Results.Ok(items);
    }
}
