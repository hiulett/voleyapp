using VoleyApp.Application.Abstractions;

namespace VoleyApp.Worker;

/// <summary>
/// Servicio base del Worker. En las siguientes fases aloja los jobs: expansión de recurrencia,
/// generación de cargos, recordatorios, insignias, exportes y respaldos.
/// </summary>
public sealed class WorkerHeartbeatService(
    ILogger<WorkerHeartbeatService> logger,
    IDateTimeProvider clock) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        logger.LogInformation("VoleyApp Worker iniciado a las {StartedAt:o}", clock.UtcNow);

        using var timer = new PeriodicTimer(TimeSpan.FromMinutes(5));
        try
        {
            while (await timer.WaitForNextTickAsync(stoppingToken))
            {
                logger.LogInformation("Worker heartbeat {Time:o}", clock.UtcNow);
            }
        }
        catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested)
        {
            logger.LogInformation("VoleyApp Worker detenido a las {StoppedAt:o}", clock.UtcNow);
        }
    }
}
