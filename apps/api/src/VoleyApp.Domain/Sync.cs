namespace VoleyApp.Domain;

/// <summary>Registro de una mutación de sincronización ya procesada (idempotencia ante reenvíos del outbox).</summary>
public sealed class ProcessedMutation
{
    public Guid MutationId { get; private set; }
    public Guid AcademyId { get; private set; }
    public string DeviceId { get; private set; } = string.Empty;
    public Guid UserId { get; private set; }
    public string EntityType { get; private set; } = string.Empty;
    public string ResultJson { get; private set; } = string.Empty;
    public DateTimeOffset ProcessedAt { get; private set; }

    private ProcessedMutation()
    {
    }

    public static ProcessedMutation Create(Guid mutationId, Guid academyId, string deviceId, Guid userId, string entityType, string resultJson, DateTimeOffset now)
    {
        return new ProcessedMutation
        {
            MutationId = mutationId,
            AcademyId = academyId,
            DeviceId = deviceId,
            UserId = userId,
            EntityType = entityType,
            ResultJson = resultJson,
            ProcessedAt = now
        };
    }
}

/// <summary>Conflicto de sincronización sobre un registro mutable: conserva la versión del cliente y la del servidor.</summary>
public sealed class SyncConflict
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public string EntityType { get; private set; } = string.Empty;
    public Guid EntityId { get; private set; }
    public long? BaseVersion { get; private set; }
    public long ServerVersion { get; private set; }
    public string ClientPayloadJson { get; private set; } = string.Empty;
    public string ServerPayloadJson { get; private set; } = string.Empty;
    public Guid ClientMutationId { get; private set; }
    public string DeviceId { get; private set; } = string.Empty;
    public Guid CreatedByUserId { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }
    public DateTimeOffset? ResolvedAt { get; private set; }
    public string? Resolution { get; private set; }
    public string? ResolvedPayloadJson { get; private set; }
    public Guid? ResolvedByUserId { get; private set; }

    private SyncConflict()
    {
    }

    public static SyncConflict Create(
        Guid academyId,
        string entityType,
        Guid entityId,
        long? baseVersion,
        long serverVersion,
        string clientPayloadJson,
        string serverPayloadJson,
        Guid clientMutationId,
        string deviceId,
        Guid createdByUserId,
        DateTimeOffset now)
    {
        return new SyncConflict
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            EntityType = entityType,
            EntityId = entityId,
            BaseVersion = baseVersion,
            ServerVersion = serverVersion,
            ClientPayloadJson = clientPayloadJson,
            ServerPayloadJson = serverPayloadJson,
            ClientMutationId = clientMutationId,
            DeviceId = deviceId,
            CreatedByUserId = createdByUserId,
            CreatedAt = now
        };
    }

    public void Resolve(string resolution, string resolvedPayloadJson, Guid resolvedByUserId, DateTimeOffset now)
    {
        if (ResolvedAt is not null)
        {
            throw new InvalidOperationException("El conflicto ya fue resuelto.");
        }

        if (resolution is not ("keep_client" or "keep_server"))
        {
            throw new ArgumentException("Resolución inválida. Use keep_client o keep_server.", nameof(resolution));
        }

        ResolvedAt = now;
        Resolution = resolution;
        ResolvedPayloadJson = resolvedPayloadJson;
        ResolvedByUserId = resolvedByUserId;
    }
}
