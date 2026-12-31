namespace VoleyApp.Application.Abstractions;

/// <summary>Reloj de la aplicación: la lógica de dominio y aplicación nunca usa DateTimeOffset.UtcNow directamente.</summary>
public interface IDateTimeProvider
{
    DateTimeOffset UtcNow { get; }
}
