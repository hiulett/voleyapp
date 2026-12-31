import 'package:flutter_test/flutter_test.dart';
import 'package:voley_app/core/stats/stats_calculator.dart';

void main() {
  group('StatsCalculator (mismas fórmulas que el servidor)', () {
    test(
      'sin intentos deja los indicadores en null (la interfaz muestra «Sin datos»)',
      () {
        final indicators = StatIndicators.compute(ActionAggregate());

        expect(indicators.serveQuality.value, isNull);
        expect(indicators.serveAcesPct.value, isNull);
        expect(indicators.serveErrorPct.value, isNull);
        expect(indicators.receptionAverage.value, isNull);
        expect(indicators.receptionPerfectPct.value, isNull);
        expect(indicators.attackEfficiency.value, isNull);
        expect(indicators.defenseEffectiveness.value, isNull);
        expect(indicators.serveQuality.attempts, 0);
        expect(indicators.attackEfficiency.display, 'Sin datos');
      },
    );

    test(
      'saque, recepción, ataque y defensa coinciden con el requerimiento 5.3',
      () {
        final actions = <(String, int)>[
          ('Serve', 4),
          ('Serve', 2),
          ('Serve', 0),
          ('Serve', 4),
          ('Reception', 3),
          ('Reception', 2),
          ('Reception', 1),
          ('Attack', 2),
          ('Attack', 2),
          ('Attack', 0),
          ('Attack', 1),
          ('Defense', 1),
          ('Defense', 1),
          ('Defense', 1),
          ('Defense', 0),
        ];
        final indicators = StatIndicators.compute(
          ActionAggregate.fromActions(actions),
        );

        expect(
          indicators.serveQuality.value,
          closeTo(2.5, 0.0001),
        ); // (4+2+0+4)/4
        expect(indicators.serveAcesPct.value, closeTo(50, 0.0001)); // 2/4*100
        expect(indicators.serveErrorPct.value, closeTo(25, 0.0001)); // 1/4*100
        expect(
          indicators.receptionAverage.value,
          closeTo(2, 0.0001),
        ); // (3+2+1)/3
        expect(
          indicators.receptionPerfectPct.value,
          closeTo(33.3333, 0.001),
        ); // 1/3*100
        expect(
          indicators.attackEfficiency.value,
          closeTo(0.25, 0.0001),
        ); // (2-1)/4
        expect(
          indicators.defenseEffectiveness.value,
          closeTo(75, 0.0001),
        ); // 3/4*100
        expect(indicators.serveQuality.attempts, 4);
        expect(indicators.attackEfficiency.attempts, 4);
      },
    );

    test(
      'las acciones anuladas no se incluyen (se filtran antes de agregar)',
      () {
        final actions = <(String, int)>[('Serve', 4), ('Serve', 0)];
        // El llamador solo pasa acciones no anuladas; aquí comprobamos el agregado de una sola acción.
        final indicators = StatIndicators.compute(
          ActionAggregate.fromActions([actions.first]),
        );

        expect(indicators.serveQuality.value, closeTo(4, 0.0001));
        expect(indicators.serveQuality.attempts, 1);
        expect(indicators.attackEfficiency.value, isNull);
      },
    );

    test('el catálogo de fundamentos tiene las escalas del requerimiento', () {
      double? maxOf(String fundamental) {
        final option = fundamentalCatalog.firstWhere(
          (f) => f.fundamental == fundamental,
        );
        return option.outcomes
            .map((o) => o.rating)
            .reduce((a, b) => a > b ? a : b)
            .toDouble();
      }

      expect(maxOf('Serve'), 4);
      expect(maxOf('Reception'), 3);
      expect(maxOf('Attack'), 2);
      expect(maxOf('Set'), 2);
      expect(maxOf('Block'), 2);
      expect(maxOf('Defense'), 1);
      expect(fundamentalByCode('Defense').outcomes.length, 2);
    });
  });
}
