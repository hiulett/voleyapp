namespace VoleyApp.Domain;

public enum InvitationStatus
{
    Pending,
    Accepted,
    Revoked,
    Expired
}

/// <summary>Invitación de un solo uso. Solo se guarda el hash del token; el token en claro se entrega una vez.</summary>
public sealed class Invitation
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public string Email { get; private set; } = string.Empty;
    public Role Role { get; private set; }
    public Guid? PlayerId { get; private set; }
    public Guid? TeamId { get; private set; }
    public string? Relationship { get; private set; }
    public string TokenHash { get; private set; } = string.Empty;
    public DateTimeOffset ExpiresAt { get; private set; }
    public DateTimeOffset? AcceptedAt { get; private set; }
    public Guid? InvitedByUserId { get; private set; }
    public InvitationStatus Status { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }

    private Invitation()
    {
    }

    public static Invitation Create(
        Guid academyId,
        string email,
        Role role,
        string tokenHash,
        DateTimeOffset expiresAt,
        DateTimeOffset now,
        Guid? invitedByUserId,
        Guid? playerId = null,
        Guid? teamId = null,
        string? relationship = null)
    {
        if (string.IsNullOrWhiteSpace(email) || !email.Contains('@'))
        {
            throw new ArgumentException("El correo electrónico no es válido.", nameof(email));
        }

        if (string.IsNullOrWhiteSpace(tokenHash))
        {
            throw new ArgumentException("El hash del token es obligatorio.", nameof(tokenHash));
        }

        if (role == Role.Guardian && playerId is null)
        {
            throw new ArgumentException("La invitación de acudiente requiere una jugadora vinculada.", nameof(playerId));
        }

        if (role == Role.Player && playerId is null)
        {
            throw new ArgumentException("La invitación de jugadora requiere la jugadora a vincular.", nameof(playerId));
        }

        return new Invitation
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            Email = User.NormalizeEmail(email),
            Role = role,
            PlayerId = playerId,
            TeamId = teamId,
            Relationship = string.IsNullOrWhiteSpace(relationship) ? null : relationship.Trim(),
            TokenHash = tokenHash,
            ExpiresAt = expiresAt,
            InvitedByUserId = invitedByUserId,
            Status = InvitationStatus.Pending,
            CreatedAt = now
        };
    }

    public bool IsExpired(DateTimeOffset now) => now >= ExpiresAt;

    public void Accept(DateTimeOffset now)
    {
        if (Status != InvitationStatus.Pending)
        {
            throw new InvalidOperationException("La invitación no está pendiente.");
        }

        Status = InvitationStatus.Accepted;
        AcceptedAt = now;
    }

    public void Revoke()
    {
        if (Status == InvitationStatus.Pending)
        {
            Status = InvitationStatus.Revoked;
        }
    }

    public void Expire() => Revoke();
}

/// <summary>Token de refresco opaco por dispositivo. Se guarda solo su hash; se rota en cada uso.</summary>
public sealed class RefreshToken
{
    public Guid Id { get; private set; }
    public Guid UserId { get; private set; }
    public string DeviceId { get; private set; } = string.Empty;
    public string TokenHash { get; private set; } = string.Empty;
    public DateTimeOffset ExpiresAt { get; private set; }
    public DateTimeOffset? RevokedAt { get; private set; }
    public Guid? ReplacedByTokenId { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }

    private RefreshToken()
    {
    }

    public static RefreshToken Create(Guid userId, string deviceId, string tokenHash, DateTimeOffset expiresAt, DateTimeOffset now)
    {
        return new RefreshToken
        {
            Id = Guid.CreateVersion7(now),
            UserId = userId,
            DeviceId = deviceId,
            TokenHash = tokenHash,
            ExpiresAt = expiresAt,
            CreatedAt = now
        };
    }

    public void Revoke(DateTimeOffset now, Guid? replacedByTokenId = null)
    {
        RevokedAt ??= now;
        ReplacedByTokenId ??= replacedByTokenId;
    }
}
