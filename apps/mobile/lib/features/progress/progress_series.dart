import '../../core/models/progress_models.dart';

/// Punto de una serie para graficar: una barra por periodo con su valor (o null) y sus intentos (n).
class ChartPoint {
  const ChartPoint(this.label, this.value, this.attempts);
  final String label;
  final double? value;
  final int attempts;

  bool get hasData => value != null;
}

/// Serie de un indicador por periodo (semana/mes) tal como la devuelve el servidor.
/// Los periodos sin intentos quedan con value null para mostrar «Sin datos», nunca 0.
List<ChartPoint> buildIndicatorSeries(
  List<StatsPeriod> periods,
  String indicatorKey,
) {
  return periods.map((period) {
    final point = period.indicators[indicatorKey];
    return ChartPoint(
      _shortLabel(period.periodStart, period.periodKey),
      point?.value,
      point?.attempts ?? 0,
    );
  }).toList();
}

String _shortLabel(String periodStart, String fallback) {
  if (periodStart.length >= 10) {
    return '${periodStart.substring(8, 10)}/${periodStart.substring(5, 7)}';
  }
  return fallback;
}

/// Indica si hay al menos un periodo con datos para el indicador.
bool seriesHasData(List<ChartPoint> series) => series.any((p) => p.hasData);

/// Texto de resumen de la serie: valor total con intentos o «Sin datos».
String seriesSummary(StatsPeriod total, String indicatorKey) {
  final point = total.indicators[indicatorKey];
  if (point == null || !point.hasData) return 'Sin datos';
  return '${point.value!.toStringAsFixed(2)} · n=${point.attempts}';
}
