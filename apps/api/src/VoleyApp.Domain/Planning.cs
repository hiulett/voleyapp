namespace VoleyApp.Domain;

/// <summary>Tipo de práctica al que está orientada una plantilla de plan (los partidos no llevan plan).</summary>
public enum PlanActivity
{
    Training,
    PracticeFree,
    Individual,
    MeasurableChallenge
}

public enum PlanItemKind
{
    Exercise,
    Challenge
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
/// Plantilla de práctica reutilizable (se crea días antes y se aplica a una o varias sesiones).
/// Contiene ejercicios y, opcionalmente, bloques de retos medibles.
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
        Guid createdByUserId,
        DateTimeOffset now)
    {
        Validate(name, activity, description, targetMinutes);
        return new TrainingPlan
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            TeamId = teamId,
            Name = name.Trim(),
            Activity = activity,
            Description = string.IsNullOrWhiteSpace(description) ? null : description.Trim(),
            TargetMinutes = targetMinutes,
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
        DateTimeOffset now)
    {
        Validate(name, activity, description, targetMinutes);
        TeamId = teamId;
        Name = name.Trim();
        Activity = activity;
        Description = string.IsNullOrWhiteSpace(description) ? null : description.Trim();
        TargetMinutes = targetMinutes;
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

    private static void Validate(string name, PlanActivity activity, string? description, int? targetMinutes)
    {
        if (string.IsNullOrWhiteSpace(name))
        {
            throw new ArgumentException("El nombre del plan es obligatorio.", nameof(name));
        }

        if (name.Trim().Length > 150)
        {
            throw new ArgumentException("El nombre del plan no puede superar 150 caracteres.", nameof(name));
        }

        if (!Enum.IsDefined(activity))
        {
            throw new ArgumentException("Actividad del plan inválida.", nameof(activity));
        }

        if (description is not null && description.Trim().Length > 1000)
        {
            throw new ArgumentException("La descripción del plan no puede superar 1000 caracteres.", nameof(description));
        }

        if (targetMinutes is < 1 or > 1440)
        {
            throw new ArgumentException("La duración objetivo debe estar entre 1 y 1440 minutos.", nameof(targetMinutes));
        }
    }
}

/// <summary>Bloque dentro de una plantilla de plan: un ejercicio de la biblioteca o un reto medible.</summary>
public sealed class TrainingPlanItem
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid PlanId { get; private set; }
    public PlanItemKind Kind { get; private set; }
    public Guid? DrillId { get; private set; }
    public Guid? ChallengeDefinitionId { get; private set; }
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
        PlanItemKind kind,
        Guid? drillId,
        Guid? challengeDefinitionId,
        string name,
        string? description,
        int durationSeconds,
        int restSeconds,
        int sets,
        int sortOrder,
        DateTimeOffset now)
    {
        ValidateItem(kind, name, durationSeconds, restSeconds, sets, challengeDefinitionId);
        return new TrainingPlanItem
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            PlanId = planId,
            Kind = kind,
            DrillId = kind == PlanItemKind.Exercise ? drillId : null,
            ChallengeDefinitionId = kind == PlanItemKind.Challenge ? challengeDefinitionId : null,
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

    internal static void ValidateItem(PlanItemKind kind, string name, int durationSeconds, int restSeconds, int sets, Guid? challengeDefinitionId)
    {
        if (string.IsNullOrWhiteSpace(name))
        {
            throw new ArgumentException(kind == PlanItemKind.Challenge ? "El nombre del reto es obligatorio." : "El nombre del ejercicio del plan es obligatorio.", nameof(name));
        }

        if (name.Trim().Length > 150)
        {
            throw new ArgumentException("El nombre no puede superar 150 caracteres.", nameof(name));
        }

        if (kind == PlanItemKind.Challenge && challengeDefinitionId is null)
        {
            throw new ArgumentException("El bloque de reto debe indicar la definición del reto.", nameof(challengeDefinitionId));
        }

        if (durationSeconds is < 0 or > 36000 || (kind == PlanItemKind.Exercise && durationSeconds < 1))
        {
            throw new ArgumentException("La duración debe estar entre 1 segundo y 10 horas (los retos admiten 0 para no cronometrar).", nameof(durationSeconds));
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
/// Bloque dentro de la ejecución de una sesión (copia de la plantilla o armado en el momento).
/// Puede ser un ejercicio o un reto medible (con su definición y, opcionalmente, limitado a algunas jugadoras).
/// Guarda también el estado de ejecución para el temporizador (trabajo y descanso).
/// </summary>
public sealed class SessionPlanItem
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid SessionId { get; private set; }
    public PlanItemKind Kind { get; private set; }
    public Guid? DrillId { get; private set; }
    public Guid? ChallengeDefinitionId { get; private set; }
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
        PlanItemKind kind,
        Guid? drillId,
        Guid? challengeDefinitionId,
        string name,
        string? description,
        int durationSeconds,
        int restSeconds,
        int sets,
        int sortOrder,
        DateTimeOffset now)
    {
        TrainingPlanItem.ValidateItem(kind, name, durationSeconds, restSeconds, sets, challengeDefinitionId);
        return new SessionPlanItem
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            SessionId = sessionId,
            Kind = kind,
            DrillId = kind == PlanItemKind.Exercise ? drillId : null,
            ChallengeDefinitionId = kind == PlanItemKind.Challenge ? challengeDefinitionId : null,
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
        TrainingPlanItem.ValidateItem(Kind, name, durationSeconds, restSeconds, sets, ChallengeDefinitionId);
        Name = name.Trim();
        Description = string.IsNullOrWhiteSpace(description) ? null : description.Trim();
        DurationSeconds = durationSeconds;
        RestSeconds = restSeconds;
        Sets = sets;
        SortOrder = sortOrder;
        UpdatedAt = now;
    }

    /// <summary>Registra el resultado de ejecutar el bloque con el temporizador.</summary>
    public void MarkRun(PlanItemStatus status, DateTimeOffset? startedAt, DateTimeOffset? completedAt, int? elapsedSeconds, DateTimeOffset now)
    {
        Status = status;
        StartedAt = startedAt ?? StartedAt;
        CompletedAt = completedAt;
        ElapsedSeconds = elapsedSeconds is < 0 ? 0 : elapsedSeconds;
        UpdatedAt = now;
    }
}

/// <summary>
/// Restricción de un bloque de reto dentro de la sesión: si hay filas, el reto aplica solo a esas jugadoras.
/// Si no hay filas, el reto aplica a todas las presentes/convocadas.
/// </summary>
public sealed class SessionPlanItemPlayer
{
    public Guid SessionPlanItemId { get; private set; }
    public Guid PlayerId { get; private set; }
    public Guid AcademyId { get; private set; }

    private SessionPlanItemPlayer()
    {
    }

    public static SessionPlanItemPlayer Create(Guid academyId, Guid sessionPlanItemId, Guid playerId) => new()
    {
        AcademyId = academyId,
        SessionPlanItemId = sessionPlanItemId,
        PlayerId = playerId
    };
}
