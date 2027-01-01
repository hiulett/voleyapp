import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/api/api_client.dart';
import '../../../core/auth/auth_controller.dart';
import '../../../core/models/models.dart';
import '../../../core/stats/stats_calculator.dart';
import '../../../core/sync/sync_controller.dart';

const Map<String, String> challengeFundamentalLabels = {
  'Serve': 'Saque',
  'Reception': 'Recepción',
  'Attack': 'Ataque',
  'Set': 'Colocación',
  'Block': 'Bloqueo',
  'Defense': 'Defensa',
};

/// Hoja para crear/editar un reto medible (definición: nombre, fundamento, intentos, protocolo, unidad).
class ChallengeFormSheet extends StatefulWidget {
  const ChallengeFormSheet({super.key, this.challenge});

  final ChallengeDefRow? challenge;

  @override
  State<ChallengeFormSheet> createState() => _ChallengeFormSheetState();
}

class _ChallengeFormSheetState extends State<ChallengeFormSheet> {
  final _name = TextEditingController();
  final _description = TextEditingController();
  final _attempts = TextEditingController(text: '10');
  final _protocol = TextEditingController();
  final _unit = TextEditingController();
  String? _fundamental;
  String? _error;

  @override
  void initState() {
    super.initState();
    final c = widget.challenge;
    if (c != null) {
      _name.text = c.name;
      _attempts.text = '${c.attempts}';
      _protocol.text = c.protocol ?? '';
      _unit.text = c.unit ?? '';
      _fundamental =
          c.fundamental != null &&
              challengeFundamentalLabels.containsKey(c.fundamental)
          ? c.fundamental
          : null;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _attempts.dispose();
    _protocol.dispose();
    _unit.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    final attempts = int.tryParse(_attempts.text.trim());
    final protocol = _protocol.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Escribe el nombre del reto.');
      return;
    }
    if (attempts == null || attempts < 1 || attempts > 1000) {
      setState(
        () => _error = 'Los intentos deben ser un número entre 1 y 1000.',
      );
      return;
    }
    if (protocol.isEmpty) {
      setState(() => _error = 'Escribe el protocolo del reto (cómo se mide).');
      return;
    }
    final desc = _description.text.trim();
    final unit = _unit.text.trim();
    Navigator.of(context).pop({
      'name': name,
      'description': desc.isEmpty ? null : desc,
      'fundamental': _fundamental,
      'attempts': attempts,
      'protocol': protocol,
      'unit': unit.isEmpty ? null : unit,
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.challenge == null
                    ? 'Nuevo reto medible'
                    : 'Editar reto medible',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontSize: 25,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Los retos medibles aparecen en el desplegable al crear una sesión de reto.',
                style: TextStyle(fontSize: 13, color: AppColors.inkSoft),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Nombre *',
                  hintText: 'Ej.: Serie de 10 saques',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      key: ValueKey('fund-$_fundamental'),
                      initialValue: _fundamental,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Fundamento',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text('Sin fundamento'),
                        ),
                        for (final entry in challengeFundamentalLabels.entries)
                          DropdownMenuItem(
                            value: entry.key,
                            child: Text(entry.value),
                          ),
                      ],
                      onChanged: (v) => setState(
                        () =>
                            _fundamental = (v == null || v.isEmpty) ? null : v,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 110,
                    child: TextField(
                      controller: _attempts,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Intentos *',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _protocol,
                maxLines: 2,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Protocolo *',
                  hintText: 'Ej.: Saques desde línea de fondo a zona 1',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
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
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 110,
                    child: TextField(
                      controller: _unit,
                      decoration: const InputDecoration(
                        labelText: 'Unidad',
                        hintText: 'intentos',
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
              const SizedBox(height: 14),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(54),
                ),
                onPressed: _submit,
                icon: const Icon(Icons.save_outlined),
                label: Text(
                  widget.challenge == null ? 'Guardar reto' : 'Guardar cambios',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Pestaña «Retos»: definiciones de retos medibles de la academia.
class ChallengesTab extends ConsumerStatefulWidget {
  const ChallengesTab({super.key});

  @override
  ConsumerState<ChallengesTab> createState() => _ChallengesTabState();
}

class _ChallengesTabState extends ConsumerState<ChallengesTab> {
  List<ChallengeDefRow> _items = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = _items.isEmpty;
      _error = null;
    });
    final db = ref.read(localDbProvider);
    try {
      final cached = await db.challengeDefinitions();
      if (mounted && cached.isNotEmpty) {
        setState(() {
          _items = cached;
          _loading = false;
        });
      }
      final raw = await ref.read(apiClientProvider).challengeDefinitions();
      final active = <ChallengeDefRow>[];
      for (final e in raw) {
        final m = Map<String, dynamic>.from(e as Map);
        await db.upsertChallengeDefinition(m);
        if (m['isActive'] != false) {
          active.add(
            ChallengeDefRow(
              id: m['id'] as String,
              name: (m['name'] as String?) ?? '',
              attempts: (m['attempts'] as num?)?.toInt() ?? 0,
              fundamental: m['fundamental'] as String?,
              protocol: m['protocol'] as String?,
              unit: m['unit'] as String?,
            ),
          );
        }
      }
      if (!mounted) return;
      setState(() {
        _items = active;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (_items.isEmpty) _error = ApiClient.messageOf(e);
      });
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openForm([ChallengeDefRow? challenge]) async {
    final body = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ChallengeFormSheet(challenge: challenge),
    );
    if (body == null || !mounted) return;
    try {
      final api = ref.read(apiClientProvider);
      if (challenge == null) {
        await api.createChallengeDefinition(body);
        _toast('Reto creado: ya aparece al crear sesiones de reto medible.');
      } else {
        await api.updateChallengeDefinition(challenge.id, body);
        _toast('Reto actualizado.');
      }
      unawaited(ref.read(syncControllerProvider.notifier).refreshAll());
      _load();
    } catch (e) {
      _toast(ApiClient.messageOf(e));
    }
  }

  Future<void> _delete(ChallengeDefRow challenge) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Eliminar reto'),
        content: Text(
          '¿Quitar «${challenge.name}» del desplegable de retos? Las sesiones ya creadas no cambian.',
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
      await ref.read(apiClientProvider).deleteChallengeDefinition(challenge.id);
      _toast('Reto eliminado.');
      unawaited(ref.read(syncControllerProvider.notifier).refreshAll());
      _load();
    } catch (e) {
      _toast(ApiClient.messageOf(e));
    }
  }

  static String _fundamentalLabel(String? code) => code == null
      ? 'Sin fundamento'
      : (challengeFundamentalLabels[code] ?? code);

  static String _unitLabel(String? unit) {
    final u = (unit ?? '').trim();
    return u.isEmpty ? 'intentos' : u;
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _items.isEmpty) {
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
                'No se pudieron cargar los retos.\n$_error',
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
            'Retos medibles de la academia. Se usan en las sesiones de tipo «Reto medible» (tope de intentos por jugadora) y en los planes de reto.',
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
            label: const Text('Nuevo reto medible'),
          ),
          const SizedBox(height: 14),
          if (_items.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Text(
                'Aún no hay retos medibles. Crea el primero: nombre, fundamento, intentos y protocolo.',
                textAlign: TextAlign.center,
              ),
            ),
          for (final c in _items)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                child: Row(
                  children: [
                    const Icon(Icons.timer_outlined, color: AppColors.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            c.name,
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            '${_fundamentalLabel(c.fundamental)} · ${c.attempts} ${_unitLabel(c.unit)}',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primary,
                            ),
                          ),
                          if (c.protocol != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                c.protocol!,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                        ],
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'Opciones del reto',
                      onSelected: (action) {
                        if (action == 'edit') {
                          _openForm(c);
                        } else if (action == 'delete') {
                          _delete(c);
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

/// Etiqueta de fundamento para el reto (re-exporta el catálogo de fundamentos si se necesita).
String fundamentalLabelOf(String code) =>
    fundamentalCatalog.any((f) => f.fundamental == code)
    ? (challengeFundamentalLabels[code] ?? code)
    : code;
