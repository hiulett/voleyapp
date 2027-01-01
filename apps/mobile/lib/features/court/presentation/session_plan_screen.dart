import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/api/api_client.dart';
import '../../../core/auth/auth_controller.dart';
import '../../../core/models/planning_models.dart';

/// Planificador de entrenamientos: plan de la sesión (ejercicios con duración y orden)
/// y biblioteca de ejercicios de la academia para reutilizarlos.
class SessionPlanScreen extends ConsumerStatefulWidget {
  const SessionPlanScreen({
    super.key,
    required this.sessionId,
    required this.teamName,
  });

  final String sessionId;
  final String teamName;

  @override
  ConsumerState<SessionPlanScreen> createState() => _SessionPlanScreenState();
}

class _SessionPlanScreenState extends ConsumerState<SessionPlanScreen> {
  bool _loading = true;
  String? _error;
  int _tab = 0;
  List<DrillItem> _drills = [];
  List<PlanItem> _items = [];
  bool _dirty = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = ref.read(apiClientProvider);
      final results = await Future.wait<dynamic>([
        api.sessionPlan(widget.sessionId),
        api.drills(),
      ]);
      final plan = SessionPlanData.fromJson(
        Map<String, dynamic>.from(results[0] as Map),
      );
      final drills = (results[1] as List)
          .map((e) => DrillItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      if (!mounted) return;
      setState(() {
        _items = List<PlanItem>.from(plan.items);
        _drills = drills;
        _dirty = false;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = ApiClient.messageOf(e);
      });
    }
  }

  int get _totalMinutes => _items.fold(0, (sum, i) => sum + i.durationMinutes);

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await ref.read(apiClientProvider).saveSessionPlan(widget.sessionId, [
        for (final item in _items) item.toInputJson(),
      ]);
      if (!mounted) return;
      setState(() {
        _saving = false;
        _dirty = false;
      });
      _toast('Plan guardado.');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _toast(ApiClient.messageOf(e));
    }
  }

  Future<void> _addCustom() async {
    final name = TextEditingController();
    final description = TextEditingController();
    final duration = TextEditingController(text: '10');
    String? error;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Ejercicio personalizado'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: name,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Nombre *',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: description,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Descripción (opcional)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: duration,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Duración en minutos *',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      error!,
                      style: const TextStyle(
                        color: AppColors.danger,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () {
                final n = name.text.trim();
                final d = int.tryParse(duration.text.trim());
                if (n.isEmpty || d == null || d < 1) {
                  setDialogState(
                    () => error = 'Escribe nombre y duración válida.',
                  );
                  return;
                }
                Navigator.of(dialogContext).pop(true);
              },
              child: const Text('Agregar'),
            ),
          ],
        ),
      ),
    );
    if (ok == true && mounted) {
      final desc = description.text.trim();
      setState(() {
        _items = [
          ..._items,
          PlanItem(
            name: name.text.trim(),
            description: desc.isEmpty ? null : desc,
            durationMinutes: int.parse(duration.text.trim()),
          ),
        ];
        _dirty = true;
      });
    }
  }

  Future<void> _addFromLibrary() async {
    if (_drills.isEmpty) {
      _toast(
        'La biblioteca está vacía. Crea un ejercicio en la pestaña «Biblioteca».',
      );
      setState(() => _tab = 1);
      return;
    }
    final picked = await showModalBottomSheet<DrillItem>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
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
                            _categoryIcon(drill.category),
                            color: AppColors.primary,
                          ),
                          title: Text(
                            drill.name,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            '${drillCategoryLabel(drill.category)} · ${drill.durationMinutes} min'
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
      setState(() {
        _items = [..._items, PlanItem.fromDrill(picked)];
        _dirty = true;
      });
    }
  }

  Future<void> _drillForm([DrillItem? drill]) async {
    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _DrillFormSheet(drill: drill),
    );
    if (result == null || !mounted) return;
    try {
      final api = ref.read(apiClientProvider);
      if (drill == null) {
        await api.createDrill(result);
        _toast('Ejercicio agregado a la biblioteca.');
      } else {
        await api.updateDrill(drill.id, result);
        _toast('Ejercicio actualizado.');
      }
      final raw = await api.drills();
      if (!mounted) return;
      setState(() {
        _drills = raw
            .map((e) => DrillItem.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      });
    } catch (e) {
      _toast(ApiClient.messageOf(e));
    }
  }

  Future<void> _deleteDrill(DrillItem drill) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Eliminar ejercicio'),
        content: Text(
          '¿Quitar «${drill.name}» de la biblioteca? Los planes ya guardados no cambian.',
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
      final api = ref.read(apiClientProvider);
      await api.deleteDrill(drill.id);
      final raw = await api.drills();
      if (!mounted) return;
      setState(() {
        _drills = raw
            .map((e) => DrillItem.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      });
      _toast('Ejercicio eliminado de la biblioteca.');
    } catch (e) {
      _toast(ApiClient.messageOf(e));
    }
  }

  IconData _categoryIcon(String category) => switch (category) {
    'Calentamiento' => Icons.directions_run,
    'Tecnica' => Icons.sports_volleyball_outlined,
    'Tactica' => Icons.schema_outlined,
    'Fisico' => Icons.fitness_center,
    'Juego' => Icons.emoji_events_outlined,
    _ => Icons.sports_volleyball_outlined,
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'PLAN DE ENTRENAMIENTO',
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
          : _error != null
          ? Center(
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
                      'No se pudo cargar el plan.\n$_error',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _load,
                      child: const Text('Reintentar'),
                    ),
                  ],
                ),
              ),
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: SegmentedButton<int>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: 0,
                        label: Text('Plan de la sesión'),
                        icon: Icon(Icons.checklist),
                      ),
                      ButtonSegment(
                        value: 1,
                        label: Text('Biblioteca'),
                        icon: Icon(Icons.menu_book_outlined),
                      ),
                    ],
                    selected: {_tab},
                    onSelectionChanged: (s) => setState(() => _tab = s.first),
                  ),
                ),
                Expanded(child: _tab == 0 ? _planTab() : _libraryTab()),
              ],
            ),
    );
  }

  Widget _planTab() {
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _items.isEmpty
                      ? AppColors.surface
                      : AppColors.primaryTint,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.timer_outlined, color: AppColors.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _items.isEmpty
                            ? 'Sin ejercicios todavía. Agrega de la biblioteca o crea uno personalizado.'
                            : 'Total: $_totalMinutes min · ${_items.length} ejercicio${_items.length == 1 ? '' : 's'}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 14.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              for (var i = 0; i < _items.length; i++) _planItemCard(i),
              const SizedBox(height: 4),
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
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            decoration: const BoxDecoration(
              color: AppColors.canvas,
              border: Border(top: BorderSide(color: AppColors.hairline)),
            ),
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(54),
              ),
              onPressed: (_saving || !_dirty) ? null : _save,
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
                    : (_dirty ? 'Guardar plan' : 'Plan guardado'),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _planItemCard(int index) {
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
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.inkSoft,
                      ),
                    ),
                  Text(
                    '${item.durationMinutes} min${item.drillId != null ? ' · biblioteca' : ' · personalizado'}',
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
                      onPressed: index == 0
                          ? null
                          : () => setState(() {
                              final copy = [..._items];
                              final moved = copy.removeAt(index);
                              copy.insert(index - 1, moved);
                              _items = copy;
                              _dirty = true;
                            }),
                    ),
                    IconButton(
                      tooltip: 'Bajar',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.arrow_downward, size: 20),
                      onPressed: index == _items.length - 1
                          ? null
                          : () => setState(() {
                              final copy = [..._items];
                              final moved = copy.removeAt(index);
                              copy.insert(index + 1, moved);
                              _items = copy;
                              _dirty = true;
                            }),
                    ),
                  ],
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.danger,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => setState(() {
                    _items = [..._items]..removeAt(index);
                    _dirty = true;
                  }),
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('Quitar'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _libraryTab() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
      children: [
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          onPressed: () => _drillForm(),
          icon: const Icon(Icons.add),
          label: const Text('Nuevo ejercicio'),
        ),
        const SizedBox(height: 12),
        if (_drills.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'La biblioteca de ejercicios está vacía. Crea ejercicios para reutilizarlos en cualquier sesión.',
              textAlign: TextAlign.center,
            ),
          ),
        for (final drill in _drills)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
              child: Row(
                children: [
                  Icon(_categoryIcon(drill.category), color: AppColors.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          drill.name,
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '${drillCategoryLabel(drill.category)} · ${drill.durationMinutes} min'
                          '${drill.focus != null ? ' · ${drill.focus}' : ''}'
                          '${drill.playersNeeded != null ? ' · ${drill.playersNeeded} jugadoras' : ''}',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.inkSoft,
                          ),
                        ),
                        if (drill.description != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              drill.description!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Opciones del ejercicio',
                    onSelected: (action) {
                      if (action == 'add') {
                        setState(() {
                          _items = [..._items, PlanItem.fromDrill(drill)];
                          _dirty = true;
                          _tab = 0;
                        });
                        _toast('«${drill.name}» agregado al plan.');
                      } else if (action == 'edit') {
                        _drillForm(drill);
                      } else if (action == 'delete') {
                        _deleteDrill(drill);
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'add',
                        child: ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.playlist_add),
                          title: Text('Agregar al plan'),
                        ),
                      ),
                      PopupMenuItem(
                        value: 'edit',
                        child: ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.edit_outlined),
                          title: Text('Editar'),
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
      ],
    );
  }
}

class _DrillFormSheet extends StatefulWidget {
  const _DrillFormSheet({this.drill});

  final DrillItem? drill;

  @override
  State<_DrillFormSheet> createState() => _DrillFormSheetState();
}

class _DrillFormSheetState extends State<_DrillFormSheet> {
  final _name = TextEditingController();
  final _focus = TextEditingController();
  final _duration = TextEditingController(text: '10');
  final _players = TextEditingController();
  final _description = TextEditingController();
  String _category = 'Tecnica';
  String? _error;

  @override
  void initState() {
    super.initState();
    final d = widget.drill;
    if (d != null) {
      _name.text = d.name;
      _focus.text = d.focus ?? '';
      _duration.text = '${d.durationMinutes}';
      _players.text = d.playersNeeded?.toString() ?? '';
      _description.text = d.description ?? '';
      _category = d.category.isEmpty ? 'Tecnica' : d.category;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _focus.dispose();
    _duration.dispose();
    _players.dispose();
    _description.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    final duration = int.tryParse(_duration.text.trim());
    if (name.isEmpty || duration == null || duration < 1) {
      setState(
        () => _error = 'Escribe el nombre y una duración válida (minutos).',
      );
      return;
    }
    final playersText = _players.text.trim();
    final players = playersText.isEmpty ? null : int.tryParse(playersText);
    if (playersText.isNotEmpty && (players == null || players <= 0)) {
      setState(
        () => _error =
            'Las jugadoras necesarias deben ser un número mayor que 0.',
      );
      return;
    }
    final focus = _focus.text.trim();
    final description = _description.text.trim();
    Navigator.of(context).pop({
      'name': name,
      'description': description.isEmpty ? null : description,
      'category': _category,
      'focus': focus.isEmpty ? null : focus,
      'durationMinutes': duration,
      'playersNeeded': players,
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
                widget.drill == null ? 'Nuevo ejercicio' : 'Editar ejercicio',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Nombre *',
                  hintText: 'Ej.: Saque en parejas',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      key: ValueKey('cat-$_category'),
                      initialValue: _category,
                      decoration: const InputDecoration(
                        labelText: 'Categoría',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (final entry in drillCategoryLabels.entries)
                          DropdownMenuItem(
                            value: entry.key,
                            child: Text(entry.value),
                          ),
                      ],
                      onChanged: (v) =>
                          setState(() => _category = v ?? _category),
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 110,
                    child: TextField(
                      controller: _duration,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Minutos *',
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
                      controller: _focus,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        labelText: 'Foco (opcional)',
                        hintText: 'Saque, Recepción…',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 130,
                    child: TextField(
                      controller: _players,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Jugadoras',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _description,
                maxLines: 3,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Descripción (opcional)',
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
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(54),
                ),
                onPressed: _submit,
                icon: const Icon(Icons.save_outlined),
                label: Text(
                  widget.drill == null
                      ? 'Guardar ejercicio'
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
