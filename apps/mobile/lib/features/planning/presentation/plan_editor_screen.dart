import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/api/api_client.dart';
import '../../../core/auth/auth_controller.dart';
import '../../../core/models/models.dart';
import '../../../core/models/planning_models.dart';
import 'plan_item_dialog.dart';
import 'plans_tab.dart';
import 'planning_sync.dart';

int _planTotalSeconds(List<PlanItem> items) =>
    items.fold(0, (sum, i) => sum + i.totalSeconds);

/// Editor de una plantilla de plan: nombre, actividad, equipo, bloque objetivo, reto (si es reto medible)
/// y ejercicios ordenados con duración y descanso. Permite rellenar automáticamente hasta cubrir el bloque.
class PlanEditorScreen extends ConsumerStatefulWidget {
  const PlanEditorScreen({super.key, this.planId});

  final String? planId;

  @override
  ConsumerState<PlanEditorScreen> createState() => _PlanEditorScreenState();
}

class _PlanEditorScreenState extends ConsumerState<PlanEditorScreen> {
  final _name = TextEditingController();
  final _targetMinutes = TextEditingController();
  final _description = TextEditingController();

  String _activity = 'Training';
  String? _teamId;
  String? _challengeId;
  List<PlanItem> _items = [];
  List<DrillItem> _drills = [];
  List<ChallengeDefRow> _challenges = [];
  List<TeamRow> _teams = [];

  bool _loading = true;
  bool _saving = false;
  String? _error;

  bool get _isEditing => widget.planId != null;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _targetMinutes.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final db = ref.read(localDbProvider);
    try {
      if (_isEditing) {
        final raw = await ref
            .read(apiClientProvider)
            .trainingPlan(widget.planId!);
        final plan = TrainingPlanData.fromJson(raw);
        _name.text = plan.name;
        _activity = plan.activity;
        _teamId = plan.teamId;
        _challengeId = plan.challengeDefinitionId;
        _targetMinutes.text = plan.targetMinutes?.toString() ?? '';
        _description.text = plan.description ?? '';
        _items = List<PlanItem>.from(plan.items);
      }
      _teams = await db.teams();
      _challenges = await db.challengeDefinitions();
      _drills = await db.cachedDrills();
      if (!mounted) return;
      setState(() => _loading = false);
      // Refresca la biblioteca en segundo plano (si hay conexión).
      try {
        final fresh = await refreshDrillsCache(ref);
        if (mounted && fresh.isNotEmpty) setState(() => _drills = fresh);
      } catch (_) {}
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = ApiClient.messageOf(e);
      });
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  int? get _target => int.tryParse(_targetMinutes.text.trim());

  Future<void> _addCustom() async {
    final item = await showPlanItemDialog(context);
    if (item != null && mounted) {
      setState(() => _items = [..._items, item]);
    }
  }

  Future<void> _addFromLibrary() async {
    if (_drills.isEmpty) {
      try {
        _drills = await refreshDrillsCache(ref);
      } catch (_) {}
    }
    if (!mounted) return;
    if (_drills.isEmpty) {
      _toast(
        'La biblioteca está vacía. Crea ejercicios en la pestaña Biblioteca o agrega uno personalizado.',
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
                          leading: Icon(
                            planActivityIcon(drill.category),
                            color: AppColors.primary,
                          ),
                          title: Text(
                            drill.name,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            '${drillCategoryLabel(drill.category)} · ${formatWorkRest(durationSeconds: drill.durationSeconds, restSeconds: drill.restSeconds, sets: drill.sets)}'
                            '${drill.focus != null ? ' · ${drill.focus}' : ''}',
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
      setState(() => _items = [..._items, PlanItem.fromDrill(picked)]);
    }
  }

  void _fillBlock() {
    final target = _target;
    if (target == null || target <= 0) {
      _toast('Escribe primero la duración objetivo (bloque en minutos).');
      return;
    }
    if (_drills.isEmpty) {
      _toast(
        'La biblioteca está vacía: crea ejercicios en la pestaña Biblioteca para rellenar el bloque.',
      );
      return;
    }
    final added = autoFillPlan(
      current: _items,
      library: _drills,
      targetMinutes: target,
    );
    if (added.isEmpty) {
      _toast('El plan ya cubre el bloque de $target min.');
      return;
    }
    setState(() => _items = [..._items, ...added]);
    _toast(
      'Se agregaron ${added.length} ejercicios de la biblioteca. Puedes editarlos, quitarlos o reordenarlos.',
    );
  }

  Future<void> _editItem(int index) async {
    final item = _items[index];
    final edited = await showPlanItemDialog(context, initial: item);
    if (edited != null && mounted) {
      setState(() {
        final copy = [..._items];
        copy[index] = edited;
        _items = copy;
      });
    }
  }

  void _moveItem(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _items.length) return;
    setState(() {
      final copy = [..._items];
      final moved = copy.removeAt(index);
      copy.insert(target, moved);
      _items = copy;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _name.text.trim();
    final targetText = _targetMinutes.text.trim();
    final target = targetText.isEmpty ? null : int.tryParse(targetText);
    if (name.isEmpty) {
      _toast('Escribe el nombre del plan.');
      return;
    }
    if (targetText.isNotEmpty && (target == null || target < 1)) {
      _toast('La duración objetivo debe ser un número de minutos mayor que 0.');
      return;
    }
    if (_activity == 'MeasurableChallenge' && _challengeId == null) {
      _toast('Elige el reto medible del plan (o créalo en la pestaña Retos).');
      return;
    }
    if (_items.isEmpty) {
      _toast('Agrega al menos un ejercicio al plan.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final desc = _description.text.trim();
      final body = <String, dynamic>{
        'teamId': _teamId,
        'name': name,
        'activity': _activity,
        'description': desc.isEmpty ? null : desc,
        'targetMinutes': target,
        'challengeDefinitionId': _activity == 'MeasurableChallenge'
            ? _challengeId
            : null,
        'items': [for (final item in _items) item.toInputJson()],
      };
      final api = ref.read(apiClientProvider);
      if (_isEditing) {
        await api.updateTrainingPlan(widget.planId!, body);
      } else {
        await api.createTrainingPlan(body);
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = ApiClient.messageOf(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_isEditing ? 'Editar plan' : 'Nuevo plan')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                TextField(
                  controller: _name,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Nombre del plan *',
                    hintText: 'Ej.: Domingo técnico 3 h',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        key: ValueKey('activity-$_activity'),
                        initialValue: _activity,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Actividad',
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          for (final a in planActivityOrder)
                            DropdownMenuItem(
                              value: a,
                              child: Text(
                                planActivityLabel(a),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) =>
                            setState(() => _activity = v ?? _activity),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        key: ValueKey('team-${_teamId ?? ''}'),
                        initialValue: _teamId ?? '',
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Equipo',
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: '',
                            child: Text('Toda la academia'),
                          ),
                          for (final team in _teams)
                            DropdownMenuItem(
                              value: team.id,
                              child: Text(
                                team.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) => setState(
                          () => _teamId = (v == null || v.isEmpty) ? null : v,
                        ),
                      ),
                    ),
                  ],
                ),
                if (_activity == 'MeasurableChallenge') ...[
                  const SizedBox(height: 12),
                  if (_challenges.isEmpty)
                    const Text(
                      'No hay retos medibles definidos. Créalos en la pestaña «Retos» y vuelve a elegir la actividad.',
                      style: TextStyle(fontSize: 13, color: AppColors.inkSoft),
                    )
                  else
                    DropdownButtonFormField<String>(
                      key: ValueKey('challenge-${_challengeId ?? ''}'),
                      initialValue: _challenges.any((c) => c.id == _challengeId)
                          ? _challengeId
                          : null,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Reto medible *',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (final c in _challenges)
                          DropdownMenuItem(
                            value: c.id,
                            child: Text(
                              '${c.name} · ${c.attempts} intentos',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) => setState(() => _challengeId = v),
                    ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _targetMinutes,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Bloque objetivo (min, opcional)',
                          hintText: 'Ej.: 180',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _description,
                        decoration: const InputDecoration(
                          labelText: 'Descripción (opcional)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _summaryCard(),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(50),
                        ),
                        onPressed: _addFromLibrary,
                        icon: const Icon(Icons.menu_book_outlined, size: 20),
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
                const SizedBox(height: 10),
                if (_items.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      'Sin ejercicios todavía. Agrega de la biblioteca o crea uno personalizado.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                for (var i = 0; i < _items.length; i++) _itemCard(i),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      _error!,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: AppColors.danger,
                      ),
                    ),
                  ),
              ],
            ),
      bottomNavigationBar: _loading
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(54),
                  ),
                  onPressed: _saving ? null : _save,
                  icon: _saving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 3,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.save_outlined),
                  label: Text(
                    _saving
                        ? 'Guardando…'
                        : (_isEditing ? 'Guardar cambios' : 'Crear plan'),
                  ),
                ),
              ),
            ),
    );
  }

  Widget _summaryCard() {
    final total = _planTotalSeconds(_items);
    final target = _target;
    final targetSec = target != null && target > 0 ? target * 60 : null;
    final diff = targetSec == null ? null : targetSec - total;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.primaryTint,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.timer_outlined, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Total: ${formatMinutesText(total)} (${formatClock(total)}) · ${_items.length} ejercicio${_items.length == 1 ? '' : 's'}'
                  '${targetSec == null ? '' : ' · Bloque: $target min'}',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          if (diff != null && diff > 0) ...[
            const SizedBox(height: 6),
            Text(
              'Faltan ${formatMinutesText(diff)} para cubrir el bloque.',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.inkSoft,
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(46),
                ),
                onPressed: _fillBlock,
                icon: const Icon(Icons.auto_awesome, size: 18),
                label: Text(
                  'Rellenar ${formatMinutesText(diff)} automáticamente',
                ),
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Toma ejercicios de la biblioteca según la categoría. Después puedes editarlos, quitarlos o reordenarlos.',
              style: TextStyle(fontSize: 12, color: AppColors.inkSoft),
            ),
          ] else if (diff != null && diff < 0) ...[
            const SizedBox(height: 4),
            Text(
              'El plan supera el bloque en ${formatMinutesText(-diff)}.',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.warning,
              ),
            ),
          ] else if (diff == 0) ...[
            const SizedBox(height: 4),
            const Text(
              'El plan cubre exactamente el bloque.',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.success,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _itemCard(int index) {
    final item = _items[index];
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: AppColors.ink,
                shape: BoxShape.circle,
              ),
              child: Text(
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
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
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
                ],
              ),
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Subir',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.arrow_upward, size: 20),
                      onPressed: index == 0 ? null : () => _moveItem(index, -1),
                    ),
                    IconButton(
                      tooltip: 'Bajar',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.arrow_downward, size: 20),
                      onPressed: index == _items.length - 1
                          ? null
                          : () => _moveItem(index, 1),
                    ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () => _editItem(index),
                      icon: const Icon(Icons.edit_outlined, size: 17),
                      label: const Text('Editar'),
                    ),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.danger,
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () =>
                          setState(() => _items = [..._items]..removeAt(index)),
                      icon: const Icon(Icons.delete_outline, size: 17),
                      label: const Text('Quitar'),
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
