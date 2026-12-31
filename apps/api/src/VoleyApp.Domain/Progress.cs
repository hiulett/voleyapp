namespace VoleyApp.Domain;

public enum MetricDirection
{
    HigherBetter,
    LowerBetter
}

public enum PlayerGoalStatus
{
    Active,
    Achieved,
    Missed,
    Cancelled
}

/// <summary>Meta de una jugadora: indicador, valor inicial, valor esperado y fecha límite (requerimiento §8).</summary>
public sealed class PlayerGoal
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid PlayerId { get; private set; }
    public string MetricCode { get; private set; } = string.Empty;
    /// <summary>Solo para la métrica <c>physical_test</c>: prueba física concreta.</summary>
    public Guid? PhysicalTestDefinitionId { get; private set; }
    public decimal BaselineValue { get; private set; }
    public decimal TargetValue { get; private set; }
    public MetricDirection Direction { get; private set; }
    public DateOnly StartDate { get; private set; }
    public DateOnly DueDate { get; private set; }
    public PlayerGoalStatus Status { get; private set; }
    public DateTimeOffset? AchievedAt { get; private set; }
    public string? Notes { get; private set; }
    public Guid CreatedByUserId { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }
    public DateTimeOffset UpdatedAt { get; private set; }
    public long Version { get; private set; }

    private PlayerGoal()
    {
    }

    public static PlayerGoal Create(
        Guid academyId,
        Guid playerId,
        string metricCode,
        Guid? physicalTestDefinitionId,
        decimal baselineValue,
        decimal targetValue,
        MetricDirection direction,
        DateOnly startDate,
        DateOnly dueDate,
        string? notes,
        Guid createdByUserId,
        DateTimeOffset now)
    {
        if (string.IsNullOrWhiteSpace(metricCode))
        {
            throw new ArgumentException("El indicador de la meta es obligatorio.", nameof(metricCode));
        }

        if (!string.Equals(metricCode, MetricCodes.PhysicalTest, StringComparison.OrdinalIgnoreCase) && !MetricCodes.IsActionOrAttendance(metricCode))
        {
            throw new ArgumentException($"Indicador desconocido: {metricCode}.", nameof(metricCode));
        }

        if (string.Equals(metricCode, MetricCodes.PhysicalTest, StringComparison.OrdinalIgnoreCase) && physicalTestDefinitionId is null)
        {
            throw new ArgumentException("La meta de prueba física requiere la definición de la prueba.", nameof(physicalTestDefinitionId));
        }

        if (baselineValue == targetValue)
        {
            throw new ArgumentException("El valor esperado debe ser distinto del valor inicial.", nameof(targetValue));
        }

        if (dueDate <= startDate)
        {
            throw new ArgumentException("La fecha límite debe ser posterior a la fecha de inicio.", nameof(dueDate));
        }

        var normalizedDirection = direction;
        if (baselineValue > targetValue)
        {
            normalizedDirection = MetricDirection.LowerBetter;
        }
        else if (baselineValue < targetValue)
        {
            normalizedDirection = MetricDirection.HigherBetter;
        }

        return new PlayerGoal
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            PlayerId = playerId,
            MetricCode = metricCode.Trim().ToLowerInvariant(),
            PhysicalTestDefinitionId = physicalTestDefinitionId,
            BaselineValue = baselineValue,
            TargetValue = targetValue,
            Direction = normalizedDirection,
            StartDate = startDate,
            DueDate = dueDate,
            Status = PlayerGoalStatus.Active,
            Notes = string.IsNullOrWhiteSpace(notes) ? null : notes.Trim(),
            CreatedByUserId = createdByUserId,
            CreatedAt = now,
            UpdatedAt = now,
            Version = 1
        };
    }

    public void Update(decimal targetValue, DateOnly dueDate, string? notes, DateTimeOffset now)
    {
        if (targetValue == BaselineValue)
        {
            throw new ArgumentException("El valor esperado debe ser distinto del valor inicial.", nameof(targetValue));
        }

        if (dueDate <= StartDate)
        {
            throw new ArgumentException("La fecha límite debe ser posterior a la fecha de inicio.", nameof(dueDate));
        }

        TargetValue = targetValue;
        Direction = targetValue > BaselineValue ? MetricDirection.HigherBetter : MetricDirection.LowerBetter;
        DueDate = dueDate;
        Notes = string.IsNullOrWhiteSpace(notes) ? null : notes.Trim();
        if (Status == PlayerGoalStatus.Missed)
        {
            Status = PlayerGoalStatus.Active;
        }

        UpdatedAt = now;
        Version++;
    }

    public void MarkAchieved(DateTimeOffset now)
    {
        if (Status == PlayerGoalStatus.Achieved)
        {
            return;
        }

        Status = PlayerGoalStatus.Achieved;
        AchievedAt = now;
        UpdatedAt = now;
        Version++;
    }

    public void MarkMissed(DateTimeOffset now)
    {
        if (Status != PlayerGoalStatus.Active)
        {
            return;
        }

        Status = PlayerGoalStatus.Missed;
        UpdatedAt = now;
        Version++;
    }

    public void MarkActive(DateTimeOffset now)
    {
        if (Status is PlayerGoalStatus.Achieved or PlayerGoalStatus.Missed)
        {
            Status = PlayerGoalStatus.Active;
            AchievedAt = null;
            UpdatedAt = now;
            Version++;
        }
    }

    public void Cancel(DateTimeOffset now)
    {
        if (Status == PlayerGoalStatus.Cancelled)
        {
            throw new InvalidOperationException("La meta ya está cancelada.");
        }

        Status = PlayerGoalStatus.Cancelled;
        UpdatedAt = now;
        Version++;
    }
}

/// <summary>Catálogo de indicadores disponibles para metas y su relación con los cálculos de estadísticas.</summary>
public static class MetricCodes
{
    public const string ServeQuality = "serve_quality";
    public const string ServeAcesPct = "serve_aces_pct";
    public const string ServeErrorPct = "serve_error_pct";
    public const string ReceptionAvg = "reception_avg";
    public const string ReceptionPerfectPct = "reception_perfect_pct";
    public const string AttackEfficiency = "attack_efficiency";
    public const string DefenseEffectiveness = "defense_effectiveness";
    public const string AttendancePct = "attendance_pct";
    public const string PhysicalTest = "physical_test";

    public static readonly string[] ActionMetrics =
    [
        ServeQuality, ServeAcesPct, ServeErrorPct, ReceptionAvg, ReceptionPerfectPct, AttackEfficiency, DefenseEffectiveness
    ];

    public static bool IsActionOrAttendance(string code) =>
        ActionMetrics.Contains(code.ToLowerInvariant()) || code.Equals(AttendancePct, StringComparison.OrdinalIgnoreCase);
}

public sealed record GoalProgress(
    decimal? CurrentValue,
    decimal? ProgressPercent,
    bool Achieved,
    PlayerGoalStatus EffectiveStatus);

/// <summary>Cálculo puro del avance de una meta de jugadora (mismo criterio en API, Worker y pruebas).</summary>
public static class GoalProgressCalculator
{
    public static GoalProgress Evaluate(
        decimal baseline,
        decimal target,
        MetricDirection direction,
        decimal? current,
        DateOnly dueDate,
        DateOnly today)
    {
        if (current is null)
        {
            return new GoalProgress(null, null, false, today > dueDate ? PlayerGoalStatus.Missed : PlayerGoalStatus.Active);
        }

        var value = current.Value;
        decimal? progress;
        bool achieved;

        if (direction == MetricDirection.HigherBetter)
        {
            achieved = value >= target;
            progress = target == baseline ? (achieved ? 100m : 0m) : (value - baseline) / (target - baseline) * 100m;
        }
        else
        {
            achieved = value <= target;
            progress = baseline == target ? (achieved ? 100m : 0m) : (baseline - value) / (baseline - target) * 100m;
        }

        var clamped = progress < 0m ? 0m : (progress > 100m ? 100m : progress);
        var status = achieved ? PlayerGoalStatus.Achieved : (today > dueDate ? PlayerGoalStatus.Missed : PlayerGoalStatus.Active);
        return new GoalProgress(value, clamped, achieved, status);
    }
}

public enum BadgeRuleType
{
    MetricThreshold,
    Streak,
    Improvement,
    Attendance,
    Manual
}

/// <summary>Definición de insignia. <see cref="AcademyId"/> null = insignia del sistema disponible en todas las academias.</summary>
public sealed class BadgeDefinition
{
    public Guid Id { get; private set; }
    public Guid? AcademyId { get; private set; }
    public string Code { get; private set; } = string.Empty;
    public string Name { get; private set; } = string.Empty;
    public string Description { get; private set; } = string.Empty;
    public string Icon { get; private set; } = string.Empty;
    public BadgeRuleType RuleType { get; private set; }
    public string RuleJson { get; private set; } = "{}";
    public bool IsActive { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }

    private BadgeDefinition()
    {
    }

    public static BadgeDefinition Create(
        Guid? academyId,
        string code,
        string name,
        string description,
        string icon,
        BadgeRuleType ruleType,
        string ruleJson,
        DateTimeOffset now)
    {
        if (string.IsNullOrWhiteSpace(code) || string.IsNullOrWhiteSpace(name))
        {
            throw new ArgumentException("La insignia requiere código y nombre.");
        }

        return new BadgeDefinition
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            Code = code.Trim().ToLowerInvariant(),
            Name = name.Trim(),
            Description = string.IsNullOrWhiteSpace(description) ? string.Empty : description.Trim(),
            Icon = string.IsNullOrWhiteSpace(icon) ? "emoji_events" : icon.Trim(),
            RuleType = ruleType,
            RuleJson = string.IsNullOrWhiteSpace(ruleJson) ? "{}" : ruleJson,
            IsActive = true,
            CreatedAt = now
        };
    }

    public void SetActive(bool isActive) => IsActive = isActive;
}

/// <summary>Insignia ganada por una jugadora. Append-only: no se revoca ni se edita.</summary>
public sealed class PlayerBadge
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid PlayerId { get; private set; }
    public Guid BadgeDefinitionId { get; private set; }
    public DateTimeOffset AwardedAt { get; private set; }
    public string? EvidenceJson { get; private set; }
    public string Reason { get; private set; } = string.Empty;
    public Guid? AwardedByUserId { get; private set; }

    private PlayerBadge()
    {
    }

    public static PlayerBadge Award(
        Guid academyId,
        Guid playerId,
        Guid badgeDefinitionId,
        string? evidenceJson,
        string reason,
        Guid? awardedByUserId,
        DateTimeOffset now)
    {
        if (string.IsNullOrWhiteSpace(reason))
        {
            throw new ArgumentException("La insignia requiere un motivo.", nameof(reason));
        }

        return new PlayerBadge
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            PlayerId = playerId,
            BadgeDefinitionId = badgeDefinitionId,
            AwardedAt = now,
            EvidenceJson = evidenceJson,
            Reason = reason.Trim(),
            AwardedByUserId = awardedByUserId
        };
    }
}

/// <summary>Jugadora de la semana: una por equipo y por semana (lunes como inicio).</summary>
public sealed class PlayerOfWeek
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid TeamId { get; private set; }
    public DateOnly WeekStart { get; private set; }
    public Guid PlayerId { get; private set; }
    public string Reason { get; private set; } = string.Empty;
    public Guid SelectedByMembershipId { get; private set; }
    public string? SuggestionSnapshotJson { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }
    public DateTimeOffset PublishedAt { get; private set; }

    private PlayerOfWeek()
    {
    }

    public static PlayerOfWeek Create(
        Guid academyId,
        Guid teamId,
        DateOnly weekStart,
        Guid playerId,
        string reason,
        Guid selectedByMembershipId,
        string? suggestionSnapshotJson,
        DateTimeOffset now)
    {
        if (string.IsNullOrWhiteSpace(reason))
        {
            throw new ArgumentException("La selección requiere una razón en texto.", nameof(reason));
        }

        if (weekStart.DayOfWeek != DayOfWeek.Monday)
        {
            throw new ArgumentException("La semana debe iniciar en lunes.", nameof(weekStart));
        }

        return new PlayerOfWeek
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            TeamId = teamId,
            WeekStart = weekStart,
            PlayerId = playerId,
            Reason = reason.Trim(),
            SelectedByMembershipId = selectedByMembershipId,
            SuggestionSnapshotJson = suggestionSnapshotJson,
            CreatedAt = now,
            PublishedAt = now
        };
    }
}

/// <summary>Actitud registrada por el entrenador para una jugadora en una sesión (1–5). Insumo de la sugerencia semanal.</summary>
public sealed class AttitudeEntry
{
    public Guid SessionId { get; private set; }
    public Guid PlayerId { get; private set; }
    public Guid AcademyId { get; private set; }
    public int Score { get; private set; }
    public string? Note { get; private set; }
    public Guid RatedByUserId { get; private set; }
    public DateTimeOffset UpdatedAt { get; private set; }
    public long Version { get; private set; }

    private AttitudeEntry()
    {
    }

    public static AttitudeEntry Create(Guid academyId, Guid sessionId, Guid playerId, int score, string? note, Guid ratedByUserId, DateTimeOffset now)
    {
        Validate(score);
        return new AttitudeEntry
        {
            AcademyId = academyId,
            SessionId = sessionId,
            PlayerId = playerId,
            Score = score,
            Note = string.IsNullOrWhiteSpace(note) ? null : note.Trim(),
            RatedByUserId = ratedByUserId,
            UpdatedAt = now,
            Version = 1
        };
    }

    public void Update(int score, string? note, Guid ratedByUserId, DateTimeOffset now)
    {
        Validate(score);
        if (Score == score && Note == (string.IsNullOrWhiteSpace(note) ? null : note.Trim()))
        {
            return;
        }

        Score = score;
        Note = string.IsNullOrWhiteSpace(note) ? null : note.Trim();
        RatedByUserId = ratedByUserId;
        UpdatedAt = now;
        Version++;
    }

    private static void Validate(int score)
    {
        if (score is < 1 or > 5)
        {
            throw new ArgumentException("La actitud debe estar entre 1 y 5.", nameof(score));
        }
    }
}

/// <summary>Notificación en la bandeja interna del usuario (push/email se añaden con el outbox cuando haya credenciales).</summary>
public sealed class Notification
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid UserId { get; private set; }
    public string Type { get; private set; } = string.Empty;
    public string Title { get; private set; } = string.Empty;
    public string Body { get; private set; } = string.Empty;
    public string? DataJson { get; private set; }
    public string? DedupeKey { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }
    public DateTimeOffset? ReadAt { get; private set; }

    private Notification()
    {
    }

    public static Notification Create(
        Guid academyId, Guid userId, string type, string title, string body, string? dataJson, string? dedupeKey, DateTimeOffset now)
    {
        if (string.IsNullOrWhiteSpace(type) || string.IsNullOrWhiteSpace(title))
        {
            throw new ArgumentException("La notificación requiere tipo y título.");
        }

        return new Notification
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            UserId = userId,
            Type = type.Trim(),
            Title = title.Trim(),
            Body = body ?? string.Empty,
            DataJson = dataJson,
            DedupeKey = string.IsNullOrWhiteSpace(dedupeKey) ? null : dedupeKey.Trim(),
            CreatedAt = now
        };
    }

    public void MarkRead(DateTimeOffset now) => ReadAt ??= now;
}

/// <summary>Cálculo puro de la racha más larga (p. ej., 10 saques seguidos sin error).</summary>
public static class StreakCalculator
{
    public static int LongestStreak(IEnumerable<int> ratings, int minRating)
    {
        var longest = 0;
        var current = 0;
        foreach (var rating in ratings)
        {
            if (rating >= minRating)
            {
                current++;
                if (current > longest)
                {
                    longest = current;
                }
            }
            else
            {
                current = 0;
            }
        }

        return longest;
    }
}
