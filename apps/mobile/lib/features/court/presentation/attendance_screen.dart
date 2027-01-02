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
import 'kiosk_screen.dart';
import 'session_screen.dart';
import 'summary_screen.dart';

const _uuid = Uuid();

/// Sección de asistencia: el entrenador llega, marca presente / tarde / ausente / excusa
/// y solo las presentes (o con tardanza) aparecen luego en la sesión para anotar.
class AttendanceScreen extends ConsumerStatefulWidget {
  const AttendanceScreen({super.key, required this.sessionId});

  final String sessionId;

  @override
  ConsumerState<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends ConsumerState<AttendanceScreen> {
  SessionRow? _session;
  List<PlayerRow> _players = [];
  Map<String, AttendanceRow> _attendance = {};
  bool _loading = true;
  bool _savingAll = false;

  static const _options = [
    (
      'Present',
      'Presente',
      Icons.check_circle_outline,
      AppColors.success,
      AppColors.successTint,
    ),
    ('Late', 'Tarde', Icons.schedule, AppColors.warning, AppColors.warningTint),
    (
      'Absent',
      'Ausente',
      Icons.cancel_outlined,
      AppColors.danger,
      AppColors.dangerTint,
    ),
    (
      'Excused',
      'Excusa',
      Icons.assignment_outlined,
      AppColors.navy,
      AppColors.navyTint,
    ),
  ];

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
    if (!mounted) return;
    setState(() {
      _session = session;
      _players = players;
      _attendance = attendance;
      _loading = false;
    });
  }

  void _triggerSync() {
    unawaited(ref.read(syncControllerProvider.notifier).refreshAll());
  }

  Future<void> _saveOnly(
    PlayerRow player,
    String status, {
    String source = 'Staff',
  }) async {
    final db = ref.read(localDbProvider);
    final existing = _attendance[player.id];
    final optimistic = AttendanceRow(
      id: existing?.id ?? _uuid.v4(),
      playerId: player.id,
      status: status,
      note: existing?.note,
      source: source,
      version: existing?.version ?? 0,
    );
    await db.upsertAttendance({
      'id': optimistic.id,
      'sessionId': widget.sessionId,
      'playerId': player.id,
      'status': status,
      'note': existing?.note,
      'source': source,
      'version': existing?.version ?? 0,
    });
    await db.enqueueAttendanceUpsert(
      entityId: optimistic.id,
      sessionId: widget.sessionId,
      playerId: player.id,
      status: status,
      note: existing?.note,
      source: source,
      baseVersion: (existing != null && existing.version > 0)
          ? existing.version
          : null,
    );

    // Respuesta inmediata en pantalla; el envío al servidor ocurre en segundo plano.
    if (mounted) {
      setState(() {
        _attendance = {..._attendance, player.id: optimistic};
      });
    }
  }

  Future<void> _setStatus(PlayerRow player, String status) async {
    HapticFeedback.selectionClick();
    await _saveOnly(player, status);
    await _reload();
    await ref.read(syncControllerProvider.notifier).refreshPendingOnly();
    _triggerSync();
  }

  Future<void> _markAllPresent() async {
    setState(() => _savingAll = true);
    for (final player in _players) {
      if (_attendance[player.id]?.status == 'Present') continue;
      await _saveOnly(player, 'Present');
    }
    HapticFeedback.mediumImpact();
    await _reload();
    await ref.read(syncControllerProvider.notifier).refreshPendingOnly();
    if (mounted) setState(() => _savingAll = false);
    _triggerSync();
  }

  Future<void> _goToSession(SessionRow session) async {
    if (!session.isOpen) {
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => SummaryScreen(sessionId: widget.sessionId),
        ),
      );
      return;
    }
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => SessionScreen(sessionId: widget.sessionId),
      ),
    );
  }

  int _count(String status) =>
      _players.where((p) => _attendance[p.id]?.status == status).length;

  /// Llegadas marcadas por la propia jugadora en el modo kiosco, pendientes de que el entrenador confirme.
  List<PlayerRow> get _kioskPending =>
      _players.where((p) => _attendance[p.id]?.source == 'Kiosk').toList();

  Future<void> _confirmKiosk() async {
    final pending = _kioskPending;
    if (pending.isEmpty) return;
    for (final player in pending) {
      final row = _attendance[player.id];
      if (row == null) continue;
      await _saveOnly(player, row.status, source: 'Staff');
    }
    HapticFeedback.mediumImpact();
    await _reload();
    await ref.read(syncControllerProvider.notifier).refreshPendingOnly();
    _triggerSync();
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('Llegadas confirmadas: ${pending.length}.')),
        );
    }
  }

  Future<void> _openKiosk() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => KioskScreen(sessionId: widget.sessionId),
      ),
    );
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<SyncState>(syncControllerProvider, (previous, next) {
      if (previous?.syncing == true && !next.syncing) {
        _reload();
      }
    });

    final session = _session;
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (session == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Asistencia')),
        body: const Center(child: Text('Sesión no encontrada.')),
      );
    }

    final isOpen = session.isOpen;
    final unmarked = _players.where((p) => _attendance[p.id] == null).length;
    final present = _count('Present');
    final late = _count('Late');

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'ASISTENCIA · ${session.kindLabel.toUpperCase()}',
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
              session.teamName.isEmpty ? 'Equipo' : session.teamName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: kDisplayFont,
                fontSize: 27,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
              ),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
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
                            'La sesión está cerrada: la asistencia ya no se puede cambiar.',
                          ),
                        ),
                      ],
                    ),
                  ),
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Asistencia de hoy',
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(
                                fontSize: 23,
                                fontWeight: FontWeight.w800,
                              ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$present presentes · $late tarde · ${_count('Absent')} ausentes · ${_count('Excused')} con excusa'
                          '${unmarked > 0 ? ' · $unmarked sin marcar' : ''}',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Las marcadas «Presente» o «Tarde» son las que aparecen en la sesión para anotar.',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: AppColors.inkSoft,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final o in _options)
                              _SummaryPill(
                                label: o.$2,
                                count: _count(o.$1),
                                color: o.$4,
                                background: o.$5,
                              ),
                          ],
                        ),
                        if (_kioskPending.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: AppColors.warningTint,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.qr_code_2,
                                  color: AppColors.warning,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '${_kioskPending.length} llegada${_kioskPending.length == 1 ? '' : 's'} marcada${_kioskPending.length == 1 ? '' : 's'} en el kiosco, por confirmar.',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.warning,
                                    ),
                                  ),
                                ),
                                FilledButton(
                                  style: FilledButton.styleFrom(
                                    minimumSize: const Size(0, 40),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                    ),
                                    backgroundColor: AppColors.warning,
                                    foregroundColor: AppColors.onPrimary,
                                  ),
                                  onPressed: _confirmKiosk,
                                  child: const Text('Confirmar'),
                                ),
                              ],
                            ),
                          ),
                        ],
                        if (isOpen && _players.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(50),
                            ),
                            onPressed: _savingAll ? null : _markAllPresent,
                            icon: const Icon(Icons.done_all),
                            label: Text(
                              _savingAll
                                  ? 'Marcando…'
                                  : 'Marcar todas presentes',
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                if (_players.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      'No hay jugadoras convocadas en esta sesión.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                for (final player in _players)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _playerCard(player, isOpen),
                  ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              decoration: const BoxDecoration(
                color: AppColors.canvas,
                border: Border(top: BorderSide(color: AppColors.hairline)),
              ),
              child: Row(
                children: [
                  if (isOpen) ...[
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 56),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      onPressed: _openKiosk,
                      icon: const Icon(Icons.qr_code_2),
                      label: const Text(
                        'Kiosco',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(56),
                      ),
                      onPressed: () => _goToSession(session),
                      icon: Icon(
                        isOpen
                            ? Icons.sports_volleyball_outlined
                            : Icons.summarize_outlined,
                      ),
                      label: Text(
                        isOpen
                            ? 'Ir a la sesión en cancha'
                            : 'Ver resumen de la sesión',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _playerCard(PlayerRow player, bool isOpen) {
    final attendance = _attendance[player.id];
    final status = attendance?.status;
    final fromKiosk = attendance?.source == 'Kiosk';
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: AppColors.ink,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    player.jerseyNumber?.toString() ?? '–',
                    style: const TextStyle(
                      color: AppColors.canvas,
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    player.fullName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (status != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: fromKiosk
                          ? AppColors.warningTint
                          : AppColors.surface,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (fromKiosk) ...[
                          const Icon(
                            Icons.qr_code_2,
                            size: 15,
                            color: AppColors.warning,
                          ),
                          const SizedBox(width: 4),
                        ],
                        Text(
                          fromKiosk
                              ? 'Llegó · kiosco'
                              : (attendanceLabels[status] ?? status),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: fromKiosk
                                ? AppColors.warning
                                : _options
                                      .firstWhere(
                                        (o) => o.$1 == status,
                                        orElse: () => _options.first,
                                      )
                                      .$4,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                for (final o in _options) ...[
                  Expanded(
                    child: _StatusButton(
                      label: o.$2,
                      icon: o.$3,
                      color: o.$4,
                      selected: status == o.$1,
                      enabled: isOpen,
                      onTap: () => _setStatus(player, o.$1),
                    ),
                  ),
                  if (o != _options.last) const SizedBox(width: 6),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryPill extends StatelessWidget {
  const _SummaryPill({
    required this.label,
    required this.count,
    required this.color,
    required this.background,
  });

  final String label;
  final int count;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      '$count $label',
      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: color),
    ),
  );
}

class _StatusButton extends StatelessWidget {
  const _StatusButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final background = selected ? color : AppColors.canvas;
    final foreground = selected ? AppColors.onPrimary : AppColors.ink;
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: SizedBox(
        height: 48,
        child: OutlinedButton(
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            backgroundColor: background,
            foregroundColor: foreground,
            side: BorderSide(
              color: selected ? color : AppColors.hairline,
              width: selected ? 2 : 1.2,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          onPressed: enabled ? onTap : null,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 17,
                color: selected ? AppColors.onPrimary : color,
              ),
              const SizedBox(height: 1),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
