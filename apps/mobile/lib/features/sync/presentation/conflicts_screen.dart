import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/api/api_client.dart';
import '../../../core/auth/auth_controller.dart';
import '../../../core/stats/stats_calculator.dart';
import '../../../core/sync/sync_controller.dart';

/// Conflictos de sincronización: se conservan ambas versiones y la persona decide cuál queda.
class ConflictsScreen extends ConsumerStatefulWidget {
  const ConflictsScreen({super.key});

  @override
  ConsumerState<ConflictsScreen> createState() => _ConflictsScreenState();
}

class _ConflictsScreenState extends ConsumerState<ConflictsScreen> {
  List<Map<String, dynamic>> _conflicts = [];
  bool _loading = true;
  String? _busyId;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await ref.read(syncControllerProvider.notifier).refreshAll();
      if (mounted) await _load();
    });
  }

  Future<void> _load() async {
    final rows = await ref.read(localDbProvider).conflicts();
    if (!mounted) return;
    setState(() {
      _conflicts = rows;
      _loading = false;
    });
  }

  Future<void> _resolve(String conflictId, String resolution) async {
    setState(() {
      _busyId = conflictId;
      _error = null;
    });
    try {
      await ref
          .read(syncControllerProvider.notifier)
          .resolveConflict(conflictId, resolution);
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = ApiClient.messageOf(e));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  String _entityLabel(String type) => switch (type) {
    'attendance' => 'Asistencia',
    'effort' => 'Esfuerzo percibido',
    'session_player' => 'Convocatoria',
    'session' => 'Cierre de sesión',
    _ => type,
  };

  String _describe(String entityType, Map<String, dynamic> payload) =>
      switch (entityType) {
        'attendance' =>
          'Estado: ${attendanceLabels[payload['status']] ?? payload['status']}',
        'effort' => 'Esfuerzo: ${payload['effort']} / 10',
        'session_player' =>
          payload['calledUp'] == true ? 'Convocada' : 'No convocada',
        'session' => 'Cerrar la sesión',
        _ => payload.toString(),
      };

  @override
  Widget build(BuildContext context) {
    final sync = ref.watch(syncControllerProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Conflictos por resolver'),
        actions: [
          IconButton(
            tooltip: 'Actualizar',
            icon: sync.syncing
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 3),
                  )
                : const Icon(Icons.sync),
            onPressed: sync.syncing
                ? null
                : () async {
                    await ref
                        .read(syncControllerProvider.notifier)
                        .refreshAll();
                    await _load();
                  },
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFDECEC),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      _error!,
                      style: const TextStyle(
                        color: AppColors.danger,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                if (_conflicts.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 48),
                    child: Center(
                      child: Text(
                        'No hay conflictos pendientes. Todo está sincronizado.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                for (final conflict in _conflicts) _conflictCard(conflict),
              ],
            ),
    );
  }

  Widget _conflictCard(Map<String, dynamic> conflict) {
    final id = conflict['id'] as String;
    final entityType = (conflict['entity_type'] as String?) ?? '';
    Map<String, dynamic> parse(dynamic raw) {
      try {
        return Map<String, dynamic>.from(
          jsonDecode((raw as String?) ?? '{}') as Map,
        );
      } catch (_) {
        return const {};
      }
    }

    final client = parse(conflict['client_payload']);
    final server = parse(conflict['server_payload']);
    final busy = _busyId == id;
    final entityId = (conflict['entity_id'] as String?) ?? '';

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _entityLabel(entityType),
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 2),
            Text(
              'Registro ${entityId.length >= 8 ? entityId.substring(0, 8) : entityId}…',
              style: const TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Tu versión: ${_describe(entityType, client)}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Servidor: ${_describe(entityType, server)}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: busy ? null : () => _resolve(id, 'keep_client'),
                    child: busy
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 3),
                          )
                        : const Text('Conservar la mía'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: busy ? null : () => _resolve(id, 'keep_server'),
                    child: const Text('Conservar servidor'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
