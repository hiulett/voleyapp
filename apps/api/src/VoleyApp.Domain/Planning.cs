namespace VoleyApp.Domain;

/// <summary>Ejercicio de la biblioteca de entrenamientos de la academia (drill).</summary>
public sealed class Drill
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public string Name { get; private set; } = string.Empty;
    public string? Description { get; private set; }
    public string Category { get; private set; } = "Tecnica";
    public string? Focus { get; private set; }
    public int DurationMinutes { get; private set; }
    public int? PlayersNeeded { get; private set; }
    public bool IsActive { get; private set; }
    public Guid CreatedByUserId { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }
    public DateTimeOffset UpdatedAt { get; private set; }
    public long Version { get; private set; }

    private Drill()
    {
    }

    public static Drill Create(
        Guid academyId,
        string name,
        string? description,
        string? category,
        string? focus,
        int durationMinutes,
        int? playersNeeded,
        Guid createdByUserId,
        DateTimeOffset now)
    {
        Validate(name, durationMinutes, playersNeeded);
        return new Drill
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            Name = name.Trim(),
            Description = Clean(description),
            Category = Clean(category) ?? "Tecnica",
            Focus = Clean(focus),
            DurationMinutes = durationMinutes,
            PlayersNeeded = playersNeeded,
            IsActive = true,
            CreatedByUserId = createdByUserId,
            CreatedAt = now,
            UpdatedAt = now,
            Version = 1
        };
    }

    public void Update(
        string name,
        string? description,
        string? category,
        string? focus,
        int durationMinutes,
        int? playersNeeded,
        DateTimeOffset now)
    {
        Validate(name, durationMinutes, playersNeeded);
        Name = name.Trim();
        Description = Clean(description);
        Category = Clean(category) ?? Category;
        Focus = Clean(focus);
        DurationMinutes = durationMinutes;
        PlayersNeeded = playersNeeded;
        Touch(now);
    }

    public void Deactivate(DateTimeOffset now)
    {
        if (!IsActive)
        {
            return;
        }

        IsActive = false;
        Touch(now);
    }

    private void Touch(DateTimeOffset now)
    {
        UpdatedAt = now;
        Version++;
    }

    private static void Validate(string name, int durationMinutes, int? playersNeeded)
    {
        if (string.IsNullOrWhiteSpace(name))
        {
            throw new ArgumentException("El nombre del ejercicio es obligatorio.", nameof(name));
        }

        if (name.Trim().Length > 150)
        {
            throw new ArgumentException("El nombre del ejercicio no puede superar 150 caracteres.", nameof(name));
        }

        if (durationMinutes is < 1 or > 600)
        {
            throw new ArgumentException("La duración debe estar entre 1 y 600 minutos.", nameof(durationMinutes));
        }

        if (playersNeeded is <= 0)
        {
            throw new ArgumentException("Las jugadoras necesarias deben ser mayores que cero.", nameof(playersNeeded));
        }
    }

    private static string? Clean(string? value) => string.IsNullOrWhiteSpace(value) ? null : value.Trim();
}

/// <summary>Ejercicio (de biblioteca o personalizado) dentro del plan de una sesión.</summary>
public sealed class SessionPlanItem
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid SessionId { get; private set; }
    public Guid? DrillId { get; private set; }
    public string Name { get; private set; } = string.Empty;
    public string? Description { get; private set; }
    public int DurationMinutes { get; private set; }
    public int SortOrder { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }
    public DateTimeOffset UpdatedAt { get; private set; }

    private SessionPlanItem()
    {
    }

    public static SessionPlanItem Create(
        Guid academyId,
        Guid sessionId,
        Guid? drillId,
        string name,
        string? description,
        int durationMinutes,
        int sortOrder,
        DateTimeOffset now)
    {
        if (string.IsNullOrWhiteSpace(name))
        {
            throw new ArgumentException("El nombre del ejercicio del plan es obligatorio.", nameof(name));
        }

        if (durationMinutes is < 1 or > 600)
        {
            throw new ArgumentException("La duración debe estar entre 1 y 600 minutos.", nameof(durationMinutes));
        }

        return new SessionPlanItem
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            SessionId = sessionId,
            DrillId = drillId,
            Name = name.Trim(),
            Description = string.IsNullOrWhiteSpace(description) ? null : description.Trim(),
            DurationMinutes = durationMinutes,
            SortOrder = sortOrder,
            CreatedAt = now,
            UpdatedAt = now
        };
    }
}
