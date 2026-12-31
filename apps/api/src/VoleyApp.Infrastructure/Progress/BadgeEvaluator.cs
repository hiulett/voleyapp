using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using VoleyApp.Application.Abstractions;
using VoleyApp.Domain;
using VoleyApp.Infrastructure.Persistence;

namespace VoleyApp.Infrastructure.Progress;

/// <summary>
/// Evalúa las insignias automáticas de una academia (tenant ya publicado en la sesión de PostgreSQL).
/// Reglas soportadas: metric_threshold, streak, improvement y attendance. Las manuales se otorgan por endpoint.
/// </summary>
public sealed class BadgeEvaluator(
    VoleyDbContext db,
    PlayerMetrics metrics,
    IDateTimeProvider clock,
    INotificationService notifications)
{
    private static readonly JsonSerializerOptions JsonOpts = new(JsonSerializerDefaults.Web);

    private sealed record ThresholdRule(string? Metric, string? Operator, decimal Value, int MinAttempts = 1);

    private sealed record StreakRule(string? Fundamental, int MinRating, int Count);

    private sealed record ImprovementRule(string? Metric, decimal Delta, int WindowDays, int MinAttempts = 1);

    private sealed record AttendanceRule(decimal MinPct, int MinSessions, int WindowDays);

    public async Task<List<PlayerBadge>> EvaluateAcademyAsync(Guid academyId, CancellationToken ct)
    {
        var now = clock.UtcNow;
        var definitions = await db.BadgeDefinitions
            .Where(d => d.IsActive && (d.AcademyId == null || d.AcademyId == academyId))
            .ToListAsync(ct);

        var players = await db.Players
            .Where(p => p.AcademyId == academyId && p.Status == PlayerStatus.Active)
            .ToListAsync(ct);

        var existingRows = await db.PlayerBadges
            .Where(b => b.AcademyId == academyId)
            .Select(b => new { b.PlayerId, b.BadgeDefinitionId })
            .ToListAsync(ct);
        var existing = existingRows.Select(x => (x.PlayerId, x.BadgeDefinitionId)).ToHashSet();

        var awarded = new List<PlayerBadge>();
        foreach (var player in players)
        {
            foreach (var definition in definitions)
            {
                if (definition.RuleType == BadgeRuleType.Manual || existing.Contains((player.Id, definition.Id)))
                {
                    continue;
                }

                var (ok, evidenceJson, reason) = await EvaluateRuleAsync(academyId, player.Id, definition, now, ct);
                if (!ok)
                {
                    continue;
                }

                var badge = PlayerBadge.Award(academyId, player.Id, definition.Id, evidenceJson, reason, null, now);
                db.PlayerBadges.Add(badge);
                awarded.Add(badge);
                existing.Add((player.Id, definition.Id));

                await db.SaveChangesAsync(ct);
                await NotifyPlayerAsync(
                    academyId, player.Id, "badge_awarded",
                    $"¡Nueva insignia: {definition.Name}!",
                    $"{player.FullName} ganó la insignia «{definition.Name}». {definition.Description}",
                    JsonSerializer.Serialize(new { badgeId = badge.Id, code = definition.Code }, JsonOpts),
                    ct);
            }
        }

        return awarded;
    }

    private async Task<(bool Ok, string? EvidenceJson, string Reason)> EvaluateRuleAsync(
        Guid academyId, Guid playerId, BadgeDefinition definition, DateTimeOffset now, CancellationToken ct)
    {
        var allTimeFrom = new DateTimeOffset(2000, 1, 1, 0, 0, 0, TimeSpan.Zero);
        var to = now.AddDays(1);

        try
        {
            switch (definition.RuleType)
            {
                case BadgeRuleType.MetricThreshold:
                {
                    var rule = JsonSerializer.Deserialize<ThresholdRule>(definition.RuleJson, JsonOpts);
                    if (rule?.Metric is null)
                    {
                        return (false, null, string.Empty);
                    }

                    decimal? value;
                    int attempts;
                    if (string.Equals(rule.Metric, MetricCodes.AttendancePct, StringComparison.OrdinalIgnoreCase))
                    {
                        var attendance = await metrics.AttendanceAsync(playerId, allTimeFrom, to, ct);
                        value = attendance.Percent;
                        attempts = attendance.CalledUp;
                    }
                    else
                    {
                        (value, attempts) = await metrics.ActionMetricAsync(playerId, rule.Metric, allTimeFrom, to, ct);
                    }

                    if (value is null || attempts < rule.MinAttempts)
                    {
                        return (false, null, string.Empty);
                    }

                    var ok = rule.Operator?.ToLowerInvariant() switch
                    {
                        "gt" or ">" => value > rule.Value,
                        "gte" or ">=" => value >= rule.Value,
                        "lt" or "<" => value < rule.Value,
                        "lte" or "<=" => value <= rule.Value,
                        "eq" or "==" => value == rule.Value,
                        _ => value >= rule.Value
                    };
                    var evidence = JsonSerializer.Serialize(new { metric = rule.Metric, value, attempts, threshold = rule.Value, @operator = rule.Operator ?? ">=" }, JsonOpts);
                    return (ok, evidence, $"{rule.Metric} = {value:0.##} (n={attempts}) cumple {rule.Operator ?? ">="} {rule.Value:0.##}");
                }

                case BadgeRuleType.Streak:
                {
                    var rule = JsonSerializer.Deserialize<StreakRule>(definition.RuleJson, JsonOpts);
                    if (rule is null || !Enum.TryParse<Fundamental>(rule.Fundamental, true, out var fundamental) || rule.Count <= 0)
                    {
                        return (false, null, string.Empty);
                    }

                    var ratings = await db.ActionEntries.AsNoTracking()
                        .Where(a => a.AcademyId == academyId && a.PlayerId == playerId && a.Fundamental == fundamental && a.VoidedAt == null)
                        .OrderBy(a => a.CreatedAt).ThenBy(a => a.ClientCreatedAt)
                        .Select(a => a.Rating)
                        .ToListAsync(ct);

                    var streak = StreakCalculator.LongestStreak(ratings, rule.MinRating);
                    var ok = streak >= rule.Count;
                    var evidence = JsonSerializer.Serialize(new { fundamental = fundamental.ToString(), minRating = rule.MinRating, streak, required = rule.Count }, JsonOpts);
                    return (ok, evidence, $"Racha de {streak} {fundamental.ToString().ToLowerInvariant()}s con calificación ≥ {rule.MinRating} (requiere {rule.Count})");
                }

                case BadgeRuleType.Improvement:
                {
                    var rule = JsonSerializer.Deserialize<ImprovementRule>(definition.RuleJson, JsonOpts);
                    if (rule?.Metric is null || rule.WindowDays <= 0)
                    {
                        return (false, null, string.Empty);
                    }

                    var currentFrom = now.AddDays(-rule.WindowDays);
                    var previousFrom = now.AddDays(-2 * rule.WindowDays);
                    var (current, currentAttempts) = await metrics.ActionMetricAsync(playerId, rule.Metric, currentFrom, to, ct);
                    var (previous, previousAttempts) = await metrics.ActionMetricAsync(playerId, rule.Metric, previousFrom, currentFrom, ct);
                    if (current is null || previous is null || currentAttempts < rule.MinAttempts || previousAttempts < rule.MinAttempts)
                    {
                        return (false, null, string.Empty);
                    }

                    var delta = current.Value - previous.Value;
                    var ok = delta >= rule.Delta;
                    var evidence = JsonSerializer.Serialize(new { metric = rule.Metric, previous, current, delta, windowDays = rule.WindowDays, requiredDelta = rule.Delta }, JsonOpts);
                    return (ok, evidence, $"Mejora de {rule.Metric}: {previous:0.##} → {current:0.##} (Δ {delta:+0.##;-0.##}) en {rule.WindowDays} días");
                }

                case BadgeRuleType.Attendance:
                {
                    var rule = JsonSerializer.Deserialize<AttendanceRule>(definition.RuleJson, JsonOpts);
                    if (rule is null || rule.WindowDays <= 0)
                    {
                        return (false, null, string.Empty);
                    }

                    var attendance = await metrics.AttendanceAsync(playerId, now.AddDays(-rule.WindowDays), to, ct);
                    var pct = attendance.Percent;
                    var ok = attendance.CalledUp >= rule.MinSessions && pct is not null && pct >= rule.MinPct;
                    var evidence = JsonSerializer.Serialize(new { attendance.Present, attendance.Late, attendance.Absent, attendance.Excused, attendance.CalledUp, pct, windowDays = rule.WindowDays }, JsonOpts);
                    return (ok, evidence, pct is null
                        ? "Sin convocatorias válidas en la ventana"
                        : $"Asistencia {pct:0.#}% en {attendance.CalledUp} convocatorias (requiere {rule.MinPct:0.#}% y {rule.MinSessions} mínimo)");
                }

                default:
                    return (false, null, string.Empty);
            }
        }
        catch (JsonException)
        {
            return (false, null, string.Empty);
        }
    }

    private async Task NotifyPlayerAsync(Guid academyId, Guid playerId, string type, string title, string body, string? dataJson, CancellationToken ct)
    {
        var userIds = new HashSet<Guid>();
        var playerUserId = await db.Players.Where(p => p.Id == playerId).Select(p => p.UserId).FirstOrDefaultAsync(ct);
        if (playerUserId is not null)
        {
            userIds.Add(playerUserId.Value);
        }

        var guardianMembershipIds = await db.PlayerGuardians
            .Where(g => g.PlayerId == playerId && g.UnlinkedAt == null)
            .Select(g => g.GuardianMembershipId)
            .ToListAsync(ct);
        foreach (var userId in await db.Memberships
                     .Where(m => guardianMembershipIds.Contains(m.Id) && m.Status == MembershipStatus.Active)
                     .Select(m => m.UserId)
                     .ToListAsync(ct))
        {
            userIds.Add(userId);
        }

        foreach (var userId in userIds)
        {
            await notifications.NotifyUserAsync(academyId, userId, type, title, body, dataJson, cancellationToken: ct);
        }
    }
}
