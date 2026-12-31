import 'package:flutter/material.dart';
import 'package:voley_app/app/theme.dart';
import 'package:voley_app/core/config/app_config.dart';

/// Pantalla inicial del esqueleto (Fase 0). Se reemplaza en la Fase 1 por el inicio
/// por rol/contexto (entrenador, acudiente, jugadora, administrador).
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text(AppConfig.appName)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'Fundaciones listas',
              style: textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Fase 0 · Esqueleto de la app Android offline-first para academias de voleibol.',
              style: textTheme.bodyLarge,
            ),
            const SizedBox(height: 24),
            const Card(
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(Icons.cloud_outlined),
                    title: Text('API'),
                    subtitle: Text(AppConfig.apiBaseUrl),
                  ),
                  Divider(height: 1, color: AppColors.hairline),
                  ListTile(
                    leading: Icon(Icons.offline_bolt_outlined),
                    title: Text('Modo sin conexión'),
                    subtitle: Text(
                      'Se habilita en la Fase 2 (asistencia y estadísticas).',
                    ),
                  ),
                  Divider(height: 1, color: AppColors.hairline),
                  ListTile(
                    leading: Icon(Icons.verified_user_outlined),
                    title: Text('Privacidad de menores'),
                    subtitle: Text(
                      'Consentimiento y permisos por rol desde la Fase 1.',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('El inicio de sesión llega en la Fase 1.'),
                  ),
                );
              },
              icon: const Icon(Icons.login),
              label: const Text('Iniciar sesión'),
            ),
          ],
        ),
      ),
    );
  }
}
