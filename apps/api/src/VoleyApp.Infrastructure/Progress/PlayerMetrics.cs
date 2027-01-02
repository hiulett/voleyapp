using Microsoft.EntityFrameworkCore;
using VoleyApp.Domain;
using VoleyApp.Infrastructure.Persistence;

namespace VoleyApp.Infrastructure.Progress;

public sealed record AttendanceSummary(int Present, int Late, int Absent, int Excused, int CalledUp)
{
    public decimal? Percent => StatsCalculator.AttendancePercent(Present, Late, Excused, CalledUp);
}

/// <summary>Cálculo de indicadores de una jugadora en una ventana de tiempo (metas, insignias y sugerencias).
/// Incluye tanto prácticas (sesiones) como partidos.</summary>
public sealed class PlayerMetrics(VoleyDbContext db)
{
    public async Task<(decimal? Value, int Attempts)> ActionMetricAsync(
        Guid playerId, string metricCode, DateTimeOffset fromUtc, DateTimeOffset toUtc, CancellationToken ct)
    {
        var sessionRows = await (
            from a in db.ActionEntries.AsNoTracking()
            join s in db.Sessions.AsNoTracking() on a.SessionId equals s.Id
            where a.PlayerId == playerId && a.VoidedAt == null
                  && (s.StartedAt ?? s.ScheduledStart) >= fromUtc && (s.StartedAt ?? s.ScheduledStart) < toUtc
            select new { a.Fundamental, a.Rating }).ToListAsync(ct);
        var matchRows = await (
            from a in db.ActionEntries.AsNoTracking()
            join m in db.Matches.AsNoTracking() on a.MatchId equals m.Id
            where a.PlayerId == playerId && a.VoidedAt == null
                  && (m.StartedAt ?? m.ScheduledStart) >= fromUtc && (m.StartedAt ?? m.ScheduledStart) < toUtc
            select new { a.Fundamental, a.Rating }).ToListAsync(ct);

        var rows = sessionRows.Concat(matchRows);
        var aggregate = ActionAggregate.FromActions(rows.Select(r => (r.Fundamental, r.Rating)));
        var indicators = StatsCalculator.Compute(aggregate);
        return metricCode.ToLowerInvariant() switch
        {
            MetricCodes.ServeQuality => (indicators.ServeQuality.Value, indicators.ServeQuality.Attempts),
            MetricCodes.ServeAcesPct => (indicators.ServeAcesPct.Value, indicators.ServeAcesPct.Attempts),
            MetricCodes.ServeErrorPct => (indicators.ServeErrorPct.Value, indicators.ServeErrorPct.Attempts),
            MetricCodes.ReceptionAvg => (indicators.ReceptionAverage.Value, indicators.ReceptionAverage.Attempts),
            MetricCodes.ReceptionPerfectPct => (indicators.ReceptionPerfectPct.Value, indicators.ReceptionPerfectPct.Attempts),
            MetricCodes.AttackEfficiency => (indicators.AttackEfficiency.Value, indicators.AttackEfficiency.Attempts),
            MetricCodes.DefenseEffectiveness => (indicators.DefenseEffectiveness.Value, indicators.DefenseEffectiveness.Attempts),
            _ => (null, 0)
        };
    }

    public async Task<AttendanceSummary> AttendanceAsync(
        Guid playerId, DateTimeOffset fromUtc, DateTimeOffset toUtc, CancellationToken ct)
    {
        var calledSessionIds = await (
            from sp in db.SessionPlayers.AsNoTracking()
            join s in db.Sessions.AsNoTracking() on sp.SessionId equals s.Id
            where sp.PlayerId == playerId && sp.CalledUp
                  && (s.StartedAt ?? s.ScheduledStart) >= fromUtc && (s.StartedAt ?? s.ScheduledStart) < toUtc
            select s.Id).ToListAsync(ct);
        var calledMatchIds = await (
            from sp in db.SessionPlayers.AsNoTracking()
            join m in db.Matches.AsNoTracking() on sp.MatchId equals m.Id
            where sp.PlayerId == playerId && sp.CalledUp
                  && (m.StartedAt ?? m.ScheduledStart) >= fromUtc && (m.StartedAt ?? m.ScheduledStart) < toUtc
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
        var calledUp = calledSessionIds.Count + calledMatchIds.Count;

        return new AttendanceSummary(
            statuses.Count(s => s == AttendanceStatus.Present),
            statuses.Count(s => s == AttendanceStatus.Late),
            statuses.Count(s => s == AttendanceStatus.Absent),
            statuses.Count(s => s == AttendanceStatus.Excused),
            calledUp);
    }

    public async Task<decimal?> LatestPhysicalTestAsync(
        Guid playerId, Guid definitionId, DateOnly fromDate, DateOnly toDate, CancellationToken ct)
    {
        var value = await db.PhysicalTestResults.AsNoTracking()
            .Where(r => r.PlayerId == playerId && r.DefinitionId == definitionId && r.TestedOn >= fromDate && r.TestedOn <= toDate)
            .OrderByDescending(r => r.TestedOn)
            .Select(r => (decimal?)r.Value)
            .FirstOrDefaultAsync(ct);
        return value;
    }
}
