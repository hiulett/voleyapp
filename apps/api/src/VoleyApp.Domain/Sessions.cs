namespace VoleyApp.Domain;

public enum SessionType
{
    PracticeFree,
    MeasurableChallenge,
    Match
}

public enum SessionStatus
{
    Open,
    Closed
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

/// <summary>Sesión de práctica, reto medible o partido de un equipo.</summary>
public sealed class Session
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid TeamId { get; private set; }
    public Guid? OccurrenceId { get; private set; }
    public SessionType SessionType { get; private set; }
    public SessionStatus Status { get; private set; }
    public DateTimeOffset StartedAt { get; private set; }
    public DateTimeOffset? EndedAt { get; private set; }
    public Guid? ChallengeDefinitionId { get; private set; }
    public string? Opponent { get; private set; }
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

    private Session()
    {
    }

    public static Session Create(
        Guid academyId,
        Guid teamId,
        Guid? occurrenceId,
        SessionType sessionType,
        DateTimeOffset startedAt,
        Guid createdByUserId,
        DateTimeOffset now,
        Guid? challengeDefinitionId = null,
        string? opponent = null,
        string? notes = null,
        Guid? id = null)
    {
        if (sessionType == SessionType.MeasurableChallenge && challengeDefinitionId is null)
        {
            throw new ArgumentException("El reto medible requiere una definición de reto.", nameof(challengeDefinitionId));
        }

        return new Session
        {
            Id = id ?? Guid.CreateVersion7(now),
            AcademyId = academyId,
            TeamId = teamId,
            OccurrenceId = occurrenceId,
            SessionType = sessionType,
            Status = SessionStatus.Open,
            StartedAt = startedAt,
            ChallengeDefinitionId = challengeDefinitionId,
            Opponent = string.IsNullOrWhiteSpace(opponent) ? null : opponent.Trim(),
            Notes = string.IsNullOrWhiteSpace(notes) ? null : notes.Trim(),
            CreatedByUserId = createdByUserId,
            CreatedAt = now,
            UpdatedAt = now,
            Version = 1
        };
    }

    public void SetMatchDetails(string? opponent, string? setsJson, int? teamScore, int? opponentScore, DateTimeOffset now)
    {
        if (SessionType != SessionType.Match)
        {
            throw new InvalidOperationException("Solo un partido admite rival y marcador.");
        }

        Opponent = string.IsNullOrWhiteSpace(opponent) ? null : opponent.Trim();
        SetsJson = string.IsNullOrWhiteSpace(setsJson) ? null : setsJson;
        TeamScore = teamScore;
        OpponentScore = opponentScore;
        UpdatedAt = now;
        Version++;
    }

    public void Close(Guid userId, DateTimeOffset now)
    {
        if (Status == SessionStatus.Closed)
        {
            throw new InvalidOperationException("La sesión ya está cerrada.");
        }

        Status = SessionStatus.Closed;
        EndedAt ??= now;
        ClosedAt = now;
        ClosedByUserId = userId;
        UpdatedAt = now;
        Version++;
    }

    public void Reopen(DateTimeOffset now)
    {
        if (Status != SessionStatus.Closed)
        {
            throw new InvalidOperationException("La sesión ya está abierta.");
        }

        Status = SessionStatus.Open;
        ClosedAt = null;
        ClosedByUserId = null;
        UpdatedAt = now;
        Version++;
    }
}

/// <summary>Convocatoria: jugadoras llamadas a la sesión (denominador de asistencia).</summary>
public sealed class SessionPlayer
{
    public Guid SessionId { get; private set; }
    public Guid PlayerId { get; private set; }
    public Guid AcademyId { get; private set; }
    public bool CalledUp { get; private set; }
    public long Version { get; private set; }
    public long ServerSeq { get; private set; }

    private SessionPlayer()
    {
    }

    public static SessionPlayer Create(Guid academyId, Guid sessionId, Guid playerId, bool calledUp = true)
    {
        return new SessionPlayer
        {
            AcademyId = academyId,
            SessionId = sessionId,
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

/// <summary>Asistencia de una jugadora a una sesión: presente, tarde, ausente o ausente con excusa.</summary>
public sealed class Attendance
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid SessionId { get; private set; }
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
        Guid academyId, Guid sessionId, Guid playerId, AttendanceStatus status, AttendanceSource source, Guid recordedByUserId, DateTimeOffset now, string? note = null, Guid? id = null)
    {
        return new Attendance
        {
            Id = id ?? Guid.CreateVersion7(now),
            AcademyId = academyId,
            SessionId = sessionId,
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
/// Acción de juego anotada en cancha. Es un hecho inmutable: corregir = anular (void) y volver a anotar.
/// El Id lo genera el cliente (UUIDv7) para que el reenvío desde el outbox sea idempotente.
/// </summary>
public sealed class ActionEntry
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid SessionId { get; private set; }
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
        Guid sessionId,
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

        if (id == Guid.Empty)
        {
            throw new ArgumentException("La acción requiere un identificador generado por el cliente.", nameof(id));
        }

        return new ActionEntry
        {
            Id = id,
            AcademyId = academyId,
            SessionId = sessionId,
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

/// <summary>Esfuerzo percibido (RPE) de la jugadora después de la sesión, de 1 a 10.</summary>
public sealed class EffortEntry
{
    public Guid SessionId { get; private set; }
    public Guid PlayerId { get; private set; }
    public Guid AcademyId { get; private set; }
    public int Effort { get; private set; }
    public Guid RecordedByUserId { get; private set; }
    public DateTimeOffset RecordedAt { get; private set; }
    public DateTimeOffset UpdatedAt { get; private set; }
    public long Version { get; private set; }
    public long ServerSeq { get; private set; }

    private EffortEntry()
    {
    }

    public static EffortEntry Create(Guid academyId, Guid sessionId, Guid playerId, int effort, Guid recordedByUserId, DateTimeOffset now)
    {
        Validate(effort);
        return new EffortEntry
        {
            AcademyId = academyId,
            SessionId = sessionId,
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
