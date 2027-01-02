import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/auth/auth_controller.dart';
import '../../../core/models/models.dart';
import '../../../core/sync/sync_controller.dart';
import '../../../core/utils/format.dart';
import 'attendance_screen.dart';
import 'new_session_sheet.dart';

class _TeamAttendance {
  _TeamAttendance({
    required this.team,
    required this.playerCount,
    required this.openSession,
    required this.presentCount,
    required this.markedCount,
    this.todayOccurrence,
  });

  final TeamRow team;
  final int playerCount;
  final SessionRow? openSession;
  final int presentCount;
  final int markedCount;

  /// Franja del horario de hoy sin sesión creada todavía (se preselecciona al crear la sesión).
  final OccurrenceRow? todayOccurrence;

  bool get attendanceTaken => markedCount > 0;
}

/// Pestaña «Asistencia»: el entrenador llega, elige su equipo y toma asistencia.
/// Las jugadoras marcadas Presente o Tarde son las que luego aparecen en la sesión.
class AttendanceHubScreen extends ConsumerStatefulWidget {
  const AttendanceHubScreen({super.key});

  @override
  ConsumerState<AttendanceHubScreen> createState() =>
      _AttendanceHubScreenState();
}

class _AttendanceHubScreenState extends ConsumerState<AttendanceHubScreen> {
  Future<List<_TeamAttendance>>? _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<List<_TeamAttendance>> _load() async {
    final db = ref.read(localDbProvider);
    final teams = await db.teams();
    final open = await db.openSessions();
    final result = <_TeamAttendance>[];
    for (final team in teams) {
      final players = await db.playersOfTeam(team.id);
      SessionRow? openSession;
      for (final s in open) {
        if (s.teamId == team.id) {
          openSession = s;
          break; // openSessions viene ordenado del más reciente al más antiguo
        }
      }

      var present = 0;
      var marked = 0;
      if (openSession != null) {
        final attendance = await db.attendanceMap(sessionId: openSession.id);
        marked = attendance.length;
        present = attendance.values
            .where((a) => a.status == 'Present' || a.status == 'Late')
            .length;
      }

      // Franja del horario de hoy sin sesión: se usa para preseleccionar tipo y plan al crear la sesión.
      OccurrenceRow? todayOccurrence;
      if (openSession == null) {
        final now = DateTime.now();
        final occurrences = await db.teamOccurrences(
          team.id,
          limit: 4,
          horizonDays: 1,
        );
        for (final o in occurrences) {
          final local = DateTime.tryParse(o.startsAt)?.toLocal();
          final sameDay =
              local != null &&
              local.year == now.year &&
              local.month == now.month &&
              local.day == now.day;
          if (sameDay && !await db.hasSessionForOccurrence(o.id)) {
            todayOccurrence = o;
            break;
          }
        }
      }

      result.add(
        _TeamAttendance(
          team: team,
          playerCount: players.length,
          openSession: openSession,
          presentCount: present,
          markedCount: marked,
          todayOccurrence: todayOccurrence,
        ),
      );
    }
    return result;
  }

  void _reload() {
    if (mounted) setState(() => _future = _load());
  }

  Future<void> _takeAttendance(
    TeamRow team,
    SessionRow? session, {
    OccurrenceRow? todayOccurrence,
  }) async {
    var sessionId = session?.id;
    sessionId ??= await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) =>
          NewSessionSheet(team: team, initialOccurrence: todayOccurrence),
    );
    if (sessionId == null || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AttendanceScreen(sessionId: sessionId!),
      ),
    );
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<SyncState>(syncControllerProvider, (previous, next) {
      if (previous?.syncing == true && !next.syncing) {
        _reload();
      }
    });

    return RefreshIndicator(
      onRefresh: () async {
        await ref.read(syncControllerProvider.notifier).refreshAll();
        if (!mounted) return;
        final future = _load();
        setState(() => _future = future);
        await future;
      },
      child: FutureBuilder<List<_TeamAttendance>>(
        future: _future,
        builder: (context, snapshot) {
          final teams = snapshot.data;
          return ListView(
            padding: const EdgeInsets.all(16),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              Text(
                'Asistencia',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Toma la asistencia al llegar: las marcadas «Presente» o «Tarde» son las que aparecerán en la sesión para anotar.',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: AppColors.inkSoft,
                ),
              ),
              const SizedBox(height: 16),
              if (teams == null)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 48),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (teams.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    'Aún no hay equipos en este dispositivo. Desliza hacia abajo para sincronizar.',
                  ),
                )
              else
                for (final item in teams) _teamCard(item),
            ],
          );
        },
      ),
    );
  }

  Widget _teamCard(_TeamAttendance item) {
    final team = item.team;
    final session = item.openSession;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.ink,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    team.name.isEmpty
                        ? '?'
                        : team.name.substring(0, 1).toUpperCase(),
                    style: const TextStyle(
                      fontFamily: kDisplayFont,
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: AppColors.canvas,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        team.name,
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                      Text(
                        '${item.playerCount} jugadoras'
                        '${team.seasonLabel.isEmpty ? '' : ' · ${team.seasonLabel}'}',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.inkSoft,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (session != null) ...[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: item.attendanceTaken
                      ? AppColors.successTint
                      : AppColors.navyTint,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      item.attendanceTaken
                          ? Icons.how_to_reg_outlined
                          : Icons.sports_volleyball_outlined,
                      color: item.attendanceTaken
                          ? AppColors.success
                          : AppColors.navy,
                      size: 22,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Sesión en curso · ${session.kindLabel} · ${formatTime(session.startedAt)}',
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            item.attendanceTaken
                                ? '${item.presentCount} de ${item.playerCount} presentes para anotar'
                                : 'Sin asistencia tomada todavía',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.inkSoft,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(54),
                ),
                onPressed: () => _takeAttendance(team, session),
                icon: const Icon(Icons.how_to_reg_outlined),
                label: const Text('Tomar asistencia'),
              ),
            ] else ...[
              Text(
                item.todayOccurrence == null
                    ? 'Sin sesión abierta. Crea una para tomar la asistencia de hoy.'
                    : 'Hoy en el horario: ${item.todayOccurrence!.title} · ${(item.todayOccurrence!.type ?? "")}. Crea la sesión y toma asistencia.',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.inkSoft,
                ),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(54),
                ),
                onPressed: () => _takeAttendance(
                  team,
                  null,
                  todayOccurrence: item.todayOccurrence,
                ),
                icon: const Icon(Icons.how_to_reg_outlined),
                label: const Text('Nueva sesión y asistencia'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
