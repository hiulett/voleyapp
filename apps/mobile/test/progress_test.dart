import 'package:flutter_test/flutter_test.dart';
import 'package:voley_app/core/models/progress_models.dart';
import 'package:voley_app/features/progress/progress_series.dart';

void main() {
  group('Series de gráficas', () {
    test(
      'construye la serie por periodo con intentos y null cuando no hay datos',
      () {
        final periods = [
          StatsPeriod.fromJson({
            'periodKey': '2026-12-28',
            'periodStart': '2026-12-28',
            'sessions': 1,
            'indicators': {
              'serveQuality': {'value': 2.5, 'attempts': 4},
              'receptionAverage': {'value': null, 'attempts': 0},
            },
          }),
          StatsPeriod.fromJson({
            'periodKey': '2027-01-04',
            'periodStart': '2027-01-04',
            'sessions': 2,
            'indicators': {
              'serveQuality': {'value': 3.0, 'attempts': 6},
            },
          }),
        ];

        final series = buildIndicatorSeries(periods, 'serveQuality');

        expect(series.length, 2);
        expect(series[0].label, '28/12');
        expect(series[0].value, 2.5);
        expect(series[0].attempts, 4);
        expect(series[1].label, '04/01');
        expect(series[1].value, 3.0);
        expect(seriesHasData(series), isTrue);
      },
    );

    test('indicador sin intentos queda como «Sin datos» (nunca 0)', () {
      final periods = [
        StatsPeriod.fromJson({
          'periodKey': 'w',
          'periodStart': '2026-12-28',
          'indicators': {
            'defenseEffectiveness': {'value': null, 'attempts': 0},
          },
        }),
      ];

      final series = buildIndicatorSeries(periods, 'defenseEffectiveness');

      expect(series.single.hasData, isFalse);
      expect(series.single.attempts, 0);
      expect(seriesHasData(series), isFalse);
    });

    test('resumen total: valor con n o «Sin datos»', () {
      final total = StatsPeriod.fromJson({
        'periodKey': 'total',
        'periodStart': '2026-12-01',
        'indicators': {
          'attackEfficiency': {'value': 0.25, 'attempts': 4},
          'serveQuality': {'value': null, 'attempts': 0},
        },
      });

      expect(seriesSummary(total, 'attackEfficiency'), '0.25 · n=4');
      expect(seriesSummary(total, 'serveQuality'), 'Sin datos');
      expect(seriesSummary(total, 'inexistente'), 'Sin datos');
    });
  });

  group('Modelos de progreso', () {
    test('GoalItem: etiqueta del indicador y estado efectivo', () {
      final achieved = GoalItem.fromJson({
        'id': 'g1',
        'metricCode': 'reception_avg',
        'direction': 'HigherBetter',
        'baselineValue': 2,
        'targetValue': 3,
        'startDate': '2027-01-01',
        'dueDate': '2027-02-01',
        'status': 'Active',
        'effectiveStatus': 'Achieved',
        'currentValue': 3.1,
        'progressPercent': 100,
        'achieved': true,
        'hasData': true,
      });
      expect(achieved.metricLabel, 'Promedio de recepción');
      expect(achieved.statusLabel, 'Lograda');
      expect(achieved.isActive, isFalse);

      final noData = GoalItem.fromJson({
        'id': 'g2',
        'metricCode': 'attack_efficiency',
        'direction': 'HigherBetter',
        'baselineValue': 0.2,
        'targetValue': 0.5,
        'startDate': '2027-01-01',
        'dueDate': '2027-02-01',
        'status': 'Active',
        'effectiveStatus': 'Active',
        'currentValue': null,
        'progressPercent': null,
        'achieved': false,
        'hasData': false,
      });
      expect(noData.hasData, isFalse);
      expect(noData.progressPercent, isNull);
      expect(noData.statusLabel, 'Activa');
      expect(noData.isActive, isTrue);
    });

    test('Notificación y sugerencia de jugadora de la semana se parsean', () {
      final notification = NotificationItem.fromJson({
        'id': 'n1',
        'type': 'badge_awarded',
        'title': '¡Nueva insignia!',
        'body': 'Ganó la insignia',
        'createdAt': '2027-01-01T00:00:00Z',
        'readAt': null,
      });
      expect(notification.isUnread, isTrue);
      expect(
        notification.copyWith(readAt: '2027-01-02T00:00:00Z').isUnread,
        isFalse,
      );

      final suggestion = PotwSuggestionItem.fromJson({
        'playerId': 'p1',
        'fullName': 'Ana',
        'jerseyNumber': 7,
        'score': 0.75,
        'improvement': 0,
        'attendancePct': 100,
        'attitudeAvg': 5,
        'sessionsInWeek': 1,
        'rationale': 'actitud 5.0/5',
      });
      expect(suggestion.score, 0.75);
      expect(suggestion.attendancePct, 100);
      expect(suggestion.attitudeAvg, 5);
      expect(suggestion.rationale, isNotEmpty);
    });
  });
}
