namespace VoleyApp.Domain;

/// <summary>Estado de una práctica (sesión). Puede crearse ya en curso o programarse para una fecha futura.</summary>
public enum SessionStatus
{
    Planned,
    InProgress,
    Completed,
    Cancelled
}

/// <summary>Estado de un partido. No es una sesión: es una entidad propia con su fecha, hora y marcador.</summary>
public enum MatchStatus
{
    Planned,
    InProgress,
    Played,
    Cancelled
}

public enum AttendanceStatus
{
    Present,
    Late,
    Absent,
    Excused
}

public enum AttendanceSource
{
    Staff,
    GuardianNotice,

    /// <summary>La jugadora marcó su llegada en el modo kiosco; el entrenador solo confirma.</summary>
    Kiosk
}

public enum Fundamental
{
    Serve,
    Reception,
    Attack,
    Set,
    Block,
    Defense
}

/// <summary>Escalas de calificación por fundamento (requerimiento §5.2).</summary>
public static class FundamentalCatalog
{
    public static (int Min, int Max) Range(Fundamental fundamental) => fundamental switch
    {
        Fundamental.Serve => (0, 4),
        Fundamental.Reception => (0, 3),
        Fundamental.Attack or Fundamental.Set or Fundamental.Block => (0, 2),
        Fundamental.Defense => (0, 1),
        _ => throw new ArgumentOutOfRangeException(nameof(fundamental))
    };

    public static bool IsValidRating(Fundamental fundamental, int rating)
    {
        var (min, max) = Range(fundamental);
        return rating >= min && rating <= max;
    }
}

/// <summary>
/// Sesión = práctica de un equipo (entrenamiento, práctica libre o práctica con retos).
/// Se puede crear en el momento (InProgress) o programar (Planned) con fecha, hora de inicio y hora de fin.
/// </summary>
public sealed class Session
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid TeamId { get; private set; }
    public SessionStatus Status { get; private set; }
    public DateTimeOffset ScheduledStart { get; private set; }
    public DateTimeOffset ScheduledEnd { get; private set; }
    public DateTimeOffset? StartedAt { get; private set; }
    public DateTimeOffset? EndedAt { get; private set; }
    public Guid? PlanTemplateId { get; private set; }
    public string? Notes { get; private set; }
    public Guid CreatedByUserId { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }
    public DateTimeOffset UpdatedAt { get; private set; }
    public DateTimeOffset? ClosedAt { get; private set; }
    public Guid? ClosedByUserId { get; private set; }
    public long Version { get; private set; }
    public long ServerSeq { get; private set; }

    private Session()
    {
    }

    public static Session Create(
        Guid academyId,
        Guid teamId,
        DateTimeOffset scheduledStart,
        DateTimeOffset scheduledEnd,
        bool startNow,
        string? notes,
        Guid? planTemplateId,
        Guid createdByUserId,
        DateTimeOffset now,
        Guid? id = null)
    {
        ValidateSchedule(scheduledStart, scheduledEnd, notes);
        if (notes is not null && notes.Trim().Length > 1000)
        {
            throw new ArgumentException("Las notas no pueden superar 1000 caracteres.", nameof(notes));
        }

        return new Session
        {
            Id = id ?? Guid.CreateVersion7(now),
            AcademyId = academyId,
            TeamId = teamId,
            Status = startNow ? SessionStatus.InProgress : SessionStatus.Planned,
            ScheduledStart = scheduledStart,
            ScheduledEnd = scheduledEnd,
            StartedAt = startNow ? scheduledStart : null,
            PlanTemplateId = planTemplateId,
            Notes = string.IsNullOrWhiteSpace(notes) ? null : notes.Trim(),
            CreatedByUserId = createdByUserId,
            CreatedAt = now,
            UpdatedAt = now,
            Version = 1
        };
    }

    public void UpdateSchedule(DateTimeOffset scheduledStart, DateTimeOffset scheduledEnd, string? notes, Guid? planTemplateId, DateTimeOffset now)
    {
        if (Status == SessionStatus.Completed || Status == SessionStatus.Cancelled)
        {
            throw new InvalidOperationException("No se puede reprogramar una sesión finalizada o cancelada.");
        }

        ValidateSchedule(scheduledStart, scheduledEnd, notes);
        ScheduledStart = scheduledStart;
        ScheduledEnd = scheduledEnd;
        if (notes is not null && notes.Trim().Length > 1000)
        {
            throw new ArgumentException("Las notas no pueden superar 1000 caracteres.", nameof(notes));
        }

        if (planTemplateId is not null)
        {
            PlanTemplateId = planTemplateId;
        }

        Notes = string.IsNullOrWhiteSpace(notes) ? Notes : notes.Trim();
        UpdatedAt = now;
        Version++;
    }

    /// <summary>Pasa una sesión programada a en curso (se puede tomar asistencia y anotar).</summary>
    public void Start(DateTimeOffset now)
    {
        if (Status == SessionStatus.InProgress)
        {
            return;
        }

        if (Status != SessionStatus.Planned)
        {
            throw new InvalidOperationException("Solo una sesión programada puede iniciarse.");
        }

        Status = SessionStatus.InProgress;
        StartedAt = now;
        UpdatedAt = now;
        Version++;
    }

    public void Close(Guid userId, DateTimeOffset now)
    {
        if (Status == SessionStatus.Completed)
        {
            throw new InvalidOperationException("La sesión ya está finalizada.");
        }

        if (Status == SessionStatus.Cancelled)
        {
            throw new InvalidOperationException("La sesión está cancelada.");
        }

        if (Status == SessionStatus.Planned)
        {
            throw new InvalidOperationException("La sesión aún no ha iniciado.");
        }

        Status = SessionStatus.Completed;
        EndedAt ??= now;
        ClosedAt = now;
        ClosedByUserId = userId;
        UpdatedAt = now;
        Version++;
    }

    public void Reopen(DateTimeOffset now)
    {
        if (Status != SessionStatus.Completed)
        {
            throw new InvalidOperationException("Solo una sesión finalizada puede reabrirse.");
        }

        Status = SessionStatus.InProgress;
        ClosedAt = null;
        ClosedByUserId = null;
        UpdatedAt = now;
        Version++;
    }

    public void Cancel(DateTimeOffset now)
    {
        if (Status != SessionStatus.Planned)
        {
            throw new InvalidOperationException("Solo una sesión programada puede cancelarse.");
        }

        Status = SessionStatus.Cancelled;
        UpdatedAt = now;
        Version++;
    }

    private static void ValidateSchedule(DateTimeOffset scheduledStart, DateTimeOffset scheduledEnd, string? notes)
    {
        if (scheduledEnd <= scheduledStart)
        {
            throw new ArgumentException("La sesión debe terminar después de empezar.", nameof(scheduledEnd));
        }
    }
}

/// <summary>
/// Partido de un equipo: entidad propia (no es una sesión). Se puede crear en el momento o programar,
/// y lleva su asistencia, anotación de acciones y marcador igual que una práctica.
/// </summary>
public sealed class Match
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid TeamId { get; private set; }
    public string Opponent { get; private set; } = string.Empty;
    public string? Location { get; private set; }
    public MatchStatus Status { get; private set; }
    public DateTimeOffset ScheduledStart { get; private set; }
    public DateTimeOffset ScheduledEnd { get; private set; }
    public DateTimeOffset? StartedAt { get; private set; }
    public DateTimeOffset? EndedAt { get; private set; }
    public string? SetsJson { get; private set; }
    public int? TeamScore { get; private set; }
    public int? OpponentScore { get; private set; }
    public string? Notes { get; private set; }
    public Guid CreatedByUserId { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }
    public DateTimeOffset UpdatedAt { get; private set; }
    public DateTimeOffset? ClosedAt { get; private set; }
    public Guid? ClosedByUserId { get; private set; }
    public long Version { get; private set; }
    public long ServerSeq { get; private set; }

    private Match()
    {
    }

    public static Match Create(
        Guid academyId,
        Guid teamId,
        string opponent,
        string? location,
        DateTimeOffset scheduledStart,
        DateTimeOffset scheduledEnd,
        bool startNow,
        string? notes,
        Guid createdByUserId,
        DateTimeOffset now,
        Guid? id = null)
    {
        ValidateCore(opponent, location, scheduledStart, scheduledEnd, notes);
        return new Match
        {
            Id = id ?? Guid.CreateVersion7(now),
            AcademyId = academyId,
            TeamId = teamId,
            Opponent = opponent.Trim(),
            Location = Clean(location),
            Status = startNow ? MatchStatus.InProgress : MatchStatus.Planned,
            ScheduledStart = scheduledStart,
            ScheduledEnd = scheduledEnd,
            StartedAt = startNow ? scheduledStart : null,
            Notes = Clean(notes),
            CreatedByUserId = createdByUserId,
            CreatedAt = now,
            UpdatedAt = now,
            Version = 1
        };
    }

    public void UpdateDetails(
        string opponent,
        string? location,
        DateTimeOffset scheduledStart,
        DateTimeOffset scheduledEnd,
        string? notes,
        string? setsJson,
        int? teamScore,
        int? opponentScore,
        DateTimeOffset now)
    {
        if (Status == MatchStatus.Cancelled)
        {
            throw new InvalidOperationException("No se puede editar un partido cancelado.");
        }

        ValidateCore(opponent, location, scheduledStart, scheduledEnd, notes);
        if (setsJson is not null && setsJson.Trim().Length > 2000)
        {
            throw new ArgumentException("Los sets no pueden superar 2000 caracteres.", nameof(setsJson));
        }

        if (teamScore is < 0 || opponentScore is < 0)
        {
            throw new ArgumentException("El marcador no puede ser negativo.");
        }

        Opponent = opponent.Trim();
        Location = Clean(location);
        ScheduledStart = scheduledStart;
        ScheduledEnd = scheduledEnd;
        Notes = Clean(notes);
        SetsJson = Clean(setsJson);
        TeamScore = teamScore;
        OpponentScore = opponentScore;
        UpdatedAt = now;
        Version++;
    }

    public void Start(DateTimeOffset now)
    {
        if (Status == MatchStatus.InProgress)
        {
            return;
        }

        if (Status != MatchStatus.Planned)
        {
            throw new InvalidOperationException("Solo un partido programado puede iniciarse.");
        }

        Status = MatchStatus.InProgress;
        StartedAt = now;
        UpdatedAt = now;
        Version++;
    }

    public void Close(Guid userId, DateTimeOffset now)
    {
        if (Status == MatchStatus.Played)
        {
            throw new InvalidOperationException("El partido ya está finalizado.");
        }

        if (Status == MatchStatus.Cancelled)
        {
            throw new InvalidOperationException("El partido está cancelado.");
        }

        if (Status == MatchStatus.Planned)
        {
            throw new InvalidOperationException("El partido aún no ha iniciado.");
        }

        Status = MatchStatus.Played;
        EndedAt ??= now;
        ClosedAt = now;
        ClosedByUserId = userId;
        UpdatedAt = now;
        Version++;
    }

    public void Reopen(DateTimeOffset now)
    {
        if (Status != MatchStatus.Played)
        {
            throw new InvalidOperationException("Solo un partido finalizado puede reabrirse.");
        }

        Status = MatchStatus.InProgress;
        ClosedAt = null;
        ClosedByUserId = null;
        UpdatedAt = now;
        Version++;
    }

    public void Cancel(DateTimeOffset now)
    {
        if (Status != MatchStatus.Planned)
        {
            throw new InvalidOperationException("Solo un partido programado puede cancelarse.");
        }

        Status = MatchStatus.Cancelled;
        UpdatedAt = now;
        Version++;
    }

    private static void ValidateCore(string opponent, string? location, DateTimeOffset scheduledStart, DateTimeOffset scheduledEnd, string? notes)
    {
        if (string.IsNullOrWhiteSpace(opponent))
        {
            throw new ArgumentException("El rival del partido es obligatorio.", nameof(opponent));
        }

        if (opponent.Trim().Length > 150)
        {
            throw new ArgumentException("El rival no puede superar 150 caracteres.", nameof(opponent));
        }

        if (location is not null && location.Trim().Length > 200)
        {
            throw new ArgumentException("El lugar no puede superar 200 caracteres.", nameof(location));
        }

        if (notes is not null && notes.Trim().Length > 1000)
        {
            throw new ArgumentException("Las notas no pueden superar 1000 caracteres.", nameof(notes));
        }

        if (scheduledEnd <= scheduledStart)
        {
            throw new ArgumentException("El partido debe terminar después de empezar.", nameof(scheduledEnd));
        }
    }

    private static string? Clean(string? value) => string.IsNullOrWhiteSpace(value) ? null : value.Trim();
}

/// <summary>Convocatoria: jugadora llamada a una sesión (práctica) o a un partido (denominador de asistencia).</summary>
public sealed class SessionPlayer
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid? SessionId { get; private set; }
    public Guid? MatchId { get; private set; }
    public Guid PlayerId { get; private set; }
    public bool CalledUp { get; private set; }
    public long Version { get; private set; }
    public long ServerSeq { get; private set; }

    private SessionPlayer()
    {
    }

    public static SessionPlayer CreateForSession(Guid academyId, Guid sessionId, Guid playerId, bool calledUp = true, Guid? id = null)
    {
        return new SessionPlayer
        {
            Id = id ?? Guid.CreateVersion7(),
            AcademyId = academyId,
            SessionId = sessionId,
            PlayerId = playerId,
            CalledUp = calledUp,
            Version = 1
        };
    }

    public static SessionPlayer CreateForMatch(Guid academyId, Guid matchId, Guid playerId, bool calledUp = true, Guid? id = null)
    {
        return new SessionPlayer
        {
            Id = id ?? Guid.CreateVersion7(),
            AcademyId = academyId,
            MatchId = matchId,
            PlayerId = playerId,
            CalledUp = calledUp,
            Version = 1
        };
    }

    public void SetCalledUp(bool calledUp)
    {
        if (CalledUp == calledUp)
        {
            return;
        }

        CalledUp = calledUp;
        Version++;
    }
}

/// <summary>Asistencia de una jugadora a una práctica o a un partido: presente, tarde, ausente o ausente con excusa.</summary>
public sealed class Attendance
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid? SessionId { get; private set; }
    public Guid? MatchId { get; private set; }
    public Guid PlayerId { get; private set; }
    public AttendanceStatus Status { get; private set; }
    public string? Note { get; private set; }
    public AttendanceSource Source { get; private set; }
    public Guid RecordedByUserId { get; private set; }
    public DateTimeOffset RecordedAt { get; private set; }
    public DateTimeOffset UpdatedAt { get; private set; }
    public long Version { get; private set; }
    public long ServerSeq { get; private set; }

    private Attendance()
    {
    }

    public static Attendance Create(
        Guid academyId, Guid? sessionId, Guid? matchId, Guid playerId, AttendanceStatus status, AttendanceSource source,
        Guid recordedByUserId, DateTimeOffset now, string? note = null, Guid? id = null)
    {
        if ((sessionId is null) == (matchId is null))
        {
            throw new ArgumentException("La asistencia debe pertenecer a una sesión o a un partido (exactamente uno).");
        }

        return new Attendance
        {
            Id = id ?? Guid.CreateVersion7(now),
            AcademyId = academyId,
            SessionId = sessionId,
            MatchId = matchId,
            PlayerId = playerId,
            Status = status,
            Note = string.IsNullOrWhiteSpace(note) ? null : note.Trim(),
            Source = source,
            RecordedByUserId = recordedByUserId,
            RecordedAt = now,
            UpdatedAt = now,
            Version = 1
        };
    }

    public void Update(AttendanceStatus status, string? note, AttendanceSource source, Guid recordedByUserId, DateTimeOffset now)
    {
        Status = status;
        Note = string.IsNullOrWhiteSpace(note) ? null : note.Trim();
        Source = source;
        RecordedByUserId = recordedByUserId;
        UpdatedAt = now;
        Version++;
    }
}

public sealed class ChallengeDefinition
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public string Name { get; private set; } = string.Empty;
    public string? Description { get; private set; }
    public Fundamental? Fundamental { get; private set; }
    public int Attempts { get; private set; }
    public string Protocol { get; private set; } = string.Empty;
    public string? Unit { get; private set; }
    public bool IsActive { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }
    public long ServerSeq { get; private set; }

    private ChallengeDefinition()
    {
    }

    public static ChallengeDefinition Create(
        Guid academyId, string name, string? description, Fundamental? fundamental, int attempts, string protocol, string? unit, DateTimeOffset now)
    {
        if (string.IsNullOrWhiteSpace(name) || string.IsNullOrWhiteSpace(protocol) || attempts <= 0)
        {
            throw new ArgumentException("El reto medible requiere nombre, protocolo escrito e intentos mayores que cero.");
        }

        return new ChallengeDefinition
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            Name = name.Trim(),
            Description = string.IsNullOrWhiteSpace(description) ? null : description.Trim(),
            Fundamental = fundamental,
            Attempts = attempts,
            Protocol = protocol.Trim(),
            Unit = string.IsNullOrWhiteSpace(unit) ? null : unit.Trim(),
            IsActive = true,
            CreatedAt = now
        };
    }

    public void Update(
        string name,
        string? description,
        Fundamental? fundamental,
        int attempts,
        string protocol,
        string? unit,
        DateTimeOffset now)
    {
        if (string.IsNullOrWhiteSpace(name) || string.IsNullOrWhiteSpace(protocol) || attempts <= 0)
        {
            throw new ArgumentException("El reto medible requiere nombre, protocolo escrito e intentos mayores que cero.");
        }

        Name = name.Trim();
        Description = string.IsNullOrWhiteSpace(description) ? null : description.Trim();
        Fundamental = fundamental;
        Attempts = attempts;
        Protocol = protocol.Trim();
        Unit = string.IsNullOrWhiteSpace(unit) ? null : unit.Trim();
    }

    public void Deactivate()
    {
        IsActive = false;
    }
}

/// <summary>
/// Acción de juego anotada en cancha, ya sea de una práctica (Session) o de un partido (Match).
/// Es un hecho inmutable: corregir = anular (void) y volver a anotar.
/// Si pertenece a un bloque de reto de la práctica, guarda <see cref="SessionPlanItemId"/>.
/// </summary>
public sealed class ActionEntry
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid? SessionId { get; private set; }
    public Guid? MatchId { get; private set; }
    public Guid? SessionPlanItemId { get; private set; }
    public Guid PlayerId { get; private set; }
    public Fundamental Fundamental { get; private set; }
    public int Rating { get; private set; }
    public string? Zone { get; private set; }
    public DateTimeOffset ClientCreatedAt { get; private set; }
    public Guid CreatedByUserId { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }
    public DateTimeOffset? VoidedAt { get; private set; }
    public Guid? VoidedByUserId { get; private set; }
    public string? VoidReason { get; private set; }
    public Guid? ClientMutationId { get; private set; }
    public long ServerSeq { get; private set; }

    private ActionEntry()
    {
    }

    public static ActionEntry Create(
        Guid id,
        Guid academyId,
        Guid? sessionId,
        Guid? matchId,
        Guid? sessionPlanItemId,
        Guid playerId,
        Fundamental fundamental,
        int rating,
        string? zone,
        DateTimeOffset clientCreatedAt,
        Guid createdByUserId,
        DateTimeOffset now,
        Guid? clientMutationId = null)
    {
        if (!FundamentalCatalog.IsValidRating(fundamental, rating))
        {
            var (min, max) = FundamentalCatalog.Range(fundamental);
            throw new ArgumentException($"Calificación inválida para {fundamental}: {rating}. Rango permitido {min}–{max}.", nameof(rating));
        }

        if ((sessionId is null) == (matchId is null))
        {
            throw new ArgumentException("La acción debe pertenecer a una sesión o a un partido (exactamente uno).");
        }

        if (sessionPlanItemId is not null && (sessionId is null || matchId is not null))
        {
            throw new ArgumentException("Un bloque de reto solo aplica a las acciones de una práctica.", nameof(sessionPlanItemId));
        }

        if (id == Guid.Empty)
        {
            throw new ArgumentException("La acción requiere un identificador generado por el cliente.", nameof(id));
        }

        return new ActionEntry
        {
            Id = id,
            AcademyId = academyId,
            SessionId = sessionId,
            MatchId = matchId,
            SessionPlanItemId = sessionPlanItemId,
            PlayerId = playerId,
            Fundamental = fundamental,
            Rating = rating,
            Zone = string.IsNullOrWhiteSpace(zone) ? null : zone.Trim(),
            ClientCreatedAt = clientCreatedAt,
            CreatedByUserId = createdByUserId,
            CreatedAt = now,
            ClientMutationId = clientMutationId
        };
    }

    public void Void(Guid userId, string? reason, DateTimeOffset now)
    {
        if (VoidedAt is not null)
        {
            return;
        }

        VoidedAt = now;
        VoidedByUserId = userId;
        VoidReason = string.IsNullOrWhiteSpace(reason) ? null : reason.Trim();
    }
}

/// <summary>Esfuerzo percibido (RPE) de la jugadora después de una práctica o un partido, de 1 a 10.</summary>
public sealed class EffortEntry
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid? SessionId { get; private set; }
    public Guid? MatchId { get; private set; }
    public Guid PlayerId { get; private set; }
    public int Effort { get; private set; }
    public Guid RecordedByUserId { get; private set; }
    public DateTimeOffset RecordedAt { get; private set; }
    public DateTimeOffset UpdatedAt { get; private set; }
    public long Version { get; private set; }
    public long ServerSeq { get; private set; }

    private EffortEntry()
    {
    }

    public static EffortEntry Create(
        Guid academyId, Guid? sessionId, Guid? matchId, Guid playerId, int effort, Guid recordedByUserId, DateTimeOffset now, Guid? id = null)
    {
        Validate(effort);
        if ((sessionId is null) == (matchId is null))
        {
            throw new ArgumentException("El esfuerzo debe pertenecer a una sesión o a un partido (exactamente uno).");
        }

        return new EffortEntry
        {
            Id = id ?? Guid.CreateVersion7(now),
            AcademyId = academyId,
            SessionId = sessionId,
            MatchId = matchId,
            PlayerId = playerId,
            Effort = effort,
            RecordedByUserId = recordedByUserId,
            RecordedAt = now,
            UpdatedAt = now,
            Version = 1
        };
    }

    public void Update(int effort, Guid recordedByUserId, DateTimeOffset now)
    {
        Validate(effort);
        if (Effort == effort)
        {
            return;
        }

        Effort = effort;
        RecordedByUserId = recordedByUserId;
        UpdatedAt = now;
        Version++;
    }

    private static void Validate(int effort)
    {
        if (effort is < 1 or > 10)
        {
            throw new ArgumentException("El esfuerzo percibido debe estar entre 1 y 10.", nameof(effort));
        }
    }
}

public sealed class PhysicalTestDefinition
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public string Name { get; private set; } = string.Empty;
    public string Protocol { get; private set; } = string.Empty;
    public string Unit { get; private set; } = string.Empty;
    public int? FrequencyMonths { get; private set; }
    public bool IsActive { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }
    public long ServerSeq { get; private set; }

    private PhysicalTestDefinition()
    {
    }

    public static PhysicalTestDefinition Create(Guid academyId, string name, string protocol, string unit, int? frequencyMonths, DateTimeOffset now)
    {
        if (string.IsNullOrWhiteSpace(name) || string.IsNullOrWhiteSpace(protocol) || string.IsNullOrWhiteSpace(unit))
        {
            throw new ArgumentException("La prueba física requiere nombre, protocolo escrito y unidad.");
        }

        if (frequencyMonths is <= 0)
        {
            throw new ArgumentException("La frecuencia debe ser positiva.", nameof(frequencyMonths));
        }

        return new PhysicalTestDefinition
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            Name = name.Trim(),
            Protocol = protocol.Trim(),
            Unit = unit.Trim(),
            FrequencyMonths = frequencyMonths,
            IsActive = true,
            CreatedAt = now
        };
    }
}

public sealed class PhysicalTestResult
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid PlayerId { get; private set; }
    public Guid DefinitionId { get; private set; }
    public decimal Value { get; private set; }
    public DateOnly TestedOn { get; private set; }
    public string? Notes { get; private set; }
    public Guid RecordedByUserId { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }
    public DateTimeOffset UpdatedAt { get; private set; }
    public long Version { get; private set; }
    public long ServerSeq { get; private set; }

    private PhysicalTestResult()
    {
    }

    public static PhysicalTestResult Create(
        Guid academyId, Guid playerId, Guid definitionId, decimal value, DateOnly testedOn, string? notes, Guid recordedByUserId, DateTimeOffset now)
    {
        if (value < 0)
        {
            throw new ArgumentException("El resultado de la prueba no puede ser negativo.", nameof(value));
        }

        return new PhysicalTestResult
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            PlayerId = playerId,
            DefinitionId = definitionId,
            Value = value,
            TestedOn = testedOn,
            Notes = string.IsNullOrWhiteSpace(notes) ? null : notes.Trim(),
            RecordedByUserId = recordedByUserId,
            CreatedAt = now,
            UpdatedAt = now,
            Version = 1
        };
    }

    public void Update(decimal value, DateOnly testedOn, string? notes, Guid recordedByUserId, DateTimeOffset now)
    {
        Value = value;
        TestedOn = testedOn;
        Notes = string.IsNullOrWhiteSpace(notes) ? null : notes.Trim();
        RecordedByUserId = recordedByUserId;
        UpdatedAt = now;
        Version++;
    }
}

/// <summary>Comentario del entrenador sobre una jugadora. Visible solo para ella y su acudiente.</summary>
public sealed class CoachComment
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid PlayerId { get; private set; }
    public Guid? SessionId { get; private set; }
    public Guid AuthorMembershipId { get; private set; }
    public string Body { get; private set; } = string.Empty;
    public DateTimeOffset CreatedAt { get; private set; }
    public DateTimeOffset UpdatedAt { get; private set; }
    public DateTimeOffset? DeletedAt { get; private set; }
    public long Version { get; private set; }
    public long ServerSeq { get; private set; }

    private CoachComment()
    {
    }

    public static CoachComment Create(Guid academyId, Guid playerId, Guid? sessionId, Guid authorMembershipId, string body, DateTimeOffset now)
    {
        if (string.IsNullOrWhiteSpace(body))
        {
            throw new ArgumentException("El comentario no puede estar vacío.", nameof(body));
        }

        return new CoachComment
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            PlayerId = playerId,
            SessionId = sessionId,
            AuthorMembershipId = authorMembershipId,
            Body = body.Trim(),
            CreatedAt = now,
            UpdatedAt = now,
            Version = 1
        };
    }

    public void Delete(DateTimeOffset now)
    {
        DeletedAt ??= now;
        UpdatedAt = now;
        Version++;
    }
}
