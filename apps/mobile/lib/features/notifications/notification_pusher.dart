import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/models/progress_models.dart';
import 'notifications_controller.dart';

/// Entrega de avisos al instante mientras la app está abierta: hace long-poll al servidor y,
/// cuando llega algo nuevo, actualiza la bandeja (contador incluido) y lo publica para que
/// la pantalla muestre un aviso emergente.
/// (El push con la app cerrada del todo requiere credenciales FCM, que aún no están configuradas.)
class NotificationPusher extends StateNotifier<NotificationItem?> {
  NotificationPusher(this._ref) : super(null) {
    unawaited(_loop());
  }

  final Ref _ref;
  bool _stopped = false;
  final Set<String> _seen = {};

  ApiClient get _api => _ref.read(apiClientProvider);

  void dismiss() {
    if (mounted) state = null;
  }

  Future<void> _loop() async {
    DateTime? after;
    // Se parte de la hora del servidor para no depender del reloj del dispositivo.
    try {
      final init = await _api.waitNotifications(after: null);
      after = DateTime.tryParse((init['serverTime'] as String?) ?? '')?.toUtc();
    } catch (_) {
      after = DateTime.now().toUtc();
    }

    while (!_stopped && mounted) {
      try {
        final resp = await _api.waitNotifications(
          after: after,
          timeoutSeconds: 20,
        );
        if (_stopped || !mounted) return;

        final serverTime = DateTime.tryParse(
          (resp['serverTime'] as String?) ?? '',
        )?.toUtc();
        final items = ((resp['items'] as List?) ?? const [])
            .map(
              (e) => NotificationItem.fromJson(
                Map<String, dynamic>.from(e as Map),
              ),
            )
            .toList();

        if (items.isNotEmpty) {
          // Siguiente ciclo desde el aviso más reciente recibido.
          after =
              DateTime.tryParse(items.last.createdAt)?.toUtc() ?? serverTime;
          final fresh = items.where((n) => _seen.add(n.id)).toList();
          if (fresh.isNotEmpty) {
            state = fresh.last;
            // Bandeja y contador de no leídos se actualizan de inmediato.
            unawaited(
              _ref.read(notificationsControllerProvider.notifier).refresh(),
            );
          }
        } else if (serverTime != null) {
          // Pequeño solape para no perder avisos creados justo antes de responder.
          after = serverTime.subtract(const Duration(seconds: 2));
        }
      } catch (_) {
        // Sin red o error temporal: espera y reintenta sin molestar.
        if (_stopped || !mounted) return;
        await Future<void>.delayed(const Duration(seconds: 6));
        if (_stopped || !mounted) return;
        after = DateTime.now().toUtc();
      }
    }
  }

  @override
  void dispose() {
    _stopped = true;
    super.dispose();
  }
}

/// Se inicia al abrir la app autenticada y se detiene sola al cerrar sesión (autoDispose).
final notificationPusherProvider =
    StateNotifierProvider.autoDispose<NotificationPusher, NotificationItem?>(
      (ref) => NotificationPusher(ref),
    );
