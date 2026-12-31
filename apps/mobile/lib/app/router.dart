import 'package:go_router/go_router.dart';
import 'package:voley_app/features/home/presentation/home_screen.dart';

/// Ruteo de la app. En la Fase 1 se añaden redirecciones por sesión y rol/contexto activo.
final GoRouter appRouter = GoRouter(
  initialLocation: '/',
  routes: [
    GoRoute(
      path: '/',
      name: 'home',
      builder: (context, state) => const HomeScreen(),
    ),
  ],
);
