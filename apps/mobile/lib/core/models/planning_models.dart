/// Modelos del planificador de entrenamientos: biblioteca de ejercicios y plan de sesión.
library;

const Map<String, String> drillCategoryLabels = {
  'Calentamiento': 'Calentamiento',
  'Tecnica': 'Técnica',
  'Tactica': 'Táctica',
  'Fisico': 'Físico',
  'Juego': 'Juego',
};

String drillCategoryLabel(String value) =>
    drillCategoryLabels[value] ?? (value.isEmpty ? 'Técnica' : value);

class DrillItem {
  const DrillItem({
    required this.id,
    required this.name,
    required this.category,
    required this.durationMinutes,
    this.description,
    this.focus,
    this.playersNeeded,
    this.isActive = true,
  });

  final String id;
  final String name;
  final String? description;
  final String category;
  final String? focus;
  final int durationMinutes;
  final int? playersNeeded;
  final bool isActive;

  factory DrillItem.fromJson(Map<String, dynamic> json) => DrillItem(
    id: json['id'] as String,
    name: (json['name'] as String?) ?? '',
    description: json['description'] as String?,
    category: (json['category'] as String?) ?? 'Tecnica',
    focus: json['focus'] as String?,
    durationMinutes: (json['durationMinutes'] as num?)?.toInt() ?? 10,
    playersNeeded: (json['playersNeeded'] as num?)?.toInt(),
    isActive: json['isActive'] != false,
  );
}

class PlanItem {
  const PlanItem({
    this.id,
    this.drillId,
    required this.name,
    this.description,
    required this.durationMinutes,
  });

  final String? id;
  final String? drillId;
  final String name;
  final String? description;
  final int durationMinutes;

  factory PlanItem.fromJson(Map<String, dynamic> json) => PlanItem(
    id: json['id'] as String?,
    drillId: json['drillId'] as String?,
    name: (json['name'] as String?) ?? '',
    description: json['description'] as String?,
    durationMinutes: (json['durationMinutes'] as num?)?.toInt() ?? 10,
  );

  factory PlanItem.fromDrill(DrillItem drill) => PlanItem(
    drillId: drill.id,
    name: drill.name,
    description: drill.description,
    durationMinutes: drill.durationMinutes,
  );

  Map<String, dynamic> toInputJson() => {
    'drillId': drillId,
    'name': name,
    'description': description,
    'durationMinutes': durationMinutes,
  };
}

class SessionPlanData {
  const SessionPlanData({
    required this.sessionId,
    required this.totalMinutes,
    required this.items,
  });

  final String sessionId;
  final int totalMinutes;
  final List<PlanItem> items;

  factory SessionPlanData.fromJson(Map<String, dynamic> json) =>
      SessionPlanData(
        sessionId: (json['sessionId'] as String?) ?? '',
        totalMinutes: (json['totalMinutes'] as num?)?.toInt() ?? 0,
        items: ((json['items'] as List?) ?? const [])
            .map((e) => PlanItem.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );
}
