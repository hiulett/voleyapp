namespace VoleyApp.Domain;

/// <summary>Categoría configurable por academia (p. ej., Sub-13, Sub-15, Sub-17).</summary>
public sealed class Category
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public string Name { get; private set; } = string.Empty;
    public int SortOrder { get; private set; }
    public bool IsActive { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }
    public DateTimeOffset UpdatedAt { get; private set; }
    public long ServerSeq { get; private set; }

    private Category()
    {
    }

    public static Category Create(Guid academyId, string name, int sortOrder, DateTimeOffset now)
    {
        if (string.IsNullOrWhiteSpace(name))
        {
            throw new ArgumentException("El nombre de la categoría es obligatorio.", nameof(name));
        }

        return new Category
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            Name = name.Trim(),
            SortOrder = sortOrder,
            IsActive = true,
            CreatedAt = now,
            UpdatedAt = now
        };
    }

    public void Rename(string name, DateTimeOffset now)
    {
        if (string.IsNullOrWhiteSpace(name))
        {
            throw new ArgumentException("El nombre de la categoría es obligatorio.", nameof(name));
        }

        Name = name.Trim();
        UpdatedAt = now;
    }
}

public sealed class Team
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid CategoryId { get; private set; }
    public string Name { get; private set; } = string.Empty;
    public string SeasonLabel { get; private set; } = string.Empty;
    public bool IsActive { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }
    public DateTimeOffset UpdatedAt { get; private set; }
    public long ServerSeq { get; private set; }

    private Team()
    {
    }

    public static Team Create(Guid academyId, Guid categoryId, string name, string seasonLabel, DateTimeOffset now)
    {
        if (string.IsNullOrWhiteSpace(name))
        {
            throw new ArgumentException("El nombre del equipo es obligatorio.", nameof(name));
        }

        return new Team
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            CategoryId = categoryId,
            Name = name.Trim(),
            SeasonLabel = seasonLabel.Trim(),
            IsActive = true,
            CreatedAt = now,
            UpdatedAt = now
        };
    }
}

public enum StaffRole
{
    Coach,
    Assistant
}

/// <summary>Asignación de un miembro (entrenador o asistente) a un equipo; define su alcance de permisos.</summary>
public sealed class TeamStaff
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid TeamId { get; private set; }
    public Guid MembershipId { get; private set; }
    public StaffRole StaffRole { get; private set; }
    public DateTimeOffset AssignedAt { get; private set; }
    public DateTimeOffset? RemovedAt { get; private set; }

    private TeamStaff()
    {
    }

    public static TeamStaff Assign(Guid academyId, Guid teamId, Guid membershipId, StaffRole staffRole, DateTimeOffset now)
    {
        return new TeamStaff
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            TeamId = teamId,
            MembershipId = membershipId,
            StaffRole = staffRole,
            AssignedAt = now
        };
    }

    public void Remove(DateTimeOffset now) => RemovedAt ??= now;
}

/// <summary>Pertenencia de una jugadora a un equipo. Al cambiar de equipo se cierra la fila y se crea otra
/// (el historial se conserva porque las sesiones referencian a la jugadora y al equipo de la fecha).</summary>
public sealed class TeamPlayer
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid TeamId { get; private set; }
    public Guid PlayerId { get; private set; }
    public DateOnly JoinedOn { get; private set; }
    public DateOnly? LeftOn { get; private set; }
    public long ServerSeq { get; private set; }

    private TeamPlayer()
    {
    }

    public static TeamPlayer Join(Guid academyId, Guid teamId, Guid playerId, DateOnly joinedOn, DateTimeOffset now)
    {
        return new TeamPlayer
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            TeamId = teamId,
            PlayerId = playerId,
            JoinedOn = joinedOn
        };
    }

    public void Leave(DateOnly on)
    {
        if (LeftOn is not null)
        {
            throw new InvalidOperationException("La jugadora ya fue dada de baja de este equipo.");
        }

        LeftOn = on;
    }
}
