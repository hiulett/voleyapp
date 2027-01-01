import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/auth/auth_controller.dart';
import '../../../core/models/models.dart';
import '../../../core/models/progress_models.dart';
import '../../../core/sync/sync_controller.dart';
import '../../../core/utils/format.dart';
import '../../court/presentation/add_player_sheet.dart';
import '../../court/presentation/attendance_hub_screen.dart';
import '../../court/presentation/attendance_screen.dart';
import '../../court/presentation/inventory_screen.dart';
import '../../court/presentation/new_session_sheet.dart';
import '../../planning/presentation/planning_hub_screen.dart';
import '../../court/presentation/session_screen.dart';
import '../../court/presentation/summary_screen.dart';
import '../../notifications/notification_pusher.dart';
import '../../notifications/notifications_controller.dart';
import '../../notifications/presentation/notifications_screen.dart';
import '../../fees/presentation/fees_hub_screen.dart';
import '../../progress/presentation/progress_hub_screen.dart';
import '../../sync/presentation/conflicts_screen.dart';

/// Contenedor principal con tres pestañas: Cancha (offline-first), Progreso y Avisos.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  int _tab = 0;
  Timer? _bannerTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await ref.read(syncControllerProvider.notifier).refreshAll();
      if (mounted &&
          ref.read(authControllerProvider).status == AuthStatus.authenticated) {
        ref.read(notificationsControllerProvider.notifier).refresh();
      }
    });
  }

  @override
  void dispose() {
    _bannerTimer?.cancel();
    super.dispose();
  }

  /// Aviso emergente cuando llega una notificación nueva por el long-poll (al instante).
  void _showNotificationBanner(NotificationItem item) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    void close() {
      _bannerTimer?.cancel();
      messenger.hideCurrentMaterialBanner();
      if (mounted) ref.read(notificationPusherProvider.notifier).dismiss();
    }

    messenger
      ..hideCurrentMaterialBanner()
      ..showMaterialBanner(
        MaterialBanner(
          backgroundColor: AppColors.ink,
          leading: const Icon(
            Icons.notifications_active_outlined,
            color: AppColors.primaryTint,
          ),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                item.title,
                style: const TextStyle(
                  color: AppColors.canvas,
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                ),
              ),
              if (item.body.isNotEmpty)
                Text(
                  item.body,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppColors.canvas, fontSize: 13),
                ),
            ],
          ),
          actions: [
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: AppColors.primaryTint,
              ),
              onPressed: () {
                close();
                if (mounted) setState(() => _tab = 4);
              },
              child: const Text(
                'Ver avisos',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: AppColors.canvas),
              onPressed: close,
              child: const Text('Cerrar'),
            ),
          ],
        ),
      );
    _bannerTimer?.cancel();
    _bannerTimer = Timer(const Duration(seconds: 9), close);
  }

  Future<void> _syncNow() async {
    await ref.read(syncControllerProvider.notifier).refreshAll();
    if (mounted) {
      ref.read(notificationsControllerProvider.notifier).refresh();
    }
  }

  Future<void> _logout() async {
    ref.read(notificationsControllerProvider.notifier).reset();
    await ref.read(authControllerProvider.notifier).logout();
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final sync = ref.watch(syncControllerProvider);
    // La opción manual de sincronizar solo se muestra si no hay internet o falló la última sync.
    final offline = ref.watch(offlineProvider);
    // Long-poll de avisos: se inicia con la sesión abierta y se detiene al cerrar sesión.
    ref.watch(notificationPusherProvider);
    ref.listen<NotificationItem?>(notificationPusherProvider, (previous, next) {
      if (next != null) _showNotificationBanner(next);
    });
    final unread = ref.watch(notificationsControllerProvider).unreadCount;
    final badgeLabel = unread > 99 ? '99+' : '$unread';

    // Atrás del sistema: si estás en Progreso/Cuotas/Avisos vuelve a «Cancha» antes de salir de la app.
    return PopScope(
      canPop: _tab == 0,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _tab != 0) {
          setState(() => _tab = 0);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${auth.membership?.academyName ?? ''} · ${auth.membership?.roleLabel ?? ''}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                  color: AppColors.inkSoft,
                  fontFamily: kBodyFont,
                ),
              ),
              const Text('VoleyApp'),
            ],
          ),
          actions: [
            if (offline)
              IconButton(
                tooltip: 'Reintentar sincronización',
                icon: sync.syncing
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 3),
                      )
                    : const Icon(Icons.cloud_sync_outlined),
                onPressed: sync.syncing ? null : _syncNow,
              ),
            IconButton(
              tooltip: 'Cerrar sesión',
              icon: const Icon(Icons.logout),
              onPressed: _logout,
            ),
          ],
        ),
        body: IndexedStack(
          index: _tab,
          children: const [
            _CourtTab(),
            AttendanceHubScreen(),
            ProgressHubScreen(),
            FeesHubScreen(),
            NotificationsScreen(),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (index) {
            setState(() => _tab = index);
            if (index == 4) {
              ref.read(notificationsControllerProvider.notifier).refresh();
            }
          },
          destinations: [
            const NavigationDestination(
              icon: Icon(Icons.sports_volleyball_outlined),
              selectedIcon: Icon(Icons.sports_volleyball),
              label: 'Cancha',
            ),
            const NavigationDestination(
              icon: Icon(Icons.how_to_reg_outlined),
              selectedIcon: Icon(Icons.how_to_reg),
              label: 'Asistencia',
            ),
            const NavigationDestination(
              icon: Icon(Icons.insights_outlined),
              selectedIcon: Icon(Icons.insights),
              label: 'Progreso',
            ),
            const NavigationDestination(
              icon: Icon(Icons.receipt_long_outlined),
              selectedIcon: Icon(Icons.receipt_long),
              label: 'Cuotas',
            ),
            NavigationDestination(
              icon: Badge(
                isLabelVisible: unread > 0,
                label: Text(badgeLabel),
                child: const Icon(Icons.notifications_outlined),
              ),
              selectedIcon: Badge(
                isLabelVisible: unread > 0,
                label: Text(badgeLabel),
                child: const Icon(Icons.notifications),
              ),
              label: 'Avisos',
            ),
          ],
        ),
      ),
    );
  }
}

class _HomeData {
  _HomeData({
    required this.teams,
    required this.counts,
    required this.openSessions,
    required this.todaySessions,
    required this.occurrences,
    required this.failed,
    required this.conflicts,
  });

  final List<TeamRow> teams;
  final Map<String, int> counts;
  final List<SessionRow> openSessions;
  final List<SessionRow> todaySessions;
  final List<OccurrenceRow> occurrences;
  final List<Map<String, dynamic>> failed;
  final List<Map<String, dynamic>> conflicts;
}

/// Pestaña «Cancha»: inicio del día, equipos, sesiones abiertas, eventos y conflictos de sincronización.
class _CourtTab extends ConsumerStatefulWidget {
  const _CourtTab();

  @override
  ConsumerState<_CourtTab> createState() => _CourtTabState();
}

class _CourtTabState extends ConsumerState<_CourtTab> {
  Future<_HomeData>? _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_HomeData> _load() async {
    final db = ref.read(localDbProvider);
    final teams = await db.teams();
    final counts = <String, int>{};
    for (final team in teams) {
      counts[team.id] = (await db.playersOfTeam(team.id)).length;
    }
    final now = DateTime.now();
    final startLocal = DateTime(now.year, now.month, now.day);
    final endLocal = startLocal.add(const Duration(days: 1));
    return _HomeData(
      teams: teams,
      counts: counts,
      openSessions: await db.openSessions(),
      todaySessions: await db.sessionsBetween(
        startLocal.toUtc().toIso8601String(),
        endLocal.toUtc().toIso8601String(),
      ),
      occurrences: await db.upcomingOccurrences(limit: 8),
      failed: await db.failedOutbox(),
      conflicts: await db.conflicts(),
    );
  }

  void _reload() {
    setState(() => _future = _load());
  }

  Future<void> _syncNow() async {
    await ref.read(syncControllerProvider.notifier).refreshAll();
    _reload();
  }

  Future<void> _newSession(TeamRow team) async {
    final sessionId = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => NewSessionSheet(team: team),
    );
    if (sessionId == null || !mounted) return;
    // Al crear la sesión se pasa primero por la asistencia: solo las presentes quedan para anotar.
    await _openAttendance(sessionId);
  }

  Future<void> _addPlayer(TeamRow team) async {
    final added = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => AddPlayerSheet(team: team),
    );
    if (added != true || !mounted) return;
    await ref.read(syncControllerProvider.notifier).refreshAll();
    if (!mounted) return;
    _reload();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text('Jugadora agregada a ${team.name}.')),
      );
  }

  Future<void> _openInventory(TeamRow team) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => InventoryScreen(team: team)),
    );
  }

  Future<void> _openAttendance(String sessionId) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AttendanceScreen(sessionId: sessionId),
      ),
    );
    if (mounted) _reload();
  }

  Future<void> _openSession(String sessionId) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SessionScreen(sessionId: sessionId),
      ),
    );
    if (mounted) _reload();
  }

  Future<void> _openSummary(String sessionId) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SummaryScreen(sessionId: sessionId),
      ),
    );
    if (mounted) _reload();
  }

  IconData _sessionIcon(SessionRow s) => switch (s.sessionType) {
    'Match' => Icons.emoji_events_outlined,
    'MeasurableChallenge' => Icons.timer_outlined,
    _ => Icons.sports_volleyball_outlined,
  };

  Future<void> _openConflicts() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const ConflictsScreen()));
    if (mounted) _reload();
  }

  Future<void> _openPlanning(int tab) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlanningHubScreen(initialTab: tab),
      ),
    );
    if (mounted) _reload();
  }

  /// Tarjetas del dashboard para la sección «Planificación»: planes, biblioteca, retos y horario.
  Widget _planningCards() {
    final cards = [
      (0, 'Planes', 'Plantillas de entrenamiento', Icons.checklist),
      (1, 'Biblioteca', 'Ejercicios y descansos', Icons.fitness_center),
      (2, 'Retos', 'Retos medibles', Icons.timer_outlined),
      (3, 'Horario', 'Franjas semanales', Icons.event_note_outlined),
    ];
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 2.35,
      children: [
        for (final c in cards)
          Card(
            margin: EdgeInsets.zero,
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => _openPlanning(c.$1),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: AppColors.primaryTint,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(c.$4, color: AppColors.primary, size: 22),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            c.$2,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            c.$3,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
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
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final sync = ref.watch(syncControllerProvider);
    final offline = ref.watch(offlineProvider);

    ref.listen<SyncState>(syncControllerProvider, (previous, next) {
      if (previous?.syncing == true && !next.syncing) {
        _reload();
      }
    });

    return RefreshIndicator(
      onRefresh: _syncNow,
      child: FutureBuilder<_HomeData>(
        future: _future,
        builder: (context, snapshot) {
          final data = snapshot.data;
          return ListView(
            padding: const EdgeInsets.all(16),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              // Solo sin conexión: con internet todo se guarda solo y no hay nada que tocar.
              if (offline) ...[
                _SyncBanner(sync: sync, onRetry: _syncNow),
                const SizedBox(height: 12),
              ],
              if (data == null)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 48),
                  child: Center(child: CircularProgressIndicator()),
                )
              else ...[
                if (sync.conflicts > 0 || data.conflicts.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Card(
                    color: AppColors.warningTint,
                    child: ListTile(
                      minTileHeight: 60,
                      leading: const Icon(
                        Icons.warning_amber_rounded,
                        color: AppColors.warning,
                      ),
                      title: Text(
                        'Conflictos por resolver (${sync.conflicts > 0 ? sync.conflicts : data.conflicts.length})',
                      ),
                      subtitle: const Text(
                        'Otra persona modificó el mismo registro. Decide cuál versión conservar.',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _openConflicts,
                    ),
                  ),
                ],
                if (data.failed.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _FailedOutboxCard(
                    rows: data.failed,
                    onDiscard: (id) async {
                      await ref
                          .read(syncControllerProvider.notifier)
                          .discardFailed(id);
                      _reload();
                    },
                  ),
                ],
                const SizedBox(height: 20),
                _SectionTitle('Planificación'),
                _planningCards(),
                const SizedBox(height: 20),
                _SectionTitle('Hoy'),
                if (data.todaySessions.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 12),
                    child: Text(
                      'Aún no hay sesiones hoy. Toca «Nueva sesión» en un equipo para crear una práctica, un reto medible o un partido.',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        color: AppColors.inkSoft,
                      ),
                    ),
                  ),
                for (final session in data.todaySessions)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Card(
                      child: ListTile(
                        minTileHeight: 64,
                        leading: Icon(
                          _sessionIcon(session),
                          color: session.isOpen
                              ? AppColors.primary
                              : AppColors.inkSoft,
                        ),
                        title: Text(
                          '${session.teamName} · ${session.typeLabel}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          '${formatTime(session.startedAt)} · ${session.isOpen ? 'En curso' : 'Cerrada'}'
                          '${(session.opponent ?? '').isEmpty ? '' : ' · vs ${session.opponent}'}',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              session.isOpen
                                  ? Icons.play_circle_fill_outlined
                                  : Icons.summarize_outlined,
                              color: session.isOpen
                                  ? AppColors.primary
                                  : AppColors.inkSoft,
                            ),
                            const SizedBox(width: 4),
                            const Icon(Icons.chevron_right),
                          ],
                        ),
                        onTap: session.isOpen
                            ? () => _openSession(session.id)
                            : () => _openSummary(session.id),
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                _SectionTitle('Equipos'),
                if (data.teams.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'Aún no hay equipos en este dispositivo. Desliza hacia abajo para sincronizar.',
                    ),
                  ),
                for (final team in data.teams)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 52,
                                  height: 52,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: AppColors.ink,
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: Text(
                                    team.name.isEmpty
                                        ? '?'
                                        : team.name
                                              .substring(0, 1)
                                              .toUpperCase(),
                                    style: const TextStyle(
                                      fontFamily: kDisplayFont,
                                      fontSize: 28,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.canvas,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        team.name,
                                        style: Theme.of(context)
                                            .textTheme
                                            .headlineSmall
                                            ?.copyWith(
                                              fontSize: 28,
                                              fontWeight: FontWeight.w800,
                                            ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${data.counts[team.id] ?? 0} jugadoras${team.seasonLabel.isEmpty ? '' : ' · ${team.seasonLabel}'}',
                                        style: const TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.inkSoft,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                minimumSize: const Size.fromHeight(56),
                              ),
                              onPressed: () => _newSession(team),
                              icon: const Icon(Icons.add_circle_outline),
                              label: const Text('Nueva sesión'),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      minimumSize: const Size.fromHeight(52),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                      ),
                                    ),
                                    onPressed: () => _addPlayer(team),
                                    icon: const Icon(
                                      Icons.person_add_alt_1,
                                      size: 20,
                                    ),
                                    label: const FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text('Agregar jugadora'),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      minimumSize: const Size.fromHeight(52),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                      ),
                                    ),
                                    onPressed: () => _openInventory(team),
                                    icon: const Icon(
                                      Icons.inventory_2_outlined,
                                      size: 20,
                                    ),
                                    label: const FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text('Inventario'),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (data.openSessions
                    .where((s) => !data.todaySessions.any((t) => t.id == s.id))
                    .isNotEmpty) ...[
                  const SizedBox(height: 16),
                  _SectionTitle('Sesiones abiertas anteriores'),
                  for (final session in data.openSessions.where(
                    (s) => !data.todaySessions.any((t) => t.id == s.id),
                  ))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Card(
                        child: ListTile(
                          minTileHeight: 64,
                          leading: Icon(
                            _sessionIcon(session),
                            color: AppColors.primary,
                          ),
                          title: Text(
                            '${session.teamName} · ${session.typeLabel}',
                          ),
                          subtitle: Text(formatDateTime(session.startedAt)),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => _openSession(session.id),
                        ),
                      ),
                    ),
                ],
                if (data.occurrences.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  _SectionTitle('Próximos eventos'),
                  for (final occ in data.occurrences)
                    Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: Icon(
                          occ.type == 'Match'
                              ? Icons.emoji_events_outlined
                              : Icons.event_outlined,
                          color: AppColors.primary,
                        ),
                        title: Text(occ.title),
                        subtitle: Text(formatDateTime(occ.startsAt)),
                      ),
                    ),
                ],
                const SizedBox(height: 16),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: Theme.of(
        context,
      ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
    ),
  );
}

/// Aviso que SOLO aparece cuando no hay conexión (o falló la última sincronización).
/// Con internet, la app guarda y envía cada cambio al instante sin mostrar botones.
class _SyncBanner extends StatelessWidget {
  const _SyncBanner({required this.sync, required this.onRetry});

  final SyncState sync;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    const background = Color(0xFFFFF4E5);
    const foreground = AppColors.warning;
    final error = sync.error?.toLowerCase() ?? '';
    final isNetwork =
        error.isEmpty ||
        error.contains('sin conexión') ||
        error.contains('error de red');
    final text =
        '${isNetwork ? 'Sin conexión' : 'No se pudo sincronizar'} · ${sync.pending} cambio${sync.pending == 1 ? '' : 's'} pendiente${sync.pending == 1 ? '' : 's'}';

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Icon(Icons.cloud_off_outlined, color: foreground),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  text,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: foreground,
                    fontSize: 16,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    isNetwork
                        ? 'Los cambios quedan guardados en el teléfono y se enviarán solos al recuperar la conexión.'
                        : (sync.error ?? ''),
                    style: const TextStyle(color: foreground, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: foreground),
            onPressed: sync.syncing ? null : onRetry,
            child: sync.syncing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  )
                : const Text(
                    'Reintentar',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
          ),
        ],
      ),
    );
  }
}

class _FailedOutboxCard extends StatelessWidget {
  const _FailedOutboxCard({required this.rows, required this.onDiscard});

  final List<Map<String, dynamic>> rows;
  final void Function(String mutationId) onDiscard;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: AppColors.dangerTint,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Cambios rechazados por el servidor (${rows.length})',
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                color: AppColors.danger,
              ),
            ),
            for (final row in rows)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${row['entity']} · ${row['op']}'),
                subtitle: Text((row['error'] as String?) ?? 'Rechazado'),
                trailing: TextButton(
                  onPressed: () => onDiscard(row['mutation_id'] as String),
                  child: const Text('Descartar'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
