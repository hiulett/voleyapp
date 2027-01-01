import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voley_app/core/sync/connectivity.dart';
import 'package:voley_app/core/sync/sync_controller.dart';

/// Conectividad simulada para pruebas (sin plugin de plataforma).
class _FakeConnectivity extends StateNotifier<bool>
    implements ConnectivityController {
  _FakeConnectivity(super.initial);
}

/// Controlador de sync simulado: solo expone el estado que mira la interfaz.
class _FakeSyncController extends StateNotifier<SyncState>
    implements SyncController {
  _FakeSyncController(super.initial);

  @override
  Future<void> refreshAll() async {}

  @override
  Future<void> refreshPendingOnly() async {}

  @override
  void reset() => state = const SyncState();

  @override
  Future<void> resolveConflict(String conflictId, String resolution) async {}

  @override
  Future<void> discardFailed(String mutationId) async {}
}

ProviderContainer _container({required bool online, SyncState? sync}) {
  final container = ProviderContainer(
    overrides: [
      connectivityProvider.overrideWith((ref) => _FakeConnectivity(online)),
      syncControllerProvider.overrideWith(
        (ref) => _FakeSyncController(sync ?? const SyncState()),
      ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  test('con internet y sin errores no se ofrece sincronizar a mano', () {
    final container = _container(online: true);
    expect(container.read(offlineProvider), isFalse);
  });

  test('sin red se ofrece sincronizar a mano aunque no haya errores', () {
    final container = _container(online: false);
    expect(container.read(offlineProvider), isTrue);
  });

  test('con red pero última sincronización fallida se ofrece reintentar', () {
    final container = _container(
      online: true,
      sync: const SyncState(error: 'Sin conexión con el servidor.'),
    );
    expect(container.read(offlineProvider), isTrue);
  });

  test('al volver la red el estado offline desaparece', () {
    final fake = _FakeConnectivity(false);
    final container = ProviderContainer(
      overrides: [
        connectivityProvider.overrideWith((ref) => fake),
        syncControllerProvider.overrideWith(
          (ref) => _FakeSyncController(const SyncState()),
        ),
      ],
    );
    addTearDown(container.dispose);

    expect(container.read(offlineProvider), isTrue);
    fake.state = true;
    expect(container.read(offlineProvider), isFalse);
  });
}
