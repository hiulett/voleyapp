import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/auth/auth_controller.dart';
import '../../../core/models/models.dart';
import '../../../core/stats/stats_calculator.dart';
import '../../../core/sync/sync_controller.dart';
import '../../../core/utils/format.dart';

/// Resumen de sesión: asistencia, acciones, indicadores (con «Sin datos» si no hay intentos) y RPE por jugadora.
class SummaryScreen extends ConsumerStatefulWidget {
  const SummaryScreen({super.key, required this.sessionId});

  final String sessionId;

  @override
  ConsumerState<SummaryScreen> createState() => _SummaryScreenState();
}

class _SummaryScreenState extends ConsumerState<SummaryScreen> {
  SessionRow? _session;
  List<PlayerRow> _players = [];
  Map<String, AttendanceRow> _attendance = {};
  List<ActionRow> _actions = [];
  Map<String, int> _efforts = {};
  bool _loading = true;
  bool _syncing = false;
  bool _reopening = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final db = ref.read(localDbProvider);
    final session = await db.sessionById(widget.sessionId);
    var players = await db.sessionPlayers(widget.sessionId);
    if (players.isEmpty && session != null) {
      players = await db.playersOfTeam(session.teamId);
    }
    final attendance = await db.attendanceMap(sessionId: widget.sessionId);
    final actions = await db.actions(sessionId: widget.sessionId);
    final efforts = await db.effortMap(sessionId: widget.sessionId);
    if (!mounted) return;
    setState(() {
      _session = session;
      _players = players;
      _attendance = attendance;
      _actions = actions;
      _efforts = efforts;
      _loading = false;
    });
  }

  Future<void> _saveEffort(PlayerRow player, int effort) async {
    final db = ref.read(localDbProvider);
    final row = await db.effortRow(
      sessionId: widget.sessionId,
      playerId: player.id,
    );
    final version = (row?['version'] as int?) ?? 0;
    await db.upsertEffort({
      'sessionId': widget.sessionId,
      'playerId': player.id,
      'effort': effort,
      'version': version,
    });
    await db.enqueueEffortUpsert(
      sessionId: widget.sessionId,
      playerId: player.id,
      entityId: widget.sessionId,
      effort: effort,
      baseVersion: version > 0 ? version : null,
    );
    await _reload();
    await ref.read(syncControllerProvider.notifier).refreshPendingOnly();
    unawaited(ref.read(syncControllerProvider.notifier).refreshAll());
  }

  Future<void> _pickEffort(PlayerRow player) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Esfuerzo percibido · ${player.shortName}',
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              const Text(
                '¿Cuánto le costó la práctica? (1 = muy fácil, 10 = máximo esfuerzo)',
              ),
              const SizedBox(height: 12),
              GridView.count(
                crossAxisCount: 5,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                children: [
                  for (var i = 1; i <= 10; i++)
                    FilledButton(
                      style: FilledButton.styleFrom(
                        padding: EdgeInsets.zero,
                        backgroundColor: _efforts[player.id] == i
                            ? AppColors.primary
                            : AppColors.surface,
                        foregroundColor: _efforts[player.id] == i
                            ? AppColors.onPrimary
                            : AppColors.ink,
                        side: const BorderSide(color: AppColors.hairline),
                      ),
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        _saveEffort(player, i);
                      },
                      child: Text(
                        '$i',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _syncNow() async {
    setState(() => _syncing = true);
    await ref.read(syncControllerProvider.notifier).refreshAll();
    await _reload();
    if (mounted) setState(() => _syncing = false);
  }

  Future<void> _reopen(SessionRow session) async {
    setState(() => _reopening = true);
    try {
      await ref.read(localDbProvider).reopenLocalSession(session.id);
      await ref.read(syncControllerProvider.notifier).refreshPendingOnly();
      unawaited(ref.read(syncControllerProvider.notifier).refreshAll());
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Sesión reabierta: ya puedes corregir en cancha.'),
          ),
        );
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() => _reopening = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('No se pudo reabrir: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final session = _session;
    if (session == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Resumen')),
        body: const Center(child: Text('Sesión no encontrada.')),
      );
    }

    final activeActions = _actions.where((a) => !a.isVoided).toList();
    final teamAggregate = ActionAggregate.fromActions(
      activeActions.map((a) => (a.fundamental, a.rating)),
    );
    final teamIndicators = StatIndicators.compute(teamAggregate);
    final typeLabel = session.kindLabel;
    final membership = ref.watch(authControllerProvider).membership;
    final canReopen =
        membership != null &&
        (membership.isAdmin || membership.roles.contains('Coach'));
    // La opción de sincronizar solo se muestra sin conexión (o si falló la última sync).
    final offline = ref.watch(offlineProvider);
    final syncState = ref.watch(syncControllerProvider);

    ref.listen<SyncState>(syncControllerProvider, (previous, next) {
      // Cuando termina cualquier sincronización, recarga para ver lo anotado por otras personas.
      if (previous?.syncing == true && !next.syncing) {
        _reload();
      }
    });

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Resumen · ${session.teamName}'),
            Text(
              '$typeLabel · ${formatDateTime(session.startedAt)} · ${session.isOpen ? 'En curso' : 'Cerrada'}',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Equipo · ${teamAggregate.totalActions} acciones',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (teamAggregate.totalActions == 0)
                    const Text(
                      'Sin datos: no se anotaron acciones en esta sesión.',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    )
                  else ...[
                    _row(
                      'Calidad de saque',
                      teamIndicators.serveQuality.display,
                    ),
                    _row(
                      'Puntos directos de saque',
                      teamIndicators.serveAcesPct.display,
                    ),
                    _row(
                      'Error de saque',
                      teamIndicators.serveErrorPct.display,
                    ),
                    _row(
                      'Promedio de recepción',
                      teamIndicators.receptionAverage.display,
                    ),
                    _row(
                      'Recepción perfecta',
                      teamIndicators.receptionPerfectPct.display,
                    ),
                    _row(
                      'Eficiencia de ataque',
                      teamIndicators.attackEfficiency.display,
                    ),
                    _row(
                      'Efectividad de defensa',
                      teamIndicators.defenseEffectiveness.display,
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          for (final player in _players)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _PlayerSummaryCard(
                player: player,
                attendance: _attendance[player.id],
                effort: _efforts[player.id],
                actions: activeActions
                    .where((a) => a.playerId == player.id)
                    .toList(),
                onEffortTap: () => _pickEffort(player),
              ),
            ),
          const SizedBox(height: 8),
          if (offline) ...[
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(56),
              ),
              onPressed: (_syncing || syncState.syncing) ? null : _syncNow,
              icon: (_syncing || syncState.syncing)
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 3),
                    )
                  : const Icon(Icons.cloud_sync_outlined),
              label: Text(
                (_syncing || syncState.syncing)
                    ? 'Sincronizando…'
                    : 'Reintentar sincronización',
              ),
            ),
            const SizedBox(height: 10),
          ],
          if (!session.isOpen && canReopen) ...[
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(56),
              ),
              onPressed: _reopening ? null : () => _reopen(session),
              icon: const Icon(Icons.lock_open_outlined),
              label: Text(
                _reopening ? 'Reabriendo…' : 'Reabrir sesión para corregir',
              ),
            ),
            const SizedBox(height: 10),
          ],
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
            ),
            onPressed: () =>
                Navigator.of(context).popUntil((route) => route.isFirst),
            icon: const Icon(Icons.home_outlined),
            label: const Text('Volver al inicio'),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _row(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        Expanded(child: Text(label, style: const TextStyle(fontSize: 15))),
        Text(
          value,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
        ),
      ],
    ),
  );
}

class _PlayerSummaryCard extends StatelessWidget {
  const _PlayerSummaryCard({
    required this.player,
    required this.attendance,
    required this.effort,
    required this.actions,
    required this.onEffortTap,
  });

  final PlayerRow player;
  final AttendanceRow? attendance;
  final int? effort;
  final List<ActionRow> actions;
  final VoidCallback onEffortTap;

  @override
  Widget build(BuildContext context) {
    final aggregate = ActionAggregate.fromActions(
      actions.map((a) => (a.fundamental, a.rating)),
    );
    final indicators = StatIndicators.compute(aggregate);
    final status = attendance?.status;
    final attendanceLabel = status == null
        ? 'Sin marcar'
        : (attendanceLabels[status] ?? status);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${player.jerseyNumber != null ? '#${player.jerseyNumber} ' : ''}${player.fullName}',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppColors.hairline),
                  ),
                  child: Text(
                    attendanceLabel,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Acciones: ${aggregate.totalActions} · Saque ${aggregate.serveCount} · Recepción ${aggregate.receptionCount} · Ataque ${aggregate.attackAttempts} · Colocación ${aggregate.setAttempts} · Bloqueo ${aggregate.blockAttempts} · Defensa ${aggregate.defenseAttempts}',
              style: const TextStyle(fontSize: 14),
            ),
            const SizedBox(height: 8),
            if (aggregate.totalActions == 0)
              const Text(
                'Sin datos',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              )
            else ...[
              _line(
                'Saque',
                '${indicators.serveQuality.display} · aces ${indicators.serveAcesPct.display}',
              ),
              _line(
                'Recepción',
                '${indicators.receptionAverage.display} · perfecta ${indicators.receptionPerfectPct.display}',
              ),
              _line('Ataque', indicators.attackEfficiency.display),
              _line('Defensa', indicators.defenseEffectiveness.display),
            ],
            const SizedBox(height: 8),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
              onPressed: onEffortTap,
              icon: const Icon(Icons.bolt_outlined),
              label: Text(
                effort == null
                    ? 'Registrar esfuerzo (1–10)'
                    : 'Esfuerzo percibido: $effort / 10',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _line(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 1),
    child: Row(
      children: [
        SizedBox(
          width: 92,
          child: Text(
            label,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
        ),
        Expanded(child: Text(value, style: const TextStyle(fontSize: 14))),
      ],
    ),
  );
}
