import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../app/theme.dart';
import '../../../core/auth/auth_controller.dart';
import '../../../core/models/models.dart';
import '../../../core/stats/stats_calculator.dart';
import '../../../core/sync/connectivity.dart';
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

FundamentalOption? _fundamentalOrNull(String code) {
  for (final f in fundamentalCatalog) {
    if (f.fundamental == code) return f;
  }
  return null;
}

/// Panel de cancha rápida.
///
/// Dos modos de anotación:
/// - **Por jugadora**: se elige la jugadora en la tira fija de abajo, se toca el fundamento
///   (queda activo) y luego el resultado. Si repite fundamento es **1 toque** por acción.
/// - **Por jugada**: se toca primero el resultado y luego la jugadora en la tira fija: **2 toques**
///   siempre, aunque la protagonista cambie en cada jugada.
///
/// Todo se escribe primero en la base local cifrada y se sincroniza después; mientras la sesión
/// está abierta se hace un pull automático cada 10 s para ver lo que anotan otras personas.
class SessionScreen extends ConsumerStatefulWidget {
  const SessionScreen({super.key, required this.sessionId});

  final String sessionId;

  @override
  ConsumerState<SessionScreen> createState() => _SessionScreenState();
}

class _SessionScreenState extends ConsumerState<SessionScreen>
    with WidgetsBindingObserver {
  SessionRow? _session;
  List<PlayerRow> _players = [];
  Map<String, AttendanceRow> _attendance = {};
  List<ActionRow> _actions = [];
  ChallengeDefRow? _challenge;

  /// Jugadora elegida en modo «Por jugadora» (se mantiene resaltada en la tira).
  String? _selectedPlayerId;

  /// Última jugadora a la que se le asignó una acción en modo «Por jugada»
  /// (solo para estadísticas/reto: en ese modo la tira no deja a nadie marcado).
  String? _playPlayerId;

  /// Jugadora resaltada un instante al asignarle la jugada en modo «Por jugada».
  String? _flashPlayerId;
  Timer? _flashTimer;

  /// Resultado resaltado un instante en modo «Por jugadora» al registrar la acción.
  ({String fundamental, int rating})? _flashOutcome;
  Timer? _flashOutcomeTimer;
  String _activeFundamental = fundamentalCatalog.first.fundamental;
  bool _fundamentalTouched = false;
  String _mode = 'player';
  ({FundamentalOption fundamental, OutcomeOption outcome})? _pending;
  bool _loading = true;
  bool _reopening = false;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _reload();
    // Auto-pull: mientras la sesión está abierta, trae lo que anotaron otras personas cada 5 s.
    _poll = Timer.periodic(const Duration(seconds: 5), (_) => _autoPull());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Al volver a la app, sincroniza y recarga de inmediato.
    if (state == AppLifecycleState.resumed) {
      unawaited(_autoPull());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _flashTimer?.cancel();
    _flashOutcomeTimer?.cancel();
    super.dispose();
  }

  /// Jugadora activa para la tarjeta de reto y las estadísticas en vivo.
  PlayerRow? get _activePlayer =>
      _playerById(_mode == 'player' ? _selectedPlayerId : _playPlayerId);

  Future<void> _autoPull() async {
    if (!mounted || _loading) return;
    final session = _session;
    if (session == null || !session.isOpen) return;
    // Sin red no se intenta: cuando vuelva la conexión, el controlador de sync la retoma solo.
    if (!ref.read(connectivityProvider)) return;
    final sync = ref.read(syncControllerProvider);
    if (sync.syncing) return;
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
    final attendance = await db.attendanceMap(widget.sessionId);
    final actions = await db.actions(widget.sessionId);
    ChallengeDefRow? challenge;
    if (session?.challengeDefinitionId != null) {
      challenge = await db.challengeDefinitionById(
        session!.challengeDefinitionId!,
      );
    }
    if (!mounted) return;
    setState(() {
      _session = session;
      _players = players;
      _attendance = attendance;
      _actions = actions;
      _challenge = challenge;
      _loading = false;
      if (!_fundamentalTouched &&
          challenge?.fundamental != null &&
          _fundamentalOrNull(challenge!.fundamental!) != null) {
        _activeFundamental = challenge.fundamental!;
      }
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

  FundamentalOption get _activeFundamentalOption =>
      _fundamentalOrNull(_activeFundamental) ?? fundamentalCatalog.first;

  List<ActionRow> get _activeActions =>
      _actions.where((a) => !a.isVoided).toList();

  int _actionCountFor(String playerId) =>
      _activeActions.where((a) => a.playerId == playerId).length;

  /// Intentos del reto medible consumidos por la jugadora (mismo criterio que el servidor:
  /// todas las acciones activas de la jugadora en la sesión).
  int _challengeDoneFor(String playerId) => _actionCountFor(playerId);

  bool _challengeCompleteFor(String playerId) {
    final challenge = _challenge;
    final session = _session;
    if (session?.sessionType != 'MeasurableChallenge' || challenge == null) {
      return false;
    }
    return challenge.attempts > 0 &&
        _challengeDoneFor(playerId) >= challenge.attempts;
  }

  Future<void> _saveAttendanceOnly(PlayerRow player, String status) async {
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
  }

  Future<void> _setAttendance(PlayerRow player, String status) async {
    await _saveAttendanceOnly(player, status);
    HapticFeedback.selectionClick();
    await _reload();
    await ref.read(syncControllerProvider.notifier).refreshPendingOnly();
    _triggerSync();
  }

  Future<void> _markAllPresent() async {
    for (final player in _players) {
      if (_attendance[player.id]?.status == 'Present') continue;
      await _saveAttendanceOnly(player, 'Present');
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
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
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

  Future<void> _recordAction(
    PlayerRow player,
    FundamentalOption fundamental,
    OutcomeOption outcome,
  ) async {
    if (_challengeCompleteFor(player.id)) {
      final attempts = _challenge?.attempts ?? 0;
      _showMessage(
        '${player.shortName} ya completó los $attempts intentos del reto.',
      );
      return;
    }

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
    setState(() {
      // El resultado elegido se limpia: los botones vuelven todos a blanco.
      _pending = null;
      _activeFundamental = fundamental.fundamental;
      if (_mode == 'player') {
        _selectedPlayerId = player.id;
      } else {
        // En «Por jugada» la jugadora solo queda marcada un instante al asignarle la acción.
        _playPlayerId = player.id;
      }
    });
    await _reload();
    await ref.read(syncControllerProvider.notifier).refreshPendingOnly();
    _triggerSync();
  }

  Future<void> _undoAction(ActionRow action) async {
    final db = ref.read(localDbProvider);
    await db.voidActionLocal(action.id);
    HapticFeedback.selectionClick();
    await _reload();
    await ref.read(syncControllerProvider.notifier).refreshPendingOnly();
    _triggerSync();
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(duration: const Duration(seconds: 3), content: Text(text)),
      );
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

  Future<void> _reopen(SessionRow session) async {
    setState(() => _reopening = true);
    await ref.read(localDbProvider).reopenLocalSession(session);
    await ref.read(syncControllerProvider.notifier).refreshPendingOnly();
    _triggerSync();
    if (!mounted) return;
    setState(() => _reopening = false);
    await _reload();
  }

  Future<void> _openSummary() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SummaryScreen(sessionId: widget.sessionId),
      ),
    );
    await _reload();
  }

  // ------------------------------------------------------------------ interacción de anotación

  void _onPlayerTap(PlayerRow player) {
    if (_mode == 'play') {
      final pending = _pending;
      if (pending == null) {
        _showMessage(
          'Primero toca el resultado de arriba y luego la jugadora.',
        );
        return;
      }
      if (_challengeCompleteFor(player.id)) {
        final attempts = _challenge?.attempts ?? 0;
        _showMessage(
          '${player.shortName} ya completó los $attempts intentos del reto.',
        );
        return;
      }
      HapticFeedback.selectionClick();
      // La jugadora se marca en el momento de asignarle la jugada y se desmarca al instante;
      // el resultado elegido también se limpia para empezar de nuevo con todo en blanco.
      setState(() {
        _flashPlayerId = player.id;
        _playPlayerId = player.id;
        _pending = null;
      });
      _flashTimer?.cancel();
      _flashTimer = Timer(const Duration(milliseconds: 450), () {
        if (mounted) setState(() => _flashPlayerId = null);
      });
      _recordAction(player, pending.fundamental, pending.outcome);
      return;
    }
    HapticFeedback.selectionClick();
    setState(() => _selectedPlayerId = player.id);
  }

  void _onModeChanged(String mode) {
    if (mode == _mode) return;
    HapticFeedback.selectionClick();
    setState(() {
      _mode = mode;
      _pending = null;
      _flashPlayerId = null;
      _flashTimer?.cancel();
      _flashOutcome = null;
      _flashOutcomeTimer?.cancel();
      if (mode == 'player' &&
          (_selectedPlayerId == null ||
              !_players.any((p) => p.id == _selectedPlayerId))) {
        _selectedPlayerId =
            _playPlayerId ?? (_players.isEmpty ? null : _players.first.id);
      }
    });
  }

  void _onFundamentalTap(String code) {
    HapticFeedback.selectionClick();
    setState(() {
      _activeFundamental = code;
      _fundamentalTouched = true;
      // Si estaba esperando jugadora con otro fundamento, se cancela para no anotar algo distinto.
      if (_pending != null && _pending!.fundamental.fundamental != code) {
        _pending = null;
      }
    });
  }

  void _onOutcomeTap(FundamentalOption fundamental, OutcomeOption outcome) {
    if (_mode == 'play') {
      HapticFeedback.selectionClick();
      setState(() {
        final current = _pending;
        final isSame =
            current != null &&
            current.fundamental.fundamental == fundamental.fundamental &&
            current.outcome.rating == outcome.rating;
        // Tocar el mismo resultado otra vez lo deselecciona (vuelve a blanco).
        _pending = isSame ? null : (fundamental: fundamental, outcome: outcome);
      });
      return;
    }
    final selected = _playerById(_selectedPlayerId);
    if (selected == null) {
      _showMessage('Primero elige una jugadora en la tira de abajo.');
      return;
    }
    // Se resalta el resultado tocado y, al terminar de registrarlo, vuelve a blanco.
    setState(() {
      _flashOutcome = (
        fundamental: fundamental.fundamental,
        rating: outcome.rating,
      );
    });
    _flashOutcomeTimer?.cancel();
    _flashOutcomeTimer = Timer(const Duration(milliseconds: 450), () {
      if (mounted) setState(() => _flashOutcome = null);
    });
    _recordAction(selected, fundamental, outcome);
  }

  // ------------------------------------------------------------------ construcción de la UI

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

    ref.listen<SyncState>(syncControllerProvider, (previous, next) {
      if (previous?.syncing == true && !next.syncing) {
        _reload();
      }
    });

    final isOpen = session.isOpen;
    final syncState = ref.watch(syncControllerProvider);
    final offline = ref.watch(offlineProvider);
    final totalPending = syncState.pending;
    final eyebrow = isOpen
        ? (totalPending > 0
              ? 'EN CURSO · $totalPending SIN ENVIAR'
              : 'EN CURSO')
        : 'CERRADA';

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              eyebrow,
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
        actions: [
          // La opción de sincronizar solo aparece sin conexión (o si falló la última sync).
          if (offline)
            IconButton(
              tooltip: 'Reintentar sincronización',
              icon: syncState.syncing
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 3),
                    )
                  : const Icon(Icons.cloud_sync_outlined),
              onPressed: syncState.syncing ? null : _syncNow,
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
      body: isOpen ? _buildOpenBody(session) : _buildClosedBody(session),
    );
  }

  Widget _buildClosedBody(SessionRow session) {
    final membership = ref.watch(authControllerProvider).membership;
    final canReopen =
        membership != null &&
        (membership.isAdmin || membership.roles.contains('Coach'));
    final active = _activeActions;
    final playersWithActions = active.map((a) => a.playerId).toSet().length;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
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
                  'La sesión está cerrada: puedes consultar el resumen, pero no anotar nuevas acciones.',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Text(
              '${active.length} acciones anotadas · $playersWithActions jugadoras con registro',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
          onPressed: _openSummary,
          icon: const Icon(Icons.summarize_outlined),
          label: const Text('Ver resumen de la sesión'),
        ),
        if (canReopen) ...[
          const SizedBox(height: 10),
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
        ],
      ],
    );
  }

  Widget _buildOpenBody(SessionRow session) {
    final active = _activeActions;
    final ActionRow? lastAction = active.isEmpty ? null : active.last;
    final multiplePlayersWithActions =
        active.map((a) => a.playerId).toSet().length > 1;

    return SafeArea(
      top: false,
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              children: [
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(
                      value: 'player',
                      label: Text('Por jugadora'),
                      icon: Icon(Icons.person_outline),
                    ),
                    ButtonSegment(
                      value: 'play',
                      label: Text('Por jugada'),
                      icon: Icon(Icons.bolt),
                    ),
                  ],
                  selected: {_mode},
                  onSelectionChanged: (value) => _onModeChanged(value.first),
                ),
                const SizedBox(height: 6),
                Text(
                  _mode == 'player'
                      ? 'Elige la jugadora en la tira de abajo y toca el resultado. Si repite el mismo fundamento es 1 toque.'
                      : 'Toca un resultado (se marca en color) y luego la jugadora en la tira de abajo. Al asignarla, todo vuelve a blanco.',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.inkSoft,
                  ),
                ),
                if (_challenge != null) ...[
                  const SizedBox(height: 10),
                  _challengeCard(),
                ],
                const SizedBox(height: 12),
                _fundamentalsGrid(),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Resultado de ${_activeFundamentalOption.label}',
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.inkSoft,
                        ),
                      ),
                    ),
                    if (_mode == 'player' && _selectedPlayerId != null)
                      Text(
                        'Jugadora: ${_playerById(_selectedPlayerId)?.shortName ?? ''}',
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink,
                        ),
                      )
                    else if (_mode == 'play' && _pending != null)
                      Text(
                        'Elegido: ${_pending!.outcome.label}',
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.primary,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                _outcomesGrid(),
                if (lastAction != null) ...[
                  const SizedBox(height: 12),
                  _UndoBar(
                    action: lastAction,
                    playerName:
                        _playerById(lastAction.playerId)?.shortName ?? '',
                    onUndo: () => _undoAction(lastAction),
                  ),
                ],
                const SizedBox(height: 12),
                _attendanceTile(),
                const SizedBox(height: 8),
                _statsTile(),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                  ),
                  onPressed: _openSummary,
                  icon: const Icon(Icons.summarize_outlined),
                  label: const Text('Ver resumen de la sesión'),
                ),
                if (multiplePlayersWithActions) ...[
                  const SizedBox(height: 8),
                  const Text(
                    'Lo que anotan las demás personas aparece solo en unos segundos.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.inkSoft,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
              ],
            ),
          ),
          _playerStrip(),
        ],
      ),
    );
  }

  Widget _challengeCard() {
    final challenge = _challenge!;
    final selected = _activePlayer;
    final done = selected == null ? 0 : _challengeDoneFor(selected.id);
    final complete = done >= challenge.attempts && challenge.attempts > 0;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: complete ? AppColors.successTint : AppColors.primaryTint,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: complete ? AppColors.success : AppColors.primary,
          width: 1.5,
        ),
      ),
      child: Row(
        children: [
          Icon(
            complete ? Icons.check_circle_outline : Icons.timer_outlined,
            color: complete ? AppColors.success : AppColors.primary,
            size: 28,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'RETO · ${challenge.name.toUpperCase()}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.2,
                    color: complete ? AppColors.success : AppColors.primary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  selected == null
                      ? '${challenge.attempts} intentos'
                      : '${selected.shortName} · $done / ${challenge.attempts} intentos${complete ? ' · completado' : ''}',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink,
                  ),
                ),
                if (challenge.fundamental != null)
                  Text(
                    'Fundamento: ${_fundamentalOrNull(challenge.fundamental!)?.label ?? challenge.fundamental}',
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
    );
  }

  Widget _fundamentalsGrid() {
    final isOpen = _session?.isOpen ?? false;
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      childAspectRatio: 2.15,
      children: [
        for (final fundamental in fundamentalCatalog)
          _fundamentalButton(fundamental, isOpen),
      ],
    );
  }

  Widget _fundamentalButton(FundamentalOption fundamental, bool isOpen) {
    final selected = fundamental.fundamental == _activeFundamental;
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        backgroundColor: selected ? AppColors.ink : AppColors.canvas,
        foregroundColor: selected ? AppColors.canvas : AppColors.ink,
        side: BorderSide(
          color: selected ? AppColors.ink : AppColors.hairline,
          width: selected ? 2 : 1.5,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      onPressed: isOpen
          ? () => _onFundamentalTap(fundamental.fundamental)
          : null,
      child: Row(
        children: [
          Icon(
            _fundamentalIcon(fundamental.fundamental),
            size: 21,
            color: selected ? AppColors.primaryTint : AppColors.primary,
          ),
          const SizedBox(width: 5),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                fundamental.label,
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _outcomesGrid() {
    final fundamental = _activeFundamentalOption;
    final isOpen = _session?.isOpen ?? false;
    final selected = _mode == 'player' ? _playerById(_selectedPlayerId) : null;
    final pending = _pending;
    final blockedByChallenge =
        _mode == 'player' &&
        selected != null &&
        _challengeCompleteFor(selected.id);
    final enabledBase = isOpen && !blockedByChallenge;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (blockedByChallenge)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              '${selected.shortName} ya completó los ${_challenge?.attempts ?? 0} intentos del reto. Elige otra jugadora.',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.success,
              ),
            ),
          ),
        LayoutBuilder(
          builder: (context, constraints) {
            const spacing = 10.0;
            final width = (constraints.maxWidth - spacing) / 2;
            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: [
                for (final outcome in fundamental.outcomes)
                  SizedBox(
                    width: width,
                    child: _outcomeButton(
                      fundamental,
                      outcome,
                      enabled: enabledBase,
                      selected: _mode == 'play'
                          ? (pending != null &&
                                pending.fundamental.fundamental ==
                                    fundamental.fundamental &&
                                pending.outcome.rating == outcome.rating)
                          : (_flashOutcome != null &&
                                _flashOutcome!.fundamental ==
                                    fundamental.fundamental &&
                                _flashOutcome!.rating == outcome.rating),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _outcomeButton(
    FundamentalOption fundamental,
    OutcomeOption outcome, {
    required bool enabled,
    required bool selected,
  }) {
    // Todos los resultados están en blanco; solo el que se toca (en «Por jugada») se pinta
    // con el color de acento para saber exactamente cuál se eligió. Al asignarlo, vuelve a blanco.
    final Color background = selected ? AppColors.primary : AppColors.canvas;
    final Color foreground = selected ? AppColors.onPrimary : AppColors.ink;
    final Color border = selected ? AppColors.primary : AppColors.ink;

    return Opacity(
      opacity: enabled ? 1 : 0.38,
      child: SizedBox(
        height: 62,
        child: FilledButton(
          style:
              FilledButton.styleFrom(
                backgroundColor: background,
                foregroundColor: foreground,
                disabledBackgroundColor: background,
                disabledForegroundColor: foreground,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ).copyWith(
                side: WidgetStatePropertyAll(
                  BorderSide(color: border, width: 2),
                ),
              ),
          onPressed: enabled ? () => _onOutcomeTap(fundamental, outcome) : null,
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: foreground.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                ),
                child: Text(
                  '${outcome.rating}',
                  style: TextStyle(
                    fontFamily: kDisplayFont,
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                    height: 1,
                    color: foreground,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  outcome.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    height: 1.05,
                    color: foreground,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _playerStrip() {
    final pending = _pending;
    return Container(
      decoration: BoxDecoration(
        color: pending != null ? AppColors.primaryTint : AppColors.canvas,
        border: const Border(top: BorderSide(color: AppColors.hairline)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  pending != null
                      ? '¿Quién hizo ${pending.fundamental.label} · ${pending.outcome.label}?'
                      : (_mode == 'play'
                            ? 'Jugadoras · elige primero un resultado de arriba'
                            : 'Jugadoras · toca para elegir'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: pending != null
                        ? AppColors.primary
                        : AppColors.inkSoft,
                  ),
                ),
              ),
              if (pending != null)
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    foregroundColor: AppColors.primary,
                  ),
                  onPressed: () => setState(() => _pending = null),
                  child: const Text('Cancelar'),
                ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 64,
            child: _players.isEmpty
                ? const Center(
                    child: Text(
                      'No hay jugadoras convocadas en esta sesión.',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  )
                : ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _players.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, index) =>
                        _stripChip(_players[index]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _stripChip(PlayerRow player) {
    // En «Por jugadora» queda marcada la jugadora elegida; en «Por jugada» la marca dura
    // solo el instante en que se le asigna la acción (después nadie queda seleccionado).
    final selected = _mode == 'player'
        ? player.id == _selectedPlayerId
        : player.id == _flashPlayerId;
    final count = _actionCountFor(player.id);
    final complete = _challengeCompleteFor(player.id);
    final Color foreground = selected ? AppColors.canvas : AppColors.ink;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => _onPlayerTap(player),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? AppColors.ink : AppColors.surface,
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
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  player.shortName,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: foreground,
                  ),
                ),
                Text(
                  complete ? 'Reto completo' : '$count acc.',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: complete
                        ? (selected ? AppColors.successTint : AppColors.success)
                        : (selected
                              ? AppColors.canvas.withValues(alpha: 0.8)
                              : AppColors.inkSoft),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _attendanceTile() {
    final present = _players
        .where((p) => _attendance[p.id]?.status == 'Present')
        .length;
    return Card(
      margin: EdgeInsets.zero,
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        tilePadding: const EdgeInsets.symmetric(horizontal: 14),
        childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        leading: const Icon(
          Icons.how_to_reg_outlined,
          color: AppColors.primary,
        ),
        title: Text(
          'Asistencia · $present de ${_players.length} presentes',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        subtitle: const Text(
          'Aparte del panel para no estorbar al anotar.',
          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
        ),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46)),
              onPressed: _markAllPresent,
              icon: const Icon(Icons.done_all),
              label: const Text('Marcar todas presentes'),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final player in _players) _attendanceChip(player, true),
            ],
          ),
        ],
      ),
    );
  }

  Widget _statsTile() {
    final selected = _activePlayer;
    final actions = selected == null
        ? <ActionRow>[]
        : _activeActions.where((a) => a.playerId == selected.id).toList();
    return Card(
      margin: EdgeInsets.zero,
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        tilePadding: const EdgeInsets.symmetric(horizontal: 14),
        childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        leading: const Icon(Icons.insights_outlined, color: AppColors.primary),
        title: Text(
          selected == null
              ? 'Estadísticas en vivo'
              : 'Estadísticas en vivo · ${selected.shortName}',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        subtitle: Text(
          selected == null
              ? (_mode == 'play'
                    ? 'Se muestran de la última jugadora a la que anotes una acción.'
                    : 'Elige una jugadora para ver sus indicadores.')
              : (_mode == 'play'
                    ? '${actions.length} acciones de ${selected.shortName} (última asignada)'
                    : '${actions.length} acciones de ${selected.shortName}'),
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
        ),
        children: [_LiveStats(actions: actions)],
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
}

class _UndoBar extends StatelessWidget {
  const _UndoBar({
    required this.action,
    required this.playerName,
    required this.onUndo,
  });

  final ActionRow action;
  final String playerName;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final fundamental = _fundamentalOrNull(action.fundamental);
    String outcomeLabel = '${action.rating}';
    if (fundamental != null) {
      for (final o in fundamental.outcomes) {
        if (o.rating == action.rating) outcomeLabel = o.label;
      }
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      decoration: BoxDecoration(
        color: AppColors.ink,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Última: ${fundamental?.label ?? action.fundamental} · $outcomeLabel — $playerName',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: AppColors.canvas,
              ),
            ),
          ),
          TextButton.icon(
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 48),
              foregroundColor: AppColors.canvas,
              backgroundColor: AppColors.canvas.withValues(alpha: 0.12),
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            onPressed: onUndo,
            icon: const Icon(Icons.undo, size: 20),
            label: const Text(
              'Deshacer',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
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

class _LiveStats extends StatelessWidget {
  const _LiveStats({required this.actions});
  final List<ActionRow> actions;

  @override
  Widget build(BuildContext context) {
    final aggregate = ActionAggregate.fromActions(
      actions.map((a) => (a.fundamental, a.rating)),
    );
    final indicators = StatIndicators.compute(aggregate);
    final hasData = aggregate.totalActions > 0;

    if (!hasData) {
      return const Align(
        alignment: Alignment.centerLeft,
        child: Text(
          'Sin datos todavía: anota la primera acción de esta jugadora.',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _IndicatorRow('Calidad de saque', indicators.serveQuality.display),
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
