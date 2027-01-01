/// Modelos del inventario del equipo (uniformes, balones, equipo) y sus movimientos.
library;

double? _dn(dynamic v) => v == null ? null : (v as num).toDouble();

const Map<String, String> inventoryKindLabels = {
  'Uniform': 'Uniforme',
  'Ball': 'Balón',
  'Equipment': 'Equipo',
  'Other': 'Otro',
};

const Map<String, String> inventoryMovementLabels = {
  'In': 'Entrada',
  'Out': 'Entrega',
  'Return': 'Devolución',
};

String inventoryKindLabel(String kind) => inventoryKindLabels[kind] ?? kind;
String inventoryMovementLabel(String type) =>
    inventoryMovementLabels[type] ?? type;

class InventoryItemData {
  const InventoryItemData({
    required this.id,
    required this.teamId,
    required this.name,
    required this.kind,
    required this.quantityTotal,
    required this.quantityAvailable,
    this.size,
    this.unitCost,
    this.notes,
  });

  final String id;
  final String teamId;
  final String name;
  final String kind;
  final String? size;
  final int quantityTotal;
  final int quantityAvailable;
  final double? unitCost;
  final String? notes;

  String get kindLabel => inventoryKindLabel(kind);
  int get delivered => quantityTotal - quantityAvailable;

  factory InventoryItemData.fromJson(Map<String, dynamic> json) =>
      InventoryItemData(
        id: json['id'] as String,
        teamId: (json['teamId'] as String?) ?? '',
        name: (json['name'] as String?) ?? '',
        kind: (json['kind'] as String?) ?? 'Other',
        size: json['size'] as String?,
        quantityTotal: (json['quantityTotal'] as num?)?.toInt() ?? 0,
        quantityAvailable: (json['quantityAvailable'] as num?)?.toInt() ?? 0,
        unitCost: _dn(json['unitCost']),
        notes: json['notes'] as String?,
      );
}

class InventoryMovementData {
  const InventoryMovementData({
    required this.id,
    required this.itemId,
    required this.itemName,
    required this.type,
    required this.quantity,
    required this.createdAt,
    this.playerId,
    this.playerName,
    this.feeId,
    this.feeName,
    this.note,
  });

  final String id;
  final String itemId;
  final String itemName;
  final String? playerId;
  final String? playerName;
  final String? feeId;
  final String? feeName;
  final String type;
  final int quantity;
  final String? note;
  final String createdAt;

  String get typeLabel => inventoryMovementLabel(type);

  factory InventoryMovementData.fromJson(Map<String, dynamic> json) =>
      InventoryMovementData(
        id: json['id'] as String,
        itemId: (json['itemId'] as String?) ?? '',
        itemName: (json['itemName'] as String?) ?? '',
        playerId: json['playerId'] as String?,
        playerName: json['playerName'] as String?,
        feeId: json['feeId'] as String?,
        feeName: json['feeName'] as String?,
        type: (json['type'] as String?) ?? '',
        quantity: (json['quantity'] as num?)?.toInt() ?? 0,
        note: json['note'] as String?,
        createdAt: (json['createdAt'] as String?) ?? '',
      );
}

class TeamInventoryData {
  const TeamInventoryData({required this.items, required this.movements});

  final List<InventoryItemData> items;
  final List<InventoryMovementData> movements;

  factory TeamInventoryData.fromJson(
    Map<String, dynamic> json,
  ) => TeamInventoryData(
    items: ((json['items'] as List?) ?? const [])
        .map(
          (e) =>
              InventoryItemData.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList(),
    movements: ((json['movements'] as List?) ?? const [])
        .map(
          (e) => InventoryMovementData.fromJson(
            Map<String, dynamic>.from(e as Map),
          ),
        )
        .toList(),
  );
}
