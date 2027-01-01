/// Modelos de cuotas (Fase 4): cuotas con propósito, cargos, pagos, entregas y vista del acudiente.
library;

double _d(dynamic v) => v == null ? 0 : (v as num).toDouble();
double? _dn(dynamic v) => v == null ? null : (v as num).toDouble();

String formatBalboa(num? value) =>
    value == null ? '—' : 'B/. ${value.toStringAsFixed(2)}';

const Map<String, String> feeStatusLabels = {
  'Draft': 'Borrador',
  'Active': 'Activa',
  'Closed': 'Cerrada',
};

const Map<String, String> feeFrequencyLabels = {
  'Unique': 'Única',
  'PerPractice': 'Por práctica',
  'Weekly': 'Semanal',
  'Monthly': 'Mensual',
};

const Map<String, String> deliveryMethodLabels = {
  'Lottery': 'Sorteo',
  'AttendancePaid': 'Asistencia y pago',
  'Manual': 'Selección manual',
};

const Map<String, String> chargeStatusLabels = {
  'Pending': 'Pendiente',
  'Paid': 'Pagado',
  'Overdue': 'Atrasado',
  'Exempted': 'Exonerado',
};

const Map<String, String> participantStatusLabels = {
  'PendingAcceptance': 'Reglas pendientes',
  'Active': 'Activa',
  'Withdrawn': 'Retirada',
};

const Map<String, String> paymentMethodLabels = {
  'cash': 'Efectivo',
  'transfer': 'Transferencia',
  'yappy': 'Yappy',
  'other': 'Otro',
};

const Map<String, String> lateJoinLabels = {
  'FromJoin': 'Desde su ingreso',
  'CatchUp': 'Ponerse al día',
};

const Map<String, String> withdrawalDecisionLabels = {
  'Refund': 'Devolver el dinero',
  'KeepForTeam': 'Dejar para el equipo',
};

class FeeSummaryItem {
  const FeeSummaryItem({
    required this.id,
    required this.name,
    required this.purpose,
    required this.amount,
    required this.frequency,
    required this.startsOn,
    required this.status,
    required this.deliveryMethod,
    required this.ruleVersion,
    required this.participantsActive,
    required this.participantsPending,
    required this.potBalance,
    required this.collected,
    required this.spent,
    required this.rulesText,
    this.teamId,
    this.endsOn,
    this.goalAmount,
    this.goalDescription,
    this.ballPrice,
  });

  final String id;
  final String? teamId;
  final String name;
  final String purpose;
  final double amount;
  final String frequency;
  final String startsOn;
  final String? endsOn;
  final double? goalAmount;
  final String? goalDescription;
  final String status;
  final String deliveryMethod;
  final double? ballPrice;
  final int ruleVersion;
  final int participantsActive;
  final int participantsPending;
  final double potBalance;
  final double collected;
  final double spent;
  final String rulesText;

  bool get isDraft => status == 'Draft';
  bool get isActive => status == 'Active';
  bool get isClosed => status == 'Closed';
  String get statusLabel => feeStatusLabels[status] ?? status;
  String get frequencyLabel => feeFrequencyLabels[frequency] ?? frequency;
  String get methodLabel =>
      deliveryMethodLabels[deliveryMethod] ?? deliveryMethod;

  /// Solo las cuotas de balón tienen método de entrega o precio de balón.
  /// Para las demás (transporte, uniformes, etc.) no se muestran esos campos.
  bool get isBallFee =>
      ballPrice != null ||
      (deliveryMethod.isNotEmpty && deliveryMethod != 'Manual');

  /// La cuota pasó al historial si está cerrada o si su fecha de fin ya pasó.
  bool get isHistory {
    if (isClosed) return true;
    if (endsOn == null || endsOn!.length < 10) return false;
    final today =
        '${DateTime.now().year.toString().padLeft(4, '0')}-${DateTime.now().month.toString().padLeft(2, '0')}-${DateTime.now().day.toString().padLeft(2, '0')}';
    return endsOn!.substring(0, 10).compareTo(today) < 0;
  }

  double? get goalProgressPct {
    final goal = goalAmount;
    if (goal == null || goal <= 0) return null;
    final pct = collected / goal * 100;
    return (pct > 100 ? 100 : (pct < 0 ? 0 : pct)).toDouble();
  }

  factory FeeSummaryItem.fromJson(Map<String, dynamic> json) => FeeSummaryItem(
    id: json['id'] as String,
    teamId: json['teamId'] as String?,
    name: (json['name'] as String?) ?? '',
    purpose: (json['purpose'] as String?) ?? '',
    amount: _d(json['amount']),
    frequency: (json['frequency'] as String?) ?? '',
    startsOn: (json['startsOn'] as String?) ?? '',
    endsOn: json['endsOn'] as String?,
    goalAmount: _dn(json['goalAmount']),
    goalDescription: json['goalDescription'] as String?,
    status: (json['status'] as String?) ?? '',
    deliveryMethod: (json['deliveryMethod'] as String?) ?? '',
    ballPrice: _dn(json['ballPrice']),
    ruleVersion: (json['ruleVersion'] as num?)?.toInt() ?? 1,
    participantsActive: (json['participantsActive'] as num?)?.toInt() ?? 0,
    participantsPending: (json['participantsPending'] as num?)?.toInt() ?? 0,
    potBalance: _d(json['potBalance']),
    collected: _d(json['collected']),
    spent: _d(json['spent']),
    rulesText: (json['rulesText'] as String?) ?? '',
  );
}

class FeeChargeItem {
  const FeeChargeItem({
    required this.chargeId,
    required this.periodKey,
    required this.periodStart,
    required this.dueDate,
    required this.amount,
    required this.exemptApplied,
    required this.paidApplied,
    required this.outstanding,
    required this.status,
  });

  final String chargeId;
  final String periodKey;
  final String periodStart;
  final String dueDate;
  final double amount;
  final double exemptApplied;
  final double paidApplied;
  final double outstanding;
  final String status;

  String get statusLabel => chargeStatusLabels[status] ?? status;

  factory FeeChargeItem.fromJson(Map<String, dynamic> json) => FeeChargeItem(
    chargeId: json['chargeId'] as String,
    periodKey: (json['periodKey'] as String?) ?? '',
    periodStart: (json['periodStart'] as String?) ?? '',
    dueDate: (json['dueDate'] as String?) ?? '',
    amount: _d(json['amount']),
    exemptApplied: _d(json['exemptApplied']),
    paidApplied: _d(json['paidApplied']),
    outstanding: _d(json['outstanding']),
    status: (json['status'] as String?) ?? '',
  );
}

class FeeParticipantItem {
  const FeeParticipantItem({
    required this.id,
    required this.playerId,
    required this.playerName,
    required this.status,
    required this.startMode,
    required this.joinedOn,
    required this.rulesAccepted,
  });

  final String id;
  final String playerId;
  final String playerName;
  final String status;
  final String startMode;
  final String joinedOn;
  final bool rulesAccepted;

  String get statusLabel => participantStatusLabels[status] ?? status;

  factory FeeParticipantItem.fromJson(Map<String, dynamic> json) =>
      FeeParticipantItem(
        id: json['id'] as String,
        playerId: json['playerId'] as String,
        playerName: (json['playerName'] as String?) ?? '',
        status: (json['status'] as String?) ?? '',
        startMode: (json['startMode'] as String?) ?? '',
        joinedOn: (json['joinedOn'] as String?) ?? '',
        rulesAccepted: json['rulesAccepted'] == true,
      );
}

class FeeAccountItem {
  const FeeAccountItem({
    required this.participantId,
    required this.playerId,
    required this.playerName,
    required this.participantStatus,
    required this.rulesAccepted,
    required this.startMode,
    required this.outstanding,
    required this.creditBalance,
    required this.totalPaid,
    required this.charges,
  });

  final String participantId;
  final String playerId;
  final String playerName;
  final String participantStatus;
  final bool rulesAccepted;
  final String startMode;
  final double outstanding;
  final double creditBalance;
  final double totalPaid;
  final List<FeeChargeItem> charges;

  factory FeeAccountItem.fromJson(Map<String, dynamic> json) => FeeAccountItem(
    participantId: json['participantId'] as String,
    playerId: json['playerId'] as String,
    playerName: (json['playerName'] as String?) ?? '',
    participantStatus: (json['participantStatus'] as String?) ?? '',
    rulesAccepted: json['rulesAccepted'] == true,
    startMode: (json['startMode'] as String?) ?? '',
    outstanding: _d(json['outstanding']),
    creditBalance: _d(json['creditBalance']),
    totalPaid: _d(json['totalPaid']),
    charges: ((json['charges'] as List?) ?? const [])
        .map((e) => FeeChargeItem.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList(),
  );
}

class FeeDetailData {
  const FeeDetailData({
    required this.fee,
    required this.participants,
    required this.accounts,
    this.payments = const [],
  });

  final FeeSummaryItem fee;
  final List<FeeParticipantItem> participants;
  final List<FeeAccountItem> accounts;
  final List<PaymentItem> payments;

  factory FeeDetailData.fromJson(Map<String, dynamic> json) => FeeDetailData(
    fee: FeeSummaryItem.fromJson(Map<String, dynamic>.from(json['fee'] as Map)),
    participants: ((json['participants'] as List?) ?? const [])
        .map(
          (e) =>
              FeeParticipantItem.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList(),
    accounts: ((json['accounts'] as List?) ?? const [])
        .map(
          (e) => FeeAccountItem.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList(),
    payments: ((json['payments'] as List?) ?? const [])
        .map((e) => PaymentItem.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList(),
  );
}

class PaymentItem {
  const PaymentItem({
    required this.id,
    required this.feeId,
    required this.playerId,
    required this.amount,
    required this.paidOn,
    required this.method,
    required this.reversed,
    this.reference,
    this.notes,
    this.correctsPaymentId,
    this.createdAt,
  });

  final String id;
  final String feeId;
  final String playerId;
  final double amount;
  final String paidOn;
  final String method;
  final String? reference;
  final String? notes;
  final bool reversed;
  final String? correctsPaymentId;
  final String? createdAt;

  String get methodLabel => paymentMethodLabels[method] ?? method;

  factory PaymentItem.fromJson(Map<String, dynamic> json) => PaymentItem(
    id: json['id'] as String,
    feeId: (json['feeId'] as String?) ?? '',
    playerId: (json['playerId'] as String?) ?? '',
    amount: _d(json['amount']),
    paidOn: (json['paidOn'] as String?) ?? '',
    method: (json['method'] as String?) ?? '',
    reference: json['reference'] as String?,
    notes: json['notes'] as String?,
    reversed: json['reversed'] == true,
    correctsPaymentId: json['correctsPaymentId'] as String?,
    createdAt: json['createdAt'] as String?,
  );
}

class DeliveryItem {
  const DeliveryItem({
    required this.id,
    required this.feeId,
    required this.playerId,
    required this.playerName,
    required this.roundNo,
    required this.unitCost,
    required this.deliveredOn,
    required this.guardianConfirmed,
    this.guardianConfirmedAt,
    this.notes,
  });

  final String id;
  final String feeId;
  final String playerId;
  final String playerName;
  final int roundNo;
  final double unitCost;
  final String deliveredOn;
  final bool guardianConfirmed;
  final String? guardianConfirmedAt;
  final String? notes;

  factory DeliveryItem.fromJson(Map<String, dynamic> json) => DeliveryItem(
    id: json['id'] as String,
    feeId: (json['feeId'] as String?) ?? '',
    playerId: (json['playerId'] as String?) ?? '',
    playerName: (json['playerName'] as String?) ?? '',
    roundNo: (json['roundNo'] as num?)?.toInt() ?? 1,
    unitCost: _d(json['unitCost']),
    deliveredOn: (json['deliveredOn'] as String?) ?? '',
    guardianConfirmed: json['guardianConfirmed'] == true,
    guardianConfirmedAt: json['guardianConfirmedAt'] as String?,
    notes: json['notes'] as String?,
  );
}

class MyFeeItem {
  const MyFeeItem({
    required this.feeId,
    required this.name,
    required this.purpose,
    required this.playerId,
    required this.playerName,
    required this.participantStatus,
    required this.rulesAccepted,
    required this.outstanding,
  });

  final String feeId;
  final String name;
  final String purpose;
  final String playerId;
  final String playerName;
  final String participantStatus;
  final bool rulesAccepted;
  final double outstanding;

  String get statusLabel =>
      participantStatusLabels[participantStatus] ?? participantStatus;

  factory MyFeeItem.fromJson(Map<String, dynamic> json) => MyFeeItem(
    feeId: json['feeId'] as String,
    name: (json['name'] as String?) ?? '',
    purpose: (json['purpose'] as String?) ?? '',
    playerId: (json['playerId'] as String?) ?? '',
    playerName: (json['playerName'] as String?) ?? '',
    participantStatus: (json['participantStatus'] as String?) ?? '',
    rulesAccepted: json['rulesAccepted'] == true,
    outstanding: _d(json['outstanding']),
  );
}

class MyParticipationItem {
  const MyParticipationItem({
    required this.participantId,
    required this.playerId,
    required this.playerName,
    required this.status,
    required this.startMode,
    required this.joinedOn,
    required this.rulesAccepted,
    required this.charges,
    required this.outstanding,
    required this.totalPaid,
    required this.payments,
    required this.deliveries,
    this.acceptedRuleVersion,
  });

  final String participantId;
  final String playerId;
  final String playerName;
  final String status;
  final String startMode;
  final String joinedOn;
  final bool rulesAccepted;
  final int? acceptedRuleVersion;
  final List<FeeChargeItem> charges;
  final List<PaymentItem> payments;
  final List<DeliveryItem> deliveries;
  final double outstanding;
  final double totalPaid;

  String get statusLabel => participantStatusLabels[status] ?? status;

  factory MyParticipationItem.fromJson(
    Map<String, dynamic> json,
  ) => MyParticipationItem(
    participantId: json['participantId'] as String,
    playerId: json['playerId'] as String,
    playerName: (json['playerName'] as String?) ?? '',
    status: (json['status'] as String?) ?? '',
    startMode: (json['startMode'] as String?) ?? '',
    joinedOn: (json['joinedOn'] as String?) ?? '',
    rulesAccepted: json['rulesAccepted'] == true,
    acceptedRuleVersion: (json['acceptedRuleVersion'] as num?)?.toInt(),
    charges: ((json['charges'] as List?) ?? const [])
        .map((e) => FeeChargeItem.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList(),
    payments: ((json['payments'] as List?) ?? const [])
        .map((e) => PaymentItem.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList(),
    deliveries: ((json['deliveries'] as List?) ?? const [])
        .map((e) => DeliveryItem.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList(),
    outstanding: _d(json['outstanding']),
    totalPaid: _d(json['totalPaid']),
  );
}

class MyFeeData {
  const MyFeeData({
    required this.feeId,
    required this.name,
    required this.purpose,
    required this.status,
    required this.amount,
    required this.frequency,
    required this.startsOn,
    required this.collected,
    required this.goalProgressPct,
    required this.rulesText,
    required this.ruleVersion,
    required this.deliveryMethod,
    required this.myParticipations,
    this.endsOn,
    this.goalAmount,
    this.goalDescription,
    this.ballPrice,
  });

  final String feeId;
  final String name;
  final String purpose;
  final String status;
  final double amount;
  final String frequency;
  final String startsOn;
  final String? endsOn;
  final double? goalAmount;
  final String? goalDescription;
  final double collected;
  final double? goalProgressPct;
  final String rulesText;
  final int ruleVersion;
  final String deliveryMethod;
  final double? ballPrice;
  final List<MyParticipationItem> myParticipations;

  String get statusLabel => feeStatusLabels[status] ?? status;
  String get frequencyLabel => feeFrequencyLabels[frequency] ?? frequency;
  String get methodLabel =>
      deliveryMethodLabels[deliveryMethod] ?? deliveryMethod;

  /// Solo las cuotas de balón muestran entrega/precio de balón.
  bool get isBallFee =>
      ballPrice != null ||
      (deliveryMethod.isNotEmpty && deliveryMethod != 'Manual');

  factory MyFeeData.fromJson(Map<String, dynamic> json) => MyFeeData(
    feeId: json['feeId'] as String,
    name: (json['name'] as String?) ?? '',
    purpose: (json['purpose'] as String?) ?? '',
    status: (json['status'] as String?) ?? '',
    amount: _d(json['amount']),
    frequency: (json['frequency'] as String?) ?? '',
    startsOn: (json['startsOn'] as String?) ?? '',
    endsOn: json['endsOn'] as String?,
    goalAmount: _dn(json['goalAmount']),
    goalDescription: json['goalDescription'] as String?,
    collected: _d(json['collected']),
    goalProgressPct: _dn(json['goalProgressPct']),
    rulesText: (json['rulesText'] as String?) ?? '',
    ruleVersion: (json['ruleVersion'] as num?)?.toInt() ?? 1,
    deliveryMethod: (json['deliveryMethod'] as String?) ?? '',
    ballPrice: _dn(json['ballPrice']),
    myParticipations: ((json['myParticipations'] as List?) ?? const [])
        .map(
          (e) =>
              MyParticipationItem.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList(),
  );
}

class PotwDrawItem {
  const PotwDrawItem({
    required this.roundNo,
    required this.seed,
    required this.algorithm,
    required this.order,
    required this.drawnAt,
  });

  final int roundNo;
  final String seed;
  final String algorithm;
  final List<String> order;
  final String drawnAt;

  factory PotwDrawItem.fromJson(Map<String, dynamic> json) => PotwDrawItem(
    roundNo: (json['roundNo'] as num?)?.toInt() ?? 1,
    seed: (json['seed'] as String?) ?? '',
    algorithm: (json['algorithm'] as String?) ?? '',
    drawnAt: (json['drawnAt'] as String?) ?? '',
    order: ((json['order'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList(),
  );
}

class FeeDeliveriesData {
  const FeeDeliveriesData({
    required this.deliveries,
    required this.potBalance,
    required this.draws,
  });

  final List<DeliveryItem> deliveries;
  final double potBalance;
  final List<PotwDrawItem> draws;

  factory FeeDeliveriesData.fromJson(
    Map<String, dynamic> json,
  ) => FeeDeliveriesData(
    deliveries: ((json['deliveries'] as List?) ?? const [])
        .map((e) => DeliveryItem.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList(),
    potBalance: _d(json['potBalance']),
    draws: ((json['draws'] as List?) ?? const [])
        .map((e) => PotwDrawItem.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList(),
  );
}
