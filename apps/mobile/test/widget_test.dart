import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voley_app/app/app.dart';
import 'package:voley_app/core/auth/auth_controller.dart';
import 'package:voley_app/features/auth/presentation/login_screen.dart';

/// Controlador de autenticación falso para probar la interfaz sin red ni base local.
class _FakeAuthController extends StateNotifier<AuthState>
    implements AuthController {
  _FakeAuthController()
    : super(const AuthState(status: AuthStatus.unauthenticated));

  String? lastEmail;

  @override
  Future<void> restore() async {}

  @override
  Future<bool> login(String email, String password) async {
    lastEmail = email;
    state = const AuthState(
      status: AuthStatus.unauthenticated,
      error: 'Credenciales inválidas (simulado).',
    );
    return false;
  }

  @override
  Future<void> logout() async {}
}

void main() {
  testWidgets(
    'el formulario de acceso valida campos y envía las credenciales',
    (tester) async {
      String? submittedEmail;
      String? submittedPassword;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LoginForm(
              loading: false,
              onSubmit: (email, password) async {
                submittedEmail = email;
                submittedPassword = password;
              },
            ),
          ),
        ),
      );

      expect(find.text('Entrar'), findsOneWidget);

      // Sin datos: muestra validación local y no envía nada.
      await tester.tap(find.byKey(const Key('login_submit')));
      await tester.pump();
      expect(find.text('Escribe tu correo y contraseña.'), findsOneWidget);
      expect(submittedEmail, isNull);

      // Con datos: llama al callback con lo escrito.
      await tester.enterText(
        find.byKey(const Key('login_email')),
        'coach@voleyapp.local',
      );
      await tester.enterText(
        find.byKey(const Key('login_password')),
        'secreta-123',
      );
      await tester.tap(find.byKey(const Key('login_submit')));
      await tester.pump();
      expect(submittedEmail, 'coach@voleyapp.local');
      expect(submittedPassword, 'secreta-123');
    },
  );

  testWidgets('la app arranca en la pantalla de acceso cuando no hay sesión', (
    tester,
  ) async {
    final fake = _FakeAuthController();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [authControllerProvider.overrideWith((ref) => fake)],
        child: const VoleyApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('VoleyApp'), findsOneWidget);
    expect(find.text('CANCHA · OFFLINE-FIRST'), findsOneWidget);
    expect(find.text('Entrar'), findsOneWidget);
  });

  testWidgets('muestra el error cuando el inicio de sesión falla', (
    tester,
  ) async {
    final fake = _FakeAuthController();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [authControllerProvider.overrideWith((ref) => fake)],
        child: const VoleyApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('login_email')),
      'coach@voleyapp.local',
    );
    await tester.enterText(
      find.byKey(const Key('login_password')),
      'mala-clave',
    );
    await tester.tap(find.byKey(const Key('login_submit')));
    await tester.pumpAndSettle();

    expect(fake.lastEmail, 'coach@voleyapp.local');
    expect(find.text('Credenciales inválidas (simulado).'), findsOneWidget);
  });
}
