using Microsoft.EntityFrameworkCore;
using VoleyApp.Domain;
using VoleyApp.Infrastructure.Persistence;

namespace VoleyApp.Infrastructure.Progress;

public sealed record AttendanceSummary(int Present, int Late, int Absent, int Excused, int CalledUp)
{
    public decimal? Percent => StatsCalculator.AttendancePercent(Present, Late, Excused, CalledUp);
}

/// <summary>Cálculo de indicadores de una jugadora en una ventana de tiempo (metas, insignias y sugerencias).</summary>
public sealed class PlayerMetrics(VoleyDbContext db)
{
    public async Task<(decimal? Value, int Attempts)> ActionMetricAsync(
        Guid playerId, string metricCode, DateTimeOffset fromUtc, DateTimeOffset toUtc, CancellationToken ct)
    {
        var rows = await (
            from a in db.ActionEntries.AsNoTracking()
            join s in db.Sessions.AsNoTracking() on a.SessionId equals s.Id
            where a.PlayerId == playerId && a.VoidedAt == null && s.StartedAt >= fromUtc && s.StartedAt < toUtc
            select new { a.Fundamental, a.Rating }).ToListAsync(ct);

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
            where sp.PlayerId == playerId && sp.CalledUp && s.StartedAt >= fromUtc && s.StartedAt < toUtc
            select s.Id).ToListAsync(ct);

        var statuses = await db.Attendance.AsNoTracking()
            .Where(a => a.PlayerId == playerId && calledSessionIds.Contains(a.SessionId))
            .Select(a => a.Status)
            .ToListAsync(ct);

        return new AttendanceSummary(
            statuses.Count(s => s == AttendanceStatus.Present),
            statuses.Count(s => s == AttendanceStatus.Late),
            statuses.Count(s => s == AttendanceStatus.Absent),
            statuses.Count(s => s == AttendanceStatus.Excused),
            calledSessionIds.Count);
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
