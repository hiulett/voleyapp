namespace VoleyApp.Domain;

/// <summary>Bitácora append-only de cambios sensibles (pagos, estadísticas, permisos, consentimientos, reglas).</summary>
public sealed class AuditLog
{
    public long Id { get; private set; }
    public Guid? AcademyId { get; private set; }
    public Guid? ActorUserId { get; private set; }
    public Guid? ActorMembershipId { get; private set; }
    public string Action { get; private set; } = string.Empty;
    public string EntityType { get; private set; } = string.Empty;
    public string? EntityId { get; private set; }
    public string? BeforeJson { get; private set; }
    public string? AfterJson { get; private set; }
    public string? Ip { get; private set; }
    public string? UserAgent { get; private set; }
    public DateTimeOffset OccurredAt { get; private set; }

    private AuditLog()
    {
    }

    public static AuditLog Create(
        Guid? academyId,
        Guid? actorUserId,
        Guid? actorMembershipId,
        string action,
        string entityType,
        string? entityId,
        string? beforeJson,
        string? afterJson,
        string? ip,
        string? userAgent,
        DateTimeOffset now)
    {
        return new AuditLog
        {
            AcademyId = academyId,
            ActorUserId = actorUserId,
            ActorMembershipId = actorMembershipId,
            Action = action,
            EntityType = entityType,
            EntityId = entityId,
            BeforeJson = beforeJson,
            AfterJson = afterJson,
            Ip = ip,
            UserAgent = userAgent,
            OccurredAt = now
        };
    }
}

/// <summary>Registro de cada lectura de datos médicos o acceso de soporte.</summary>
public sealed class SensitiveAccessLog
{
    public long Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid ActorUserId { get; private set; }
    public string EntityType { get; private set; } = string.Empty;
    public string EntityId { get; private set; } = string.Empty;
    public string Context { get; private set; } = string.Empty;
    public DateTimeOffset OccurredAt { get; private set; }

    private SensitiveAccessLog()
    {
    }

    public static SensitiveAccessLog Create(Guid academyId, Guid actorUserId, string entityType, string entityId, string context, DateTimeOffset now)
    {
        return new SensitiveAccessLog
        {
            AcademyId = academyId,
            ActorUserId = actorUserId,
            EntityType = entityType,
            EntityId = entityId,
            Context = context,
            OccurredAt = now
        };
    }
}

public enum DataSubjectRequestType
{
    Access,
    Rectification,
    Deletion
}

public enum DataSubjectRequestStatus
{
    Open,
    InReview,
    Resolved,
    Rejected
}

/// <summary>Solicitud del acudiente para ver, corregir o eliminar los datos de su hija.</summary>
public sealed class DataSubjectRequest
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid PlayerId { get; private set; }
    public Guid RequestedByUserId { get; private set; }
    public DataSubjectRequestType Type { get; private set; }
    public DataSubjectRequestStatus Status { get; private set; }
    public string Description { get; private set; } = string.Empty;
    public string? ResolutionNotes { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }
    public DateTimeOffset? ResolvedAt { get; private set; }

    private DataSubjectRequest()
    {
    }

    public static DataSubjectRequest Create(
        Guid academyId,
        Guid playerId,
        Guid requestedByUserId,
        DataSubjectRequestType type,
        string description,
        DateTimeOffset now)
    {
        if (string.IsNullOrWhiteSpace(description))
        {
            throw new ArgumentException("La descripción de la solicitud es obligatoria.", nameof(description));
        }

        return new DataSubjectRequest
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            PlayerId = playerId,
            RequestedByUserId = requestedByUserId,
            Type = type,
            Status = DataSubjectRequestStatus.Open,
            Description = description.Trim(),
            CreatedAt = now
        };
    }

    public void Resolve(DataSubjectRequestStatus status, string resolutionNotes, DateTimeOffset now)
    {
        if (status is not (DataSubjectRequestStatus.Resolved or DataSubjectRequestStatus.Rejected))
        {
            throw new ArgumentException("La solicitud solo puede resolverse como Resolved o Rejected.", nameof(status));
        }

        if (string.IsNullOrWhiteSpace(resolutionNotes))
        {
            throw new ArgumentException("Las notas de resolución son obligatorias.", nameof(resolutionNotes));
        }

        Status = status;
        ResolutionNotes = resolutionNotes.Trim();
        ResolvedAt = now;
    }
}
