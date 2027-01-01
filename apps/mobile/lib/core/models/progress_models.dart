/// Modelos de progreso (metas de jugadora, insignias, jugadora de la semana, notificaciones y estadísticas).
library;

double? _d(dynamic v) => v == null ? null : (v as num).toDouble();

class IndicatorPoint {
  const IndicatorPoint(this.value, this.attempts);
  final double? value;
  final int attempts;

  bool get hasData => value != null;

  String get display {
    final v = value;
    if (v == null) return 'Sin datos';
    return '${v.toStringAsFixed(2)} · n=$attempts';
  }
}

/// Indicadores que devuelve el servidor en `total.indicators` y `periods[].indicators`.
const Map<String, String> indicatorLabels = {
  'serveQuality': 'Calidad de saque',
  'serveAcesPct': 'Puntos directos de saque (%)',
  'serveErrorPct': 'Error de saque (%)',
  'receptionAverage': 'Promedio de recepción',
  'receptionPerfectPct': 'Recepción perfecta (%)',
  'attackEfficiency': 'Eficiencia de ataque',
  'defenseEffectiveness': 'Efectividad de defensa (%)',
};

/// Indicadores disponibles para crear una meta de jugadora (código del API → etiqueta).
const Map<String, String> goalMetricLabels = {
  'serve_quality': 'Calidad de saque',
  'serve_aces_pct': 'Puntos directos de saque (%)',
  'serve_error_pct': 'Error de saque (%)',
  'reception_avg': 'Promedio de recepción',
  'reception_perfect_pct': 'Recepción perfecta (%)',
  'attack_efficiency': 'Eficiencia de ataque',
  'defense_effectiveness': 'Efectividad de defensa (%)',
  'attendance_pct': 'Asistencia (%)',
};

class StatsPeriod {
  const StatsPeriod({
    required this.periodKey,
    required this.periodStart,
    required this.sessions,
    required this.indicators,
  });

  final String periodKey;
  final String periodStart;
  final int sessions;
  final Map<String, IndicatorPoint> indicators;

  factory StatsPeriod.fromJson(Map<String, dynamic> json) {
    final rawIndicators = (json['indicators'] as Map?) ?? const {};
    final indicators = <String, IndicatorPoint>{};
    rawIndicators.forEach((key, value) {
      final m = Map<String, dynamic>.from((value as Map?) ?? const {});
      indicators[key.toString()] = IndicatorPoint(
        _d(m['value']),
        (m['attempts'] as num?)?.toInt() ?? 0,
      );
    });
    return StatsPeriod(
      periodKey: (json['periodKey'] as String?) ?? '',
      periodStart: (json['periodStart'] as String?) ?? '',
      sessions: (json['sessions'] as num?)?.toInt() ?? 0,
      indicators: indicators,
    );
  }
}

class PlayerStatsResult {
  const PlayerStatsResult({
    required this.sessionType,
    required this.total,
    required this.periods,
  });

  final String sessionType;
  final StatsPeriod total;
  final List<StatsPeriod> periods;

  factory PlayerStatsResult.fromJson(
    Map<String, dynamic> json,
    String sessionType,
  ) => PlayerStatsResult(
    sessionType: sessionType,
    total: StatsPeriod.fromJson(
      Map<String, dynamic>.from((json['total'] as Map?) ?? const {}),
    ),
    periods: ((json['periods'] as List?) ?? const [])
        .map((e) => StatsPeriod.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList(),
  );
}

class GoalItem {
  const GoalItem({
    required this.id,
    required this.metricCode,
    required this.direction,
    required this.baselineValue,
    required this.targetValue,
    required this.startDate,
    required this.dueDate,
    required this.effectiveStatus,
    required this.achieved,
    required this.hasData,
    this.currentValue,
    this.progressPercent,
    this.notes,
  });

  final String id;
  final String metricCode;
  final String direction;
  final double baselineValue;
  final double targetValue;
  final String startDate;
  final String dueDate;
  final String effectiveStatus;
  final double? currentValue;
  final double? progressPercent;
  final bool achieved;
  final bool hasData;
  final String? notes;

  String get metricLabel =>
      goalMetricLabels[metricCode] ?? metricCode.replaceAll('_', ' ');

  String get statusLabel => switch (effectiveStatus) {
    'Achieved' => 'Lograda',
    'Missed' => 'Vencida',
    'Cancelled' => 'Cancelada',
    _ => 'Activa',
  };

  bool get isActive => effectiveStatus == 'Active';

  factory GoalItem.fromJson(Map<String, dynamic> json) => GoalItem(
    id: json['id'] as String,
    metricCode: json['metricCode'] as String,
    direction: (json['direction'] as String?) ?? 'HigherBetter',
    baselineValue: _d(json['baselineValue']) ?? 0,
    targetValue: _d(json['targetValue']) ?? 0,
    startDate: (json['startDate'] as String?) ?? '',
    dueDate: (json['dueDate'] as String?) ?? '',
    effectiveStatus: (json['effectiveStatus'] as String?) ?? 'Active',
    currentValue: _d(json['currentValue']),
    progressPercent: _d(json['progressPercent']),
    achieved: json['achieved'] == true,
    hasData: json['hasData'] == true,
    notes: json['notes'] as String?,
  );
}

class BadgeDefinitionItem {
  const BadgeDefinitionItem({
    required this.id,
    required this.code,
    required this.name,
    required this.description,
    required this.icon,
    required this.ruleType,
    required this.isSystem,
    required this.isActive,
  });

  final String id;
  final String code;
  final String name;
  final String description;
  final String icon;
  final String ruleType;
  final bool isSystem;
  final bool isActive;

  bool get isManual => ruleType == 'Manual';

  factory BadgeDefinitionItem.fromJson(Map<String, dynamic> json) =>
      BadgeDefinitionItem(
        id: json['id'] as String,
        code: (json['code'] as String?) ?? '',
        name: (json['name'] as String?) ?? '',
        description: (json['description'] as String?) ?? '',
        icon: (json['icon'] as String?) ?? '',
        ruleType: (json['ruleType'] as String?) ?? '',
        isSystem: json['isSystem'] == true,
        isActive: json['isActive'] != false,
      );
}

class PlayerBadgeItem {
  const PlayerBadgeItem({
    required this.id,
    required this.badgeDefinitionId,
    required this.code,
    required this.name,
    required this.description,
    required this.icon,
    required this.awardedAt,
    required this.reason,
    required this.awardedManually,
  });

  final String id;
  final String badgeDefinitionId;
  final String code;
  final String name;
  final String description;
  final String icon;
  final String awardedAt;
  final String reason;
  final bool awardedManually;

  factory PlayerBadgeItem.fromJson(Map<String, dynamic> json) =>
      PlayerBadgeItem(
        id: json['id'] as String,
        badgeDefinitionId: json['badgeDefinitionId'] as String,
        code: (json['code'] as String?) ?? '',
        name: (json['name'] as String?) ?? '',
        description: (json['description'] as String?) ?? '',
        icon: (json['icon'] as String?) ?? '',
        awardedAt: (json['awardedAt'] as String?) ?? '',
        reason: (json['reason'] as String?) ?? '',
        awardedManually: json['awardedManually'] == true,
      );
}

class PotwSuggestionItem {
  const PotwSuggestionItem({
    required this.playerId,
    required this.fullName,
    required this.score,
    required this.improvement,
    required this.sessionsInWeek,
    required this.rationale,
    this.jerseyNumber,
    this.attendancePct,
    this.attitudeAvg,
  });

  final String playerId;
  final String fullName;
  final int? jerseyNumber;
  final double score;
  final double improvement;
  final double? attendancePct;
  final double? attitudeAvg;
  final int sessionsInWeek;
  final String rationale;

  factory PotwSuggestionItem.fromJson(Map<String, dynamic> json) =>
      PotwSuggestionItem(
        playerId: json['playerId'] as String,
        fullName: (json['fullName'] as String?) ?? '',
        jerseyNumber: (json['jerseyNumber'] as num?)?.toInt(),
        score: _d(json['score']) ?? 0,
        improvement: _d(json['improvement']) ?? 0,
        attendancePct: _d(json['attendancePct']),
        attitudeAvg: _d(json['attitudeAvg']),
        sessionsInWeek: (json['sessionsInWeek'] as num?)?.toInt() ?? 0,
        rationale: (json['rationale'] as String?) ?? '',
      );
}

class PotwItem {
  const PotwItem({
    required this.id,
    required this.teamId,
    required this.weekStart,
    required this.playerId,
    required this.playerName,
    required this.reason,
    required this.publishedAt,
  });

  final String id;
  final String teamId;
  final String weekStart;
  final String playerId;
  final String playerName;
  final String reason;
  final String publishedAt;

  factory PotwItem.fromJson(Map<String, dynamic> json) => PotwItem(
    id: json['id'] as String,
    teamId: json['teamId'] as String,
    weekStart: (json['weekStart'] as String?) ?? '',
    playerId: json['playerId'] as String,
    playerName: (json['playerName'] as String?) ?? '',
    reason: (json['reason'] as String?) ?? '',
    publishedAt: (json['publishedAt'] as String?) ?? '',
  );
}

class PotwHistoryItem {
  const PotwHistoryItem({
    required this.playerId,
    required this.fullName,
    required this.timesSelected,
    this.lastWeekStart,
  });

  final String playerId;
  final String fullName;
  final int timesSelected;
  final String? lastWeekStart;

  factory PotwHistoryItem.fromJson(Map<String, dynamic> json) =>
      PotwHistoryItem(
        playerId: json['playerId'] as String,
        fullName: (json['fullName'] as String?) ?? '',
        timesSelected: (json['timesSelected'] as num?)?.toInt() ?? 0,
        lastWeekStart: json['lastWeekStart'] as String?,
      );
}

class NotificationItem {
  const NotificationItem({
    required this.id,
    required this.type,
    required this.title,
    required this.body,
    required this.createdAt,
    this.readAt,
  });

  final String id;
  final String type;
  final String title;
  final String body;
  final String createdAt;
  final String? readAt;

  bool get isUnread => readAt == null;

  NotificationItem copyWith({String? readAt}) => NotificationItem(
    id: id,
    type: type,
    title: title,
    body: body,
    createdAt: createdAt,
    readAt: readAt ?? this.readAt,
  );

  factory NotificationItem.fromJson(Map<String, dynamic> json) =>
      NotificationItem(
        id: json['id'] as String,
        type: (json['type'] as String?) ?? '',
        title: (json['title'] as String?) ?? '',
        body: (json['body'] as String?) ?? '',
        createdAt: (json['createdAt'] as String?) ?? '',
        readAt: json['readAt'] as String?,
      );
}

/// Estadísticas de asistencia de una jugadora (incluye tardanzas y ausencias).
class PlayerAttendanceStats {
  const PlayerAttendanceStats({
    required this.attendancePct,
    required this.present,
    required this.late,
    required this.absent,
    required this.excused,
    required this.calledUp,
  });

  final double? attendancePct;
  final int present;
  final int late;
  final int absent;
  final int excused;
  final int calledUp;

  String get pctLabel {
    final pct = attendancePct;
    if (pct == null) return 'Sin datos';
    return '${pct.toStringAsFixed(1)} %';
  }

  factory PlayerAttendanceStats.fromJson(Map<String, dynamic> json) =>
      PlayerAttendanceStats(
        attendancePct: (json['attendancePct'] as num?)?.toDouble(),
        present: (json['present'] as num?)?.toInt() ?? 0,
        late: (json['late'] as num?)?.toInt() ?? 0,
        absent: (json['absent'] as num?)?.toInt() ?? 0,
        excused: (json['excused'] as num?)?.toInt() ?? 0,
        calledUp: (json['calledUp'] as num?)?.toInt() ?? 0,
      );
}
