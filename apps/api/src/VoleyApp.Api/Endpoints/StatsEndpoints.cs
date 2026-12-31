using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using VoleyApp.Api.Http;
using VoleyApp.Api.Services;
using VoleyApp.Application.Abstractions;
using VoleyApp.Domain;
using VoleyApp.Infrastructure.Persistence;

namespace VoleyApp.Api.Endpoints;

public sealed record StatsPeriodDto(string PeriodKey, DateOnly PeriodStart, int Sessions, ActionAggregate Counts, StatIndicators Indicators);

public sealed record PlayerStatsResponse(
    Guid PlayerId,
    DateTimeOffset From,
    DateTimeOffset To,
    string GroupBy,
    string SessionType,
    StatsPeriodDto Total,
    StatsPeriodDto[] Periods);

public sealed record AttendanceStatsResponse(
    Guid PlayerId,
    DateTimeOffset From,
    DateTimeOffset To,
    decimal? AttendancePct,
    int Present,
    int Late,
    int Absent,
    int Excused,
    int CalledUp);

public static class StatsEndpoints
{
    private sealed record StatRow(Fundamental Fundamental, int Rating, DateTimeOffset StartedAt, Guid SessionId);

    public static void MapStatsEndpoints(this IEndpointRouteBuilder app)
    {
        app.MapGet("/api/v1/stats/players/{playerId:guid}", PlayerStats).WithTags("Stats").RequireAuthorization();
        app.MapGet("/api/v1/stats/players/{playerId:guid}/attendance", AttendanceStats).WithTags("Stats").RequireAuthorization();
    }

    private static async Task RequirePlayerAccessAsync(VoleyDbContext db, AcademyContext ac, Guid playerId, CancellationToken ct)
    {
        if (!await db.Players.AnyAsync(p => p.Id == playerId, ct))
        {
            throw new ApiException(404, "Jugadora no encontrada.");
        }

        var allowed = await ac.StaffCoversPlayerAsync(playerId, ct)
                      || await ac.IsGuardianOfAsync(playerId, ct)
                      || await ac.IsSelfPlayerAsync(playerId, ct);
        if (!allowed)
        {
            throw new ApiException(404, "Jugadora no encontrada.");
        }
    }

    private static async Task<IResult> PlayerStats(
        Guid playerId,
        DateTimeOffset? from,
        DateTimeOffset? to,
        string? groupBy,
        string? sessionType,
        Guid? challengeDefinitionId,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        await RequirePlayerAccessAsync(db, ac, playerId, ct);

        var fromValue = from ?? clock.UtcNow.AddDays(-90);
        var toValue = to ?? clock.UtcNow.AddDays(1);
        var group = (groupBy ?? "none").ToLowerInvariant();
        if (group is not ("none" or "week" or "month"))
        {
            throw new ApiException(400, "groupBy inválido: use none, week o month.");
        }

        var type = (sessionType ?? "all").ToLowerInvariant();
        if (type is not ("all" or "practice" or "match"))
        {
            throw new ApiException(400, "sessionType inválido: use all, practice o match.");
        }

        var query = from a in db.ActionEntries.AsNoTracking()
                    join s in db.Sessions.AsNoTracking() on a.SessionId equals s.Id
                    where a.PlayerId == playerId && a.VoidedAt == null && s.StartedAt >= fromValue && s.StartedAt < toValue
                    select new { a.Fundamental, a.Rating, s.StartedAt, s.Id, s.SessionType, s.ChallengeDefinitionId };

        if (type == "practice")
        {
            query = query.Where(x => x.SessionType == SessionType.PracticeFree || x.SessionType == SessionType.MeasurableChallenge);
        }
        else if (type == "match")
        {
            query = query.Where(x => x.SessionType == SessionType.Match);
        }

        if (challengeDefinitionId is not null)
        {
            query = query.Where(x => x.ChallengeDefinitionId == challengeDefinitionId);
        }

        var rows = await query
            .Select(x => new StatRow(x.Fundamental, x.Rating, x.StartedAt, x.Id))
            .ToListAsync(ct);

        var tz = TimeZoneInfo.FindSystemTimeZoneById(ac.AcademyTimezone);
        DateOnly LocalDate(DateTimeOffset instant) => DateOnly.FromDateTime(TimeZoneInfo.ConvertTime(instant, tz).DateTime);

        StatsPeriodDto Build(IEnumerable<StatRow> source, string key, DateOnly start)
        {
            var items = source.ToList();
            var aggregate = ActionAggregate.FromActions(items.Select(i => (i.Fundamental, i.Rating)));
            return new StatsPeriodDto(key, start, items.Select(i => i.SessionId).Distinct().Count(), aggregate, StatsCalculator.Compute(aggregate));
        }

        var total = Build(rows, "total", LocalDate(fromValue));

        StatsPeriodDto[] periods = group switch
        {
            "week" => rows
                .GroupBy(r => StartOfWeek(LocalDate(r.StartedAt)))
                .OrderBy(g => g.Key)
                .Select(g => Build(g, $"{g.Key:yyyy-MM-dd}", g.Key))
                .ToArray(),
            "month" => rows
                .GroupBy(r => { var d = LocalDate(r.StartedAt); return new DateOnly(d.Year, d.Month, 1); })
                .OrderBy(g => g.Key)
                .Select(g => Build(g, $"{g.Key:yyyy-MM}", g.Key))
                .ToArray(),
            _ => []
        };

        return Results.Ok(new PlayerStatsResponse(playerId, fromValue, toValue, group, type, total, periods));
    }

    private static async Task<IResult> AttendanceStats(
        Guid playerId,
        DateTimeOffset? from,
        DateTimeOffset? to,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        await RequirePlayerAccessAsync(db, ac, playerId, ct);

        var fromValue = from ?? clock.UtcNow.AddDays(-90);
        var toValue = to ?? clock.UtcNow.AddDays(1);

        var calledSessionIds = await (
            from sp in db.SessionPlayers.AsNoTracking()
            join s in db.Sessions.AsNoTracking() on sp.SessionId equals s.Id
            where sp.PlayerId == playerId && sp.CalledUp && s.StartedAt >= fromValue && s.StartedAt < toValue
            select s.Id).ToListAsync(ct);

        var statuses = await db.Attendance.AsNoTracking()
            .Where(a => a.PlayerId == playerId && calledSessionIds.Contains(a.SessionId))
            .Select(a => a.Status)
            .ToListAsync(ct);

        var present = statuses.Count(s => s == AttendanceStatus.Present);
        var late = statuses.Count(s => s == AttendanceStatus.Late);
        var absent = statuses.Count(s => s == AttendanceStatus.Absent);
        var excused = statuses.Count(s => s == AttendanceStatus.Excused);
        var calledUp = calledSessionIds.Count;

        return Results.Ok(new AttendanceStatsResponse(
            playerId, fromValue, toValue,
            StatsCalculator.AttendancePercent(present, late, excused, calledUp),
            present, late, absent, excused, calledUp));
    }

    private static DateOnly StartOfWeek(DateOnly date)
    {
        var diff = ((int)date.DayOfWeek + 6) % 7; // lunes = 0
        return date.AddDays(-diff);
    }
}
