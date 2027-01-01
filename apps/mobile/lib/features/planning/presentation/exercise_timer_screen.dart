import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/theme.dart';
import '../../../core/models/planning_models.dart';

/// Resultado de ejecutar un ejercicio con el temporizador.
class ExerciseRunResult {
  const ExerciseRunResult({
    required this.status,
    required this.startedAt,
    required this.completedAt,
    required this.elapsedSeconds,
  });

  /// Done (terminado) o Skipped (saltado).
  final String status;
  final String startedAt;
  final String completedAt;
  final int elapsedSeconds;
}

/// Temporizador de un ejercicio: alterna series de trabajo y descanso según la duración y el
/// descanso recomendado. Avisa con vibración y sonido al cambiar de fase.
class ExerciseTimerScreen extends StatefulWidget {
  const ExerciseTimerScreen({super.key, required this.item});

  final PlanItem item;

  @override
  State<ExerciseTimerScreen> createState() => _ExerciseTimerScreenState();
}

class _ExerciseTimerScreenState extends State<ExerciseTimerScreen> {
  late final DateTime _itemStartedAt = DateTime.now();
  int _set = 1;
  bool _rest = false;
  bool _running = true;
  int _phaseTotal = 1;
  int _remaining = 1;
  DateTime? _phaseEndsAt;
  Timer? _ticker;
  AudioPlayer? _player;

  PlanItem get _item => widget.item;

  @override
  void initState() {
    super.initState();
    try {
      _player = AudioPlayer();
    } catch (_) {
      _player = null;
    }
    _startPhase(rest: false, seconds: _item.durationSeconds);
    _ticker = Timer.periodic(const Duration(milliseconds: 150), (_) => _tick());
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _player?.dispose();
    super.dispose();
  }

  Future<void> _playSound(String asset) async {
    try {
      final player = _player;
      if (player == null) return;
      await player.stop();
      await player.play(AssetSource('sounds/$asset'));
    } catch (_) {
      // Si el audio no está disponible, la vibración y la pantalla siguen avisando.
    }
  }

  void _startPhase({required bool rest, required int seconds}) {
    _rest = rest;
    _phaseTotal = seconds < 1 ? 1 : seconds;
    _remaining = _phaseTotal;
    _phaseEndsAt = DateTime.now().add(
      Duration(milliseconds: _phaseTotal * 1000),
    );
    _running = true;
  }

  void _tick() {
    if (!_running || _phaseEndsAt == null || !mounted) return;
    final ms = _phaseEndsAt!.difference(DateTime.now()).inMilliseconds;
    final remaining = ms <= 0 ? 0 : (ms / 1000).ceil();
    if (remaining != _remaining) {
      setState(() => _remaining = remaining);
    }
    if (ms <= 0) {
      _onPhaseEnd();
    }
  }

  void _onPhaseEnd() {
    if (!mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    if (!_rest) {
      // Terminó una serie de trabajo.
      HapticFeedback.heavyImpact();
      unawaited(_playSound('beep.wav'));
      if (_item.restSeconds > 0) {
        setState(() => _startPhase(rest: true, seconds: _item.restSeconds));
        return;
      }
      _advanceAfterRest();
      return;
    }

    // Terminó un descanso.
    HapticFeedback.heavyImpact();
    unawaited(_playSound('rest_end.wav'));
    _advanceAfterRest();
  }

  void _advanceAfterRest() {
    if (_set < _item.sets) {
      setState(() {
        _set++;
        _startPhase(rest: false, seconds: _item.durationSeconds);
      });
      return;
    }
    _finish('Done');
  }

  void _skipRest() {
    if (!_rest) return;
    HapticFeedback.selectionClick();
    _advanceAfterRest();
  }

  void _togglePause() {
    if (_running) {
      final ms = _phaseEndsAt?.difference(DateTime.now()).inMilliseconds ?? 0;
      final remaining = ms <= 0 ? 0 : (ms / 1000).ceil();
      setState(() {
        _running = false;
        _remaining = remaining;
      });
    } else {
      setState(() {
        _running = true;
        _phaseEndsAt = DateTime.now().add(
          Duration(milliseconds: (_remaining < 1 ? 1 : _remaining) * 1000),
        );
      });
    }
  }

  void _finish(String status) {
    _ticker?.cancel();
    _ticker = null;
    final now = DateTime.now();
    final result = ExerciseRunResult(
      status: status,
      startedAt: _itemStartedAt.toUtc().toIso8601String(),
      completedAt: now.toUtc().toIso8601String(),
      elapsedSeconds: now.difference(_itemStartedAt).inSeconds,
    );
    if (mounted) Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final isWork = !_rest;
    final phaseColor = isWork ? AppColors.primary : AppColors.success;
    final progress = _phaseTotal <= 0
        ? 0.0
        : ((_phaseTotal - _remaining) / _phaseTotal).clamp(0.0, 1.0);

    return Scaffold(
      backgroundColor: AppColors.ink,
      appBar: AppBar(
        backgroundColor: AppColors.ink,
        foregroundColor: AppColors.canvas,
        title: const Text(
          'Temporizador',
          style: TextStyle(
            fontFamily: kDisplayFont,
            fontSize: 24,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _item.name,
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.canvas,
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _item.sets > 1 ? 'Serie $_set de ${_item.sets}' : 'Serie única',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppColors.primaryTint,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: phaseColor,
                    borderRadius: BorderRadius.circular(30),
                  ),
                  child: Text(
                    isWork ? 'TRABAJO' : 'DESCANSO',
                    style: const TextStyle(
                      color: AppColors.onPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.6,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    formatClock(_remaining),
                    style: const TextStyle(
                      fontFamily: kDisplayFont,
                      fontSize: 128,
                      fontWeight: FontWeight.w800,
                      height: 1,
                      color: AppColors.canvas,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              LinearProgressIndicator(
                value: progress,
                minHeight: 10,
                borderRadius: BorderRadius.circular(6),
                backgroundColor: AppColors.canvas.withValues(alpha: 0.15),
                color: phaseColor,
              ),
              const SizedBox(height: 14),
              Text(
                isWork
                    ? (_item.restSeconds > 0
                          ? 'Al terminar: descanso ${formatClock(_item.restSeconds)}'
                          : 'Sin descanso entre series')
                    : 'Prepárate: vuelve el trabajo en ${formatClock(_remaining)}',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppColors.primaryTint,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(56),
                  backgroundColor: AppColors.primary,
                  foregroundColor: AppColors.onPrimary,
                ),
                onPressed: _togglePause,
                icon: Icon(_running ? Icons.pause : Icons.play_arrow),
                label: Text(
                  _running ? 'Pausar' : 'Reanudar',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              if (_rest)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    foregroundColor: AppColors.canvas,
                    side: const BorderSide(color: AppColors.canvas),
                  ),
                  onPressed: _skipRest,
                  icon: const Icon(Icons.skip_next),
                  label: const Text(
                    'Saltar descanso',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                )
              else
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    foregroundColor: AppColors.canvas,
                    side: const BorderSide(color: AppColors.canvas),
                  ),
                  onPressed: () => _finish('Done'),
                  icon: const Icon(Icons.check_circle_outline),
                  label: const Text(
                    'Terminar ejercicio',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              const SizedBox(height: 8),
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.primaryTint,
                ),
                onPressed: () => _finish('Skipped'),
                child: const Text(
                  'Saltar ejercicio',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
