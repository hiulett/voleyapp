/// Modelos de planificación: biblioteca de ejercicios, retos medibles, plantillas de práctica,
/// plan de sesión con ejecución (temporizador) y retos dentro de la práctica.
library;

const Map<String, String> planActivityLabels = {
  'Training': 'Entrenamiento',
  'PracticeFree': 'Práctica libre',
  'Individual': 'Ejercicio individual',
  'MeasurableChallenge': 'Práctica con retos',
};

const List<String> planActivityOrder = [
  'Training',
  'PracticeFree',
  'Individual',
  'MeasurableChallenge',
];

String planActivityLabel(String value) => planActivityLabels[value] ?? value;

const Map<String, String> drillCategoryLabels = {
  'Calentamiento': 'Calentamiento',
  'Tecnica': 'Técnica',
  'Tactica': 'Táctica',
  'Fisico': 'Físico',
  'Juego': 'Juego',
};

const List<String> drillCategoryOrder = [
  'Calentamiento',
  'Tecnica',
  'Tactica',
  'Fisico',
  'Juego',
];

String drillCategoryLabel(String value) =>
    drillCategoryLabels[value] ?? (value.isEmpty ? 'Técnica' : value);

/// Segundos como reloj: 0:45, 12:00, 1:05:30.
String formatClock(int totalSeconds) {
  final s = totalSeconds < 0 ? 0 : totalSeconds;
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final sec = s % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(sec)}' : '${two(m)}:${two(sec)}';
}

/// Texto de duración aproximada para encabezados: 20 min, 1 h 30 min.
String formatMinutesText(int totalSeconds) {
  final mins = (totalSeconds / 60).round();
  if (mins < 60) return '$mins min';
  final h = mins ~/ 60;
  final m = mins % 60;
  return m == 0 ? '$h h' : '$h h ${m.toString().padLeft(2, '0')} min';
}

/// Descripción corta de un ejercicio: "12:00 × 3 series · descanso 0:45".
String formatWorkRest({
  required int durationSeconds,
  required int restSeconds,
  required int sets,
}) {
  final parts = <String>[
    formatClock(durationSeconds),
    if (sets > 1) '$sets series',
    if (restSeconds > 0) 'descanso ${formatClock(restSeconds)}',
  ];
  return parts.join(' · ');
}

/// Tiempo total previsto de un bloque: series × (trabajo + descanso).
int itemTotalSeconds(int durationSeconds, int restSeconds, int sets) =>
    sets * (durationSeconds + restSeconds);

/// Descripción corta de un bloque del plan (ejercicio o reto).
String formatPlanItemSummary(PlanItem item) {
  if (item.isChallenge) {
    final parts = <String>[
      'Reto',
      if (item.challengeAttempts != null)
        '${item.challengeAttempts} intento${item.challengeAttempts == 1 ? '' : 's'}',
      if (item.durationSeconds > 0) formatClock(item.durationSeconds),
      if (item.restrictedPlayerIds.isNotEmpty)
        'solo ${item.restrictedPlayerIds.length} jugadora${item.restrictedPlayerIds.length == 1 ? '' : 's'}',
    ];
    return parts.join(' · ');
  }
  return '${formatWorkRest(durationSeconds: item.durationSeconds, restSeconds: item.restSeconds, sets: item.sets)} · total ${formatClock(item.totalSeconds)}';
}

class DrillItem {
  const DrillItem({
    required this.id,
    required this.name,
    required this.category,
    required this.durationSeconds,
    this.restSeconds = 0,
    this.sets = 1,
    this.repetitions,
    this.description,
    this.focus,
    this.playersNeeded,
    this.isActive = true,
  });

  final String id;
  final String name;
  final String? description;
  final String category;
  final String? focus;
  final int durationSeconds;
  final int restSeconds;
  final int sets;
  final String? repetitions;
  final int? playersNeeded;
  final bool isActive;

  int get totalSeconds => itemTotalSeconds(durationSeconds, restSeconds, sets);

  Map<String, dynamic> toRequestJson() => {
    'name': name,
    'description': description,
    'category': category,
    'focus': focus,
    'durationSeconds': durationSeconds,
    'restSeconds': restSeconds,
    'sets': sets,
    'repetitions': repetitions,
    'playersNeeded': playersNeeded,
  };

  factory DrillItem.fromJson(Map<String, dynamic> json) => DrillItem(
    id: json['id'] as String,
    name: (json['name'] as String?) ?? '',
    description: json['description'] as String?,
    category: (json['category'] as String?) ?? 'Tecnica',
    focus: json['focus'] as String?,
    durationSeconds: (json['durationSeconds'] as num?)?.toInt() ?? 600,
    restSeconds: (json['restSeconds'] as num?)?.toInt() ?? 0,
    sets: (json['sets'] as num?)?.toInt() ?? 1,
    repetitions: json['repetitions'] as String?,
    playersNeeded: (json['playersNeeded'] as num?)?.toInt(),
    isActive: json['isActive'] != false,
  );
}

/// Bloque de un plan: sirve para plantillas, para el plan de una sesión y para su ejecución.
/// [kind] es 'Exercise' (ejercicio) o 'Challenge' (reto medible dentro de la práctica).
class PlanItem {
  const PlanItem({
    this.id,
    this.drillId,
    this.kind = 'Exercise',
    this.challengeDefinitionId,
    this.challengeAttempts,
    this.restrictedPlayerIds = const [],
    required this.name,
    this.description,
    required this.durationSeconds,
    this.restSeconds = 0,
    this.sets = 1,
    this.status = 'Pending',
    this.startedAt,
    this.completedAt,
    this.elapsedSeconds,
  });

  final String? id;
  final String? drillId;
  final String kind;
  final String? challengeDefinitionId;
  final int? challengeAttempts;

  /// Jugadoras a las que aplica el reto. Vacío = todas las presentes.
  final List<String> restrictedPlayerIds;
  final String name;
  final String? description;
  final int durationSeconds;
  final int restSeconds;
  final int sets;
  final String status;
  final String? startedAt;
  final String? completedAt;
  final int? elapsedSeconds;

  bool get isChallenge => kind == 'Challenge';
  bool get isExercise => kind != 'Challenge';
  bool get isDone => status == 'Done';
  bool get isSkipped => status == 'Skipped';
  bool get isPending => !isDone && !isSkipped;
  int get totalSeconds => itemTotalSeconds(durationSeconds, restSeconds, sets);

  PlanItem copyWith({
    String? id,
    String? drillId,
    String? kind,
    String? challengeDefinitionId,
    int? challengeAttempts,
    List<String>? restrictedPlayerIds,
    String? name,
    String? description,
    int? durationSeconds,
    int? restSeconds,
    int? sets,
    String? status,
    String? startedAt,
    String? completedAt,
    int? elapsedSeconds,
    bool clearDescription = false,
    bool clearRun = false,
  }) => PlanItem(
    id: id ?? this.id,
    drillId: drillId ?? this.drillId,
    kind: kind ?? this.kind,
    challengeDefinitionId: challengeDefinitionId ?? this.challengeDefinitionId,
    challengeAttempts: challengeAttempts ?? this.challengeAttempts,
    restrictedPlayerIds: restrictedPlayerIds ?? this.restrictedPlayerIds,
    name: name ?? this.name,
    description: clearDescription ? null : (description ?? this.description),
    durationSeconds: durationSeconds ?? this.durationSeconds,
    restSeconds: restSeconds ?? this.restSeconds,
    sets: sets ?? this.sets,
    status: clearRun ? 'Pending' : (status ?? this.status),
    startedAt: clearRun ? null : (startedAt ?? this.startedAt),
    completedAt: clearRun ? null : (completedAt ?? this.completedAt),
    elapsedSeconds: clearRun ? null : (elapsedSeconds ?? this.elapsedSeconds),
  );

  factory PlanItem.fromJson(Map<String, dynamic> json) => PlanItem(
    id: json['id'] as String?,
    drillId: json['drillId'] as String?,
    kind: (json['kind'] as String?) ?? 'Exercise',
    challengeDefinitionId: json['challengeDefinitionId'] as String?,
    challengeAttempts: (json['challengeAttempts'] as num?)?.toInt(),
    restrictedPlayerIds: ((json['restrictedPlayerIds'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList(),
    name: (json['name'] as String?) ?? '',
    description: json['description'] as String?,
    durationSeconds:
        (json['durationSeconds'] as num?)?.toInt() ??
        ((json['durationMinutes'] as num?)?.toInt() ?? 10) * 60,
    restSeconds: (json['restSeconds'] as num?)?.toInt() ?? 0,
    sets: (json['sets'] as num?)?.toInt() ?? 1,
    status: (json['status'] as String?) ?? 'Pending',
    startedAt: json['startedAt'] as String?,
    completedAt: json['completedAt'] as String?,
    elapsedSeconds: (json['elapsedSeconds'] as num?)?.toInt(),
  );

  factory PlanItem.fromDrill(DrillItem drill) => PlanItem(
    drillId: drill.id,
    name: drill.name,
    description: drill.description,
    durationSeconds: drill.durationSeconds,
    restSeconds: drill.restSeconds,
    sets: drill.sets,
  );

  factory PlanItem.fromChallenge({
    required String challengeDefinitionId,
    required String name,
    String? protocol,
    int? attempts,
    int durationSeconds = 0,
  }) => PlanItem(
    kind: 'Challenge',
    challengeDefinitionId: challengeDefinitionId,
    challengeAttempts: attempts,
    name: name,
    description: protocol,
    durationSeconds: durationSeconds,
    restSeconds: 0,
    sets: 1,
  );

  Map<String, dynamic> toInputJson() => {
    'id': id,
    'drillId': drillId,
    'kind': kind,
    'challengeDefinitionId': challengeDefinitionId,
    'restrictedPlayerIds': restrictedPlayerIds,
    'name': name,
    'description': description,
    'durationSeconds': durationSeconds,
    'restSeconds': restSeconds,
    'sets': sets,
  };
}

class TrainingPlanSummary {
  const TrainingPlanSummary({
    required this.id,
    required this.name,
    required this.activity,
    required this.totalSeconds,
    required this.itemCount,
    this.challengeCount = 0,
    this.teamId,
    this.description,
    this.targetMinutes,
  });

  final String id;
  final String? teamId;
  final String name;
  final String activity;
  final String? description;
  final int? targetMinutes;
  final int totalSeconds;
  final int itemCount;
  final int challengeCount;

  int get exerciseCount =>
      itemCount - challengeCount > 0 ? itemCount - challengeCount : 0;

  String get activityLabel => planActivityLabel(activity);

  factory TrainingPlanSummary.fromJson(Map<String, dynamic> json) =>
      TrainingPlanSummary(
        id: json['id'] as String,
        teamId: json['teamId'] as String?,
        name: (json['name'] as String?) ?? '',
        activity: (json['activity'] as String?) ?? 'Training',
        description: json['description'] as String?,
        targetMinutes: (json['targetMinutes'] as num?)?.toInt(),
        totalSeconds: (json['totalSeconds'] as num?)?.toInt() ?? 0,
        itemCount: (json['itemCount'] as num?)?.toInt() ?? 0,
        challengeCount: (json['challengeCount'] as num?)?.toInt() ?? 0,
      );
}

class TrainingPlanData {
  const TrainingPlanData({
    required this.id,
    required this.name,
    required this.activity,
    required this.items,
    this.teamId,
    this.description,
    this.targetMinutes,
  });

  final String id;
  final String? teamId;
  final String name;
  final String activity;
  final String? description;
  final int? targetMinutes;
  final List<PlanItem> items;

  factory TrainingPlanData.fromJson(Map<String, dynamic> json) =>
      TrainingPlanData(
        id: json['id'] as String,
        teamId: json['teamId'] as String?,
        name: (json['name'] as String?) ?? '',
        activity: (json['activity'] as String?) ?? 'Training',
        description: json['description'] as String?,
        targetMinutes: (json['targetMinutes'] as num?)?.toInt(),
        items: ((json['items'] as List?) ?? const [])
            .map((e) => PlanItem.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );
}

class SessionPlanData {
  const SessionPlanData({
    required this.sessionId,
    required this.totalSeconds,
    required this.items,
  });

  final String sessionId;
  final int totalSeconds;
  final List<PlanItem> items;

  factory SessionPlanData.fromJson(Map<String, dynamic> json) =>
      SessionPlanData(
        sessionId: (json['sessionId'] as String?) ?? '',
        totalSeconds: (json['totalSeconds'] as num?)?.toInt() ?? 0,
        items: ((json['items'] as List?) ?? const [])
            .map((e) => PlanItem.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );
}
