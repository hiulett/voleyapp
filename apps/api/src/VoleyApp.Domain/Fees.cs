namespace VoleyApp.Domain;

public enum FeeFrequency
{
    Unique,
    PerPractice,
    Weekly,
    Monthly
}

public enum DeliveryMethod
{
    Lottery,
    AttendancePaid,
    Manual
}

public enum FeeStatus
{
    Draft,
    Active,
    Closed
}

public enum FeeParticipantStatus
{
    PendingAcceptance,
    Active,
    Withdrawn
}

public enum LateJoinMode
{
    FromJoin,
    CatchUp
}

public enum LedgerEntryType
{
    Charge,
    Payment,
    Exemption,
    Adjustment,
    PaymentReversal,
    Purchase,
    DeliveryCost,
    Refund,
    TransferIn,
    TransferOut
}

public enum WithdrawalDecision
{
    Refund,
    KeepForTeam
}

/// <summary>Cuota con propósito (requerimiento §6). El propósito es obligatorio y las reglas se aceptan antes de participar.</summary>
public sealed class Fee
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid? TeamId { get; private set; }
    public string Name { get; private set; } = string.Empty;
    public string Purpose { get; private set; } = string.Empty;
    public decimal Amount { get; private set; }
    public FeeFrequency Frequency { get; private set; }
    public DateOnly StartsOn { get; private set; }
    public DateOnly? EndsOn { get; private set; }
    public decimal? GoalAmount { get; private set; }
    public string? GoalDescription { get; private set; }
    public string RulesText { get; private set; } = string.Empty;
    public int RuleVersion { get; private set; }
    public DeliveryMethod DeliveryMethod { get; private set; }
    public decimal? BallPrice { get; private set; }
    public FeeStatus Status { get; private set; }
    public Guid CreatedByUserId { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }
    public DateTimeOffset UpdatedAt { get; private set; }
    public long Version { get; private set; }

    /// <summary>Eliminación lógica: la cuota deja de mostrarse pero su historial económico se conserva.</summary>
    public DateTimeOffset? DeletedAt { get; private set; }
    public Guid? DeletedByUserId { get; private set; }
    public bool IsDeleted => DeletedAt is not null;

    private Fee()
    {
    }

    public static Fee Create(
        Guid academyId,
        Guid? teamId,
        string name,
        string purpose,
        decimal amount,
        FeeFrequency frequency,
        DateOnly startsOn,
        DateOnly? endsOn,
        decimal? goalAmount,
        string? goalDescription,
        string rulesText,
        DeliveryMethod deliveryMethod,
        decimal? ballPrice,
        Guid createdByUserId,
        DateTimeOffset now)
    {
        if (string.IsNullOrWhiteSpace(name))
        {
            throw new ArgumentException("El nombre de la cuota es obligatorio.", nameof(name));
        }

        if (string.IsNullOrWhiteSpace(purpose))
        {
            throw new ArgumentException("El propósito de la cuota es obligatorio.", nameof(purpose));
        }

        if (amount <= 0)
        {
            throw new ArgumentException("El monto de la cuota debe ser mayor que cero.", nameof(amount));
        }

        if (string.IsNullOrWhiteSpace(rulesText))
        {
            throw new ArgumentException("Las reglas de la cuota son obligatorias.", nameof(rulesText));
        }

        if (endsOn is not null && endsOn < startsOn)
        {
            throw new ArgumentException("La fecha de fin no puede ser anterior al inicio.", nameof(endsOn));
        }

        if (goalAmount is <= 0)
        {
            throw new ArgumentException("La meta de la cuota debe ser mayor que cero.", nameof(goalAmount));
        }

        if (ballPrice is <= 0)
        {
            throw new ArgumentException("El precio del balón debe ser mayor que cero.", nameof(ballPrice));
        }

        return new Fee
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            TeamId = teamId,
            Name = name.Trim(),
            Purpose = purpose.Trim(),
            Amount = amount,
            Frequency = frequency,
            StartsOn = startsOn,
            EndsOn = endsOn,
            GoalAmount = goalAmount,
            GoalDescription = string.IsNullOrWhiteSpace(goalDescription) ? null : goalDescription.Trim(),
            RulesText = rulesText.Trim(),
            RuleVersion = 1,
            DeliveryMethod = deliveryMethod,
            BallPrice = ballPrice,
            Status = FeeStatus.Draft,
            CreatedByUserId = createdByUserId,
            CreatedAt = now,
            UpdatedAt = now,
            Version = 1
        };
    }

    public void Activate(DateTimeOffset now)
    {
        if (Status != FeeStatus.Draft)
        {
            throw new InvalidOperationException("Solo una cuota en borrador puede activarse.");
        }

        Status = FeeStatus.Active;
        Touch(now);
    }

    public void Close(DateTimeOffset now)
    {
        if (Status != FeeStatus.Active)
        {
            throw new InvalidOperationException("Solo una cuota activa puede cerrarse.");
        }

        Status = FeeStatus.Closed;
        Touch(now);
    }

    /// <summary>
    /// Elimina la cuota de la vista (eliminación lógica). No se borran pagos, cargos, entregas ni eventos:
    /// el libro mayor es append-only y debe conservarse para auditoría.
    /// </summary>
    public void Delete(Guid userId, DateTimeOffset now)
    {
        if (DeletedAt is not null)
        {
            return;
        }

        DeletedAt = now;
        DeletedByUserId = userId;
        Touch(now);
    }

    public void ChangeRules(string rulesText, DateTimeOffset now)
    {
        if (string.IsNullOrWhiteSpace(rulesText))
        {
            throw new ArgumentException("Las reglas de la cuota son obligatorias.", nameof(rulesText));
        }

        RulesText = rulesText.Trim();
        RuleVersion++;
        Touch(now);
    }

    public void ChangeDeliveryMethod(DeliveryMethod method, DateTimeOffset now)
    {
        if (DeliveryMethod == method)
        {
            return;
        }

        DeliveryMethod = method;
        Touch(now);
    }

    /// <summary>
    /// Edita los datos de la cuota. El monto, la frecuencia y la fecha de inicio solo pueden cambiarse
    /// mientras no existan cargos generados (allowFinancialChanges). El método de entrega y el precio
    /// del balón son opcionales: solo aplican a cuotas de balón.
    /// </summary>
    public void UpdateDetails(
        string name,
        string purpose,
        decimal amount,
        FeeFrequency frequency,
        DateOnly startsOn,
        DateOnly? endsOn,
        decimal? goalAmount,
        string? goalDescription,
        DeliveryMethod deliveryMethod,
        decimal? ballPrice,
        bool allowFinancialChanges,
        DateTimeOffset now)
    {
        if (IsDeleted)
        {
            throw new InvalidOperationException("La cuota fue eliminada: ya no se puede editar.");
        }

        if (Status == FeeStatus.Closed)
        {
            throw new InvalidOperationException("La cuota está cerrada: ya no se puede editar.");
        }

        if (string.IsNullOrWhiteSpace(name))
        {
            throw new ArgumentException("El nombre de la cuota es obligatorio.", nameof(name));
        }

        if (string.IsNullOrWhiteSpace(purpose))
        {
            throw new ArgumentException("El propósito de la cuota es obligatorio.", nameof(purpose));
        }

        if (amount <= 0)
        {
            throw new ArgumentException("El monto de la cuota debe ser mayor que cero.", nameof(amount));
        }

        if (endsOn is not null && endsOn < startsOn)
        {
            throw new ArgumentException("La fecha de fin no puede ser anterior al inicio.", nameof(endsOn));
        }

        if (goalAmount is <= 0)
        {
            throw new ArgumentException("La meta de la cuota debe ser mayor que cero.", nameof(goalAmount));
        }

        if (ballPrice is <= 0)
        {
            throw new ArgumentException("El precio del balón debe ser mayor que cero.", nameof(ballPrice));
        }

        if (!allowFinancialChanges && (amount != Amount || frequency != Frequency || startsOn != StartsOn))
        {
            throw new InvalidOperationException("La cuota ya tiene cargos generados: no se pueden cambiar el monto, la frecuencia ni la fecha de inicio.");
        }

        Name = name.Trim();
        Purpose = purpose.Trim();
        Amount = amount;
        Frequency = frequency;
        StartsOn = startsOn;
        EndsOn = endsOn;
        GoalAmount = goalAmount;
        GoalDescription = string.IsNullOrWhiteSpace(goalDescription) ? null : goalDescription.Trim();
        DeliveryMethod = deliveryMethod;
        BallPrice = ballPrice;
        Touch(now);
    }

    private void Touch(DateTimeOffset now)
    {
        UpdatedAt = now;
        Version++;
    }
}

public sealed class FeeParticipant
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid FeeId { get; private set; }
    public Guid PlayerId { get; private set; }
    public DateOnly JoinedOn { get; private set; }
    public FeeParticipantStatus Status { get; private set; }
    public LateJoinMode StartMode { get; private set; }
    public DateOnly? WithdrawnOn { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }
    public DateTimeOffset UpdatedAt { get; private set; }
    public long Version { get; private set; }

    private FeeParticipant()
    {
    }

    public static FeeParticipant Create(Guid academyId, Guid feeId, Guid playerId, DateOnly joinedOn, LateJoinMode startMode, DateTimeOffset now)
    {
        return new FeeParticipant
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            FeeId = feeId,
            PlayerId = playerId,
            JoinedOn = joinedOn,
            Status = FeeParticipantStatus.PendingAcceptance,
            StartMode = startMode,
            CreatedAt = now,
            UpdatedAt = now,
            Version = 1
        };
    }

    public void Accept(DateTimeOffset now)
    {
        if (Status != FeeParticipantStatus.PendingAcceptance)
        {
            throw new InvalidOperationException($"No se pueden aceptar reglas de una participante en estado {Status}.");
        }

        Status = FeeParticipantStatus.Active;
        UpdatedAt = now;
        Version++;
    }

    public void Withdraw(DateOnly on, DateTimeOffset now)
    {
        if (Status == FeeParticipantStatus.Withdrawn)
        {
            throw new InvalidOperationException("La participante ya fue retirada.");
        }

        Status = FeeParticipantStatus.Withdrawn;
        WithdrawnOn = on;
        UpdatedAt = now;
        Version++;
    }
}

/// <summary>Evidencia de que el acudiente aceptó una versión concreta de las reglas antes de participar.</summary>
public sealed class FeeRuleAcceptance
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid FeeParticipantId { get; private set; }
    public Guid GuardianUserId { get; private set; }
    public int RuleVersion { get; private set; }
    public string RulesTextHash { get; private set; } = string.Empty;
    public DateTimeOffset AcceptedAt { get; private set; }
    public string? EvidenceJson { get; private set; }

    private FeeRuleAcceptance()
    {
    }

    public static FeeRuleAcceptance Create(Guid academyId, Guid feeParticipantId, Guid guardianUserId, int ruleVersion, string rulesTextHash, string? evidenceJson, DateTimeOffset now)
    {
        if (ruleVersion <= 0 || string.IsNullOrWhiteSpace(rulesTextHash))
        {
            throw new ArgumentException("La aceptación requiere versión y hash de las reglas.");
        }

        return new FeeRuleAcceptance
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            FeeParticipantId = feeParticipantId,
            GuardianUserId = guardianUserId,
            RuleVersion = ruleVersion,
            RulesTextHash = rulesTextHash.Trim(),
            AcceptedAt = now,
            EvidenceJson = evidenceJson
        };
    }
}

/// <summary>Cargo generado a una participante por un periodo. Inmutable (unique fee+player+period_key).</summary>
public sealed class FeeCharge
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid FeeId { get; private set; }
    public Guid PlayerId { get; private set; }
    public string PeriodKey { get; private set; } = string.Empty;
    public DateOnly PeriodStart { get; private set; }
    public DateOnly DueDate { get; private set; }
    public decimal Amount { get; private set; }
    public Guid? CreatedByUserId { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }

    private FeeCharge()
    {
    }

    public static FeeCharge Create(Guid academyId, Guid feeId, Guid playerId, string periodKey, DateOnly periodStart, DateOnly dueDate, decimal amount, Guid? createdByUserId, DateTimeOffset now)
    {
        if (string.IsNullOrWhiteSpace(periodKey) || amount <= 0)
        {
            throw new ArgumentException("El cargo requiere periodo y monto positivo.");
        }

        return new FeeCharge
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            FeeId = feeId,
            PlayerId = playerId,
            PeriodKey = periodKey.Trim(),
            PeriodStart = periodStart,
            DueDate = dueDate,
            Amount = amount,
            CreatedByUserId = createdByUserId,
            CreatedAt = now
        };
    }
}

/// <summary>Pago registrado. Append-only: corregir = reversar el original y registrar uno nuevo.</summary>
public sealed class Payment
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid FeeId { get; private set; }
    public Guid PlayerId { get; private set; }
    public decimal Amount { get; private set; }
    public DateOnly PaidOn { get; private set; }
    public string Method { get; private set; } = "cash";
    public string? Reference { get; private set; }
    public Guid? ReceiptFileId { get; private set; }
    public Guid RegisteredByMembershipId { get; private set; }
    public string? Notes { get; private set; }
    public Guid? CorrectsPaymentId { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }

    private Payment()
    {
    }

    public static Payment Create(
        Guid academyId, Guid feeId, Guid playerId, decimal amount, DateOnly paidOn, string method, string? reference,
        string? notes, Guid? correctsPaymentId, Guid registeredByMembershipId, DateTimeOffset now)
    {
        if (amount <= 0)
        {
            throw new ArgumentException("El monto del pago debe ser mayor que cero.", nameof(amount));
        }

        var normalizedMethod = (method ?? "cash").Trim().ToLowerInvariant();
        if (normalizedMethod is not ("cash" or "transfer" or "yappy" or "other"))
        {
            throw new ArgumentException("Método de pago inválido. Use cash, transfer, yappy u other.", nameof(method));
        }

        return new Payment
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            FeeId = feeId,
            PlayerId = playerId,
            Amount = amount,
            PaidOn = paidOn,
            Method = normalizedMethod,
            Reference = string.IsNullOrWhiteSpace(reference) ? null : reference.Trim(),
            Notes = string.IsNullOrWhiteSpace(notes) ? null : notes.Trim(),
            CorrectsPaymentId = correctsPaymentId,
            RegisteredByMembershipId = registeredByMembershipId,
            CreatedAt = now
        };
    }
}

public sealed class PaymentReversal
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid PaymentId { get; private set; }
    public string Reason { get; private set; } = string.Empty;
    public Guid ReversedByMembershipId { get; private set; }
    public DateTimeOffset ReversedAt { get; private set; }

    private PaymentReversal()
    {
    }

    public static PaymentReversal Create(Guid academyId, Guid paymentId, string reason, Guid reversedByMembershipId, DateTimeOffset now)
    {
        if (string.IsNullOrWhiteSpace(reason))
        {
            throw new ArgumentException("La corrección requiere un motivo.", nameof(reason));
        }

        return new PaymentReversal
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            PaymentId = paymentId,
            Reason = reason.Trim(),
            ReversedByMembershipId = reversedByMembershipId,
            ReversedAt = now
        };
    }
}

/// <summary>
/// Asiento del libro mayor (append-only). <see cref="Amount"/> = efecto sobre la deuda de la jugadora
/// (+ debe más; − debe menos) y <see cref="PotAmount"/> = efecto sobre la caja de la cuota
/// (+ entra dinero; − sale dinero). Saldo de la cuota = SUM(PotAmount) = pagos − compras − devoluciones.
/// </summary>
public sealed class LedgerEntry
{
    public long Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid FeeId { get; private set; }
    public Guid? PlayerId { get; private set; }
    public LedgerEntryType EntryType { get; private set; }
    public decimal Amount { get; private set; }
    public decimal PotAmount { get; private set; }
    public DateOnly OccurredOn { get; private set; }
    public Guid? ChargeId { get; private set; }
    public Guid? PaymentId { get; private set; }
    public Guid? DeliveryId { get; private set; }
    public long? ReversesEntryId { get; private set; }
    public string? Memo { get; private set; }
    public Guid? CreatedByUserId { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }

    private LedgerEntry()
    {
    }

    public static LedgerEntry Create(
        Guid academyId, Guid feeId, Guid? playerId, LedgerEntryType type, decimal amount, decimal potAmount, DateOnly occurredOn,
        Guid? chargeId, Guid? paymentId, Guid? deliveryId, long? reversesEntryId, string? memo, Guid? createdByUserId, DateTimeOffset now)
    {
        return new LedgerEntry
        {
            AcademyId = academyId,
            FeeId = feeId,
            PlayerId = playerId,
            EntryType = type,
            Amount = amount,
            PotAmount = potAmount,
            OccurredOn = occurredOn,
            ChargeId = chargeId,
            PaymentId = paymentId,
            DeliveryId = deliveryId,
            ReversesEntryId = reversesEntryId,
            Memo = string.IsNullOrWhiteSpace(memo) ? null : memo.Trim(),
            CreatedByUserId = createdByUserId,
            CreatedAt = now
        };
    }
}

public sealed class FeeDelivery
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid FeeId { get; private set; }
    public Guid PlayerId { get; private set; }
    public int RoundNo { get; private set; }
    public decimal UnitCost { get; private set; }
    public DateOnly DeliveredOn { get; private set; }
    public Guid DeliveredByUserId { get; private set; }
    public DateTimeOffset? GuardianConfirmedAt { get; private set; }
    public Guid? GuardianConfirmedByUserId { get; private set; }
    public string? Notes { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }
    public DateTimeOffset UpdatedAt { get; private set; }
    public long Version { get; private set; }

    private FeeDelivery()
    {
    }

    public static FeeDelivery Create(Guid academyId, Guid feeId, Guid playerId, int roundNo, decimal unitCost, DateOnly deliveredOn, Guid deliveredByUserId, string? notes, DateTimeOffset now)
    {
        if (roundNo <= 0 || unitCost <= 0)
        {
            throw new ArgumentException("La entrega requiere ronda y costo positivos.");
        }

        return new FeeDelivery
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            FeeId = feeId,
            PlayerId = playerId,
            RoundNo = roundNo,
            UnitCost = unitCost,
            DeliveredOn = deliveredOn,
            DeliveredByUserId = deliveredByUserId,
            Notes = string.IsNullOrWhiteSpace(notes) ? null : notes.Trim(),
            CreatedAt = now,
            UpdatedAt = now,
            Version = 1
        };
    }

    public void ConfirmByGuardian(Guid guardianUserId, DateTimeOffset now)
    {
        GuardianConfirmedAt ??= now;
        GuardianConfirmedByUserId ??= guardianUserId;
        UpdatedAt = now;
        Version++;
    }
}

public sealed class FeeLotteryDraw
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid FeeId { get; private set; }
    public int RoundNo { get; private set; }
    public string Method { get; private set; } = "lottery";
    public string Seed { get; private set; } = string.Empty;
    public string Algorithm { get; private set; } = "fisher-yates-sha256";
    public DateTimeOffset DrawnAt { get; private set; }
    public Guid DrawnByUserId { get; private set; }
    public string ResultJson { get; private set; } = "[]";

    private FeeLotteryDraw()
    {
    }

    public static FeeLotteryDraw Create(Guid academyId, Guid feeId, int roundNo, string seed, string algorithm, string resultJson, Guid drawnByUserId, DateTimeOffset now)
    {
        return new FeeLotteryDraw
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            FeeId = feeId,
            RoundNo = roundNo,
            Seed = seed,
            Algorithm = algorithm,
            ResultJson = resultJson,
            DrawnByUserId = drawnByUserId,
            DrawnAt = now
        };
    }
}

public sealed class FeeWithdrawal
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid FeeId { get; private set; }
    public Guid FeeParticipantId { get; private set; }
    public Guid PlayerId { get; private set; }
    public DateOnly WithdrawnOn { get; private set; }
    public bool HasReceivedBall { get; private set; }
    public WithdrawalDecision Decision { get; private set; }
    public decimal Amount { get; private set; }
    public decimal DifferenceShown { get; private set; }
    public string Reason { get; private set; } = string.Empty;
    public Guid DecidedByUserId { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }

    private FeeWithdrawal()
    {
    }

    public static FeeWithdrawal Create(
        Guid academyId, Guid feeId, Guid feeParticipantId, Guid playerId, DateOnly withdrawnOn, bool hasReceivedBall,
        WithdrawalDecision decision, decimal amount, decimal differenceShown, string reason, Guid decidedByUserId, DateTimeOffset now)
    {
        if (string.IsNullOrWhiteSpace(reason))
        {
            throw new ArgumentException("El retiro requiere motivo.", nameof(reason));
        }

        return new FeeWithdrawal
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            FeeId = feeId,
            FeeParticipantId = feeParticipantId,
            PlayerId = playerId,
            WithdrawnOn = withdrawnOn,
            HasReceivedBall = hasReceivedBall,
            Decision = decision,
            Amount = amount,
            DifferenceShown = differenceShown,
            Reason = reason.Trim(),
            DecidedByUserId = decidedByUserId,
            CreatedAt = now
        };
    }
}

/// <summary>Bitácora de la cuota: cambios de método/reglas, ingresos, retiros, entregas, sorteos…</summary>
public sealed class FeeEvent
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid FeeId { get; private set; }
    public string Type { get; private set; } = string.Empty;
    public string PayloadJson { get; private set; } = "{}";
    public Guid? ActorUserId { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }

    private FeeEvent()
    {
    }

    public static FeeEvent Create(Guid academyId, Guid feeId, string type, string payloadJson, Guid? actorUserId, DateTimeOffset now)
    {
        return new FeeEvent
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            FeeId = feeId,
            Type = type,
            PayloadJson = string.IsNullOrWhiteSpace(payloadJson) ? "{}" : payloadJson,
            ActorUserId = actorUserId,
            CreatedAt = now
        };
    }
}
