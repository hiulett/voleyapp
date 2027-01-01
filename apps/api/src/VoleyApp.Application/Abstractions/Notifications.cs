namespace VoleyApp.Application.Abstractions;

/// <summary>Bandeja interna de notificaciones (push/email se conectan después con el outbox).</summary>
public interface INotificationService
{
    Task NotifyUserAsync(
        Guid academyId,
        Guid userId,
        string type,
        string title,
        string body,
        string? dataJson = null,
        string? dedupeKey = null,
        CancellationToken cancellationToken = default);

    /// <summary>Notifica a la jugadora (si tiene cuenta) y a sus acudientes vinculados.</summary>
    Task NotifyPlayerAsync(
        Guid academyId,
        Guid playerId,
        string type,
        string title,
        string body,
        string? dataJson = null,
        string? dedupeKey = null,
        CancellationToken cancellationToken = default);

    /// <summary>Notifica a las jugadoras activas del equipo con cuenta y a sus acudientes vinculados.</summary>
    Task NotifyTeamAsync(
        Guid academyId,
        Guid teamId,
        string type,
        string title,
        string body,
        string? dataJson = null,
        string? dedupeKey = null,
        CancellationToken cancellationToken = default);

    /// <summary>Notifica al personal asignado al equipo (entrenador, asistente) que usa la app de cancha.</summary>
    Task NotifyTeamStaffAsync(
        Guid academyId,
        Guid teamId,
        string type,
        string title,
        string body,
        string? dataJson = null,
        string? dedupeKey = null,
        CancellationToken cancellationToken = default);
}
