import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/api/api_client.dart';
import '../../../core/auth/auth_controller.dart';
import '../../../core/models/models.dart';
import '../../../core/models/planning_models.dart';
import '../../../core/sync/sync_controller.dart';
import '../../../core/utils/format.dart';
import '../../planning/presentation/challenges_tab.dart';
import '../../planning/presentation/planning_sync.dart';

/// Hoja «Nueva sesión»: crea Práctica libre, Reto medible o Partido, opcionalmente vinculada a una
/// ocurrencia del calendario (de la que hereda tipo y plan sugerido) y con un plan de entrenamiento
/// opcional (se copia a la sesión para ejecutarlo con el temporizador, incluso sin conexión).
class NewSessionSheet extends ConsumerStatefulWidget {
  const NewSessionSheet({
    super.key,
    required this.team,
    this.initialOccurrence,
  });

  final TeamRow team;

  /// Ocurrencia del horario de hoy (si existe) que se preselecciona.
  final OccurrenceRow? initialOccurrence;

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
  String? _planId;
  final _opponent = TextEditingController();
  List<OccurrenceRow> _occurrences = [];
  List<Map<String, dynamic>> _challenges = [];
  List<TrainingPlanSummary> _plans = [];
  bool _loading = true;
  bool _loadingChallenges = false;
  String? _challengesError;
  String? _error;
  bool _creating = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialOccurrence != null) {
      _occurrenceId = widget.initialOccurrence!.id;
      _type = sessionTypeForEventType(widget.initialOccurrence!.type);
      _planId = widget.initialOccurrence!.planId;
    }
    _load();
  }

  @override
  void dispose() {
    _opponent.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final db = ref.read(localDbProvider);
    final occ = await db.teamOccurrences(widget.team.id);
    var plans = await db.planTemplates();
    if (plans.isEmpty) {
      try {
        plans = await refreshPlansCache(ref);
      } catch (_) {
        // Sin conexión se usa la caché local (puede estar vacía).
      }
    }
    if (!mounted) return;
    setState(() {
      _occurrences = occ;
      _plans = plans;
      _loading = false;
    });
    if (_type == 'MeasurableChallenge') unawaited(_loadChallenges());
  }

  void _applyOccurrence(String? id) {
    setState(() {
      _occurrenceId = id;
      _error = null;
      if (id == null) return;
      OccurrenceRow? occ;
      for (final o in _occurrences) {
        if (o.id == id) {
          occ = o;
          break;
        }
      }
      if (occ == null) return;
      _type = sessionTypeForEventType(occ.type);
      _planId =
          occ.planId != null &&
              _plans.any((p) => p.id == occ!.planId) &&
              compatiblePlanActivities(
                _type,
              ).contains(_plans.firstWhere((p) => p.id == occ!.planId).activity)
          ? occ.planId
          : null;
    });
    if (_type == 'MeasurableChallenge') unawaited(_loadChallenges());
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

  Future<void> _createChallenge() async {
    final body = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const ChallengeFormSheet(),
    );
    if (body == null || !mounted) return;
    try {
      final created = await ref
          .read(apiClientProvider)
          .createChallengeDefinition(body);
      final map = Map<String, dynamic>.from(created as Map);
      await ref.read(localDbProvider).upsertChallengeDefinition(map);
      if (!mounted) return;
      setState(() {
        _challenges = [..._challenges, map];
        _challengeId = map['id'] as String?;
        _challengesError = null;
        _error = null;
      });
      unawaited(ref.read(syncControllerProvider.notifier).refreshAll());
    } catch (e) {
      if (mounted) setState(() => _error = ApiClient.messageOf(e));
    }
  }

  /// Copia el plan elegido a la sesión local (offline) y luego intenta enviarlo al servidor.
  Future<void> _applyPlanAndPush(String sessionId, String? planId) async {
    try {
      final controller = ref.read(syncControllerProvider.notifier);
      await controller.refreshAll();
      if (!mounted) return;
      final db = ref.read(localDbProvider);
      if (planId != null && (await db.sessionPlanItems(sessionId)).isEmpty) {
        final template = await db.planTemplateItems(planId);
        if (template.isNotEmpty) {
          await db.replaceSessionPlanItems(
            sessionId,
            copyTemplateItems(template),
          );
        }
      }
      final items = await db.sessionPlanItems(sessionId);
      if (items.isEmpty) return;
      final raw = await ref.read(apiClientProvider).saveSessionPlan(sessionId, [
        for (final i in items) i.toInputJson(),
      ]);
      final data = SessionPlanData.fromJson(raw);
      // Solo se adoptan los ids del servidor si nadie ha empezado a ejecutar el plan.
      final current = await db.sessionPlanItems(sessionId);
      if (current.length == data.items.length &&
          current.every((i) => i.isPending)) {
        await db.replaceSessionPlanItems(sessionId, data.items);
      }
    } catch (_) {
      // Sin conexión: el plan queda en el teléfono y se enviará al guardar desde el plan de la sesión.
    }
  }

  Future<void> _create() async {
    if (_type == 'MeasurableChallenge' && _challengeId == null) {
      setState(
        () => _error = 'Elige el reto medible (o créalo con «Crear reto»).',
      );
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

      // El plan se copia de la plantilla a la sesión (queda disponible sin conexión).
      if (_planId != null) {
        final template = await db.planTemplateItems(_planId!);
        if (template.isNotEmpty) {
          await db.replaceSessionPlanItems(
            sessionId,
            copyTemplateItems(template),
          );
        }
      }

      await ref.read(syncControllerProvider.notifier).refreshPendingOnly();
      unawaited(_applyPlanAndPush(sessionId, _planId));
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
          // Si el plan elegido no es compatible con el nuevo tipo, se limpia.
          if (_planId != null) {
            final compatible = compatiblePlanActivities(value);
            final plan = _plans.where((p) => p.id == _planId).toList();
            if (plan.isEmpty || !compatible.contains(plan.first.activity)) {
              _planId = null;
            }
          }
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
    final compatibleActivities = compatiblePlanActivities(_type);
    final compatiblePlans = _plans
        .where((p) => compatibleActivities.contains(p.activity))
        .toList();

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
                'Puedes crear varias sesiones el mismo día: práctica libre, reto medible o partido. Opcionalmente aplícale un plan de entrenamiento.',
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
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          key: ValueKey(
                            'challenge-$_challengeId-${_challenges.length}',
                          ),
                          initialValue:
                              _challenges.any((c) => c['id'] == _challengeId)
                              ? _challengeId
                              : null,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Reto medible',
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
                      ),
                      IconButton(
                        tooltip: 'Crear reto medible',
                        onPressed: _createChallenge,
                        icon: const Icon(Icons.add_circle_outline),
                      ),
                    ],
                  )
                else if (!_loadingChallenges && _challengesError == null)
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'No hay retos medibles en la academia.',
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.inkSoft,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _createChallenge,
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('Crear reto'),
                      ),
                    ],
                  )
                else if (_challenges.isNotEmpty || _challengesError != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _createChallenge,
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Crear reto'),
                    ),
                  ),
              ],
              const SizedBox(height: 16),
              const Text('PLAN DE ENTRENAMIENTO (OPCIONAL)', style: eyebrow),
              const SizedBox(height: 8),
              if (compatiblePlans.isNotEmpty)
                DropdownButtonFormField<String>(
                  key: ValueKey(
                    'plan-${_planId ?? ''}-${compatiblePlans.length}-$_type',
                  ),
                  initialValue: compatiblePlans.any((p) => p.id == _planId)
                      ? _planId
                      : '',
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Aplicar plan',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('Sin plan (puedes armarlo en la sesión)'),
                    ),
                    for (final p in compatiblePlans)
                      DropdownMenuItem(
                        value: p.id,
                        child: Text(
                          '${p.name} · ${p.itemCount} ejercicios · ${formatMinutesText(p.totalSeconds)}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(
                    () => _planId = (v == null || v.isEmpty) ? null : v,
                  ),
                )
              else
                Text(
                  'No hay planes de tipo «${planActivityLabel(compatibleActivities.first)}» todavía. Créalos en Planificación → Planes.',
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.inkSoft,
                  ),
                ),
              if (_planId != null) ...[
                const SizedBox(height: 6),
                const Text(
                  'Los ejercicios del plan se copian a la sesión: podrás ejecutarlos con el temporizador (trabajo y descanso) aunque no haya conexión.',
                  style: TextStyle(fontSize: 12.5, color: AppColors.inkSoft),
                ),
              ],
              const SizedBox(height: 16),
              const Text(
                'EVENTO DEL CALENDARIO / HORARIO (OPCIONAL)',
                style: eyebrow,
              ),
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
                  onChanged: (v) =>
                      _applyOccurrence((v == null || v.isEmpty) ? null : v),
                ),
              const SizedBox(height: 8),
              const Text(
                'Al vincularlo a una franja del horario, la sesión hereda el tipo de actividad y el plan sugerido, y los avisos de ausencia de los acudientes.',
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
