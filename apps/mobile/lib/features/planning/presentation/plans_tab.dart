import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/api/api_client.dart';
import '../../../core/auth/auth_controller.dart';
import '../../../core/models/planning_models.dart';
import 'plan_editor_screen.dart';
import 'planning_sync.dart';

IconData planActivityIcon(String activity) => switch (activity) {
  'Training' => Icons.fitness_center,
  'PracticeFree' => Icons.sports_volleyball_outlined,
  'Individual' => Icons.person_outline,
  'Match' => Icons.emoji_events_outlined,
  'MeasurableChallenge' => Icons.timer_outlined,
  _ => Icons.checklist,
};

/// Pestaña «Planes»: plantillas de entrenamiento reutilizables por actividad.
class PlansTab extends ConsumerStatefulWidget {
  const PlansTab({super.key});

  @override
  ConsumerState<PlansTab> createState() => _PlansTabState();
}

class _PlansTabState extends ConsumerState<PlansTab> {
  List<TrainingPlanSummary> _plans = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = _plans.isEmpty;
      _error = null;
    });
    final db = ref.read(localDbProvider);
    try {
      final cached = await db.planTemplates();
      if (mounted && cached.isNotEmpty) {
        setState(() {
          _plans = cached;
          _loading = false;
        });
      }
      final fresh = await refreshPlansCache(ref);
      if (!mounted) return;
      setState(() {
        _plans = fresh;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (_plans.isEmpty) _error = ApiClient.messageOf(e);
      });
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openEditor([TrainingPlanSummary? plan]) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlanEditorScreen(planId: plan?.id),
      ),
    );
    if (mounted) _load();
  }

  Future<void> _duplicate(TrainingPlanSummary plan) async {
    try {
      await ref.read(apiClientProvider).duplicateTrainingPlan(plan.id);
      _toast('Plan duplicado.');
      _load();
    } catch (e) {
      _toast(ApiClient.messageOf(e));
    }
  }

  Future<void> _delete(TrainingPlanSummary plan) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Eliminar plan'),
        content: Text(
          '¿Quitar «${plan.name}» de los planes? Las sesiones ya creadas con este plan no cambian.',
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
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await ref.read(apiClientProvider).deleteTrainingPlan(plan.id);
      _toast('Plan eliminado.');
      _load();
    } catch (e) {
      _toast(ApiClient.messageOf(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _plans.isEmpty) {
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
                'No se pudieron cargar los planes.\n$_error',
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
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const Text(
            'Planes reutilizables por actividad (entrenamiento, práctica libre, individual, partido o reto). Se crean días antes y se aplican a una sesión copiando sus ejercicios; el horario puede sugerir un plan.',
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
            onPressed: () => _openEditor(),
            icon: const Icon(Icons.add),
            label: const Text('Nuevo plan'),
          ),
          const SizedBox(height: 14),
          if (_plans.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Text(
                'Aún no hay planes. Crea el primero con «Nuevo plan»: elige la actividad, agrega ejercicios (de la biblioteca o personalizados) y su duración.',
                textAlign: TextAlign.center,
              ),
            ),
          for (final plan in _plans) _planCard(plan),
        ],
      ),
    );
  }

  Widget _planCard(TrainingPlanSummary plan) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _openEditor(plan),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.hairline),
                ),
                child: Icon(
                  planActivityIcon(plan.activity),
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      plan.name,
                      style: const TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${plan.activityLabel} · ${plan.itemCount} ejercicio${plan.itemCount == 1 ? '' : 's'} · ${formatMinutesText(plan.totalSeconds)}'
                      '${plan.targetMinutes != null ? ' · bloque ${plan.targetMinutes} min' : ''}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                    if (plan.description != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          plan.description!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'Opciones del plan',
                onSelected: (action) {
                  if (action == 'edit') {
                    _openEditor(plan);
                  } else if (action == 'duplicate') {
                    _duplicate(plan);
                  } else if (action == 'delete') {
                    _delete(plan);
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'edit',
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.edit_outlined),
                      title: Text('Editar plan'),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'duplicate',
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.copy_outlined),
                      title: Text('Duplicar'),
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
                        'Eliminar',
                        style: TextStyle(color: AppColors.danger),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
