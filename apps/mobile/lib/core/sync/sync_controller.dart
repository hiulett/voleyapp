import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_client.dart';
import '../auth/auth_controller.dart';
import '../db/local_database.dart';
import 'connectivity.dart';

final syncControllerProvider = StateNotifierProvider<SyncController, SyncState>((
  ref,
) {
  final controller = SyncController(ref);
  // Al recuperar internet, sincroniza sola de inmediato (sin tocar ningún botón).
  ref.listen<bool>(connectivityProvider, (previous, next) {
    if (previous == false && next == true) {
      unawaited(controller.refreshAll());
    }
  });
  return controller;
});

/// Verdadero cuando el dispositivo no tiene red o la última sincronización falló
/// (servidor inalcanzable). Solo en ese caso se ofrece la opción manual de sincronizar:
/// con internet la app guarda y envía cada cambio al instante, sin botones.
final offlineProvider = Provider<bool>((ref) {
  final online = ref.watch(connectivityProvider);
  final sync = ref.watch(syncControllerProvider);
  return !online || sync.error != null;
});

class SyncState {
  const SyncState({
    this.syncing = false,
    this.bootstrapped = false,
    this.pending = 0,
    this.conflicts = 0,
    this.error,
    this.lastSync,
  });

  final bool syncing;
  final bool bootstrapped;
  final int pending;
  final int conflicts;
  final String? error;
  final DateTime? lastSync;

  SyncState copyWith({
    bool? syncing,
    bool? bootstrapped,
    int? pending,
    int? conflicts,
    String? error,
    bool clearError = false,
    DateTime? lastSync,
  }) => SyncState(
    syncing: syncing ?? this.syncing,
    bootstrapped: bootstrapped ?? this.bootstrapped,
    pending: pending ?? this.pending,
    conflicts: conflicts ?? this.conflicts,
    error: clearError ? null : (error ?? this.error),
    lastSync: lastSync ?? this.lastSync,
  );
}

/// Motor de sincronización: bootstrap inicial, empuje del outbox (idempotente),
/// traída incremental por cursor y espejo de conflictos pendientes.
class SyncController extends StateNotifier<SyncState> {
  SyncController(this._ref) : super(const SyncState());

  final Ref _ref;

  LocalDatabase get _db => _ref.read(localDbProvider);
  ApiClient get _api => _ref.read(apiClientProvider);

  /// Si llega un cambio mientras hay una sincronización en curso, se encadena otra
  /// pasada apenas termine para que nada quede esperando (guardado al instante).
  bool _rerunRequested = false;

  /// Se incrementa al cerrar sesión para descartar el resultado de una sync en vuelo.
  int _runId = 0;

  void reset() {
    _rerunRequested = false;
    _runId++;
    state = const SyncState();
  }

  Future<void> refreshPendingOnly() async {
    state = state.copyWith(
      pending: await _db.pendingCount(),
      conflicts: await _db.conflictCount(),
    );
  }

  Future<void> refreshAll() async {
    if (state.syncing) {
      _rerunRequested = true;
      return;
    }
    final runId = _runId;
    state = state.copyWith(syncing: true, clearError: true);
    try {
      do {
        _rerunRequested = false;
        await _syncOnce();
      } while (_rerunRequested && mounted && runId == _runId);
      if (runId != _runId) return;

      state = state.copyWith(
        syncing: false,
        bootstrapped: true,
        pending: await _db.pendingCount(),
        conflicts: await _db.conflictCount(),
        clearError: true,
        lastSync: DateTime.now(),
      );
    } catch (e) {
      _rerunRequested = false;
      if (runId != _runId) return;
      state = state.copyWith(
        syncing: false,
        bootstrapped: await _db.bootstrapped(),
        pending: await _db.pendingCount(),
        conflicts: await _db.conflictCount(),
        error: ApiClient.messageOf(e),
      );
    }
  }

  Future<void> _syncOnce() async {
    if (!await _db.bootstrapped()) {
      final resp = await _api.bootstrap();
      await _db.applyBootstrap(
        Map<String, dynamic>.from(resp['data'] as Map),
        (resp['cursor'] as num?)?.toInt() ?? 0,
      );
    }

    await _pushPending();
    await _pullAll();

    final conflicts = await _api.listConflicts();
    await _db.replaceConflicts(conflicts);
  }

  Future<void> _pushPending() async {
    final deviceId = await _db.deviceId();
    var guard = 0;
    while (guard < 20) {
      guard++;
      final rows = await _db.pendingOutbox(limit: 100);
      if (rows.isEmpty) break;

      final mutations = rows
          .map(
            (r) => <String, dynamic>{
              'mutationId': r['mutation_id'],
              'entity': r['entity'],
              'entityId': r['entity_id'],
              'op': r['op'],
              'baseVersion': r['base_version'],
              'payload': jsonDecode(r['payload'] as String),
              'clientRecordedAt': r['client_recorded_at'],
            },
          )
          .toList();

      final resp = await _api.push(deviceId, mutations);
      final results = (resp['results'] as List? ?? const []);
      for (final raw in results) {
        final res = Map<String, dynamic>.from(raw as Map);
        final id = res['mutationId'] as String?;
        if (id == null) continue;
        final status = res['status'] as String? ?? 'rejected';
        if (status == 'applied' ||
            status == 'duplicate' ||
            status == 'conflict') {
          // 'conflict': el servidor conserva ambas versiones y la resolución se hace en la pantalla de conflictos.
          await _db.deleteOutbox(id);
        } else {
          await _db.markOutboxFailed(
            id,
            (res['error'] as String?) ?? 'Rechazado por el servidor',
          );
        }
      }

      if (rows.length < 100) break;
    }
  }

  Future<void> _pullAll() async {
    var cursor = await _db.cursor();
    var guard = 0;
    while (guard < 50) {
      guard++;
      final resp = await _api.pull(cursor, limit: 500);
      final changes = (resp['changes'] as List? ?? const []);
      await _db.applyChanges(changes);
      final next = (resp['nextCursor'] as num?)?.toInt() ?? cursor;
      if (next != cursor) {
        await _db.kvSet('cursor', next.toString());
      }
      cursor = next;
      if (resp['hasMore'] != true) break;
    }
  }

  Future<void> resolveConflict(String conflictId, String resolution) async {
    await _api.resolveConflict(conflictId, resolution);
    await refreshAll();
  }

  Future<void> discardFailed(String mutationId) async {
    await _db.deleteOutbox(mutationId);
    await refreshPendingOnly();
  }
}
