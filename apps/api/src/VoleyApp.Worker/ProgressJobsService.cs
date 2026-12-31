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
    private static readonly TimeSpan Tick = TimeSpan.FromMinutes(15);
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

            // Recordatorios de ocurrencias en las próximas 24 horas.
            var upcoming = await (
                from o in db.EventOccurrences.AsNoTracking()
                join e in db.Events.AsNoTracking() on o.EventId equals e.Id
                where o.Status == OccurrenceStatus.Scheduled && o.StartsAt > now && o.StartsAt <= now.AddHours(24)
                select new { o.Id, o.TeamId, e.Title, e.Type, o.StartsAt }).ToListAsync(ct);

            foreach (var occurrence in upcoming)
            {
                var kind = occurrence.Type == EventType.Match ? "Partido" : occurrence.Type == EventType.Practice ? "Práctica" : "Evento";
                await notifications.NotifyTeamAsync(
                    academyId, occurrence.TeamId, "reminder",
                    $"Recordatorio: {kind} · {occurrence.Title}",
                    $"Tienes {kind.ToLowerInvariant()} «{occurrence.Title}» el {occurrence.StartsAt:yyyy-MM-dd HH:mm} UTC. Revisa el calendario del equipo.",
                    JsonSerializer.Serialize(new { occurrenceId = occurrence.Id, occurrence.StartsAt }, JsonOpts),
                    dedupeKey: $"reminder:24h:{occurrence.Id}", cancellationToken: ct);
            }
        }
    }
}
