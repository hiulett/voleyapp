import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/api/api_client.dart';
import '../../../core/auth/auth_controller.dart';
import '../../../core/models/models.dart';
import '../../../core/models/planning_models.dart';
import '../../../core/sync/sync_controller.dart';
import 'planning_sync.dart';

const Map<int, String> _isoDayShort = {
  1: 'Lun',
  2: 'Mar',
  3: 'Mié',
  4: 'Jue',
  5: 'Vie',
  6: 'Sáb',
  7: 'Dom',
};

const Map<String, String> _activityToEventType = {
  'Training': 'Training',
  'PracticeFree': 'Practice',
  'Individual': 'Individual',
  'Match': 'Match',
  'MeasurableChallenge': 'MeasurableChallenge',
};

String _eventTypeToActivity(String type) => switch (type) {
  'Training' => 'Training',
  'Match' => 'Match',
  'Individual' => 'Individual',
  'MeasurableChallenge' => 'MeasurableChallenge',
  _ => 'PracticeFree',
};

String _hhmm(int h, int m) =>
    '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';

class _SlotDraft {
  _SlotDraft({
    required this.teamId,
    required this.activity,
    required this.title,
    required this.location,
    required this.days,
    required this.startHour,
    required this.startMinute,
    required this.endHour,
    required this.endMinute,
    required this.until,
    required this.planId,
  });

  final String teamId;
  final String activity;
  final String title;
  final String? location;
  final List<int> days;
  final int startHour;
  final int startMinute;
  final int endHour;
  final int endMinute;
  final DateTime until;
  final String? planId;
}

class _SlotFormResult {
  _SlotFormResult(this.draft, this.startsAt, this.endsAt);

  final _SlotDraft draft;
  final DateTime startsAt;
  final DateTime endsAt;
}

/// Pestaña «Horario»: franjas semanales del equipo (p. ej. domingos 9:00–12:00) con actividad y plan sugerido.
/// Se guardan como eventos recurrentes del calendario: generan ocurrencias y «Nueva sesión» las hereda.
class ScheduleTab extends ConsumerStatefulWidget {
  const ScheduleTab({super.key});

  @override
  ConsumerState<ScheduleTab> createState() => _ScheduleTabState();
}

class _ScheduleTabState extends ConsumerState<ScheduleTab> {
  List<ScheduleSlot> _slots = [];
  List<TeamRow> _teams = [];
  List<TrainingPlanSummary> _plans = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool refreshFromServer = false}) async {
    final db = ref.read(localDbProvider);
    setState(() {
      _loading = _slots.isEmpty;
      _error = null;
    });
    try {
      if (refreshFromServer) {
        await ref.read(syncControllerProvider.notifier).refreshAll();
      }
      _teams = await db.teams();
      _plans = await db.planTemplates();
      _slots = await db.weeklyScheduleSlots();
      if (!mounted) return;
      setState(() => _loading = false);
      if (_plans.isEmpty) {
        try {
          final fresh = await refreshPlansCache(ref);
          if (mounted && fresh.isNotEmpty) setState(() => _plans = fresh);
        } catch (_) {}
      }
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

  String _planName(String? planId) {
    if (planId == null) return '';
    for (final p in _plans) {
      if (p.id == planId) return p.name;
    }
    return '';
  }

  Future<void> _openForm([ScheduleSlot? slot]) async {
    if (_teams.isEmpty) {
      _toast('No hay equipos sincronizados todavía.');
      return;
    }
    final result = await showModalBottomSheet<_SlotFormResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _SlotFormSheet(teams: _teams, plans: _plans, slot: slot),
    );
    if (result == null || !mounted) return;

    final draft = result.draft;
    final body = <String, dynamic>{
      'type': _activityToEventType[draft.activity] ?? 'Practice',
      'title': draft.title.trim().isEmpty
          ? planActivityLabel(draft.activity)
          : draft.title.trim(),
      'location': draft.location,
      'startsAt': result.startsAt.toUtc().toIso8601String(),
      'endsAt': result.endsAt.toUtc().toIso8601String(),
      'recurrenceType': 'Weekly',
      'recurrenceDays': draft.days,
      'recurrenceUntil':
          '${draft.until.year.toString().padLeft(4, '0')}-${draft.until.month.toString().padLeft(2, '0')}-${draft.until.day.toString().padLeft(2, '0')}',
      'planId': draft.planId,
    };

    try {
      final api = ref.read(apiClientProvider);
      if (slot == null) {
        body['teamId'] = draft.teamId;
        await api.createEvent(body);
        _toast('Franja agregada al horario.');
      } else {
        await api.updateEvent(slot.id, body);
        _toast('Franja del horario actualizada.');
      }
      await _load(refreshFromServer: true);
    } catch (e) {
      _toast(ApiClient.messageOf(e));
    }
  }

  Future<void> _delete(ScheduleSlot slot) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Quitar del horario'),
        content: Text(
          '¿Quitar «${slot.title}» del horario? Se cancelan las ocurrencias futuras de esta franja; las sesiones ya creadas no cambian.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: AppColors.onPrimary,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Quitar'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await ref.read(apiClientProvider).deleteEvent(slot.id);
      _toast('Franja quitada del horario.');
      await _load(refreshFromServer: true);
    } catch (e) {
      _toast(ApiClient.messageOf(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _slots.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.cloud_off_outlined,
                size: 56,
                color: AppColors.hairline,
              ),
              const SizedBox(height: 12),
              Text(
                'No se pudo cargar el horario.\n$_error',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton(onPressed: _load, child: const Text('Reintentar')),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => _load(refreshFromServer: true),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const Text(
            'Horario semanal del equipo (por ejemplo, domingos de 9:00 a 12:00). Cada franja indica la actividad y un plan sugerido: al crear la sesión desde el calendario se heredan el tipo y el plan, y el plan puede ajustarse a la duración del bloque.',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: AppColors.inkSoft,
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(54),
            ),
            onPressed: () => _openForm(),
            icon: const Icon(Icons.add),
            label: const Text('Nueva franja de horario'),
          ),
          const SizedBox(height: 14),
          if (_slots.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Text(
                'Aún no hay franjas configuradas. Ejemplo: «Domingos · 09:00–12:00 · Entrenamiento · Plan domingo 3 h».',
                textAlign: TextAlign.center,
              ),
            ),
          for (final slot in _slots) _slotCard(slot),
        ],
      ),
    );
  }

  Widget _slotCard(ScheduleSlot slot) {
    final startLocal = DateTime.tryParse(slot.startsAt)?.toLocal();
    final endLocal = DateTime.tryParse(slot.endsAt)?.toLocal();
    final timeRange = startLocal != null && endLocal != null
        ? '${_hhmm(startLocal.hour, startLocal.minute)} – ${_hhmm(endLocal.hour, endLocal.minute)}'
        : '';
    final durationMinutes = startLocal != null && endLocal != null
        ? endLocal.difference(startLocal).inMinutes
        : 0;
    final planName = _planName(slot.planId);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.hairline),
              ),
              child: Icon(switch (slot.type) {
                'Match' => Icons.emoji_events_outlined,
                'MeasurableChallenge' => Icons.timer_outlined,
                'Individual' => Icons.person_outline,
                _ => Icons.fitness_center,
              }, color: AppColors.primary),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    slot.title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    '${slot.activityLabel} · ${formatRecurrenceDays(slot.recurrenceDays)} · $timeRange'
                    '${durationMinutes > 0 ? ' (${formatMinutesText(durationMinutes * 60)})' : ''}'
                    '${slot.teamName.isEmpty ? '' : ' · ${slot.teamName}'}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                  if (planName.isNotEmpty)
                    Text(
                      'Plan sugerido: $planName',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.inkSoft,
                      ),
                    ),
                  if (slot.location != null)
                    Text(
                      'Lugar: ${slot.location}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.inkSoft,
                      ),
                    ),
                ],
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'Opciones de la franja',
              onSelected: (action) {
                if (action == 'edit') {
                  _openForm(slot);
                } else if (action == 'delete') {
                  _delete(slot);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'edit',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.edit_outlined),
                    title: Text('Editar franja'),
                  ),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      Icons.delete_outline,
                      color: AppColors.danger,
                    ),
                    title: Text(
                      'Quitar del horario',
                      style: TextStyle(color: AppColors.danger),
                    ),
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

class _SlotFormSheet extends StatefulWidget {
  const _SlotFormSheet({required this.teams, required this.plans, this.slot});

  final List<TeamRow> teams;
  final List<TrainingPlanSummary> plans;
  final ScheduleSlot? slot;

  @override
  State<_SlotFormSheet> createState() => _SlotFormSheetState();
}

class _SlotFormSheetState extends State<_SlotFormSheet> {
  late String _teamId;
  late String _activity;
  late final TextEditingController _title;
  late final TextEditingController _location;
  late Set<int> _days;
  late TimeOfDay _start;
  late TimeOfDay _end;
  late DateTime _until;
  String? _planId;
  String? _error;

  @override
  void initState() {
    super.initState();
    final slot = widget.slot;
    _teamId = slot?.teamId ?? widget.teams.first.id;
    _activity = slot == null ? 'Training' : _eventTypeToActivity(slot.type);
    _title = TextEditingController(text: slot?.title ?? '');
    _location = TextEditingController(text: slot?.location ?? '');
    final startLocal = slot == null
        ? null
        : DateTime.tryParse(slot.startsAt)?.toLocal();
    final endLocal = slot == null
        ? null
        : DateTime.tryParse(slot.endsAt)?.toLocal();
    _days = (slot?.recurrenceDays.isNotEmpty ?? false)
        ? slot!.recurrenceDays.toSet()
        : <int>{startLocal?.weekday ?? DateTime.sunday};
    _start = startLocal != null
        ? TimeOfDay(hour: startLocal.hour, minute: startLocal.minute)
        : const TimeOfDay(hour: 9, minute: 0);
    _end = endLocal != null
        ? TimeOfDay(hour: endLocal.hour, minute: endLocal.minute)
        : const TimeOfDay(hour: 12, minute: 0);
    _until =
        DateTime.tryParse(slot?.recurrenceUntil ?? '') ??
        DateTime.now().add(const Duration(days: 84));
    _planId = slot?.planId;
  }

  @override
  void dispose() {
    _title.dispose();
    _location.dispose();
    super.dispose();
  }

  int get _startMinutes => _start.hour * 60 + _start.minute;
  int get _endMinutes => _end.hour * 60 + _end.minute;

  DateTime _firstDateFor(Set<int> days) {
    final now = DateTime.now();
    for (var i = 0; i < 8; i++) {
      final candidate = DateTime(now.year, now.month, now.day + i);
      if (!days.contains(candidate.weekday)) continue;
      // Si es hoy y ya terminó la franja, se toma la próxima semana.
      final endToday = DateTime(
        candidate.year,
        candidate.month,
        candidate.day,
        _end.hour,
        _end.minute,
      );
      if (i == 0 && endToday.isBefore(now)) continue;
      return candidate;
    }
    return DateTime(now.year, now.month, now.day + 1);
  }

  Future<void> _pickTime(bool start) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: start ? _start : _end,
      helpText: start ? 'Hora de inicio' : 'Hora de fin',
    );
    if (picked == null) return;
    setState(() {
      if (start) {
        _start = picked;
      } else {
        _end = picked;
      }
    });
  }

  Future<void> _pickUntil() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _until.isBefore(now) ? now : _until,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
      helpText: 'Horario vigente hasta',
    );
    if (picked != null) setState(() => _until = picked);
  }

  void _submit() {
    if (_days.isEmpty) {
      setState(() => _error = 'Elige al menos un día de la semana.');
      return;
    }
    if (_endMinutes <= _startMinutes) {
      setState(
        () => _error = 'La hora de fin debe ser posterior a la de inicio.',
      );
      return;
    }
    final firstDay = _firstDateFor(_days);
    final startsAt = DateTime(
      firstDay.year,
      firstDay.month,
      firstDay.day,
      _start.hour,
      _start.minute,
    );
    final endsAt = DateTime(
      firstDay.year,
      firstDay.month,
      firstDay.day,
      _end.hour,
      _end.minute,
    );
    final loc = _location.text.trim();
    final draft = _SlotDraft(
      teamId: _teamId,
      activity: _activity,
      title: _title.text.trim(),
      location: loc.isEmpty ? null : loc,
      days: _days.toList()..sort(),
      startHour: _start.hour,
      startMinute: _start.minute,
      endHour: _end.hour,
      endMinute: _end.minute,
      until: _until,
      planId: _planId,
    );
    Navigator.of(context).pop(_SlotFormResult(draft, startsAt, endsAt));
  }

  @override
  Widget build(BuildContext context) {
    final compatiblePlans = widget.plans
        .where((p) => p.activity == _activity)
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
                widget.slot == null
                    ? 'Nueva franja del horario'
                    : 'Editar franja del horario',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontSize: 25,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      key: ValueKey('team-$_teamId'),
                      initialValue: _teamId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Equipo',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (final t in widget.teams)
                          DropdownMenuItem(value: t.id, child: Text(t.name)),
                      ],
                      onChanged: widget.slot == null
                          ? (v) => setState(() => _teamId = v ?? _teamId)
                          : null,
                    ),
                  ),
                  const SizedBox(width: 10),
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
                      onChanged: (v) => setState(() {
                        _activity = v ?? _activity;
                        _planId = null;
                      }),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                'DÍAS DE LA SEMANA *',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final d in const [1, 2, 3, 4, 5, 6, 7])
                    FilterChip(
                      label: Text(_isoDayShort[d] ?? '$d'),
                      selected: _days.contains(d),
                      showCheckmark: false,
                      selectedColor: AppColors.ink,
                      backgroundColor: AppColors.canvas,
                      side: const BorderSide(color: AppColors.hairline),
                      labelStyle: TextStyle(
                        fontFamily: kBodyFont,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: _days.contains(d)
                            ? AppColors.canvas
                            : AppColors.ink,
                      ),
                      onSelected: (selected) => setState(() {
                        if (selected) {
                          _days.add(d);
                        } else {
                          _days.remove(d);
                        }
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(54),
                      ),
                      onPressed: () => _pickTime(true),
                      icon: const Icon(
                        Icons.schedule,
                        color: AppColors.primary,
                      ),
                      label: Text(
                        'Inicio ${_hhmm(_start.hour, _start.minute)}',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(54),
                      ),
                      onPressed: () => _pickTime(false),
                      icon: const Icon(
                        Icons.schedule,
                        color: AppColors.primary,
                      ),
                      label: Text(
                        'Fin ${_hhmm(_end.hour, _end.minute)}',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_endMinutes > _startMinutes)
                Text(
                  'Duración del bloque: ${formatMinutesText((_endMinutes - _startMinutes) * 60)}',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.inkSoft,
                  ),
                ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey(
                  'plan-${_planId ?? ''}-${compatiblePlans.length}',
                ),
                initialValue: compatiblePlans.any((p) => p.id == _planId)
                    ? _planId
                    : '',
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Plan sugerido (opcional)',
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem(value: '', child: Text('Sin plan')),
                  for (final p in compatiblePlans)
                    DropdownMenuItem(
                      value: p.id,
                      child: Text(
                        '${p.name} · ${formatMinutesText(p.totalSeconds)}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) => setState(
                  () => _planId = (v == null || v.isEmpty) ? null : v,
                ),
              ),
              if (compatiblePlans.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text(
                    'No hay planes de esta actividad todavía. Créalos en la pestaña «Planes».',
                    style: TextStyle(fontSize: 12, color: AppColors.inkSoft),
                  ),
                ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _title,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        labelText: 'Nombre (opcional)',
                        hintText: 'Ej.: Entrenamiento domingo',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _location,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        labelText: 'Lugar (opcional)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: _pickUntil,
                icon: const Icon(
                  Icons.event_outlined,
                  color: AppColors.primary,
                ),
                label: Text(
                  'Vigente hasta ${_until.day.toString().padLeft(2, '0')}/${_until.month.toString().padLeft(2, '0')}/${_until.year}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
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
              const SizedBox(height: 14),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(54),
                ),
                onPressed: _submit,
                icon: const Icon(Icons.save_outlined),
                label: Text(
                  widget.slot == null
                      ? 'Agregar al horario'
                      : 'Guardar cambios',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
