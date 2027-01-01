import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/api/api_client.dart';
import '../../../core/auth/auth_controller.dart';
import '../../../core/models/models.dart';
import '../../../core/sync/sync_controller.dart';
import '../../../core/utils/format.dart';

/// Hoja «Nueva sesión»: permite crear Práctica libre, Reto medible o Partido,
/// opcionalmente vinculada a una ocurrencia del calendario. Se crea primero en la base local
/// (funciona sin internet) y se encola su sincronización.
class NewSessionSheet extends ConsumerStatefulWidget {
  const NewSessionSheet({super.key, required this.team});

  final TeamRow team;

  @override
  ConsumerState<NewSessionSheet> createState() => _NewSessionSheetState();
}

class _NewSessionSheetState extends ConsumerState<NewSessionSheet> {
  static const _types = [
    ('PracticeFree', 'Práctica libre', Icons.sports_volleyball_outlined),
    ('MeasurableChallenge', 'Reto medible', Icons.timer_outlined),
    ('Match', 'Partido', Icons.emoji_events_outlined),
  ];

  String _type = 'PracticeFree';
  String? _occurrenceId;
  String? _challengeId;
  final _opponent = TextEditingController();
  List<OccurrenceRow> _occurrences = [];
  List<Map<String, dynamic>> _challenges = [];
  bool _loading = true;
  bool _loadingChallenges = false;
  String? _challengesError;
  String? _error;
  bool _creating = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _opponent.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final occ = await ref.read(localDbProvider).teamOccurrences(widget.team.id);
    if (!mounted) return;
    setState(() {
      _occurrences = occ;
      _loading = false;
    });
  }

  Future<void> _loadChallenges() async {
    if (_challenges.isNotEmpty || _loadingChallenges) return;
    setState(() {
      _loadingChallenges = true;
      _challengesError = null;
    });
    final db = ref.read(localDbProvider);
    try {
      final raw = await ref.read(apiClientProvider).challengeDefinitions();
      final items = raw
          .map((e) => Map<String, dynamic>.from(e as Map))
          .where((c) => c['isActive'] != false)
          .toList();
      // Se guardan en el dispositivo para poder mostrar y crear retos aunque luego no haya internet.
      for (final c in items) {
        await db.upsertChallengeDefinition(c);
      }
      if (!mounted) return;
      setState(() {
        _challenges = items;
        _loadingChallenges = false;
      });
    } catch (e) {
      // Sin conexión: usa las definiciones que ya se hayan sincronizado antes.
      // Si la base local fallara, se muestra el error sin dejar la hoja colgada.
      List<ChallengeDefRow> local;
      try {
        local = await db.challengeDefinitions();
      } catch (_) {
        local = const [];
      }
      if (!mounted) return;
      setState(() {
        _loadingChallenges = false;
        if (local.isNotEmpty) {
          _challenges = [
            for (final c in local)
              {
                'id': c.id,
                'name': c.name,
                'attempts': c.attempts,
                'isActive': true,
              },
          ];
        } else {
          _challengesError =
              'Sin conexión y no hay retos guardados en el dispositivo. ${ApiClient.messageOf(e)}';
        }
      });
    }
  }

  Future<void> _create() async {
    if (_type == 'MeasurableChallenge' && _challengeId == null) {
      setState(() => _error = 'Elige el reto medible.');
      return;
    }

    setState(() {
      _creating = true;
      _error = null;
    });

    try {
      final db = ref.read(localDbProvider);
      if (_occurrenceId != null &&
          await db.hasSessionForOccurrence(_occurrenceId!)) {
        setState(() {
          _creating = false;
          _error =
              'Ese evento del calendario ya tiene una sesión creada. Elige otro o «Sin evento».';
        });
        return;
      }

      final opponent = _type == 'Match' ? _opponent.text.trim() : '';
      final sessionId = await db.startLocalSession(
        widget.team.id,
        sessionType: _type,
        occurrenceId: _occurrenceId,
        challengeDefinitionId: _type == 'MeasurableChallenge'
            ? _challengeId
            : null,
        opponent: opponent.isEmpty ? null : opponent,
      );
      await ref.read(syncControllerProvider.notifier).refreshPendingOnly();
      unawaited(ref.read(syncControllerProvider.notifier).refreshAll());
      if (mounted) Navigator.of(context).pop(sessionId);
    } catch (e) {
      if (mounted) {
        setState(() {
          _creating = false;
          _error = ApiClient.messageOf(e);
        });
      }
    }
  }

  Widget _typeChip(String value, String label, IconData icon) {
    final selected = _type == value;
    return ChoiceChip(
      showCheckmark: false,
      selected: selected,
      selectedColor: AppColors.ink,
      backgroundColor: AppColors.canvas,
      side: const BorderSide(color: AppColors.hairline),
      labelStyle: TextStyle(
        fontFamily: kBodyFont,
        fontSize: 14,
        fontWeight: FontWeight.w700,
        color: selected ? AppColors.canvas : AppColors.ink,
      ),
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 18,
            color: selected ? AppColors.canvas : AppColors.ink,
          ),
          const SizedBox(width: 6),
          Text(label),
        ],
      ),
      onSelected: (_) {
        setState(() {
          _type = value;
          _error = null;
        });
        if (value == 'MeasurableChallenge') unawaited(_loadChallenges());
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    const eyebrow = TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w800,
      letterSpacing: 1.4,
      color: AppColors.primary,
    );

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Nueva sesión · ${widget.team.name}',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Puedes crear varias sesiones el mismo día: práctica libre, reto medible o partido.',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: AppColors.inkSoft,
                ),
              ),
              const SizedBox(height: 16),
              const Text('TIPO DE SESIÓN', style: eyebrow),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [for (final t in _types) _typeChip(t.$1, t.$2, t.$3)],
              ),
              if (_type == 'Match') ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _opponent,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Rival (opcional)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
              if (_type == 'MeasurableChallenge') ...[
                const SizedBox(height: 12),
                if (_loadingChallenges) const LinearProgressIndicator(),
                if (_challengesError != null)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _challengesError!,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.danger,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: _loadChallenges,
                        child: const Text('Reintentar'),
                      ),
                    ],
                  ),
                if (_challenges.isNotEmpty)
                  DropdownButtonFormField<String>(
                    key: ValueKey(
                      'challenge-$_challengeId-${_challenges.length}',
                    ),
                    initialValue: _challengeId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Reto',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final c in _challenges)
                        DropdownMenuItem(
                          value: c['id'] as String,
                          child: Text(
                            '${c['name']} · ${c['attempts']} intentos',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) => setState(() => _challengeId = v),
                  ),
                if (!_loadingChallenges &&
                    _challengesError == null &&
                    _challenges.isEmpty)
                  const Text(
                    'No hay retos definidos en la academia. Crea uno desde la administración para usar este tipo de sesión.',
                    style: TextStyle(fontSize: 13, color: AppColors.inkSoft),
                  ),
              ],
              const SizedBox(height: 16),
              const Text('EVENTO DEL CALENDARIO (OPCIONAL)', style: eyebrow),
              const SizedBox(height: 8),
              if (_loading)
                const LinearProgressIndicator()
              else
                DropdownButtonFormField<String>(
                  key: ValueKey(
                    'occ-${_occurrenceId ?? ''}-${_occurrences.length}',
                  ),
                  initialValue: _occurrenceId ?? '',
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Vincular a evento',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('Sin evento (sesión suelta)'),
                    ),
                    for (final o in _occurrences)
                      DropdownMenuItem(
                        value: o.id,
                        child: Text(
                          '${o.title} · ${formatDateTime(o.startsAt)}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(
                    () => _occurrenceId = (v == null || v.isEmpty) ? null : v,
                  ),
                ),
              const SizedBox(height: 8),
              const Text(
                'Al vincularlo, la sesión usa la fecha del evento y hereda los avisos de ausencia de los acudientes.',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: AppColors.inkSoft,
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    _error!,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.danger,
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(56),
                ),
                onPressed: _creating ? null : _create,
                icon: _creating
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 3,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.play_arrow_rounded),
                label: Text(_creating ? 'Creando…' : 'Iniciar sesión'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
