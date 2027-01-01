import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/api/api_client.dart';
import '../../../core/auth/auth_controller.dart';
import '../../../core/models/fee_models.dart';
import '../../../core/models/inventory_models.dart';
import '../../../core/models/models.dart';
import '../../../core/utils/format.dart';

class _InventoryBundle {
  _InventoryBundle({
    required this.inventory,
    required this.players,
    required this.fees,
  });

  final TeamInventoryData inventory;
  final List<PlayerRow> players;
  final List<FeeSummaryItem> fees;
}

/// Inventario del equipo: uniformes, balones y equipo con stock, entregas a jugadoras
/// (opcionalmente ligadas a una cuota del equipo), devoluciones e historial de movimientos.
class InventoryScreen extends ConsumerStatefulWidget {
  const InventoryScreen({super.key, required this.team});

  final TeamRow team;

  @override
  ConsumerState<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends ConsumerState<InventoryScreen> {
  Future<_InventoryBundle>? _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_InventoryBundle> _load() async {
    final api = ref.read(apiClientProvider);
    final db = ref.read(localDbProvider);
    final results = await Future.wait<dynamic>([
      api.teamInventory(widget.team.id),
      db.playersOfTeam(widget.team.id),
      () async {
        try {
          final raw = await api.fees();
          return raw
              .map(
                (e) => FeeSummaryItem.fromJson(
                  Map<String, dynamic>.from(e as Map),
                ),
              )
              .where(
                (f) =>
                    f.teamId == widget.team.id && !f.isClosed && !f.isHistory,
              )
              .toList();
        } catch (_) {
          return <FeeSummaryItem>[];
        }
      }(),
    ]);
    return _InventoryBundle(
      inventory: TeamInventoryData.fromJson(
        Map<String, dynamic>.from(results[0] as Map),
      ),
      players: (results[1] as List).cast<PlayerRow>(),
      fees: (results[2] as List).cast<FeeSummaryItem>(),
    );
  }

  void _reload() {
    if (mounted) setState(() => _future = _load());
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _addItem() async {
    final body = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _InventoryItemSheet(),
    );
    if (body == null || !mounted) return;
    try {
      await ref
          .read(apiClientProvider)
          .createInventoryItem(widget.team.id, body);
      _toast('Artículo agregado al inventario.');
      _reload();
    } catch (e) {
      _toast(ApiClient.messageOf(e));
    }
  }

  Future<void> _deleteItem(InventoryItemData item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Eliminar artículo'),
        content: Text(
          '¿Quitar «${item.name}» del inventario? El historial de movimientos se conserva.',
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
      await ref.read(apiClientProvider).deleteInventoryItem(item.id);
      _toast('Artículo eliminado.');
      _reload();
    } catch (e) {
      _toast(ApiClient.messageOf(e));
    }
  }

  Future<void> _movement(
    InventoryItemData item,
    _InventoryBundle bundle, {
    required String type,
  }) async {
    final isOut = type == 'Out';
    final qtyController = TextEditingController(text: '1');
    final noteController = TextEditingController();
    String? playerId;
    String? feeId;
    String? error;
    var saving = false;

    final done = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(sheetContext).viewInsets.bottom,
          ),
          child: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    isOut
                        ? 'Entregar · ${item.name}'
                        : (type == 'In'
                              ? 'Agregar stock · ${item.name}'
                              : 'Devolución · ${item.name}'),
                    style: Theme.of(sheetContext).textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Disponibles: ${item.quantityAvailable} de ${item.quantityTotal}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.inkSoft,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (isOut) ...[
                    DropdownButtonFormField<String>(
                      key: ValueKey('player-$playerId'),
                      initialValue: playerId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Jugadora *',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (final p in bundle.players)
                          DropdownMenuItem(
                            value: p.id,
                            child: Text(
                              '${p.jerseyNumber != null ? '#${p.jerseyNumber} ' : ''}${p.fullName}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) => setSheetState(() => playerId = v),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      key: ValueKey('fee-${feeId ?? ''}'),
                      initialValue: feeId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Ligado a cuota (opcional)',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text('Sin cuota'),
                        ),
                        for (final f in bundle.fees)
                          DropdownMenuItem(
                            value: f.id,
                            child: Text(
                              f.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) => setSheetState(
                        () => feeId = (v == null || v.isEmpty) ? null : v,
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextField(
                    controller: qtyController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Cantidad *',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: noteController,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      labelText: 'Nota (opcional)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        error!,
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
                    onPressed: saving
                        ? null
                        : () async {
                            final qty = int.tryParse(qtyController.text.trim());
                            if (qty == null || qty <= 0) {
                              setSheetState(
                                () =>
                                    error = 'Escribe una cantidad mayor que 0.',
                              );
                              return;
                            }
                            if (isOut && playerId == null) {
                              setSheetState(
                                () => error = 'Elige la jugadora que recibe.',
                              );
                              return;
                            }
                            setSheetState(() {
                              saving = true;
                              error = null;
                            });
                            try {
                              final note = noteController.text.trim();
                              await ref
                                  .read(apiClientProvider)
                                  .createInventoryMovement(item.id, {
                                    'type': type,
                                    'quantity': qty,
                                    'playerId': isOut ? playerId : null,
                                    'feeId': isOut ? feeId : null,
                                    'note': note.isEmpty ? null : note,
                                  });
                              if (sheetContext.mounted) {
                                Navigator.of(sheetContext).pop(true);
                              }
                            } catch (e) {
                              if (sheetContext.mounted) {
                                setSheetState(() {
                                  saving = false;
                                  error = ApiClient.messageOf(e);
                                });
                              }
                            }
                          },
                    icon: saving
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 3,
                              color: Colors.white,
                            ),
                          )
                        : Icon(
                            isOut
                                ? Icons.outbox_outlined
                                : (type == 'In'
                                      ? Icons.add_box_outlined
                                      : Icons.assignment_return_outlined),
                          ),
                    label: Text(
                      saving
                          ? 'Guardando…'
                          : (isOut
                                ? 'Registrar entrega'
                                : (type == 'In'
                                      ? 'Agregar stock'
                                      : 'Registrar devolución')),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (done == true && mounted) {
      _toast(
        isOut
            ? 'Entrega registrada.'
            : (type == 'In' ? 'Stock actualizado.' : 'Devolución registrada.'),
      );
      _reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'INVENTARIO',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5,
                color: AppColors.inkSoft,
                fontFamily: kBodyFont,
              ),
            ),
            Text(
              widget.team.name,
              style: const TextStyle(
                fontFamily: kDisplayFont,
                fontSize: 26,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
      body: FutureBuilder<_InventoryBundle>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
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
                      'No se pudo cargar el inventario.\n${ApiClient.messageOf(snapshot.error!)}',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _reload,
                      child: const Text('Reintentar'),
                    ),
                  ],
                ),
              ),
            );
          }

          final bundle = snapshot.data!;
          final inventory = bundle.inventory;
          return RefreshIndicator(
            onRefresh: () async {
              final future = _load();
              setState(() => _future = future);
              await future;
            },
            child: ListView(
              padding: const EdgeInsets.all(16),
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                const Text(
                  'Uniformes por talla, balones y equipo. Registra entregas a las jugadoras (puedes ligarlas a una cuota del equipo), devoluciones y stock.',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: AppColors.inkSoft,
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(54),
                  ),
                  onPressed: _addItem,
                  icon: const Icon(Icons.add),
                  label: const Text('Agregar artículo'),
                ),
                const SizedBox(height: 16),
                if (inventory.items.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      'Aún no hay artículos en el inventario del equipo. Agrega el primero con «Agregar artículo».',
                      textAlign: TextAlign.center,
                    ),
                  ),
                for (final item in inventory.items) _itemCard(item, bundle),
                if (inventory.movements.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  Text(
                    'Movimientos recientes',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final m in inventory.movements) _movementRow(m),
                ],
                const SizedBox(height: 24),
              ],
            ),
          );
        },
      ),
    );
  }

  IconData _kindIcon(String kind) => switch (kind) {
    'Uniform' => Icons.checkroom_outlined,
    'Ball' => Icons.sports_volleyball_outlined,
    'Equipment' => Icons.sports_outlined,
    _ => Icons.inventory_2_outlined,
  };

  Widget _itemCard(InventoryItemData item, _InventoryBundle bundle) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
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
              child: Icon(_kindIcon(item.kind), color: AppColors.primary),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.size == null
                        ? item.name
                        : '${item.name} · Talla ${item.size}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${item.kindLabel} · ${item.quantityAvailable} disponibles de ${item.quantityTotal}'
                    '${item.unitCost != null ? ' · ${formatBalboa(item.unitCost)}' : ''}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.inkSoft,
                    ),
                  ),
                ],
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'Acciones del artículo',
              onSelected: (action) {
                if (action == 'delete') {
                  _deleteItem(item);
                } else {
                  _movement(item, bundle, type: action);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'Out',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.outbox_outlined),
                    title: Text('Entregar a jugadora'),
                  ),
                ),
                PopupMenuItem(
                  value: 'Return',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.assignment_return_outlined),
                    title: Text('Devolución'),
                  ),
                ),
                PopupMenuItem(
                  value: 'In',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.add_box_outlined),
                    title: Text('Agregar stock'),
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
                      'Eliminar artículo',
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

  Widget _movementRow(InventoryMovementData m) {
    final detail = [
      '${m.typeLabel} · ${m.quantity} × ${m.itemName}',
      if (m.playerName != null) '→ ${m.playerName}',
      if (m.feeName != null) '· cuota: ${m.feeName}',
    ].join(' ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              m.type == 'Out'
                  ? Icons.outbox_outlined
                  : (m.type == 'In'
                        ? Icons.add_box_outlined
                        : Icons.assignment_return_outlined),
              size: 18,
              color: m.type == 'Out' ? AppColors.primary : AppColors.success,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  detail,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '${formatDateTime(m.createdAt)}${(m.note ?? '').isEmpty ? '' : ' · ${m.note}'}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.inkSoft,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InventoryItemSheet extends StatefulWidget {
  const _InventoryItemSheet();

  @override
  State<_InventoryItemSheet> createState() => _InventoryItemSheetState();
}

class _InventoryItemSheetState extends State<_InventoryItemSheet> {
  final _name = TextEditingController();
  final _size = TextEditingController();
  final _quantity = TextEditingController(text: '1');
  final _unitCost = TextEditingController();
  final _notes = TextEditingController();
  String _kind = 'Uniform';
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _size.dispose();
    _quantity.dispose();
    _unitCost.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Escribe el nombre del artículo.');
      return;
    }
    final qty = int.tryParse(_quantity.text.trim());
    if (qty == null || qty < 0) {
      setState(
        () => _error = 'La cantidad debe ser un número igual o mayor que 0.',
      );
      return;
    }
    final costText = _unitCost.text.trim().replaceAll(',', '.');
    final cost = costText.isEmpty ? null : double.tryParse(costText);
    if (costText.isNotEmpty && (cost == null || cost < 0)) {
      setState(() => _error = 'El costo unitario debe ser un número válido.');
      return;
    }
    final size = _size.text.trim();
    final notes = _notes.text.trim();
    Navigator.of(context).pop({
      'name': name,
      'kind': _kind,
      'size': size.isEmpty ? null : size,
      'quantity': qty,
      'unitCost': cost,
      'notes': notes.isEmpty ? null : notes,
    });
  }

  @override
  Widget build(BuildContext context) {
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
                'Agregar artículo',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Nombre *',
                  hintText: 'Ej.: Uniforme titular, Balón de entrenamiento',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      key: ValueKey('kind-$_kind'),
                      initialValue: _kind,
                      decoration: const InputDecoration(
                        labelText: 'Tipo',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (final entry in inventoryKindLabels.entries)
                          DropdownMenuItem(
                            value: entry.key,
                            child: Text(entry.value),
                          ),
                      ],
                      onChanged: (v) => setState(() => _kind = v ?? _kind),
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 110,
                    child: TextField(
                      controller: _size,
                      decoration: const InputDecoration(
                        labelText: 'Talla',
                        hintText: 'S, M, L…',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _quantity,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Cantidad *',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _unitCost,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Costo unitario B/. (opcional)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _notes,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Notas (opcional)',
                  border: OutlineInputBorder(),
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
              const SizedBox(height: 16),
              const Text(
                'Los artículos se guardan en el servidor (necesitas conexión).',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.inkSoft,
                ),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(54),
                ),
                onPressed: _submit,
                icon: const Icon(Icons.save_outlined),
                label: const Text('Guardar artículo'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
