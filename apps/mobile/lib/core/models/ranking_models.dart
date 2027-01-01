/// Modelos del ranking y percentiles del equipo.
library;

const List<String> rankingMetricOrder = [
  'serveQuality',
  'serveAces',
  'receptionAvg',
  'receptionPerfect',
  'attackEfficiency',
  'defenseEffectiveness',
  'attendance',
];

const Map<String, String> rankingMetricShortLabels = {
  'serveQuality': 'Saque',
  'serveAces': 'Aces %',
  'receptionAvg': 'Recepción',
  'receptionPerfect': 'Recep. %',
  'attackEfficiency': 'Ataque',
  'defenseEffectiveness': 'Defensa',
  'attendance': 'Asistencia',
};

const Map<String, String> rankingMetricLongLabels = {
  'serveQuality': 'Calidad de saque',
  'serveAces': 'Puntos directos de saque (%)',
  'receptionAvg': 'Promedio de recepción',
  'receptionPerfect': 'Recepción perfecta (%)',
  'attackEfficiency': 'Eficiencia de ataque',
  'defenseEffectiveness': 'Efectividad de defensa (%)',
  'attendance': 'Asistencia (%)',
};

String formatRankingValue(String metric, double? value) {
  if (value == null) return 'Sin datos';
  switch (metric) {
    case 'attackEfficiency':
      return value.toStringAsFixed(3);
    case 'serveAces':
    case 'receptionPerfect':
    case 'defenseEffectiveness':
    case 'attendance':
      return '${value.toStringAsFixed(1)} %';
    case 'serveQuality':
    case 'receptionAvg':
    default:
      return value.toStringAsFixed(2);
  }
}

String formatRankingDelta(String metric, double? delta) {
  if (delta == null) return '—';
  final sign = delta > 0 ? '+' : '';
  final digits = metric == 'attackEfficiency'
      ? 3
      : (metric == 'serveQuality' || metric == 'receptionAvg' ? 2 : 1);
  final unit =
      metric == 'serveAces' ||
          metric == 'receptionPerfect' ||
          metric == 'defenseEffectiveness' ||
          metric == 'attendance'
      ? ' pp'
      : '';
  return '$sign${delta.toStringAsFixed(digits)}$unit';
}

class RankingMetric {
  const RankingMetric({this.value, this.rank, this.delta});

  final double? value;
  final int? rank;
  final double? delta;

  factory RankingMetric.fromJson(Map<String, dynamic> json) => RankingMetric(
    value: (json['value'] as num?)?.toDouble(),
    rank: (json['rank'] as num?)?.toInt(),
    delta: (json['delta'] as num?)?.toDouble(),
  );
}

class RankingPlayerData {
  const RankingPlayerData({
    required this.playerId,
    required this.fullName,
    required this.actions,
    required this.metrics,
    this.jerseyNumber,
  });

  final String playerId;
  final String fullName;
  final int? jerseyNumber;
  final int actions;
  final Map<String, RankingMetric> metrics;

  factory RankingPlayerData.fromJson(Map<String, dynamic> json) {
    final rawMetrics = Map<String, dynamic>.from(
      (json['metrics'] as Map?) ?? const {},
    );
    return RankingPlayerData(
      playerId: json['playerId'] as String,
      fullName: (json['fullName'] as String?) ?? '',
      jerseyNumber: (json['jerseyNumber'] as num?)?.toInt(),
      actions: (json['actions'] as num?)?.toInt() ?? 0,
      metrics: {
        for (final entry in rawMetrics.entries)
          entry.key: RankingMetric.fromJson(
            Map<String, dynamic>.from(entry.value as Map),
          ),
      },
    );
  }
}

class TeamRankingData {
  const TeamRankingData({
    required this.teamId,
    required this.playersWithData,
    required this.teamAverage,
    required this.players,
  });

  final String teamId;
  final int playersWithData;
  final Map<String, double?> teamAverage;
  final List<RankingPlayerData> players;

  factory TeamRankingData.fromJson(Map<String, dynamic> json) {
    final rawAvg = Map<String, dynamic>.from(
      (json['teamAverage'] as Map?) ?? const {},
    );
    return TeamRankingData(
      teamId: (json['teamId'] as String?) ?? '',
      playersWithData: (json['playersWithData'] as num?)?.toInt() ?? 0,
      teamAverage: {
        for (final entry in rawAvg.entries)
          entry.key: (entry.value as num?)?.toDouble(),
      },
      players: ((json['players'] as List?) ?? const [])
          .map(
            (e) =>
                RankingPlayerData.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .toList(),
    );
  }
}
