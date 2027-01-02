using Microsoft.EntityFrameworkCore;
using VoleyApp.Domain;
using VoleyApp.Infrastructure.Persistence;

namespace VoleyApp.Infrastructure.Progress;

public sealed record PotwSuggestion(
    Guid PlayerId,
    string FullName,
    int? JerseyNumber,
    decimal Score,
    decimal Improvement,
    decimal? AttendancePct,
    decimal? AttitudeAvg,
    int SessionsInWeek,
    string Rationale);

/// <summary>
/// Sugerencia de jugadora de la semana: mejora personal (Δ indicadores vs. semana anterior),
/// asistencia de la semana y actitud registrada por el entrenador (1–5). El entrenador decide.
/// </summary>
public sealed class PlayerOfWeekSuggester(VoleyDbContext db, PlayerMetrics metrics)
{
    public async Task<List<PotwSuggestion>> SuggestAsync(Guid teamId, DateOnly weekStart, CancellationToken ct)
    {
        var from = new DateTimeOffset(weekStart.ToDateTime(TimeOnly.MinValue), TimeSpan.Zero);
        var to = from.AddDays(7);
        var prevFrom = from.AddDays(-7);

        var players = await (
            from tp in db.TeamPlayers.AsNoTracking()
            join p in db.Players.AsNoTracking() on tp.PlayerId equals p.Id
            where tp.TeamId == teamId && tp.LeftOn == null && p.Status == PlayerStatus.Active
            select new { p.Id, p.FullName, p.JerseyNumber }).ToListAsync(ct);

        var sessionIds = await db.Sessions.AsNoTracking()
            .Where(s => s.TeamId == teamId && s.StartedAt != null && s.StartedAt >= from && s.StartedAt < to)
            .Select(s => s.Id).ToListAsync(ct);

        var attitudes = sessionIds.Count == 0
            ? new Dictionary<Guid, double>()
            : await db.AttitudeEntries.AsNoTracking()
                .Where(a => sessionIds.Contains(a.SessionId))
                .GroupBy(a => a.PlayerId)
                .Select(g => new { g.Key, Avg = g.Average(x => (double)x.Score) })
                .ToDictionaryAsync(x => x.Key, x => x.Avg, ct);

        var list = new List<PotwSuggestion>();
        foreach (var player in players)
        {
            decimal improvement = 0m;
            var evaluated = 0;
            foreach (var metric in new[] { MetricCodes.ServeQuality, MetricCodes.ReceptionAvg, MetricCodes.AttackEfficiency, MetricCodes.DefenseEffectiveness })
            {
                var (current, _) = await metrics.ActionMetricAsync(player.Id, metric, from, to, ct);
                var (previous, _) = await metrics.ActionMetricAsync(player.Id, metric, prevFrom, from, ct);
                if (current is null || previous is null)
                {
                    continue;
                }

                improvement += metric == MetricCodes.DefenseEffectiveness
                    ? (current.Value - previous.Value) / 100m
                    : current.Value - previous.Value;
                evaluated++;
            }

            var attendance = await metrics.AttendanceAsync(player.Id, from, to, ct);
            var attendancePct = attendance.Percent;
            double? attitude = attitudes.TryGetValue(player.Id, out var avg) ? avg : null;

            var improvementNorm = evaluated == 0 ? 0.5m : Math.Clamp(0.5m + improvement, 0m, 1m);
            var attendanceNorm = attendancePct is null ? 0.5m : attendancePct.Value / 100m;
            var attitudeNorm = attitude is null ? 0.5m : (decimal)(attitude.Value - 1) / 4m;
            var score = Math.Round(0.5m * improvementNorm + 0.3m * attendanceNorm + 0.2m * attitudeNorm, 4);

            var parts = new List<string>();
            if (evaluated > 0)
            {
                parts.Add($"mejora personal {(improvement >= 0 ? "+" : string.Empty)}{improvement:0.00}");
            }

            if (attendancePct is not null)
            {
                parts.Add($"asistencia {attendancePct:0.#}%");
            }

            if (attitude is not null)
            {
                parts.Add($"actitud {attitude:0.0}/5");
            }

            list.Add(new PotwSuggestion(
                player.Id,
                player.FullName,
                player.JerseyNumber,
                score,
                Math.Round(improvement, 3),
                attendancePct is null ? null : Math.Round(attendancePct.Value, 1),
                attitude is null ? null : Math.Round((decimal)attitude.Value, 2),
                sessionIds.Count,
                parts.Count == 0 ? "Sin datos suficientes en la semana" : string.Join(" · ", parts)));
        }

        return list.OrderByDescending(s => s.Score).ThenByDescending(s => s.Improvement).ThenBy(s => s.FullName).ToList();
    }
}
