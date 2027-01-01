import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/auth_controller.dart';
import '../../../core/db/local_database.dart';
import '../../../core/models/planning_models.dart';

/// Descarga las plantillas de plan con sus ejercicios y las guarda en la caché local (para usar sin conexión).
Future<List<TrainingPlanSummary>> refreshPlansCache(WidgetRef ref) async {
  final api = ref.read(apiClientProvider);
  final db = ref.read(localDbProvider);
  final raw = await api.trainingPlans();
  final items = <Map<String, dynamic>>[];
  for (final e in raw) {
    final p = Map<String, dynamic>.from(e as Map);
    try {
      final detail = await api.trainingPlan(p['id'] as String);
      for (final it in ((detail['items'] as List?) ?? const [])) {
        final m = Map<String, dynamic>.from(it as Map);
        m['planId'] = p['id'];
        items.add(m);
      }
    } catch (_) {
      // Si una plantilla falla se conserva el resto de la caché.
    }
  }
  await db.replacePlanTemplates(raw, items);
  return db.planTemplates();
}

/// Descarga la biblioteca de ejercicios y la guarda en la caché local.
Future<List<DrillItem>> refreshDrillsCache(WidgetRef ref) async {
  final api = ref.read(apiClientProvider);
  final db = ref.read(localDbProvider);
  final raw = await api.drills();
  await db.replaceDrillsCache(raw);
  return db.cachedDrills();
}

/// Rellena el plan hasta cubrir el bloque objetivo (minutos) con ejercicios de la biblioteca,
/// priorizando calentamiento → técnica → táctica → físico → juego y ciclando si hace falta.
/// Los ejercicios agregados quedan como items normales: se pueden editar, quitar o reordenar.
List<PlanItem> autoFillPlan({
  required List<PlanItem> current,
  required List<DrillItem> library,
  required int targetMinutes,
}) {
  final targetSeconds = targetMinutes * 60;
  var total = current.fold<int>(0, (sum, i) => sum + i.totalSeconds);
  if (library.isEmpty || targetMinutes <= 0 || total >= targetSeconds) {
    return const [];
  }

  final ordered = [...library]
    ..sort((a, b) {
      final ca = drillCategoryOrder.indexOf(a.category);
      final cb = drillCategoryOrder.indexOf(b.category);
      final va = ca < 0 ? 99 : ca;
      final vb = cb < 0 ? 99 : cb;
      return va != vb ? va.compareTo(vb) : a.name.compareTo(b.name);
    });

  final added = <PlanItem>[];
  var index = 0;
  while (total < targetSeconds && index < 60) {
    final drill = ordered[index % ordered.length];
    index++;
    final item = PlanItem.fromDrill(drill);
    added.add(item);
    total += item.totalSeconds;
  }
  return added;
}

/// Copia los ejercicios de una plantilla a una sesión local (sin ids: se generan al guardar).
List<PlanItem> copyTemplateItems(List<PlanItem> templateItems) => [
  for (final item in templateItems) item.copyWith(clearRun: true),
];

/// Tipo de sesión a partir del tipo de evento/franja del horario.
String sessionTypeForEventType(String eventType) => switch (eventType) {
  'Match' => 'Match',
  'MeasurableChallenge' => 'MeasurableChallenge',
  _ => 'PracticeFree',
};

/// Actividades de plan compatibles con un tipo de sesión.
List<String> compatiblePlanActivities(String sessionType) =>
    switch (sessionType) {
      'Match' => const ['Match', 'Training', 'PracticeFree'],
      'MeasurableChallenge' => const ['MeasurableChallenge', 'Training'],
      _ => const ['Training', 'PracticeFree', 'Individual'],
    };

/// Guarda el plan local de la sesión como caché desde la API (si la respuesta existe).
Future<void> cacheServerSessionPlan(
  LocalDatabase db,
  String sessionId,
  Map<String, dynamic> raw,
) async {
  final data = SessionPlanData.fromJson(raw);
  if (data.items.isEmpty) return;
  await db.replaceSessionPlanItems(sessionId, [
    for (final i in data.items) i.copyWith(clearRun: true),
  ]);
}
