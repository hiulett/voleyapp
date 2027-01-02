using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using VoleyApp.Application.Abstractions;
using VoleyApp.Domain;
using VoleyApp.Infrastructure.Persistence;
using VoleyApp.Infrastructure.Progress;

namespace VoleyApp.Worker;

/// <summary>
/// Jobs periódicos de la Fase 3:
///  - Metas de jugadora: marca alcanzadas/vencidas y notifica las recién logradas (cada 6 horas).
///  - Insignias automáticas: evalúa y otorga las que correspondan, notificando a jugadora y acudientes.
///  - Recordatorios: notifica a jugadoras y acudientes las ocurrencias que empiezan en las próximas 24 horas
///    (deduplicado por ocurrencia y usuario).
/// Recorre las academias activas publicando cada una como tenant (app.academy_id) para respetar RLS.
/// </summary>
public sealed class ProgressJobsService(
    IServiceScopeFactory scopeFactory,
    ILogger<ProgressJobsService> logger) : BackgroundService
{
    private static readonly JsonSerializerOptions JsonOpts = new(JsonSerializerDefaults.Web);
    private static readonly TimeSpan Tick = TimeSpan.FromMinutes(5);
    private static readonly TimeSpan ProgressEvery = TimeSpan.FromHours(6);

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        var lastProgressRun = DateTimeOffset.MinValue;

        while (!stoppingToken.IsCancellationRequested)
        {
            try
            {
                var runProgress = DateTimeOffset.UtcNow - lastProgressRun >= ProgressEvery;
                await RunOnceAsync(runProgress, stoppingToken);
                if (runProgress)
                {
                    lastProgressRun = DateTimeOffset.UtcNow;
                }
            }
            catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested)
            {
                break;
            }
            catch (Exception ex)
            {
                logger.LogError(ex, "Error en los jobs de progreso/recordatorios.");
            }

            try
            {
                await Task.Delay(Tick, stoppingToken);
            }
            catch (OperationCanceledException)
            {
                break;
            }
        }
    }

    private async Task RunOnceAsync(bool runProgress, CancellationToken ct)
    {
        using var scope = scopeFactory.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<VoleyDbContext>();
        var tenant = scope.ServiceProvider.GetRequiredService<ITenantContext>();
        var clock = scope.ServiceProvider.GetRequiredService<IDateTimeProvider>();
        var notifications = scope.ServiceProvider.GetRequiredService<INotificationService>();
        var goalEvaluator = scope.ServiceProvider.GetRequiredService<GoalEvaluator>();
        var badgeEvaluator = scope.ServiceProvider.GetRequiredService<BadgeEvaluator>();

        var academies = await db.Academies.AsNoTracking()
            .Where(a => a.Status == AcademyStatus.Active)
            .Select(a => a.Id)
            .ToListAsync(ct);

        var now = clock.UtcNow;

        foreach (var academyId in academies)
        {
            // Cada academia se procesa como su propio tenant: el interceptor publica app.academy_id en cada conexión.
            tenant.SetAcademy(academyId);
            await db.Database.ExecuteSqlInterpolatedAsync(
                $"SELECT set_config('app.academy_id', {academyId.ToString()}, false)", ct);

            if (runProgress)
            {
                var achieved = await goalEvaluator.RefreshAcademyGoalsAsync(ct);
                if (achieved.Count > 0)
                {
                    var playerIds = achieved.Select(g => g.PlayerId).Distinct().ToList();
                    var names = await db.Players.AsNoTracking()
                        .Where(p => playerIds.Contains(p.Id))
                        .ToDictionaryAsync(p => p.Id, p => p.FullName, ct);
                    foreach (var goal in achieved)
                    {
                        var playerName = names.TryGetValue(goal.PlayerId, out var n) ? n : "Una jugadora";
                        await notifications.NotifyPlayerAsync(
                            academyId, goal.PlayerId, "goal_achieved", "¡Meta lograda!",
                            $"{playerName} alcanzó su meta de {goal.MetricCode.Replace('_', ' ')} (objetivo {goal.TargetValue:0.##}).",
                            JsonSerializer.Serialize(new { goalId = goal.Id, goal.MetricCode }, JsonOpts),
                            dedupeKey: $"goal-achieved:{goal.Id}", cancellationToken: ct);
                    }
                }

                var badges = await badgeEvaluator.EvaluateAcademyAsync(academyId, ct);

                // Cuotas semanales/mensuales: genera los cargos que falten hasta hoy para participantes activas.
                var feeService = scope.ServiceProvider.GetRequiredService<VoleyApp.Infrastructure.Fees.FeeService>();
                var chargeableFees = await db.Fees.AsNoTracking()
                    .Where(f => f.Status == FeeStatus.Active && (f.Frequency == FeeFrequency.Weekly || f.Frequency == FeeFrequency.Monthly))
                    .ToListAsync(ct);
                var todayLocal = DateOnly.FromDateTime(now.UtcDateTime);
                var chargesCreated = 0;
                foreach (var fee in chargeableFees)
                {
                    var participants = await db.FeeParticipants
                        .Where(p => p.FeeId == fee.Id && p.Status == FeeParticipantStatus.Active)
                        .ToListAsync(ct);
                    foreach (var participant in participants)
                    {
                        chargesCreated += await feeService.GenerateChargesUpToAsync(fee, participant, todayLocal, null, ct);
                    }
                }

                if (chargesCreated > 0)
                {
                    await db.SaveChangesAsync(ct);
                }

                logger.LogInformation(
                    "Progreso evaluado para academia {AcademyId}: {Goals} metas logradas, {Badges} insignias nuevas, {Charges} cargos de cuota generados.",
                    academyId, achieved.Count, badges.Count, chargesCreated);
            }

            // Recordatorios (24 h y 2 h antes) de las prácticas y partidos programados, en la hora local de la academia.
            var timezone = await db.Academies.AsNoTracking().Where(a => a.Id == academyId).Select(a => a.Timezone).FirstOrDefaultAsync(ct);
            var tz = TimeZoneInfo.FindSystemTimeZoneById(string.IsNullOrWhiteSpace(timezone) ? Academy.DefaultTimezone : timezone);
            var teamNames = await db.Teams.AsNoTracking().ToDictionaryAsync(t => t.Id, t => t.Name, ct);

            var upcomingSessions = await db.Sessions.AsNoTracking()
                .Where(s => s.Status == SessionStatus.Planned && s.ScheduledStart > now && s.ScheduledStart <= now.AddHours(24))
                .Select(s => new { s.Id, s.TeamId, s.ScheduledStart }).ToListAsync(ct);
            foreach (var session in upcomingSessions)
            {
                var minutes = (session.ScheduledStart - now).TotalMinutes;
                var localTime = TimeZoneInfo.ConvertTime(session.ScheduledStart, tz).ToString("HH:mm");
                var teamName = teamNames.GetValueOrDefault(session.TeamId, "tu equipo");
                await notifications.NotifyTeamAsync(
                    academyId, session.TeamId, "reminder",
                    $"Recordatorio: práctica · {teamName}",
                    $"Práctica de {teamName} hoy a las {localTime}.\nRevisa el plan y la agenda del equipo.",
                    JsonSerializer.Serialize(new { sessionId = session.Id, session.ScheduledStart }, JsonOpts),
                    dedupeKey: $"reminder:24h:session:{session.Id}", cancellationToken: ct);
                if (minutes <= 120)
                {
                    await notifications.NotifyTeamAsync(
                        academyId, session.TeamId, "reminder",
                        $"Empieza pronto: práctica · {teamName}",
                        $"Práctica de {teamName} a las {localTime} (en menos de 2 horas).",
                        JsonSerializer.Serialize(new { sessionId = session.Id, session.ScheduledStart }, JsonOpts),
                        dedupeKey: $"reminder:2h:session:{session.Id}", cancellationToken: ct);
                }
            }

            var upcomingMatches = await db.Matches.AsNoTracking()
                .Where(m => m.Status == MatchStatus.Planned && m.ScheduledStart > now && m.ScheduledStart <= now.AddHours(24))
                .Select(m => new { m.Id, m.TeamId, m.Opponent, m.ScheduledStart }).ToListAsync(ct);
            foreach (var match in upcomingMatches)
            {
                var minutes = (match.ScheduledStart - now).TotalMinutes;
                var localTime = TimeZoneInfo.ConvertTime(match.ScheduledStart, tz).ToString("HH:mm");
                var teamName = teamNames.GetValueOrDefault(match.TeamId, "tu equipo");
                await notifications.NotifyTeamAsync(
                    academyId, match.TeamId, "reminder",
                    $"Recordatorio: partido · {teamName}",
                    $"Partido de {teamName} contra {match.Opponent} hoy a las {localTime}.",
                    JsonSerializer.Serialize(new { matchId = match.Id, match.ScheduledStart }, JsonOpts),
                    dedupeKey: $"reminder:24h:match:{match.Id}", cancellationToken: ct);
                if (minutes <= 120)
                {
                    await notifications.NotifyTeamAsync(
                        academyId, match.TeamId, "reminder",
                        $"Empieza pronto: partido · {teamName}",
                        $"Partido de {teamName} contra {match.Opponent} a las {localTime} (en menos de 2 horas).",
                        JsonSerializer.Serialize(new { matchId = match.Id, match.ScheduledStart }, JsonOpts),
                        dedupeKey: $"reminder:2h:match:{match.Id}", cancellationToken: ct);
                }
            }
        }
    }
}
