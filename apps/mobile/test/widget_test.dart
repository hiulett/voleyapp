import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voley_app/app/app.dart';

void main() {
  testWidgets(
    'la pantalla inicial muestra VoleyApp y el estado de fundaciones',
    (tester) async {
      await tester.pumpWidget(const ProviderScope(child: VoleyApp()));
      await tester.pumpAndSettle();

      expect(find.text('VoleyApp'), findsOneWidget);
      expect(find.text('Fundaciones listas'), findsOneWidget);
      expect(find.text('Iniciar sesión'), findsOneWidget);
    },
  );
}
