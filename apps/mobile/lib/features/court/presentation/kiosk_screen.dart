import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../app/theme.dart';
import '../../../core/auth/auth_controller.dart';
import '../../../core/models/models.dart';
import '../../../core/sync/sync_controller.dart';

const _uuid = Uuid();

/// Modo kiosco: se deja el teléfono/tablet en la entrada con esta pantalla; cada jugadora
/// toca su nombre (o escanea el QR de la sesión con la app de jugadora/acudiente cuando exista)
/// y su llegada queda marcada con origen «kiosco». El entrenador solo confirma en Asistencia.
class KioskScreen extends ConsumerStatefulWidget {
  const KioskScreen({super.key, required this.sessionId});

  final String sessionId;

  @override
  ConsumerState<KioskScreen> createState() => _KioskScreenState();
}

class _KioskScreenState extends ConsumerState<KioskScreen> {
  SessionRow? _session;
  List<PlayerRow> _players = [];
  Map<String, AttendanceRow> _attendance = {};
  bool _loading = true;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _reload();
    // Refresca por si el entrenador cambia algo desde su dispositivo.
    _poll = Timer.periodic(const Duration(seconds: 8), (_) => _autoPull());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _autoPull() async {
    if (!mounted || _loading) return;
    final sync = ref.read(syncControllerProvider);
    if (sync.syncing || sync.error != null) return;
    await ref.read(syncControllerProvider.notifier).refreshAll();
    if (!mounted) return;
    await _reload();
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

  bool _arrived(String playerId) {
    final status = _attendance[playerId]?.status;
    return status == 'Present' || status == 'Late';
  }

  Future<void> _markArrival(PlayerRow player) async {
    final session = _session;
    if (session == null || !session.isOpen) return;
    if (_arrived(player.id)) {
      _toast(
        _attendance[player.id]?.source == 'Kiosk'
            ? '${player.shortName}: llegada registrada, espera la confirmación del entrenador.'
            : '${player.shortName}: ya estaba registrada.',
      );
      return;
    }

    final db = ref.read(localDbProvider);
    final existing = _attendance[player.id];
    final row = AttendanceRow(
      id: existing?.id ?? _uuid.v4(),
      playerId: player.id,
      status: 'Present',
      note: existing?.note,
      source: 'Kiosk',
      version: existing?.version ?? 0,
    );
    await db.upsertAttendance({
      'id': row.id,
      'sessionId': widget.sessionId,
      'playerId': player.id,
      'status': 'Present',
      'note': existing?.note,
      'source': 'Kiosk',
      'version': existing?.version ?? 0,
    });
    await db.enqueueAttendanceUpsert(
      entityId: row.id,
      sessionId: widget.sessionId,
      playerId: player.id,
      status: 'Present',
      note: existing?.note,
      source: 'Kiosk',
      baseVersion: (existing != null && existing.version > 0)
          ? existing.version
          : null,
    );

    HapticFeedback.mediumImpact();
    if (mounted) {
      setState(() {
        _attendance = {..._attendance, player.id: row};
      });
    }
    await ref.read(syncControllerProvider.notifier).refreshPendingOnly();
    unawaited(ref.read(syncControllerProvider.notifier).refreshAll());
    _toast('¡Llegada registrada, ${player.shortName}!');
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(duration: const Duration(seconds: 2), content: Text(message)),
      );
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
        appBar: AppBar(title: const Text('Kiosco de llegada')),
        body: const Center(child: Text('Sesión no encontrada.')),
      );
    }

    final isOpen = session.isOpen;
    final arrived = _players.where((p) => _arrived(p.id)).length;
    final pendingKiosk = _players
        .where((p) => _attendance[p.id]?.source == 'Kiosk')
        .length;
    final code = widget.sessionId
        .replaceAll('-', '')
        .substring(0, 6)
        .toUpperCase();

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'KIOSCO DE LLEGADA',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5,
                color: AppColors.inkSoft,
                fontFamily: kBodyFont,
              ),
            ),
            Text(
              session.teamName.isEmpty ? 'Equipo' : session.teamName,
              style: const TextStyle(
                fontFamily: kDisplayFont,
                fontSize: 26,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: AppColors.canvas,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.hairline),
                    ),
                    child: QrImageView(
                      data: 'voleyapp://checkin/${widget.sessionId}',
                      version: QrVersions.auto,
                      size: 108,
                      backgroundColor: AppColors.canvas,
                      eyeStyle: const QrEyeStyle(
                        eyeShape: QrEyeShape.square,
                        color: AppColors.ink,
                      ),
                      dataModuleStyle: const QrDataModuleStyle(
                        dataModuleShape: QrDataModuleShape.square,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Toca tu nombre para registrar tu llegada',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Código de sesión: $code\n$arrived de ${_players.length} llegaron'
                          '${pendingKiosk > 0 ? ' ($pendingKiosk por confirmar)' : ''}',
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.inkSoft,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'El QR sirve para que la jugadora o su acudiente lo escaneen desde su app. El entrenador confirma las llegadas en Asistencia.',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.inkSoft,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (!isOpen) ...[
            const SizedBox(height: 12),
            Container(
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
                      'La sesión está cerrada: ya no se pueden registrar llegadas.',
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          if (_players.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Text(
                'No hay jugadoras convocadas en esta sesión.',
                textAlign: TextAlign.center,
              ),
            )
          else
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.55,
              children: [
                for (final player in _players) _playerTile(player, isOpen),
              ],
            ),
        ],
      ),
    );
  }

  Widget _playerTile(PlayerRow player, bool isOpen) {
    final attendance = _attendance[player.id];
    final arrived = _arrived(player.id);
    final fromKiosk = arrived && attendance?.source == 'Kiosk';
    final status = attendance?.status;
    final enabled = isOpen && !arrived;

    final Color background;
    final Color border;
    final Color foreground;
    if (arrived) {
      background = fromKiosk ? AppColors.warningTint : AppColors.successTint;
      border = fromKiosk ? AppColors.warning : AppColors.success;
      foreground = fromKiosk ? AppColors.warning : AppColors.success;
    } else {
      background = AppColors.canvas;
      border = AppColors.ink;
      foreground = AppColors.ink;
    }

    final String subtitle;
    if (arrived) {
      subtitle = fromKiosk
          ? 'Llegó · por confirmar'
          : 'Ya registrada${status == 'Late' ? ' · tarde' : ''}';
    } else if (status != null) {
      subtitle = 'Toca para registrar tu llegada';
    } else {
      subtitle = 'Toca para registrar tu llegada';
    }

    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: enabled ? () => _markArrival(player) : null,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: border, width: arrived ? 2 : 1.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: arrived ? border : AppColors.ink,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    player.jerseyNumber?.toString() ?? '–',
                    style: const TextStyle(
                      color: AppColors.canvas,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const Spacer(),
                if (arrived)
                  Icon(
                    fromKiosk ? Icons.hourglass_bottom : Icons.check_circle,
                    color: foreground,
                    size: 22,
                  ),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  player.fullName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: arrived ? foreground : AppColors.ink,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: arrived ? foreground : AppColors.inkSoft,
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
