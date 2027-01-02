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

public sealed record RankingMetricDto(decimal? Value, int? Rank, decimal? Delta);
public sealed record RankingPlayerDto(Guid PlayerId, string FullName, int? JerseyNumber, int Actions, Dictionary<string, RankingMetricDto> Metrics);
public sealed record TeamRankingDto(Guid TeamId, DateTimeOffset From, DateTimeOffset To, int PlayersWithData, Dictionary<string, decimal?> TeamAverage, RankingPlayerDto[] Players);

public static class StatsEndpoints
{
    private sealed record StatRow(Fundamental Fundamental, int Rating, DateTimeOffset ActivityAt, Guid ActivityId, bool IsMatch, Guid? ChallengeDefinitionId);

    private sealed record ActionRow(Guid PlayerId, Fundamental Fundamental, int Rating, DateTimeOffset ActivityAt);

    public static void MapStatsEndpoints(this IEndpointRouteBuilder app)
    {
        app.MapGet("/api/v1/stats/players/{playerId:guid}", PlayerStats).WithTags("Stats").RequireAuthorization();
        app.MapGet("/api/v1/stats/players/{playerId:guid}/attendance", AttendanceStats).WithTags("Stats").RequireAuthorization();
        app.MapGet("/api/v1/teams/{teamId:guid}/ranking", TeamRanking).WithTags("Stats").RequireAuthorization();
    }

    private static readonly string[] RankingMetrics =
    [
        "serveQuality", "serveAces", "receptionAvg", "receptionPerfect", "attackEfficiency", "defenseEffectiveness", "attendance"
    ];

    private static decimal? RateMetric(string key, ActionAggregate agg) => key switch
    {
        "serveQuality" => agg.ServeCount == 0 ? null : Math.Round((decimal)agg.ServeRatingSum / agg.ServeCount, 2),
        "serveAces" => agg.ServeCount == 0 ? null : Math.Round(100m * agg.ServeAces / agg.ServeCount, 1),
        "receptionAvg" => agg.ReceptionCount == 0 ? null : Math.Round((decimal)agg.ReceptionRatingSum / agg.ReceptionCount, 2),
        "receptionPerfect" => agg.ReceptionCount == 0 ? null : Math.Round(100m * agg.ReceptionPerfect / agg.ReceptionCount, 1),
        "attackEfficiency" => agg.AttackAttempts == 0 ? null : Math.Round((decimal)(agg.AttackPoints - agg.AttackErrors) / agg.AttackAttempts, 3),
        "defenseEffectiveness" => agg.DefenseAttempts == 0 ? null : Math.Round(100m * agg.DefenseDigs / agg.DefenseAttempts, 1),
        _ => null
    };

    /// <summary>Acciones activas de una jugadora (prácticas + partidos) en un rango, en una sola lista.</summary>
    private static async Task<List<StatRow>> PlayerActionRowsAsync(
        VoleyDbContext db, Guid playerId, DateTimeOffset fromUtc, DateTimeOffset toUtc, CancellationToken ct)
    {
        var sessionRows = await (
            from a in db.ActionEntries.AsNoTracking()
            join s in db.Sessions.AsNoTracking() on a.SessionId equals s.Id
            join i in db.SessionPlanItems.AsNoTracking() on a.SessionPlanItemId equals i.Id into items
            from i in items.DefaultIfEmpty()
            where a.PlayerId == playerId && a.VoidedAt == null &&
                  (s.StartedAt ?? s.ScheduledStart) >= fromUtc && (s.StartedAt ?? s.ScheduledStart) < toUtc
            select new
            {
                a.Fundamental,
                a.Rating,
                At = s.StartedAt ?? s.ScheduledStart,
                Id = s.Id,
                ChallengeId = i != null ? i.ChallengeDefinitionId : null
            }).ToListAsync(ct);

        var matchRows = await (
            from a in db.ActionEntries.AsNoTracking()
            join m in db.Matches.AsNoTracking() on a.MatchId equals m.Id
            where a.PlayerId == playerId && a.VoidedAt == null &&
                  (m.StartedAt ?? m.ScheduledStart) >= fromUtc && (m.StartedAt ?? m.ScheduledStart) < toUtc
            select new { a.Fundamental, a.Rating, At = m.StartedAt ?? m.ScheduledStart, Id = m.Id }).ToListAsync(ct);

        return sessionRows
            .Select(r => new StatRow(r.Fundamental, r.Rating, r.At, r.Id, false, r.ChallengeId))
            .Concat(matchRows.Select(r => new StatRow(r.Fundamental, r.Rating, r.At, r.Id, true, null)))
            .ToList();
    }

    /// <summary>Ranking del equipo: indicadores por jugadora (últimos 90 días), puesto entre compañeras,
    /// variación contra el mes anterior (últimos 30 días vs. los 30 previos) y promedio del equipo.</summary>
    private static async Task<IResult> TeamRanking(
        Guid teamId,
        int? days,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        if (!await db.Teams.AnyAsync(t => t.Id == teamId, ct))
        {
            throw new ApiException(404, "Equipo no encontrado.");
        }

        if (!await ac.IsStaffOfTeamAsync(teamId, ct))
        {
            throw new ApiException(403, "No tienes permisos sobre este equipo.");
        }

        var now = clock.UtcNow;
        var spanDays = Math.Clamp(days ?? 90, 7, 365);
        var fromDate = now.AddDays(-spanDays);
        var last30 = now.AddDays(-30);
        var prev30 = now.AddDays(-60);

        var roster = await (
            from tp in db.TeamPlayers.AsNoTracking()
            join p in db.Players.AsNoTracking() on tp.PlayerId equals p.Id
            where tp.TeamId == teamId && tp.LeftOn == null
            orderby p.FullName
            select new { p.Id, p.FullName, p.JerseyNumber }).ToListAsync(ct);
        var playerIds = roster.Select(r => r.Id).ToList();

        var sessionActionRows = await (
            from a in db.ActionEntries.AsNoTracking()
            join s in db.Sessions.AsNoTracking() on a.SessionId equals s.Id
            where a.VoidedAt == null && s.TeamId == teamId && (s.StartedAt ?? s.ScheduledStart) >= prev30 && playerIds.Contains(a.PlayerId)
            select new { a.PlayerId, a.Fundamental, a.Rating, At = s.StartedAt ?? s.ScheduledStart }).ToListAsync(ct);
        var matchActionRows = await (
            from a in db.ActionEntries.AsNoTracking()
            join m in db.Matches.AsNoTracking() on a.MatchId equals m.Id
            where a.VoidedAt == null && m.TeamId == teamId && (m.StartedAt ?? m.ScheduledStart) >= prev30 && playerIds.Contains(a.PlayerId)
            select new { a.PlayerId, a.Fundamental, a.Rating, At = m.StartedAt ?? m.ScheduledStart }).ToListAsync(ct);
        var actionRows = sessionActionRows
            .Select(r => new ActionRow(r.PlayerId, r.Fundamental, r.Rating, r.At))
            .Concat(matchActionRows.Select(r => new ActionRow(r.PlayerId, r.Fundamental, r.Rating, r.At)))
            .ToList();

        // Actividades del equipo (prácticas y partidos) en el rango para la asistencia.
        var sessionStart = await db.Sessions.AsNoTracking()
            .Where(s => s.TeamId == teamId && (s.StartedAt ?? s.ScheduledStart) >= fromDate)
            .ToDictionaryAsync(s => s.Id, s => s.StartedAt ?? s.ScheduledStart, ct);
        var matchStart = await db.Matches.AsNoTracking()
            .Where(m => m.TeamId == teamId && (m.StartedAt ?? m.ScheduledStart) >= fromDate)
            .ToDictionaryAsync(m => m.Id, m => m.StartedAt ?? m.ScheduledStart, ct);
        var sessionIds = sessionStart.Keys.ToList();
        var matchIds = matchStart.Keys.ToList();
        var called = await db.SessionPlayers.AsNoTracking()
            .Where(sp => sp.CalledUp && playerIds.Contains(sp.PlayerId)
                         && ((sp.SessionId != null && sessionIds.Contains(sp.SessionId.Value)) || (sp.MatchId != null && matchIds.Contains(sp.MatchId.Value))))
            .Select(sp => new { sp.PlayerId, sp.SessionId, sp.MatchId }).ToListAsync(ct);
        var attendance = await db.Attendance.AsNoTracking()
            .Where(a => playerIds.Contains(a.PlayerId)
                        && ((a.SessionId != null && sessionIds.Contains(a.SessionId.Value)) || (a.MatchId != null && matchIds.Contains(a.MatchId.Value))))
            .Select(a => new { a.PlayerId, a.SessionId, a.MatchId, a.Status }).ToListAsync(ct);

        (Guid ActivityId, DateTimeOffset At, bool IsMatch)[] CalledActivities(Guid playerId) =>
        [
            .. called.Where(c => c.PlayerId == playerId && c.SessionId != null && sessionStart.ContainsKey(c.SessionId.Value))
                .Select(c => (c.SessionId!.Value, sessionStart[c.SessionId.Value], false)),
            .. called.Where(c => c.PlayerId == playerId && c.MatchId != null && matchStart.ContainsKey(c.MatchId.Value))
                .Select(c => (c.MatchId!.Value, matchStart[c.MatchId.Value], true))
        ];

        decimal? AttendancePct(Guid playerId, DateTimeOffset start, DateTimeOffset? end)
        {
            var activities = CalledActivities(playerId)
                .Where(c => c.At >= start && (end is null || c.At < end))
                .ToDictionary(c => (c.ActivityId, c.IsMatch));
            if (activities.Count == 0)
            {
                return null;
            }

            var statuses = attendance.Where(a => a.PlayerId == playerId
                    && ((a.SessionId != null && activities.ContainsKey((a.SessionId.Value, false))) || (a.MatchId != null && activities.ContainsKey((a.MatchId.Value, true)))))
                .Select(a => a.Status).ToList();
            var excused = statuses.Count(s => s == AttendanceStatus.Excused);
            var attended = statuses.Count(s => s == AttendanceStatus.Present || s == AttendanceStatus.Late);
            var denominator = activities.Count - excused;
            return denominator <= 0 ? null : Math.Round((decimal)attended / denominator * 100m, 1);
        }

        ActionAggregate Agg(Guid playerId, DateTimeOffset start, DateTimeOffset? end) => ActionAggregate.FromActions(
            actionRows.Where(r => r.PlayerId == playerId && r.ActivityAt >= start && (end is null || r.ActivityAt < end))
                .Select(r => (r.Fundamental, r.Rating)));

        var rows = new List<(Guid PlayerId, string FullName, int? Jersey, int Actions, Dictionary<string, decimal?> Values, Dictionary<string, decimal?> Deltas)>();
        foreach (var player in roster)
        {
            var aggAll = Agg(player.Id, fromDate, null);
            var aggLast = Agg(player.Id, last30, null);
            var aggPrev = Agg(player.Id, prev30, last30);
            var values = new Dictionary<string, decimal?>();
            var deltas = new Dictionary<string, decimal?>();
            foreach (var key in RankingMetrics.Where(k => k != "attendance"))
            {
                values[key] = RateMetric(key, aggAll);
                var a = RateMetric(key, aggLast);
                var b = RateMetric(key, aggPrev);
                deltas[key] = a is not null && b is not null ? a - b : null;
            }

            values["attendance"] = AttendancePct(player.Id, fromDate, null);
            var attLast = AttendancePct(player.Id, last30, null);
            var attPrev = AttendancePct(player.Id, prev30, last30);
            deltas["attendance"] = attLast is not null && attPrev is not null ? attLast - attPrev : null;
            var totalActions = aggAll.ServeCount + aggAll.ReceptionCount + aggAll.AttackAttempts + aggAll.SetAttempts + aggAll.BlockAttempts + aggAll.DefenseAttempts;
            rows.Add((player.Id, player.FullName, player.JerseyNumber, totalActions, values, deltas));
        }

        var teamAverage = new Dictionary<string, decimal?>();
        foreach (var key in RankingMetrics)
        {
            var withData = rows.Where(r => r.Values[key] is not null).Select(r => r.Values[key]!.Value).ToList();
            teamAverage[key] = withData.Count == 0 ? null : Math.Round(withData.Average(), 2);
        }

        var players = rows.Select(r =>
        {
            var metrics = new Dictionary<string, RankingMetricDto>();
            foreach (var key in RankingMetrics)
            {
                var value = r.Values[key];
                int? rank = value is null
                    ? null
                    : 1 + rows.Count(o => o.Values[key] is not null && o.Values[key]!.Value > value.Value);
                metrics[key] = new RankingMetricDto(value, rank, r.Deltas[key]);
            }

            return new RankingPlayerDto(r.PlayerId, r.FullName, r.Jersey, r.Actions, metrics);
        }).ToArray();

        var withDataCount = rows.Count(r => r.Actions > 0 || r.Values["attendance"] is not null);
        return Results.Ok(new TeamRankingDto(teamId, fromDate, now, withDataCount, teamAverage, players));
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

        var rows = await PlayerActionRowsAsync(db, playerId, fromValue, toValue, ct);
        if (type == "practice")
        {
            rows = rows.Where(x => !x.IsMatch).ToList();
        }
        else if (type == "match")
        {
            rows = rows.Where(x => x.IsMatch).ToList();
        }

        if (challengeDefinitionId is not null)
        {
            rows = rows.Where(x => x.ChallengeDefinitionId == challengeDefinitionId).ToList();
        }

        var tz = TimeZoneInfo.FindSystemTimeZoneById(ac.AcademyTimezone);
        DateOnly LocalDate(DateTimeOffset instant) => DateOnly.FromDateTime(TimeZoneInfo.ConvertTime(instant, tz).DateTime);

        StatsPeriodDto Build(IEnumerable<StatRow> source, string key, DateOnly start)
        {
            var items = source.ToList();
            var aggregate = ActionAggregate.FromActions(items.Select(i => (i.Fundamental, i.Rating)));
            return new StatsPeriodDto(key, start, items.Select(i => (i.ActivityId, i.IsMatch)).Distinct().Count(), aggregate, StatsCalculator.Compute(aggregate));
        }

        var total = Build(rows, "total", LocalDate(fromValue));

        StatsPeriodDto[] periods = group switch
        {
            "week" => rows
                .GroupBy(r => StartOfWeek(LocalDate(r.ActivityAt)))
                .OrderBy(g => g.Key)
                .Select(g => Build(g, $"{g.Key:yyyy-MM-dd}", g.Key))
                .ToArray(),
            "month" => rows
                .GroupBy(r => { var d = LocalDate(r.ActivityAt); return new DateOnly(d.Year, d.Month, 1); })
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
            where sp.PlayerId == playerId && sp.CalledUp && (s.StartedAt ?? s.ScheduledStart) >= fromValue && (s.StartedAt ?? s.ScheduledStart) < toValue
            select s.Id).ToListAsync(ct);
        var calledMatchIds = await (
            from sp in db.SessionPlayers.AsNoTracking()
            join m in db.Matches.AsNoTracking() on sp.MatchId equals m.Id
            where sp.PlayerId == playerId && sp.CalledUp && (m.StartedAt ?? m.ScheduledStart) >= fromValue && (m.StartedAt ?? m.ScheduledStart) < toValue
            select m.Id).ToListAsync(ct);

        var sessionStatuses = await db.Attendance.AsNoTracking()
            .Where(a => a.PlayerId == playerId && a.SessionId != null && calledSessionIds.Contains(a.SessionId.Value))
            .Select(a => a.Status)
            .ToListAsync(ct);
        var matchStatuses = await db.Attendance.AsNoTracking()
            .Where(a => a.PlayerId == playerId && a.MatchId != null && calledMatchIds.Contains(a.MatchId.Value))
            .Select(a => a.Status)
            .ToListAsync(ct);
        var statuses = sessionStatuses.Concat(matchStatuses).ToList();

        var present = statuses.Count(s => s == AttendanceStatus.Present);
        var late = statuses.Count(s => s == AttendanceStatus.Late);
        var absent = statuses.Count(s => s == AttendanceStatus.Absent);
        var excused = statuses.Count(s => s == AttendanceStatus.Excused);
        var calledUp = calledSessionIds.Count + calledMatchIds.Count;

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
