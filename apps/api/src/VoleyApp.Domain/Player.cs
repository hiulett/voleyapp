namespace VoleyApp.Domain;

public enum PlayerStatus
{
    PendingConsent,
    Active,
    Inactive,
    Withdrawn
}

/// <summary>Ficha de una jugadora. La activación requiere consentimiento del acudiente (servicio + trigger en la base).</summary>
public sealed class Player
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid? UserId { get; private set; }
    public string FullName { get; private set; } = string.Empty;
    public DateOnly BirthDate { get; private set; }
    public string? Position { get; private set; }
    public int? JerseyNumber { get; private set; }
    public string? UniformSize { get; private set; }
    public string? EmergencyContactName { get; private set; }
    public string? EmergencyContactPhone { get; private set; }
    public PlayerStatus Status { get; private set; }
    public DateOnly JoinedOn { get; private set; }
    public DateOnly? WithdrawnOn { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }
    public DateTimeOffset UpdatedAt { get; private set; }
    public long Version { get; private set; }
    public long ServerSeq { get; private set; }

    private Player()
    {
    }

    public static Player Create(
        Guid academyId,
        string fullName,
        DateOnly birthDate,
        DateOnly joinedOn,
        DateTimeOffset now,
        string? position = null,
        int? jerseyNumber = null,
        string? uniformSize = null,
        string? emergencyContactName = null,
        string? emergencyContactPhone = null)
    {
        if (string.IsNullOrWhiteSpace(fullName))
        {
            throw new ArgumentException("El nombre de la jugadora es obligatorio.", nameof(fullName));
        }

        if (birthDate >= DateOnly.FromDateTime(now.UtcDateTime))
        {
            throw new ArgumentException("La fecha de nacimiento debe ser anterior a hoy.", nameof(birthDate));
        }

        return new Player
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            FullName = fullName.Trim(),
            BirthDate = birthDate,
            Position = Normalize(position),
            JerseyNumber = jerseyNumber,
            UniformSize = Normalize(uniformSize),
            EmergencyContactName = Normalize(emergencyContactName),
            EmergencyContactPhone = Normalize(emergencyContactPhone),
            Status = PlayerStatus.PendingConsent,
            JoinedOn = joinedOn,
            CreatedAt = now,
            UpdatedAt = now,
            Version = 1
        };
    }

    public void UpdateProfile(
        string fullName,
        DateOnly birthDate,
        string? position,
        int? jerseyNumber,
        string? uniformSize,
        string? emergencyContactName,
        string? emergencyContactPhone,
        DateTimeOffset now)
    {
        if (string.IsNullOrWhiteSpace(fullName))
        {
            throw new ArgumentException("El nombre de la jugadora es obligatorio.", nameof(fullName));
        }

        FullName = fullName.Trim();
        BirthDate = birthDate;
        Position = Normalize(position);
        JerseyNumber = jerseyNumber;
        UniformSize = Normalize(uniformSize);
        EmergencyContactName = Normalize(emergencyContactName);
        EmergencyContactPhone = Normalize(emergencyContactPhone);
        Touch(now);
    }

    /// <summary>Activa a la jugadora. El consentimiento de tratamiento de datos se verifica en el servicio y en la base.</summary>
    public void Activate(DateTimeOffset now)
    {
        if (Status is not (PlayerStatus.PendingConsent or PlayerStatus.Inactive))
        {
            throw new InvalidOperationException($"No se puede activar a una jugadora en estado {Status}.");
        }

        Status = PlayerStatus.Active;
        Touch(now);
    }

    public void LinkUser(Guid userId, DateTimeOffset now)
    {
        UserId = userId;
        Touch(now);
    }

    public void Withdraw(DateOnly on, DateTimeOffset now)
    {
        Status = PlayerStatus.Withdrawn;
        WithdrawnOn = on;
        Touch(now);
    }

    private void Touch(DateTimeOffset now)
    {
        UpdatedAt = now;
        Version++;
    }

    private static string? Normalize(string? value) => string.IsNullOrWhiteSpace(value) ? null : value.Trim();
}

/// <summary>Datos médicos opcionales en tabla separada: solo los ve el acudiente y el personal asignado a la jugadora.</summary>
public sealed class PlayerMedical
{
    public Guid PlayerId { get; private set; }
    public Guid AcademyId { get; private set; }
    public string? Allergies { get; private set; }
    public string? Injuries { get; private set; }
    public Guid UpdatedByUserId { get; private set; }
    public DateTimeOffset UpdatedAt { get; private set; }
    public long Version { get; private set; }

    private PlayerMedical()
    {
    }

    public static PlayerMedical Create(Guid academyId, Guid playerId, Guid updatedByUserId, DateTimeOffset now)
    {
        return new PlayerMedical
        {
            PlayerId = playerId,
            AcademyId = academyId,
            UpdatedByUserId = updatedByUserId,
            UpdatedAt = now,
            Version = 1
        };
    }

    public void Update(string? allergies, string? injuries, Guid updatedByUserId, DateTimeOffset now)
    {
        Allergies = string.IsNullOrWhiteSpace(allergies) ? null : allergies.Trim();
        Injuries = string.IsNullOrWhiteSpace(injuries) ? null : injuries.Trim();
        UpdatedByUserId = updatedByUserId;
        UpdatedAt = now;
        Version++;
    }
}

/// <summary>Vínculo acudiente ↔ jugadora (un acudiente puede tener varias hijas vinculadas).</summary>
public sealed class PlayerGuardian
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid PlayerId { get; private set; }
    public Guid GuardianMembershipId { get; private set; }
    public string Relationship { get; private set; } = string.Empty;
    public bool IsPrimary { get; private set; }
    public DateTimeOffset LinkedAt { get; private set; }
    public DateTimeOffset? UnlinkedAt { get; private set; }

    private PlayerGuardian()
    {
    }

    public static PlayerGuardian Link(Guid academyId, Guid playerId, Guid guardianMembershipId, string relationship, bool isPrimary, DateTimeOffset now)
    {
        return new PlayerGuardian
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            PlayerId = playerId,
            GuardianMembershipId = guardianMembershipId,
            Relationship = string.IsNullOrWhiteSpace(relationship) ? "Acudiente" : relationship.Trim(),
            IsPrimary = isPrimary,
            LinkedAt = now
        };
    }

    public void Unlink(DateTimeOffset now)
    {
        if (UnlinkedAt is not null)
        {
            throw new InvalidOperationException("El vínculo con el acudiente ya fue removido.");
        }

        UnlinkedAt = now;
    }
}

public enum ConsentType
{
    DataProcessing,
    PhotoPublication,
    BirthdayVisibility
}

/// <summary>Consentimiento versionado del acudiente. Se conserva el hash del texto aceptado como evidencia.</summary>
public sealed class Consent
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid PlayerId { get; private set; }
    public Guid GuardianUserId { get; private set; }
    public ConsentType ConsentType { get; private set; }
    public string PolicyVersion { get; private set; } = string.Empty;
    public string TextHash { get; private set; } = string.Empty;
    public DateTimeOffset GrantedAt { get; private set; }
    public DateTimeOffset? RevokedAt { get; private set; }
    public string? EvidenceJson { get; private set; }

    private Consent()
    {
    }

    public static Consent Grant(
        Guid academyId,
        Guid playerId,
        Guid guardianUserId,
        ConsentType consentType,
        string policyVersion,
        string textHash,
        string? evidenceJson,
        DateTimeOffset now)
    {
        if (string.IsNullOrWhiteSpace(policyVersion))
        {
            throw new ArgumentException("La versión de la política es obligatoria.", nameof(policyVersion));
        }

        if (string.IsNullOrWhiteSpace(textHash))
        {
            throw new ArgumentException("El hash del texto del consentimiento es obligatorio.", nameof(textHash));
        }

        return new Consent
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            PlayerId = playerId,
            GuardianUserId = guardianUserId,
            ConsentType = consentType,
            PolicyVersion = policyVersion.Trim(),
            TextHash = textHash.Trim(),
            GrantedAt = now,
            EvidenceJson = evidenceJson
        };
    }

    public void Revoke(DateTimeOffset now)
    {
        if (RevokedAt is not null)
        {
            throw new InvalidOperationException("El consentimiento ya fue revocado.");
        }

        RevokedAt = now;
    }
}
