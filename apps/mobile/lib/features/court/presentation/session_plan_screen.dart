import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../app/theme.dart';
import '../../../core/auth/auth_controller.dart';
import '../../../core/models/planning_models.dart';
import '../../../core/sync/sync_controller.dart';
import '../../planning/presentation/exercise_timer_screen.dart';
import '../../planning/presentation/plan_item_dialog.dart';
import '../../planning/presentation/planning_sync.dart';

const _uuid = Uuid();

/// Plan de la sesión: ejecución con temporizador (trabajo y descanso) y edición.
/// Funciona sin conexión: el plan queda cacheado en el dispositivo y las marcas de ejecución son locales
/// (se envían al servidor cuando hay red).
class SessionPlanScreen extends ConsumerStatefulWidget {
  const SessionPlanScreen({
    super.key,
    required this.sessionId,
    required this.teamName,
    this.sessionType = 'PracticeFree',
  });

  final String sessionId;
  final String teamName;
  final String sessionType;

  @override
  ConsumerState<SessionPlanScreen> createState() => _SessionPlanScreenState();
}

class _SessionPlanScreenState extends ConsumerState<SessionPlanScreen> {
  bool _loading = true;
  List<PlanItem> _items = [];
  List<TrainingPlanSummary> _plans = [];
  List<DrillItem> _drills = [];
  bool _dirty = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = ref.read(localDbProvider);
    final api = ref.read(apiClientProvider);
    setState(() => _loading = true);
    var items = await db.sessionPlanItems(widget.sessionId);
    if (items.isEmpty) {
      // Sin caché local: intenta traer el plan del servidor (otro dispositivo lo guardó).
      try {
        final raw = await api.sessionPlan(widget.sessionId);
        final data = SessionPlanData.fromJson(raw);
        if (data.items.isNotEmpty) {
          await cacheServerSessionPlan(db, widget.sessionId, raw);
          items = await db.sessionPlanItems(widget.sessionId);
        }
      } catch (_) {
        // Sin conexión y sin plan local: el usuario puede crear el plan aquí mismo.
      }
    } else if (items.every((i) => i.isPending)) {
      // Auto-reparación: si el plan existe local pero no en el servidor, se envía.
      unawaited(_healServerPlan(items));
    }
    _plans = await db.planTemplates();
    _drills = await db.cachedDrills();
    if (!mounted) return;
    setState(() {
      _items = items;
      _dirty = false;
      _loading = false;
    });
  }

  Future<void> _healServerPlan(List<PlanItem> items) async {
    try {
      final api = ref.read(apiClientProvider);
      final raw = await api.sessionPlan(widget.sessionId);
      final remote = SessionPlanData.fromJson(raw);
      if (remote.items.isNotEmpty) return;
      await api.saveSessionPlan(widget.sessionId, [
        for (final i in items) i.toInputJson(),
      ]);
    } catch (_) {}
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  List<PlanItem> _withIds(List<PlanItem> items) => [
    for (final item in items)
      item.id == null ? item.copyWith(id: _uuid.v4()) : item,
  ];

  void _setItems(List<PlanItem> items, {bool dirty = true}) {
    setState(() {
      _items = _withIds(items);
      if (dirty) _dirty = true;
    });
  }

  int get _totalSeconds => _items.fold(0, (sum, i) => sum + i.totalSeconds);
  int get _doneCount => _items.where((i) => i.isDone).length;
  int get _skippedCount => _items.where((i) => i.isSkipped).length;

  Future<void> _savePlan() async {
    if (_saving) return;
    setState(() => _saving = true);
    final db = ref.read(localDbProvider);
    final items = _withIds(_items);
    await db.replaceSessionPlanItems(widget.sessionId, items);
    var synced = false;
    try {
      final raw = await ref.read(apiClientProvider).saveSessionPlan(
        widget.sessionId,
        [for (final i in items) i.toInputJson()],
      );
      final data = SessionPlanData.fromJson(raw);
      await db.replaceSessionPlanItems(widget.sessionId, data.items);
      if (!mounted) return;
      setState(() {
        _items = data.items;
        _dirty = false;
        _saving = false;
      });
      synced = true;
    } catch (_) {
      // Sin conexión: el plan queda guardado en el teléfono.
    }
    if (!mounted) return;
    if (!synced) {
      setState(() {
        _items = items;
        _saving = false;
      });
    }
    _toast(
      synced
          ? 'Plan guardado.'
          : 'Plan guardado en el teléfono. Se enviará al servidor cuando haya conexión.',
    );
  }

  Future<void> _applyTemplate() async {
    if (_plans.isEmpty) {
      try {
        _plans = await refreshPlansCache(ref);
      } catch (_) {}
      if (!mounted) return;
    }
    if (_plans.isEmpty) {
      _toast('No hay planes guardados. Créalos en Planificación → Planes.');
      return;
    }
    final compatible = compatiblePlanActivities(widget.sessionType);
    final preferred = _plans
        .where((p) => compatible.contains(p.activity))
        .toList();
    final options = preferred.isNotEmpty ? preferred : _plans;

    final picked = await showModalBottomSheet<TrainingPlanSummary>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Aplicar un plan guardado',
                style: Theme.of(
                  sheetContext,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              const Text(
                'Se copian sus ejercicios a esta sesión (puedes editarlos después; el plan original no cambia).',
                style: TextStyle(fontSize: 13, color: AppColors.inkSoft),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final plan in options)
                      Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          leading: Icon(
                            _activityIcon(plan.activity),
                            color: AppColors.primary,
                          ),
                          title: Text(
                            plan.name,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          subtitle: Text(
                            '${plan.activityLabel} · ${plan.itemCount} ejercicios · ${formatMinutesText(plan.totalSeconds)}',
                          ),
                          onTap: () => Navigator.of(sheetContext).pop(plan),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    final templateItems = await ref
        .read(localDbProvider)
        .planTemplateItems(picked.id);
    if (!mounted) return;
    if (templateItems.isEmpty) {
      _toast('Ese plan no tiene ejercicios.');
      return;
    }
    _setItems(copyTemplateItems(templateItems));
    _toast('Plan «${picked.name}» aplicado. Puedes editarlo o iniciarlo.');
  }

  IconData _activityIcon(String activity) => switch (activity) {
    'Training' => Icons.fitness_center,
    'Match' => Icons.emoji_events_outlined,
    'MeasurableChallenge' => Icons.timer_outlined,
    'Individual' => Icons.person_outline,
    _ => Icons.sports_volleyball_outlined,
  };

  Future<void> _addFromLibrary() async {
    if (_drills.isEmpty) {
      try {
        _drills = await refreshDrillsCache(ref);
      } catch (_) {}
      if (!mounted) return;
    }
    if (_drills.isEmpty) {
      _toast(
        'La biblioteca está vacía o sin conexión. Crea ejercicios en Planificación → Biblioteca o agrega uno personalizado.',
      );
      return;
    }
    final picked = await showModalBottomSheet<DrillItem>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Agregar de la biblioteca',
                style: Theme.of(
                  sheetContext,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final drill in _drills)
                      Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          leading: const Icon(
                            Icons.sports_volleyball_outlined,
                            color: AppColors.primary,
                          ),
                          title: Text(
                            drill.name,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            '${drillCategoryLabel(drill.category)} · ${formatWorkRest(durationSeconds: drill.durationSeconds, restSeconds: drill.restSeconds, sets: drill.sets)}',
                          ),
                          onTap: () => Navigator.of(sheetContext).pop(drill),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (picked != null && mounted) {
      _setItems([
        ..._items,
        PlanItem.fromDrill(picked).copyWith(id: _uuid.v4()),
      ]);
    }
  }

  Future<void> _addCustom() async {
    final item = await showPlanItemDialog(
      context,
      title: 'Ejercicio personalizado',
    );
    if (item != null && mounted) {
      _setItems([..._items, item.copyWith(id: _uuid.v4())]);
    }
  }

  Future<void> _editItem(int index) async {
    final edited = await showPlanItemDialog(context, initial: _items[index]);
    if (edited != null && mounted) {
      final copy = [..._items];
      copy[index] = edited.copyWith(
        id: edited.id ?? _uuid.v4(),
        clearRun: true,
      );
      _setItems(copy);
    }
  }

  void _moveItem(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _items.length) return;
    final copy = [..._items];
    final moved = copy.removeAt(index);
    copy.insert(target, moved);
    _setItems(copy);
  }

  void _removeItem(int index) {
    _setItems([..._items]..removeAt(index));
  }

  Future<void> _startItem(int index) async {
    final item = _items[index];
    if (item.id == null) return;
    final result = await Navigator.of(context).push<ExerciseRunResult>(
      MaterialPageRoute<ExerciseRunResult>(
        builder: (_) => ExerciseTimerScreen(item: item),
      ),
    );
    if (result == null || !mounted) return;

    final updated = item.copyWith(
      status: result.status,
      startedAt: result.startedAt,
      completedAt: result.completedAt,
      elapsedSeconds: result.elapsedSeconds,
    );
    final copy = [..._items];
    copy[index] = updated;
    await ref
        .read(localDbProvider)
        .updateSessionPlanItemRun(
          updated.id!,
          status: updated.status,
          startedAt: updated.startedAt,
          completedAt: updated.completedAt,
          elapsedSeconds: updated.elapsedSeconds,
        );
    if (!mounted) return;
    setState(() => _items = copy);

    // Aviso del siguiente ejercicio pendiente.
    PlanItem? next;
    for (final i in copy) {
      if (i.isPending) {
        next = i;
        break;
      }
    }
    if (result.status == 'Done') {
      _toast(
        next != null
            ? '«${item.name}» completado. Siguiente: ${next.name}.'
            : '¡Plan completado! $_doneCount de ${copy.length} ejercicios.',
      );
    }
    unawaited(_pushRun());
  }

  Future<void> _pushRun() async {
    try {
      final items = _items
          .where((i) => i.id != null && !i.isPending)
          .map(
            (i) => <String, dynamic>{
              'itemId': i.id,
              'status': i.status,
              'startedAt': i.startedAt,
              'completedAt': i.completedAt,
              'elapsedSeconds': i.elapsedSeconds,
            },
          )
          .toList();
      if (items.isEmpty) return;
      await ref
          .read(apiClientProvider)
          .saveSessionPlanRun(widget.sessionId, items);
      unawaited(ref.read(syncControllerProvider.notifier).refreshPendingOnly());
    } catch (_) {
      // Sin conexión: las marcas quedan en el dispositivo.
    }
  }

  Future<void> _resetRun() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Reiniciar plan'),
        content: const Text(
          '¿Quitar las marcas de ejecución? Todos los ejercicios vuelven a quedar pendientes.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Reiniciar'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final reset = [for (final i in _items) i.copyWith(clearRun: true)];
    await ref
        .read(localDbProvider)
        .replaceSessionPlanItems(widget.sessionId, reset);
    if (!mounted) return;
    setState(() => _items = reset);
  }

  @override
  Widget build(BuildContext context) {
    final workSeconds = _items.fold<int>(
      0,
      (s, i) => s + i.durationSeconds * i.sets,
    );
    final restSeconds = _items.fold<int>(
      0,
      (s, i) => s + i.restSeconds * i.sets,
    );

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'PLAN DE LA SESIÓN',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5,
                color: AppColors.inkSoft,
                fontFamily: kBodyFont,
              ),
            ),
            Text(
              widget.teamName.isEmpty ? 'Sesión' : widget.teamName,
              style: const TextStyle(
                fontFamily: kDisplayFont,
                fontSize: 26,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                    children: [
                      _summaryCard(workSeconds, restSeconds),
                      const SizedBox(height: 10),
                      if (_items.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Text(
                            'Esta sesión aún no tiene plan. Aplica un plan guardado (creado días antes en Planificación) o agrega ejercicios de la biblioteca o personalizados. El temporizador funciona sin conexión.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      for (var i = 0; i < _items.length; i++) _itemCard(i),
                      const SizedBox(height: 4),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(50),
                        ),
                        onPressed: _applyTemplate,
                        icon: const Icon(Icons.playlist_add_check),
                        label: const Text('Aplicar plan guardado'),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size.fromHeight(50),
                              ),
                              onPressed: _addFromLibrary,
                              icon: const Icon(
                                Icons.menu_book_outlined,
                                size: 20,
                              ),
                              label: const FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text('De la biblioteca'),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size.fromHeight(50),
                              ),
                              onPressed: _addCustom,
                              icon: const Icon(Icons.add, size: 20),
                              label: const FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text('Personalizado'),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (_doneCount + _skippedCount > 0) ...[
                        const SizedBox(height: 10),
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.inkSoft,
                          ),
                          onPressed: _resetRun,
                          icon: const Icon(Icons.restart_alt),
                          label: const Text('Reiniciar marcas del plan'),
                        ),
                      ],
                      const SizedBox(height: 8),
                      const Text(
                        'Consejo: toca «Iniciar» en el ejercicio actual. El temporizador cuenta el trabajo y el descanso recomendado, con vibración y sonido al cambiar de fase.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.inkSoft,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_dirty || _saving || _items.isNotEmpty)
                  SafeArea(
                    top: false,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                      decoration: const BoxDecoration(
                        color: AppColors.canvas,
                        border: Border(
                          top: BorderSide(color: AppColors.hairline),
                        ),
                      ),
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(52),
                        ),
                        onPressed: (_dirty && !_saving) ? _savePlan : null,
                        icon: _saving
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 3,
                                  color: Colors.white,
                                ),
                              )
                            : Icon(_dirty ? Icons.save_outlined : Icons.check),
                        label: Text(
                          _saving
                              ? 'Guardando…'
                              : (_dirty ? 'Guardar plan' : 'Plan guardado'),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _summaryCard(int workSeconds, int restSeconds) {
    final allDone = _items.isNotEmpty && _items.every((i) => i.isDone);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: allDone ? AppColors.successTint : AppColors.primaryTint,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                allDone ? Icons.emoji_events_outlined : Icons.timer_outlined,
                color: allDone ? AppColors.success : AppColors.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _items.isEmpty
                      ? 'Sin plan todavía'
                      : '${_items.length} ejercicio${_items.length == 1 ? '' : 's'} · trabajo ${formatMinutesText(workSeconds)} · descanso ${formatMinutesText(restSeconds)}',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          if (_items.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              allDone
                  ? '¡Plan completado! $_doneCount de ${_items.length} ejercicios hechos.'
                  : 'Hechos $_doneCount de ${_items.length}'
                        '${_skippedCount > 0 ? ' · saltados $_skippedCount' : ''}'
                        ' · tiempo total previsto ${formatMinutesText(_totalSeconds)}',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.inkSoft,
              ),
            ),
            if (_items.isNotEmpty) ...[
              const SizedBox(height: 6),
              LinearProgressIndicator(
                value: _items.isEmpty ? 0 : _doneCount / _items.length,
                minHeight: 8,
                borderRadius: BorderRadius.circular(4),
                backgroundColor: AppColors.canvas,
                color: allDone ? AppColors.success : AppColors.primary,
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _itemCard(int index) {
    final item = _items[index];
    final Color statusColor;
    final IconData statusIcon;
    if (item.isDone) {
      statusColor = AppColors.success;
      statusIcon = Icons.check_circle;
    } else if (item.isSkipped) {
      statusColor = AppColors.inkSoft;
      statusIcon = Icons.skip_next;
    } else {
      statusColor = AppColors.ink;
      statusIcon = Icons.play_circle_fill_outlined;
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: item.isDone || item.isSkipped
                    ? statusColor
                    : AppColors.ink,
                shape: BoxShape.circle,
              ),
              child: item.isDone || item.isSkipped
                  ? Icon(statusIcon, color: AppColors.canvas, size: 20)
                  : Text(
                      '${index + 1}',
                      style: const TextStyle(
                        color: AppColors.canvas,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      decoration: item.isSkipped
                          ? TextDecoration.lineThrough
                          : TextDecoration.none,
                    ),
                  ),
                  if (item.description != null)
                    Text(
                      item.description!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.inkSoft,
                      ),
                    ),
                  Text(
                    '${formatWorkRest(durationSeconds: item.durationSeconds, restSeconds: item.restSeconds, sets: item.sets)} · total ${formatClock(item.totalSeconds)}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                  if (item.isDone)
                    Text(
                      'Hecho${item.elapsedSeconds != null ? ' en ${formatClock(item.elapsedSeconds!)}' : ''}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.success,
                      ),
                    )
                  else if (item.isSkipped)
                    const Text(
                      'Saltado',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.inkSoft,
                      ),
                    ),
                ],
              ),
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (item.isPending || item.isSkipped)
                  Padding(
                    padding: const EdgeInsets.only(right: 8, bottom: 4),
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      onPressed: () => _startItem(index),
                      icon: const Icon(Icons.play_arrow_rounded, size: 20),
                      label: const Text(
                        'Iniciar',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                PopupMenuButton<String>(
                  tooltip: 'Opciones del ejercicio',
                  onSelected: (action) {
                    if (action == 'edit') {
                      _editItem(index);
                    } else if (action == 'up') {
                      _moveItem(index, -1);
                    } else if (action == 'down') {
                      _moveItem(index, 1);
                    } else if (action == 'remove') {
                      _removeItem(index);
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'edit',
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.edit_outlined),
                        title: Text('Editar'),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'up',
                      enabled: index > 0,
                      child: const ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.arrow_upward),
                        title: Text('Subir'),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'down',
                      enabled: index < _items.length - 1,
                      child: const ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.arrow_downward),
                        title: Text('Bajar'),
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'remove',
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.delete_outline,
                          color: AppColors.danger,
                        ),
                        title: Text(
                          'Quitar',
                          style: TextStyle(color: AppColors.danger),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
