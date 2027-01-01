namespace VoleyApp.Domain;

/// <summary>Actividad a la que está orientado un plan de entrenamiento.</summary>
public enum PlanActivity
{
    Training,
    PracticeFree,
    Individual,
    Match,
    MeasurableChallenge
}

public enum PlanItemStatus
{
    Pending,
    Done,
    Skipped
}

/// <summary>Ejercicio de la biblioteca de entrenamientos de la academia (drill).</summary>
public sealed class Drill
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public string Name { get; private set; } = string.Empty;
    public string? Description { get; private set; }
    public string Category { get; private set; } = "Tecnica";
    public string? Focus { get; private set; }
    public int DurationSeconds { get; private set; }
    public int RestSeconds { get; private set; }
    public int Sets { get; private set; } = 1;
    public string? Repetitions { get; private set; }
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
        int durationSeconds,
        int restSeconds,
        int sets,
        string? repetitions,
        int? playersNeeded,
        Guid createdByUserId,
        DateTimeOffset now)
    {
        Validate(name, durationSeconds, restSeconds, sets, repetitions, playersNeeded);
        return new Drill
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            Name = name.Trim(),
            Description = Clean(description),
            Category = Clean(category) ?? "Tecnica",
            Focus = Clean(focus),
            DurationSeconds = durationSeconds,
            RestSeconds = restSeconds,
            Sets = sets,
            Repetitions = Clean(repetitions),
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
        int durationSeconds,
        int restSeconds,
        int sets,
        string? repetitions,
        int? playersNeeded,
        DateTimeOffset now)
    {
        Validate(name, durationSeconds, restSeconds, sets, repetitions, playersNeeded);
        Name = name.Trim();
        Description = Clean(description);
        Category = Clean(category) ?? Category;
        Focus = Clean(focus);
        DurationSeconds = durationSeconds;
        RestSeconds = restSeconds;
        Sets = sets;
        Repetitions = Clean(repetitions);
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

    private static void Validate(string name, int durationSeconds, int restSeconds, int sets, string? repetitions, int? playersNeeded)
    {
        if (string.IsNullOrWhiteSpace(name))
        {
            throw new ArgumentException("El nombre del ejercicio es obligatorio.", nameof(name));
        }

        if (name.Trim().Length > 150)
        {
            throw new ArgumentException("El nombre del ejercicio no puede superar 150 caracteres.", nameof(name));
        }

        if (durationSeconds is < 1 or > 36000)
        {
            throw new ArgumentException("La duración debe estar entre 1 segundo y 10 horas.", nameof(durationSeconds));
        }

        if (restSeconds is < 0 or > 3600)
        {
            throw new ArgumentException("El descanso debe estar entre 0 y 60 minutos.", nameof(restSeconds));
        }

        if (sets is < 1 or > 30)
        {
            throw new ArgumentException("Las series deben estar entre 1 y 30.", nameof(sets));
        }

        if (repetitions is not null && repetitions.Trim().Length > 80)
        {
            throw new ArgumentException("Las repeticiones no pueden superar 80 caracteres.", nameof(repetitions));
        }

        if (playersNeeded is <= 0)
        {
            throw new ArgumentException("Las jugadoras necesarias deben ser mayores que cero.", nameof(playersNeeded));
        }
    }

    private static string? Clean(string? value) => string.IsNullOrWhiteSpace(value) ? null : value.Trim();
}

/// <summary>
/// Plantilla de plan de entrenamiento reutilizable (se crea días antes y se aplica a una o varias sesiones).
/// El tipo de actividad indica en qué sesiones se puede usar.
/// </summary>
public sealed class TrainingPlan
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid? TeamId { get; private set; }
    public string Name { get; private set; } = string.Empty;
    public PlanActivity Activity { get; private set; }
    public string? Description { get; private set; }
    public int? TargetMinutes { get; private set; }
    public Guid? ChallengeDefinitionId { get; private set; }
    public bool IsActive { get; private set; }
    public Guid CreatedByUserId { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }
    public DateTimeOffset UpdatedAt { get; private set; }
    public long Version { get; private set; }

    private TrainingPlan()
    {
    }

    public static TrainingPlan Create(
        Guid academyId,
        Guid? teamId,
        string name,
        PlanActivity activity,
        string? description,
        int? targetMinutes,
        Guid? challengeDefinitionId,
        Guid createdByUserId,
        DateTimeOffset now)
    {
        Validate(name, activity, description, targetMinutes, challengeDefinitionId);
        return new TrainingPlan
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            TeamId = teamId,
            Name = name.Trim(),
            Activity = activity,
            Description = string.IsNullOrWhiteSpace(description) ? null : description.Trim(),
            TargetMinutes = targetMinutes,
            ChallengeDefinitionId = activity == PlanActivity.MeasurableChallenge ? challengeDefinitionId : null,
            IsActive = true,
            CreatedByUserId = createdByUserId,
            CreatedAt = now,
            UpdatedAt = now,
            Version = 1
        };
    }

    public void Update(
        Guid? teamId,
        string name,
        PlanActivity activity,
        string? description,
        int? targetMinutes,
        Guid? challengeDefinitionId,
        DateTimeOffset now)
    {
        Validate(name, activity, description, targetMinutes, challengeDefinitionId);
        TeamId = teamId;
        Name = name.Trim();
        Activity = activity;
        Description = string.IsNullOrWhiteSpace(description) ? null : description.Trim();
        TargetMinutes = targetMinutes;
        ChallengeDefinitionId = activity == PlanActivity.MeasurableChallenge ? challengeDefinitionId : null;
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

    private static void Validate(string name, PlanActivity activity, string? description, int? targetMinutes, Guid? challengeDefinitionId)
    {
        if (string.IsNullOrWhiteSpace(name))
        {
            throw new ArgumentException("El nombre del plan es obligatorio.", nameof(name));
        }

        if (name.Trim().Length > 150)
        {
            throw new ArgumentException("El nombre del plan no puede superar 150 caracteres.", nameof(name));
        }

        if (description is not null && description.Trim().Length > 1000)
        {
            throw new ArgumentException("La descripción del plan no puede superar 1000 caracteres.", nameof(description));
        }

        if (targetMinutes is < 1 or > 1440)
        {
            throw new ArgumentException("La duración objetivo debe estar entre 1 y 1440 minutos.", nameof(targetMinutes));
        }

        if (activity == PlanActivity.MeasurableChallenge && challengeDefinitionId is null)
        {
            throw new ArgumentException("Un plan de reto medible debe indicar la definición del reto.", nameof(challengeDefinitionId));
        }
    }
}

/// <summary>Ejercicio dentro de una plantilla de plan.</summary>
public sealed class TrainingPlanItem
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid PlanId { get; private set; }
    public Guid? DrillId { get; private set; }
    public string Name { get; private set; } = string.Empty;
    public string? Description { get; private set; }
    public int DurationSeconds { get; private set; }
    public int RestSeconds { get; private set; }
    public int Sets { get; private set; }
    public int SortOrder { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }
    public DateTimeOffset UpdatedAt { get; private set; }

    private TrainingPlanItem()
    {
    }

    public static TrainingPlanItem Create(
        Guid academyId,
        Guid planId,
        Guid? drillId,
        string name,
        string? description,
        int durationSeconds,
        int restSeconds,
        int sets,
        int sortOrder,
        DateTimeOffset now)
    {
        ValidateItem(name, durationSeconds, restSeconds, sets);
        return new TrainingPlanItem
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            PlanId = planId,
            DrillId = drillId,
            Name = name.Trim(),
            Description = string.IsNullOrWhiteSpace(description) ? null : description.Trim(),
            DurationSeconds = durationSeconds,
            RestSeconds = restSeconds,
            Sets = sets,
            SortOrder = sortOrder,
            CreatedAt = now,
            UpdatedAt = now
        };
    }

    internal static void ValidateItem(string name, int durationSeconds, int restSeconds, int sets)
    {
        if (string.IsNullOrWhiteSpace(name))
        {
            throw new ArgumentException("El nombre del ejercicio del plan es obligatorio.", nameof(name));
        }

        if (durationSeconds is < 1 or > 36000)
        {
            throw new ArgumentException("La duración debe estar entre 1 segundo y 10 horas.", nameof(durationSeconds));
        }

        if (restSeconds is < 0 or > 3600)
        {
            throw new ArgumentException("El descanso debe estar entre 0 y 60 minutos.", nameof(restSeconds));
        }

        if (sets is < 1 or > 30)
        {
            throw new ArgumentException("Las series deben estar entre 1 y 30.", nameof(sets));
        }
    }
}

/// <summary>
/// Ejercicio dentro de la ejecución de una sesión (copia de la plantilla o armado en el momento).
/// Guarda también el estado de ejecución para el temporizador (trabajo y descanso).
/// </summary>
public sealed class SessionPlanItem
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid SessionId { get; private set; }
    public Guid? DrillId { get; private set; }
    public string Name { get; private set; } = string.Empty;
    public string? Description { get; private set; }
    public int DurationSeconds { get; private set; }
    public int RestSeconds { get; private set; }
    public int Sets { get; private set; }
    public int SortOrder { get; private set; }
    public PlanItemStatus Status { get; private set; }
    public DateTimeOffset? StartedAt { get; private set; }
    public DateTimeOffset? CompletedAt { get; private set; }
    public int? ElapsedSeconds { get; private set; }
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
        int durationSeconds,
        int restSeconds,
        int sets,
        int sortOrder,
        DateTimeOffset now)
    {
        TrainingPlanItem.ValidateItem(name, durationSeconds, restSeconds, sets);
        return new SessionPlanItem
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            SessionId = sessionId,
            DrillId = drillId,
            Name = name.Trim(),
            Description = string.IsNullOrWhiteSpace(description) ? null : description.Trim(),
            DurationSeconds = durationSeconds,
            RestSeconds = restSeconds,
            Sets = sets,
            SortOrder = sortOrder,
            Status = PlanItemStatus.Pending,
            CreatedAt = now,
            UpdatedAt = now
        };
    }

    public void UpdateDetails(string name, string? description, int durationSeconds, int restSeconds, int sets, int sortOrder, DateTimeOffset now)
    {
        TrainingPlanItem.ValidateItem(name, durationSeconds, restSeconds, sets);
        Name = name.Trim();
        Description = string.IsNullOrWhiteSpace(description) ? null : description.Trim();
        DurationSeconds = durationSeconds;
        RestSeconds = restSeconds;
        Sets = sets;
        SortOrder = sortOrder;
        UpdatedAt = now;
    }

    /// <summary>Registra el resultado de ejecutar el ejercicio con el temporizador.</summary>
    public void MarkRun(PlanItemStatus status, DateTimeOffset? startedAt, DateTimeOffset? completedAt, int? elapsedSeconds, DateTimeOffset now)
    {
        Status = status;
        StartedAt = startedAt ?? StartedAt;
        CompletedAt = completedAt;
        ElapsedSeconds = elapsedSeconds is < 0 ? 0 : elapsedSeconds;
        UpdatedAt = now;
    }
}
