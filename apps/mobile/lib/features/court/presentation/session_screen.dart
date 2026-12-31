import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../app/theme.dart';
import '../../../core/auth/auth_controller.dart';
import '../../../core/models/models.dart';
import '../../../core/stats/stats_calculator.dart';
import '../../../core/sync/sync_controller.dart';
import 'summary_screen.dart';

const _uuid = Uuid();

IconData _fundamentalIcon(String code) => switch (code) {
  'Serve' => Icons.sports_volleyball,
  'Reception' => Icons.pan_tool_alt_outlined,
  'Attack' => Icons.flash_on,
  'Set' => Icons.handshake_outlined,
  'Block' => Icons.shield_outlined,
  'Defense' => Icons.sports_handball_outlined,
  _ => Icons.circle_outlined,
};

/// Anotación en cancha: asistencia, acciones en ≤ 2 toques (fundamento → resultado) con deshacer,
/// y estadísticas en vivo. Todo se escribe primero en la base local cifrada y se sincroniza después.
class SessionScreen extends ConsumerStatefulWidget {
  const SessionScreen({super.key, required this.sessionId});

  final String sessionId;

  @override
  ConsumerState<SessionScreen> createState() => _SessionScreenState();
}

class _SessionScreenState extends ConsumerState<SessionScreen> {
  SessionRow? _session;
  List<PlayerRow> _players = [];
  Map<String, AttendanceRow> _attendance = {};
  List<ActionRow> _actions = [];
  String? _selectedPlayerId;
  bool _loading = true;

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
    final attendance = await db.attendanceMap(widget.sessionId);
    final actions = await db.actions(widget.sessionId);
    if (!mounted) return;
    setState(() {
      _session = session;
      _players = players;
      _attendance = attendance;
      _actions = actions;
      _loading = false;
      if (_selectedPlayerId == null ||
          !players.any((p) => p.id == _selectedPlayerId)) {
        _selectedPlayerId = players.isEmpty ? null : players.first.id;
      }
    });
  }

  void _triggerSync() {
    unawaited(ref.read(syncControllerProvider.notifier).refreshAll());
  }

  Future<void> _syncNow() async {
    await ref.read(syncControllerProvider.notifier).refreshAll();
    await _reload();
  }

  PlayerRow? _playerById(String? id) {
    for (final p in _players) {
      if (p.id == id) return p;
    }
    return null;
  }

  Future<void> _setAttendance(PlayerRow player, String status) async {
    final db = ref.read(localDbProvider);
    final existing = _attendance[player.id];
    if (existing == null) {
      final id = _uuid.v4();
      await db.upsertAttendance({
        'id': id,
        'sessionId': widget.sessionId,
        'playerId': player.id,
        'status': status,
        'source': 'Staff',
        'version': 0,
      });
      await db.enqueueMutation(
        entity: 'attendance',
        entityId: id,
        op: 'upsert',
        payload: {
          'sessionId': widget.sessionId,
          'playerId': player.id,
          'status': status,
        },
      );
    } else {
      await db.upsertAttendance({
        'id': existing.id,
        'sessionId': widget.sessionId,
        'playerId': player.id,
        'status': status,
        'note': existing.note,
        'source': existing.source,
        'version': existing.version,
      });
      await db.enqueueUpsert(
        entity: 'attendance',
        entityId: existing.id,
        payload: {
          'sessionId': widget.sessionId,
          'playerId': player.id,
          'status': status,
          'note': existing.note,
        },
        baseVersion: existing.version > 0 ? existing.version : null,
      );
    }

    HapticFeedback.selectionClick();
    await _reload();
    await ref.read(syncControllerProvider.notifier).refreshPendingOnly();
    _triggerSync();
  }

  Future<void> _showAttendanceSheet(PlayerRow player) async {
    const options = [
      ('Present', 'Presente', Icons.check_circle_outline),
      ('Late', 'Tarde', Icons.schedule),
      ('Absent', 'Ausente', Icons.cancel_outlined),
      ('Excused', 'Con excusa', Icons.assignment_outlined),
    ];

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
                'Asistencia · ${player.fullName}',
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              for (final (status, label, icon) in options)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(58),
                    ),
                    onPressed: () {
                      Navigator.of(sheetContext).pop();
                      _setAttendance(player, status);
                    },
                    icon: Icon(icon),
                    label: Text(label),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _chooseOutcome(
    PlayerRow player,
    FundamentalOption fundamental,
  ) async {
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
                '${fundamental.label} · ${player.shortName}',
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              const Text('Toca el resultado para registrarlo.'),
              const SizedBox(height: 12),
              for (final outcome in fundamental.outcomes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(60),
                    ),
                    onPressed: () {
                      Navigator.of(sheetContext).pop();
                      _recordAction(player, fundamental, outcome);
                    },
                    child: Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: AppColors.onPrimary.withValues(alpha: 0.2),
                            shape: BoxShape.circle,
                          ),
                          child: Text(
                            '${outcome.rating}',
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            outcome.label,
                            style: const TextStyle(fontSize: 18),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _recordAction(
    PlayerRow player,
    FundamentalOption fundamental,
    OutcomeOption outcome,
  ) async {
    final db = ref.read(localDbProvider);
    final actionId = _uuid.v4();
    final now = DateTime.now().toUtc().toIso8601String();

    await db.upsertAction({
      'id': actionId,
      'sessionId': widget.sessionId,
      'playerId': player.id,
      'fundamental': fundamental.fundamental,
      'rating': outcome.rating,
      'zone': null,
      'clientCreatedAt': now,
      'voidedAt': null,
    });
    await db.enqueueMutation(
      entity: 'action_entry',
      entityId: actionId,
      op: 'create',
      payload: {
        'sessionId': widget.sessionId,
        'playerId': player.id,
        'fundamental': fundamental.fundamental,
        'rating': outcome.rating,
        'zone': null,
        'clientCreatedAt': now,
      },
    );

    HapticFeedback.mediumImpact();
    await _reload();
    await ref.read(syncControllerProvider.notifier).refreshPendingOnly();

    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 6),
          content: Text(
            '${fundamental.label} · ${outcome.label} — ${player.shortName}',
          ),
          action: SnackBarAction(
            label: 'Deshacer',
            onPressed: () => _undoAction(actionId, player),
          ),
        ),
      );
    _triggerSync();
  }

  Future<void> _undoAction(String actionId, PlayerRow player) async {
    final db = ref.read(localDbProvider);
    await db.voidActionLocal(actionId);
    await _reload();
    await ref.read(syncControllerProvider.notifier).refreshPendingOnly();
    _triggerSync();
  }

  Future<void> _confirmClose(SessionRow session) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Finalizar sesión'),
        content: Text(
          '¿Cerrar la sesión de ${session.teamName}? Podrás ver el resumen; si hace falta corregir algo, el entrenador o el administrador pueden reabrirla.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Finalizar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final db = ref.read(localDbProvider);
    await db.closeLocalSession(session);
    await ref.read(syncControllerProvider.notifier).refreshPendingOnly();
    _triggerSync();
    if (!mounted) return;
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => SummaryScreen(sessionId: widget.sessionId),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;

    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (session == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Sesión')),
        body: const Center(child: Text('Sesión no encontrada.')),
      );
    }

    final isOpen = session.isOpen;
    final selected = _playerById(_selectedPlayerId);
    final activeActions = _actions.where((a) => !a.isVoided).toList();
    final totalPending = ref.watch(syncControllerProvider).pending;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isOpen ? (totalPending > 0 ? 'EN CURSO · $totalPending PENDIENTES' : 'EN CURSO') : 'SESIÓN CERRADA',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5,
                color: AppColors.inkSoft,
                fontFamily: kBodyFont,
              ),
            ),
            Text(
              session.teamName.isEmpty ? 'Sesión' : session.teamName,
              style: const TextStyle(
                fontFamily: kDisplayFont,
                fontSize: 27,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Sincronizar ahora',
            icon: const Icon(Icons.sync),
            onPressed: _syncNow,
          ),
          if (isOpen)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(96, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                onPressed: () => _confirmClose(session),
                child: const Text('Finalizar'),
              ),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (!isOpen)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.navyTint,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Row(
                children: [
                  Icon(Icons.lock_outline, color: AppColors.ink),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'La sesión está cerrada: puedes consultar el resumen, pero no anotar nuevas acciones.',
                    ),
                  ),
                ],
              ),
            ),
          _SectionCard(
            title: 'Asistencia',
            subtitle:
                'Toca una jugadora para marcarla (presente, tarde, ausente o con excusa).',
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final player in _players) _attendanceChip(player, isOpen),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _SectionCard(
            title: '¿Quién anota?',
            subtitle: selected == null
                ? 'Elige una jugadora para anotar acciones.'
                : 'Jugadora seleccionada: ${selected.fullName}',
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [for (final player in _players) _playerChip(player)],
            ),
          ),
          const SizedBox(height: 12),
          _SectionCard(
            title: 'Anotar acción',
            subtitle: selected == null
                ? 'Primero elige una jugadora.'
                : 'Toque 1: fundamento · Toque 2: resultado · ${selected.shortName}',
            child: GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 2.05,
              children: [
                for (final fundamental in fundamentalCatalog)
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(72),
                      backgroundColor: AppColors.canvas,
                      foregroundColor: AppColors.ink,
                      side: const BorderSide(color: AppColors.ink, width: 2),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    onPressed: (isOpen && selected != null)
                        ? () => _chooseOutcome(selected, fundamental)
                        : null,
                    child: Row(
                      children: [
                        Icon(
                          _fundamentalIcon(fundamental.fundamental),
                          size: 25,
                          color: (isOpen && selected != null)
                              ? AppColors.primary
                              : AppColors.inkSoft,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              fundamental.label,
                              maxLines: 1,
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _LiveStatsCard(
            player: selected,
            actions: selected == null
                ? const []
                : activeActions
                      .where((a) => a.playerId == selected.id)
                      .toList(),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
            ),
            onPressed: () async {
              await Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => SummaryScreen(sessionId: widget.sessionId),
                ),
              );
              await _reload();
            },
            icon: const Icon(Icons.summarize_outlined),
            label: const Text('Ver resumen de la sesión'),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _attendanceChip(PlayerRow player, bool isOpen) {
    final attendance = _attendance[player.id];
    final status = attendance?.status;
    final Color background;
    final Color foreground;
    switch (status) {
      case 'Present':
        background = AppColors.successTint;
        foreground = AppColors.success;
      case 'Late':
        background = AppColors.warningTint;
        foreground = AppColors.warning;
      case 'Absent':
        background = AppColors.dangerTint;
        foreground = AppColors.danger;
      case 'Excused':
        background = AppColors.navyTint;
        foreground = AppColors.primary;
      default:
        background = AppColors.surface;
        foreground = AppColors.ink;
    }

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: isOpen ? () => _showAttendanceSheet(player) : null,
      child: Container(
        constraints: const BoxConstraints(minHeight: 54),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.hairline),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _JerseyBadge(player.jerseyNumber),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  player.shortName,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: foreground,
                  ),
                ),
                Text(
                  status == null
                      ? 'Sin marcar'
                      : (attendanceLabels[status] ?? status),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: foreground,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _playerChip(PlayerRow player) {
    final selected = player.id == _selectedPlayerId;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => setState(() => _selectedPlayerId = player.id),
      child: Container(
        constraints: const BoxConstraints(minHeight: 54),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.ink : AppColors.canvas,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? AppColors.ink : AppColors.hairline,
            width: selected ? 2 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _JerseyBadge(player.jerseyNumber, inverted: selected),
            const SizedBox(width: 8),
            Text(
              player.shortName,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 16,
                color: selected ? AppColors.canvas : AppColors.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _JerseyBadge extends StatelessWidget {
  const _JerseyBadge(this.number, {this.inverted = false});
  final int? number;
  final bool inverted;

  @override
  Widget build(BuildContext context) => Container(
    width: 30,
    height: 30,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: inverted ? AppColors.primary : AppColors.ink,
      shape: BoxShape.circle,
    ),
    child: Text(
      number?.toString() ?? '–',
      style: const TextStyle(
        color: AppColors.canvas,
        fontWeight: FontWeight.w800,
        fontSize: 13,
      ),
    ),
  );
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.subtitle,
    required this.child,
  });
  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontSize: 23),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: AppColors.inkSoft,
            ),
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    ),
  );
}

class _LiveStatsCard extends StatelessWidget {
  const _LiveStatsCard({required this.player, required this.actions});
  final PlayerRow? player;
  final List<ActionRow> actions;

  @override
  Widget build(BuildContext context) {
    final aggregate = ActionAggregate.fromActions(
      actions.map((a) => (a.fundamental, a.rating)),
    );
    final indicators = StatIndicators.compute(aggregate);
    final hasData = aggregate.totalActions > 0;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              player == null
                  ? 'Estadísticas en vivo'
                  : 'En vivo · ${player!.shortName}',
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontSize: 23),
            ),
            const SizedBox(height: 8),
            if (!hasData)
              const Text(
                'Sin datos todavía: anota la primera acción de esta jugadora.',
                style: TextStyle(fontWeight: FontWeight.w600),
              )
            else ...[
              _IndicatorRow(
                'Calidad de saque',
                indicators.serveQuality.display,
              ),
              _IndicatorRow(
                'Puntos directos de saque',
                indicators.serveAcesPct.display,
              ),
              _IndicatorRow(
                'Promedio de recepción',
                indicators.receptionAverage.display,
              ),
              _IndicatorRow(
                'Recepción perfecta',
                indicators.receptionPerfectPct.display,
              ),
              _IndicatorRow(
                'Eficiencia de ataque',
                indicators.attackEfficiency.display,
              ),
              _IndicatorRow(
                'Efectividad de defensa',
                indicators.defenseEffectiveness.display,
              ),
              const SizedBox(height: 6),
              Text(
                'Acciones: ${aggregate.totalActions} · Saque ${aggregate.serveCount} · Recepción ${aggregate.receptionCount} · Ataque ${aggregate.attackAttempts} · Colocación ${aggregate.setAttempts} · Bloqueo ${aggregate.blockAttempts} · Defensa ${aggregate.defenseAttempts}',
                style: const TextStyle(fontSize: 13),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _IndicatorRow extends StatelessWidget {
  const _IndicatorRow(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        Expanded(child: Text(label, style: const TextStyle(fontSize: 15))),
        const SizedBox(width: 8),
        Text(
          value,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: AppColors.primary,
          ),
        ),
      ],
    ),
  );
}
