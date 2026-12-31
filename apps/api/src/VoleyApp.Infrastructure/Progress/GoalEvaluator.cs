using Microsoft.EntityFrameworkCore;
using VoleyApp.Application.Abstractions;
using VoleyApp.Domain;
using VoleyApp.Infrastructure.Persistence;

namespace VoleyApp.Infrastructure.Progress;

/// <summary>Evalúa las metas de jugadora contra los indicadores calculados (mismo StatsCalculator del servidor).</summary>
public sealed class GoalEvaluator(VoleyDbContext db, PlayerMetrics metrics, IDateTimeProvider clock)
{
    public async Task<GoalProgress> EvaluateAsync(PlayerGoal goal, CancellationToken ct)
    {
        var today = DateOnly.FromDateTime(clock.UtcNow.UtcDateTime);
        var from = new DateTimeOffset(goal.StartDate.ToDateTime(TimeOnly.MinValue), TimeSpan.Zero);
        var to = new DateTimeOffset(goal.DueDate.AddDays(1).ToDateTime(TimeOnly.MinValue), TimeSpan.Zero);

        decimal? current;
        if (string.Equals(goal.MetricCode, MetricCodes.AttendancePct, StringComparison.OrdinalIgnoreCase))
        {
            var attendance = await metrics.AttendanceAsync(goal.PlayerId, from, to, ct);
            current = attendance.Percent;
        }
        else if (string.Equals(goal.MetricCode, MetricCodes.PhysicalTest, StringComparison.OrdinalIgnoreCase) && goal.PhysicalTestDefinitionId is not null)
        {
            current = await metrics.LatestPhysicalTestAsync(goal.PlayerId, goal.PhysicalTestDefinitionId.Value, goal.StartDate, goal.DueDate, ct);
        }
        else
        {
            var (value, _) = await metrics.ActionMetricAsync(goal.PlayerId, goal.MetricCode, from, to, ct);
            current = value;
        }

        return GoalProgressCalculator.Evaluate(goal.BaselineValue, goal.TargetValue, goal.Direction, current, goal.DueDate, today);
    }

    /// <summary>
    /// Persiste el estado de las metas activas de la academia en contexto (tenant ya publicado en la sesión):
    /// marca alcanzadas/vencidas y devuelve las que se acaban de alcanzar para notificar.
    /// </summary>
    public async Task<List<PlayerGoal>> RefreshAcademyGoalsAsync(CancellationToken ct)
    {
        var now = clock.UtcNow;
        var goals = await db.PlayerGoals.Where(g => g.Status == PlayerGoalStatus.Active).ToListAsync(ct);
        var achieved = new List<PlayerGoal>();
        foreach (var goal in goals)
        {
            var progress = await EvaluateAsync(goal, ct);
            if (progress.EffectiveStatus == PlayerGoalStatus.Achieved)
            {
                goal.MarkAchieved(now);
                achieved.Add(goal);
            }
            else if (progress.EffectiveStatus == PlayerGoalStatus.Missed)
            {
                goal.MarkMissed(now);
            }
        }

        await db.SaveChangesAsync(ct);
        return achieved;
    }
}
