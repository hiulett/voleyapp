namespace VoleyApp.Domain;

public enum MembershipStatus
{
    Active,
    Suspended,
    Revoked
}

public enum Role
{
    AcademyAdmin,
    Coach,
    Assistant,
    Guardian,
    Player
}

/// <summary>Pertenencia de un usuario a una academia, con uno o varios roles.</summary>
public sealed class AcademyMembership
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid UserId { get; private set; }
    public MembershipStatus Status { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }
    public DateTimeOffset UpdatedAt { get; private set; }

    public List<MembershipRole> Roles { get; private set; } = [];

    private AcademyMembership()
    {
    }

    public static AcademyMembership Create(Guid academyId, Guid userId, DateTimeOffset now, params Role[] roles)
    {
        if (roles.Length == 0)
        {
            throw new ArgumentException("Una membresía debe tener al menos un rol.", nameof(roles));
        }

        var membership = new AcademyMembership
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            UserId = userId,
            Status = MembershipStatus.Active,
            CreatedAt = now,
            UpdatedAt = now
        };

        foreach (var role in roles.Distinct())
        {
            membership.Roles.Add(new MembershipRole(academyId, membership.Id, role));
        }

        return membership;
    }

    public bool HasRole(Role role) => Roles.Any(r => r.Role == role);

    public void AddRole(Role role, DateTimeOffset now)
    {
        if (HasRole(role))
        {
            return;
        }

        Roles.Add(new MembershipRole(AcademyId, Id, role));
        UpdatedAt = now;
    }

    public void RemoveRole(Role role, DateTimeOffset now)
    {
        var existing = Roles.FirstOrDefault(r => r.Role == role);
        if (existing is not null)
        {
            Roles.Remove(existing);
            UpdatedAt = now;
        }
    }

    public void Revoke(DateTimeOffset now)
    {
        Status = MembershipStatus.Revoked;
        UpdatedAt = now;
    }
}

public sealed class MembershipRole
{
    public Guid AcademyId { get; private set; }
    public Guid MembershipId { get; private set; }
    public Role Role { get; private set; }

    private MembershipRole()
    {
    }

    internal MembershipRole(Guid academyId, Guid membershipId, Role role)
    {
        AcademyId = academyId;
        MembershipId = membershipId;
        Role = role;
    }
}
