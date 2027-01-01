import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/api/api_client.dart';
import '../../../core/auth/auth_controller.dart';
import '../../../core/models/fee_models.dart';
import '../../../core/models/models.dart';
import 'fee_detail_screen.dart';

/// Formulario para crear o editar una cuota con propósito.
/// Al crear queda en borrador hasta agregar participantes y activarla.
class CreateFeeScreen extends ConsumerStatefulWidget {
  const CreateFeeScreen({super.key, this.fee});

  /// Si viene una cuota, el formulario trabaja en modo edición.
  final FeeSummaryItem? fee;

  @override
  ConsumerState<CreateFeeScreen> createState() => _CreateFeeScreenState();
}

class _CreateFeeScreenState extends ConsumerState<CreateFeeScreen> {
  final _name = TextEditingController();
  final _purpose = TextEditingController();
  final _amount = TextEditingController();
  final _goalAmount = TextEditingController();
  final _goalDescription = TextEditingController();
  final _rules = TextEditingController();
  final _ballPrice = TextEditingController();

  String _frequency = 'Weekly';
  String _method = 'Manual';
  bool _isBallFee = false;
  String? _teamId;
  bool _teamDefaultSet = false;
  DateTime _startsOn = DateTime.now();
  DateTime _endsOn = DateTime.now().add(const Duration(days: 90));
  bool _hasEndDate = false;
  bool _saving = false;
  String? _error;
  List<TeamRow> _teams = [];
  bool _teamsLoading = true;

  bool get _isEditing => widget.fee != null;

  bool get _isAdmin =>
      ref.read(authControllerProvider).membership?.isAdmin == true;

  static String _numText(double value) => value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(2);

  @override
  void initState() {
    super.initState();
    final fee = widget.fee;
    if (fee != null) {
      _teamId = fee.teamId;
      _teamDefaultSet = true;
      _name.text = fee.name;
      _purpose.text = fee.purpose;
      _amount.text = _numText(fee.amount);
      _goalAmount.text = fee.goalAmount == null
          ? ''
          : _numText(fee.goalAmount!);
      _goalDescription.text = fee.goalDescription ?? '';
      _rules.text = fee.rulesText;
      _frequency = fee.frequency.isEmpty ? 'Weekly' : fee.frequency;
      _isBallFee = fee.isBallFee;
      _method = fee.deliveryMethod.isEmpty ? 'Manual' : fee.deliveryMethod;
      _ballPrice.text = fee.ballPrice == null ? '' : _numText(fee.ballPrice!);
      _startsOn = DateTime.tryParse(fee.startsOn) ?? DateTime.now();
      if (fee.endsOn != null) {
        _hasEndDate = true;
        _endsOn =
            DateTime.tryParse(fee.endsOn!) ??
            _startsOn.add(const Duration(days: 90));
      }
    }
    _loadTeams();
  }

  @override
  void dispose() {
    _name.dispose();
    _purpose.dispose();
    _amount.dispose();
    _goalAmount.dispose();
    _goalDescription.dispose();
    _rules.dispose();
    _ballPrice.dispose();
    super.dispose();
  }

  Future<void> _loadTeams() async {
    final teams = await ref.read(localDbProvider).teams();
    if (!mounted) return;
    setState(() {
      _teams = teams;
      _teamsLoading = false;
      if (!_teamDefaultSet) {
        _teamId = teams.isEmpty ? null : teams.first.id;
        _teamDefaultSet = true;
      }
    });
  }

  static String _fmt(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _submit() async {
    final amount = double.tryParse(_amount.text.trim().replaceAll(',', '.'));
    final goalText = _goalAmount.text.trim();
    final goal = goalText.isEmpty
        ? null
        : double.tryParse(goalText.replaceAll(',', '.'));
    final ballText = _isBallFee ? _ballPrice.text.trim() : '';
    final ball = ballText.isEmpty
        ? null
        : double.tryParse(ballText.replaceAll(',', '.'));

    if (_name.text.trim().isEmpty ||
        _purpose.text.trim().isEmpty ||
        _rules.text.trim().isEmpty ||
        amount == null ||
        amount <= 0) {
      setState(
        () => _error =
            'Completa nombre, propósito, monto (mayor que 0) y reglas.',
      );
      return;
    }

    if (goalText.isNotEmpty && (goal == null || goal <= 0)) {
      setState(
        () => _error = 'La meta de la cuota debe ser un número mayor que 0.',
      );
      return;
    }

    if (_isBallFee && ballText.isNotEmpty && (ball == null || ball <= 0)) {
      setState(
        () => _error = 'El precio del balón debe ser un número mayor que 0.',
      );
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final body = <String, dynamic>{
        'name': _name.text.trim(),
        'purpose': _purpose.text.trim(),
        'amount': amount,
        'frequency': _frequency,
        'startsOn': _fmt(_startsOn),
        'endsOn': _hasEndDate ? _fmt(_endsOn) : null,
        'goalAmount': goal,
        'goalDescription': _goalDescription.text.trim().isEmpty
            ? null
            : _goalDescription.text.trim(),
        'rulesText': _rules.text.trim(),
        // El método de entrega y el precio del balón solo aplican a cuotas de balón.
        'deliveryMethod': _isBallFee ? _method : 'Manual',
        'ballPrice': _isBallFee ? ball : null,
      };

      final api = ref.read(apiClientProvider);
      if (_isEditing) {
        await api.updateFee(widget.fee!.id, body);
        if (!mounted) return;
        Navigator.of(context).pop(true);
      } else {
        body['teamId'] = _teamId;
        final created = await api.createFee(body);
        if (!mounted) return;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => FeeDetailScreen(feeId: created['id'] as String),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = ApiClient.messageOf(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final teamValue = _teamId ?? (_isAdmin ? '' : null);

    return Scaffold(
      appBar: AppBar(title: Text(_isEditing ? 'Editar cuota' : 'Nueva cuota')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            _isEditing
                ? 'Cambia los datos de la cuota. Si ya tiene cargos generados, el monto, la frecuencia y el inicio no se podrán cambiar.'
                : 'La cuota queda en borrador: después agregas participantes y la activas. El propósito es obligatorio.',
          ),
          const SizedBox(height: 14),
          if (!_isEditing) ...[
            if (_teamsLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: LinearProgressIndicator(),
              )
            else if (_teams.isNotEmpty || _isAdmin)
              DropdownButtonFormField<String>(
                key: ValueKey('team-$teamValue-${_teams.length}'),
                initialValue: teamValue,
                decoration: const InputDecoration(
                  labelText: 'Equipo',
                  border: OutlineInputBorder(),
                ),
                items: [
                  if (_isAdmin)
                    const DropdownMenuItem(
                      value: '',
                      child: Text('Toda la academia (sin equipo)'),
                    ),
                  for (final team in _teams)
                    DropdownMenuItem(value: team.id, child: Text(team.name)),
                ],
                onChanged: (value) => setState(
                  () =>
                      _teamId = (value == null || value.isEmpty) ? null : value,
                ),
              )
            else
              const Text(
                'No hay equipos sincronizados. Sincroniza desde la pestaña «Cancha» primero.',
              ),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _name,
            decoration: const InputDecoration(
              labelText: 'Nombre de la cuota',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _purpose,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Propósito (obligatorio)',
              hintText:
                  'Ej.: Transporte al torneo, uniformes, balones para los entrenamientos',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _amount,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Monto en B/.',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<String>(
                  key: ValueKey('freq-$_frequency'),
                  initialValue: _frequency,
                  decoration: const InputDecoration(
                    labelText: 'Frecuencia',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final entry in feeFrequencyLabels.entries)
                      DropdownMenuItem(
                        value: entry.key,
                        child: Text(entry.value),
                      ),
                  ],
                  onChanged: (value) =>
                      setState(() => _frequency = value ?? _frequency),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Inicio: ${_fmt(_startsOn)}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              TextButton(
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _startsOn,
                    firstDate: DateTime(2020),
                    lastDate: DateTime.now().add(const Duration(days: 730)),
                  );
                  if (picked != null) setState(() => _startsOn = picked);
                },
                child: const Text('Cambiar'),
              ),
            ],
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _hasEndDate,
            onChanged: (value) => setState(() => _hasEndDate = value == true),
            title: const Text('Fecha de fin (opcional)'),
            subtitle: _hasEndDate ? Text(_fmt(_endsOn)) : null,
            secondary: _hasEndDate
                ? TextButton(
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _endsOn,
                        firstDate: _startsOn,
                        lastDate: DateTime.now().add(
                          const Duration(days: 1095),
                        ),
                      );
                      if (picked != null) setState(() => _endsOn = picked);
                    },
                    child: const Text('Cambiar'),
                  )
                : null,
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _goalAmount,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Meta de la cuota en B/. (opcional)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _goalDescription,
                  decoration: const InputDecoration(
                    labelText: 'Descripción de la meta',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _rules,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: 'Reglas de la cuota (obligatorias)',
              hintText:
                  'Ej.: Aporte semanal de B/.5. El dinero se usa solo para el transporte del equipo.',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _isBallFee,
            onChanged: (v) => setState(() => _isBallFee = v),
            title: const Text(
              '¿Es para comprar o entregar balones?',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            ),
            subtitle: const Text(
              'Solo si lo marcas aparecen el método de entrega y el precio del balón. Para transporte, uniformes u otros fines déjalo apagado.',
              style: TextStyle(fontSize: 12.5),
            ),
          ),
          if (_isBallFee) ...[
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              key: ValueKey('method-$_method'),
              initialValue: _method,
              decoration: const InputDecoration(
                labelText: 'Método de entrega de balones (opcional)',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final entry in deliveryMethodLabels.entries)
                  DropdownMenuItem(value: entry.key, child: Text(entry.value)),
              ],
              onChanged: (value) => setState(() => _method = value ?? _method),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _ballPrice,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Precio del balón en B/. (opcional)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _error!,
                style: const TextStyle(
                  color: AppColors.danger,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          const SizedBox(height: 18),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
            ),
            onPressed: _saving ? null : _submit,
            icon: _saving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 3),
                  )
                : const Icon(Icons.save_outlined),
            label: Text(
              _saving
                  ? (_isEditing ? 'Guardando…' : 'Creando…')
                  : (_isEditing ? 'Guardar cambios' : 'Crear cuota'),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
