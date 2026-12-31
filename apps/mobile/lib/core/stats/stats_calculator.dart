/// Indicadores de la sección 5.3 del requerimiento (mismas fórmulas que el servidor).
/// Si no hay intentos, el valor es null: la interfaz muestra «Sin datos», nunca 0.
library;

class IndicatorValue {
  const IndicatorValue(this.value, this.attempts);
  final double? value;
  final int attempts;

  String get display {
    final v = value;
    if (v == null) return 'Sin datos';
    return '${v.toStringAsFixed(1)} · n=$attempts';
  }
}

class ActionAggregate {
  ActionAggregate();

  int serveCount = 0;
  int serveRatingSum = 0;
  int serveAces = 0;
  int serveErrors = 0;
  int receptionCount = 0;
  int receptionRatingSum = 0;
  int receptionPerfect = 0;
  int attackAttempts = 0;
  int attackPoints = 0;
  int attackErrors = 0;
  int setAttempts = 0;
  int blockAttempts = 0;
  int defenseAttempts = 0;
  int defenseDigs = 0;

  int get totalActions =>
      serveCount +
      receptionCount +
      attackAttempts +
      setAttempts +
      blockAttempts +
      defenseAttempts;

  void add(String fundamental, int rating) {
    switch (fundamental) {
      case 'Serve':
        serveCount++;
        serveRatingSum += rating;
        if (rating == 4) serveAces++;
        if (rating == 0) serveErrors++;
      case 'Reception':
        receptionCount++;
        receptionRatingSum += rating;
        if (rating == 3) receptionPerfect++;
      case 'Attack':
        attackAttempts++;
        if (rating == 2) attackPoints++;
        if (rating == 0) attackErrors++;
      case 'Set':
        setAttempts++;
      case 'Block':
        blockAttempts++;
      case 'Defense':
        defenseAttempts++;
        if (rating == 1) defenseDigs++;
    }
  }

  factory ActionAggregate.fromActions(Iterable<(String, int)> actions) {
    final aggregate = ActionAggregate();
    for (final (fundamental, rating) in actions) {
      aggregate.add(fundamental, rating);
    }
    return aggregate;
  }
}

class StatIndicators {
  const StatIndicators({
    required this.serveQuality,
    required this.serveAcesPct,
    required this.serveErrorPct,
    required this.receptionAverage,
    required this.receptionPerfectPct,
    required this.attackEfficiency,
    required this.defenseEffectiveness,
  });

  final IndicatorValue serveQuality;
  final IndicatorValue serveAcesPct;
  final IndicatorValue serveErrorPct;
  final IndicatorValue receptionAverage;
  final IndicatorValue receptionPerfectPct;
  final IndicatorValue attackEfficiency;
  final IndicatorValue defenseEffectiveness;

  static double? _ratio(num numerator, int denominator) =>
      denominator == 0 ? null : numerator / denominator;

  factory StatIndicators.compute(ActionAggregate c) => StatIndicators(
    serveQuality: IndicatorValue(
      _ratio(c.serveRatingSum, c.serveCount),
      c.serveCount,
    ),
    serveAcesPct: IndicatorValue(
      c.serveCount == 0 ? null : c.serveAces / c.serveCount * 100,
      c.serveCount,
    ),
    serveErrorPct: IndicatorValue(
      c.serveCount == 0 ? null : c.serveErrors / c.serveCount * 100,
      c.serveCount,
    ),
    receptionAverage: IndicatorValue(
      _ratio(c.receptionRatingSum, c.receptionCount),
      c.receptionCount,
    ),
    receptionPerfectPct: IndicatorValue(
      c.receptionCount == 0
          ? null
          : c.receptionPerfect / c.receptionCount * 100,
      c.receptionCount,
    ),
    attackEfficiency: IndicatorValue(
      c.attackAttempts == 0
          ? null
          : (c.attackPoints - c.attackErrors) / c.attackAttempts,
      c.attackAttempts,
    ),
    defenseEffectiveness: IndicatorValue(
      c.defenseAttempts == 0 ? null : c.defenseDigs / c.defenseAttempts * 100,
      c.defenseAttempts,
    ),
  );
}

class FundamentalOption {
  const FundamentalOption(
    this.fundamental,
    this.label,
    this.iconCode,
    this.outcomes,
  );
  final String fundamental;
  final String label;
  final String iconCode;
  final List<OutcomeOption> outcomes;
}

class OutcomeOption {
  const OutcomeOption(this.rating, this.label);
  final int rating;
  final String label;
}

/// Catálogo de fundamentos con las etiquetas de calificación del requerimiento §5.2.
const List<FundamentalOption> fundamentalCatalog = [
  FundamentalOption('Serve', 'Saque', 'serve', [
    OutcomeOption(4, 'Punto directo'),
    OutcomeOption(3, 'Rival recibe mal'),
    OutcomeOption(2, 'Rival recibe bien'),
    OutcomeOption(1, 'Rival recibe perfecto'),
    OutcomeOption(0, 'Error'),
  ]),
  FundamentalOption('Reception', 'Recepción', 'reception', [
    OutcomeOption(3, 'Perfecta'),
    OutcomeOption(2, 'Aceptable'),
    OutcomeOption(1, 'Mala'),
    OutcomeOption(0, 'Error'),
  ]),
  FundamentalOption('Attack', 'Ataque', 'attack', [
    OutcomeOption(2, 'Punto'),
    OutcomeOption(1, 'Sigue en juego'),
    OutcomeOption(0, 'Error / bloqueada'),
  ]),
  FundamentalOption('Set', 'Colocación', 'set', [
    OutcomeOption(2, 'Asistencia'),
    OutcomeOption(1, 'Sigue en juego'),
    OutcomeOption(0, 'Falta'),
  ]),
  FundamentalOption('Block', 'Bloqueo', 'block', [
    OutcomeOption(2, 'Punto'),
    OutcomeOption(1, 'Toque'),
    OutcomeOption(0, 'Error'),
  ]),
  FundamentalOption('Defense', 'Defensa', 'defense', [
    OutcomeOption(1, 'Levantada'),
    OutcomeOption(0, 'No levantada'),
  ]),
];

FundamentalOption fundamentalByCode(String code) =>
    fundamentalCatalog.firstWhere((f) => f.fundamental == code);

const Map<String, String> attendanceLabels = {
  'Present': 'Presente',
  'Late': 'Tarde',
  'Absent': 'Ausente',
  'Excused': 'Con excusa',
};
