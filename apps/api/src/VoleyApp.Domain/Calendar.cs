namespace VoleyApp.Domain;

public enum EventType
{
    Practice,
    Match,
    Event,

    /// <summary>Entrenamiento planificado (franja del horario semanal).</summary>
    Training,

    /// <summary>Ejercicio individual.</summary>
    Individual,

    /// <summary>Sesión de reto medible.</summary>
    MeasurableChallenge
}

public enum RecurrenceType
{
    None,
    Weekly
}

public enum EventStatus
{
    Active,
    Cancelled
}

public enum OccurrenceStatus
{
    Scheduled,
    Changed,
    Cancelled
}

/// <summary>Evento del calendario del equipo. La repetición semanal se expande a ocurrencias concretas.</summary>
public sealed class Event
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid TeamId { get; private set; }
    public EventType Type { get; private set; }
    public string Title { get; private set; } = string.Empty;
    public string? Location { get; private set; }
    public Guid? PlanId { get; private set; }
    public DateTimeOffset StartsAt { get; private set; }
    public DateTimeOffset EndsAt { get; private set; }
    public RecurrenceType RecurrenceType { get; private set; }
    /// <summary>Días de la semana ISO (1 = lunes … 7 = domingo) separados por coma; solo para repetición semanal.</summary>
    public string? RecurrenceDays { get; private set; }
    public DateOnly? RecurrenceUntil { get; private set; }
    public EventStatus Status { get; private set; }
    public Guid CreatedByUserId { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }
    public DateTimeOffset UpdatedAt { get; private set; }
    public long Version { get; private set; }
    public long ServerSeq { get; private set; }

    private Event()
    {
    }

    public static Event Create(
        Guid academyId,
        Guid teamId,
        EventType type,
        string title,
        string? location,
        DateTimeOffset startsAt,
        DateTimeOffset endsAt,
        RecurrenceType recurrenceType,
        IEnumerable<int>? recurrenceDays,
        DateOnly? recurrenceUntil,
        Guid createdByUserId,
        DateTimeOffset now,
        Guid? planId = null)
    {
        var days = ValidateAndFormat(recurrenceType, title, startsAt, endsAt, recurrenceDays, recurrenceUntil);
        return new Event
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            TeamId = teamId,
            Type = type,
            Title = title.Trim(),
            Location = string.IsNullOrWhiteSpace(location) ? null : location.Trim(),
            PlanId = planId,
            StartsAt = startsAt,
            EndsAt = endsAt,
            RecurrenceType = recurrenceType,
            RecurrenceDays = days,
            RecurrenceUntil = recurrenceType == RecurrenceType.Weekly ? recurrenceUntil : null,
            Status = EventStatus.Active,
            CreatedByUserId = createdByUserId,
            CreatedAt = now,
            UpdatedAt = now,
            Version = 1
        };
    }

    /// <summary>Edita el evento (usado por el horario semanal: tipo, hora, días, plan sugerido).</summary>
    public void Update(
        EventType type,
        string title,
        string? location,
        DateTimeOffset startsAt,
        DateTimeOffset endsAt,
        RecurrenceType recurrenceType,
        IEnumerable<int>? recurrenceDays,
        DateOnly? recurrenceUntil,
        Guid? planId,
        DateTimeOffset now)
    {
        if (Status == EventStatus.Cancelled)
        {
            throw new InvalidOperationException("No se puede editar un evento cancelado.");
        }

        var days = ValidateAndFormat(recurrenceType, title, startsAt, endsAt, recurrenceDays, recurrenceUntil);
        Type = type;
        Title = title.Trim();
        Location = string.IsNullOrWhiteSpace(location) ? null : location.Trim();
        PlanId = planId;
        StartsAt = startsAt;
        EndsAt = endsAt;
        RecurrenceType = recurrenceType;
        RecurrenceDays = days;
        RecurrenceUntil = recurrenceType == RecurrenceType.Weekly ? recurrenceUntil : null;
        UpdatedAt = now;
        Version++;
    }

    private static string? ValidateAndFormat(
        RecurrenceType repeats,
        string title,
        DateTimeOffset startsAt,
        DateTimeOffset endsAt,
        IEnumerable<int>? recurrenceDays,
        DateOnly? recurrenceUntil)
    {
        if (string.IsNullOrWhiteSpace(title))
        {
            throw new ArgumentException("El título del evento es obligatorio.", nameof(title));
        }

        if (endsAt <= startsAt)
        {
            throw new ArgumentException("El evento debe terminar después de empezar.", nameof(endsAt));
        }

        if (repeats != RecurrenceType.Weekly)
        {
            return null;
        }

        var list = (recurrenceDays ?? []).Distinct().OrderBy(d => d).ToList();
        if (list.Count == 0 || list.Any(d => d is < 1 or > 7))
        {
            throw new ArgumentException("La repetición semanal requiere días ISO (1–7).", nameof(recurrenceDays));
        }

        if (recurrenceUntil is null || recurrenceUntil < DateOnly.FromDateTime(startsAt.UtcDateTime))
        {
            throw new ArgumentException("La repetición semanal requiere una fecha de fin válida.", nameof(recurrenceUntil));
        }

        return string.Join(',', list);
    }

    public int[] GetRecurrenceDays() =>
        string.IsNullOrWhiteSpace(RecurrenceDays)
            ? []
            : RecurrenceDays.Split(',', StringSplitOptions.RemoveEmptyEntries).Select(int.Parse).ToArray();

    public void Cancel(DateTimeOffset now)
    {
        Status = EventStatus.Cancelled;
        UpdatedAt = now;
        Version++;
    }
}

/// <summary>Ocurrencia concreta de un evento (con fecha/hora estable: <see cref="OriginallyStartsAt"/>).</summary>
public sealed class EventOccurrence
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid EventId { get; private set; }
    public Guid TeamId { get; private set; }
    public DateTimeOffset OriginallyStartsAt { get; private set; }
    public DateTimeOffset StartsAt { get; private set; }
    public DateTimeOffset EndsAt { get; private set; }
    public string? Location { get; private set; }
    public OccurrenceStatus Status { get; private set; }
    public string? ChangeReason { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }
    public DateTimeOffset UpdatedAt { get; private set; }
    public long Version { get; private set; }
    public long ServerSeq { get; private set; }

    private EventOccurrence()
    {
    }

    public static EventOccurrence Create(
        Guid academyId, Guid eventId, Guid teamId, DateTimeOffset startsAt, DateTimeOffset endsAt, string? location, DateTimeOffset now)
    {
        return new EventOccurrence
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            EventId = eventId,
            TeamId = teamId,
            OriginallyStartsAt = startsAt,
            StartsAt = startsAt,
            EndsAt = endsAt,
            Location = location,
            Status = OccurrenceStatus.Scheduled,
            CreatedAt = now,
            UpdatedAt = now,
            Version = 1
        };
    }

    public void Reschedule(DateTimeOffset startsAt, DateTimeOffset endsAt, string reason, DateTimeOffset now)
    {
        if (Status == OccurrenceStatus.Cancelled)
        {
            throw new InvalidOperationException("No se puede reprogramar una ocurrencia cancelada.");
        }

        if (endsAt <= startsAt)
        {
            throw new ArgumentException("La ocurrencia debe terminar después de empezar.", nameof(endsAt));
        }

        if (string.IsNullOrWhiteSpace(reason))
        {
            throw new ArgumentException("El motivo del cambio es obligatorio.", nameof(reason));
        }

        StartsAt = startsAt;
        EndsAt = endsAt;
        Status = OccurrenceStatus.Changed;
        ChangeReason = reason.Trim();
        UpdatedAt = now;
        Version++;
    }

    public void Cancel(string? reason, DateTimeOffset now)
    {
        Status = OccurrenceStatus.Cancelled;
        ChangeReason = string.IsNullOrWhiteSpace(reason) ? ChangeReason : reason.Trim();
        UpdatedAt = now;
        Version++;
    }
}

/// <summary>Aviso de ausencia que hace el acudiente para una ocurrencia futura.</summary>
public sealed class AbsenceNotice
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid OccurrenceId { get; private set; }
    public Guid PlayerId { get; private set; }
    public string? Reason { get; private set; }
    public Guid CreatedByUserId { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }
    public long ServerSeq { get; private set; }

    private AbsenceNotice()
    {
    }

    public static AbsenceNotice Create(Guid academyId, Guid occurrenceId, Guid playerId, string? reason, Guid createdByUserId, DateTimeOffset now)
    {
        return new AbsenceNotice
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            OccurrenceId = occurrenceId,
            PlayerId = playerId,
            Reason = string.IsNullOrWhiteSpace(reason) ? null : reason.Trim(),
            CreatedByUserId = createdByUserId,
            CreatedAt = now
        };
    }
}
