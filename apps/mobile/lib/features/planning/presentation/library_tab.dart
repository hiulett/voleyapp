import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/api/api_client.dart';
import '../../../core/auth/auth_controller.dart';
import '../../../core/models/planning_models.dart';
import 'plans_tab.dart';
import 'planning_sync.dart';

/// Pestaña «Biblioteca»: ejercicios reutilizables (duración, descanso recomendado, series, repeticiones).
class LibraryTab extends ConsumerStatefulWidget {
  const LibraryTab({super.key});

  @override
  ConsumerState<LibraryTab> createState() => _LibraryTabState();
}

class _LibraryTabState extends ConsumerState<LibraryTab> {
  List<DrillItem> _drills = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = _drills.isEmpty;
      _error = null;
    });
    try {
      final cached = await ref.read(localDbProvider).cachedDrills();
      if (mounted && cached.isNotEmpty) {
        setState(() {
          _drills = cached;
          _loading = false;
        });
      }
      final fresh = await refreshDrillsCache(ref);
      if (!mounted) return;
      setState(() {
        _drills = fresh;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (_drills.isEmpty) _error = ApiClient.messageOf(e);
      });
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openForm([DrillItem? drill]) async {
    final body = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _DrillFormSheet(drill: drill),
    );
    if (body == null || !mounted) return;
    try {
      final api = ref.read(apiClientProvider);
      if (drill == null) {
        await api.createDrill(body);
        _toast('Ejercicio agregado a la biblioteca.');
      } else {
        await api.updateDrill(drill.id, body);
        _toast('Ejercicio actualizado.');
      }
      _load();
    } catch (e) {
      _toast(ApiClient.messageOf(e));
    }
  }

  Future<void> _delete(DrillItem drill) async {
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
      await ref.read(apiClientProvider).deleteDrill(drill.id);
      _toast('Ejercicio eliminado de la biblioteca.');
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
    if (_error != null && _drills.isEmpty) {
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
                'No se pudo cargar la biblioteca.\n$_error',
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
            'Ejercicios reutilizables de la academia: categoría, duración, descanso recomendado, series y repeticiones.',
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
            label: const Text('Nuevo ejercicio'),
          ),
          const SizedBox(height: 14),
          if (_drills.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Text(
                'La biblioteca está vacía. Crea ejercicios para reutilizarlos en los planes y las sesiones.',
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
                    Icon(
                      planActivityIcon(drill.category),
                      color: AppColors.primary,
                    ),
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
                            '${drillCategoryLabel(drill.category)} · ${formatWorkRest(durationSeconds: drill.durationSeconds, restSeconds: drill.restSeconds, sets: drill.sets)}'
                            '${drill.focus != null ? ' · ${drill.focus}' : ''}'
                            '${drill.playersNeeded != null ? ' · ${drill.playersNeeded} jugadoras' : ''}'
                            '${drill.repetitions != null ? ' · ${drill.repetitions}' : ''}',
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
                        if (action == 'edit') {
                          _openForm(drill);
                        } else if (action == 'delete') {
                          _delete(drill);
                        }
                      },
                      itemBuilder: (_) => const [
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
      ),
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
  final _minutes = TextEditingController(text: '10');
  final _seconds = TextEditingController(text: '0');
  final _rest = TextEditingController(text: '30');
  final _sets = TextEditingController(text: '1');
  final _repetitions = TextEditingController();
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
      _minutes.text = '${d.durationSeconds ~/ 60}';
      _seconds.text = '${d.durationSeconds % 60}';
      _rest.text = '${d.restSeconds}';
      _sets.text = '${d.sets}';
      _repetitions.text = d.repetitions ?? '';
      _players.text = d.playersNeeded?.toString() ?? '';
      _description.text = d.description ?? '';
      _category = d.category.isEmpty ? 'Tecnica' : d.category;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _focus.dispose();
    _minutes.dispose();
    _seconds.dispose();
    _rest.dispose();
    _sets.dispose();
    _repetitions.dispose();
    _players.dispose();
    _description.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    final min = int.tryParse(
      _minutes.text.trim().isEmpty ? '0' : _minutes.text.trim(),
    );
    final sec = int.tryParse(
      _seconds.text.trim().isEmpty ? '0' : _seconds.text.trim(),
    );
    final duration = (min ?? -1) * 60 + (sec ?? -1);
    final rest = int.tryParse(
      _rest.text.trim().isEmpty ? '0' : _rest.text.trim(),
    );
    final sets = int.tryParse(
      _sets.text.trim().isEmpty ? '1' : _sets.text.trim(),
    );
    if (name.isEmpty) {
      setState(() => _error = 'Escribe el nombre del ejercicio.');
      return;
    }
    if (min == null || sec == null || duration < 1 || duration > 36000) {
      setState(
        () => _error = 'Indica una duración válida (minutos y segundos).',
      );
      return;
    }
    if (rest == null || rest < 0 || rest > 3600) {
      setState(
        () => _error = 'El descanso debe estar entre 0 y 3600 segundos.',
      );
      return;
    }
    if (sets == null || sets < 1 || sets > 30) {
      setState(() => _error = 'Las series deben estar entre 1 y 30.');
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
    String? opt(TextEditingController c) {
      final t = c.text.trim();
      return t.isEmpty ? null : t;
    }

    Navigator.of(context).pop({
      'name': name,
      'description': opt(_description),
      'category': _category,
      'focus': opt(_focus),
      'durationSeconds': duration,
      'restSeconds': rest,
      'sets': sets,
      'repetitions': opt(_repetitions),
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
                    width: 120,
                    child: TextField(
                      controller: _focus,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        labelText: 'Foco',
                        hintText: 'Saque…',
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
                      controller: _minutes,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Minutos *',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _seconds,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Segundos',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _sets,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Series',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'Duración de cada serie. Si hay varias series, el temporizador alterna trabajo y descanso.',
                style: TextStyle(fontSize: 12, color: AppColors.inkSoft),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _rest,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Descanso recomendado (seg)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _repetitions,
                      decoration: const InputDecoration(
                        labelText: 'Repeticiones (opcional)',
                        hintText: 'Ej.: 3x10',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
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
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _description,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        labelText: 'Descripción (opcional)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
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
