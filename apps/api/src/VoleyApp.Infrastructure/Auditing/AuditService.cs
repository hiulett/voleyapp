using System.Text.Json;
using VoleyApp.Application.Abstractions;
using VoleyApp.Domain;
using VoleyApp.Infrastructure.Persistence;

namespace VoleyApp.Infrastructure.Auditing;

/// <summary>
/// Escribe la bitácora en la misma transacción del cambio de negocio. El llamador debe hacer
/// SaveChangesAsync después de invocar LogAsync (o usar el método que guarda de una vez).
/// </summary>
public sealed class AuditService(VoleyDbContext db, IDateTimeProvider clock) : IAuditService
{
    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web);

    public Task LogAsync(
        Guid? academyId,
        Guid? actorUserId,
        Guid? actorMembershipId,
        string action,
        string entityType,
        string? entityId,
        object? before = null,
        object? after = null,
        string? ip = null,
        string? userAgent = null,
        CancellationToken cancellationToken = default)
    {
        var entry = AuditLog.Create(
            academyId,
            actorUserId,
            actorMembershipId,
            action,
            entityType,
            entityId,
            before is null ? null : JsonSerializer.Serialize(before, JsonOptions),
            after is null ? null : JsonSerializer.Serialize(after, JsonOptions),
            ip,
            userAgent,
            clock.UtcNow);

        db.AuditLogs.Add(entry);
        return Task.CompletedTask;
    }
}
