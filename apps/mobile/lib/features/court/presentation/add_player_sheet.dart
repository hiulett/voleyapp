import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/api/api_client.dart';
import '../../../core/auth/auth_controller.dart';
import '../../../core/models/models.dart';

/// Hoja «Agregar jugadora»: crea la ficha en el servidor y la asigna al equipo.
/// Requiere conexión a internet (la jugadora nueva se sincroniza al resto de dispositivos).
class AddPlayerSheet extends ConsumerStatefulWidget {
  const AddPlayerSheet({super.key, required this.team});

  final TeamRow team;

  @override
  ConsumerState<AddPlayerSheet> createState() => _AddPlayerSheetState();
}

class _AddPlayerSheetState extends ConsumerState<AddPlayerSheet> {
  final _name = TextEditingController();
  final _jersey = TextEditingController();
  final _position = TextEditingController();
  final _emergencyName = TextEditingController();
  final _emergencyPhone = TextEditingController();
  DateTime? _birthDate;
  bool _consentSigned = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _jersey.dispose();
    _position.dispose();
    _emergencyName.dispose();
    _emergencyPhone.dispose();
    super.dispose();
  }

  static String _fmt(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String _fmtLocal(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  Future<void> _pickBirthDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _birthDate ?? DateTime(now.year - 12, 1, 1),
      firstDate: DateTime(1990, 1, 1),
      lastDate: now,
      helpText: 'Fecha de nacimiento',
    );
    if (picked != null) {
      setState(() {
        _birthDate = picked;
        _error = null;
      });
    }
  }

  Future<void> _submit() async {
    final name = _name.text.trim();
    final jerseyText = _jersey.text.trim();
    int? jersey;
    if (jerseyText.isNotEmpty) {
      jersey = int.tryParse(jerseyText);
      if (jersey == null || jersey <= 0) {
        setState(() => _error = 'El dorsal debe ser un número mayor que 0.');
        return;
      }
    }

    if (name.isEmpty) {
      setState(() => _error = 'Escribe el nombre completo de la jugadora.');
      return;
    }

    final birth = _birthDate;
    if (birth == null) {
      setState(() => _error = 'Elige la fecha de nacimiento.');
      return;
    }

    final today = DateTime.now();
    if (!birth.isBefore(
      DateTime(today.year, today.month, today.day).add(const Duration(days: 1)),
    )) {
      setState(
        () => _error = 'La fecha de nacimiento debe ser anterior a hoy.',
      );
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final position = _position.text.trim();
      final eName = _emergencyName.text.trim();
      final ePhone = _emergencyPhone.text.trim();
      await ref.read(apiClientProvider).createPlayer({
        'fullName': name,
        'birthDate': _fmt(birth),
        'position': position.isEmpty ? null : position,
        'jerseyNumber': jersey,
        'uniformSize': null,
        'emergencyContactName': eName.isEmpty ? null : eName,
        'emergencyContactPhone': ePhone.isEmpty ? null : ePhone,
        'teamId': widget.team.id,
        'guardianConsentSigned': _consentSigned,
        if (_consentSigned)
          'consentEvidence':
              'Consentimiento de tratamiento de datos firmado presencialmente y registrado por el personal.',
      });
      if (mounted) Navigator.of(context).pop(true);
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
    const eyebrow = TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w800,
      letterSpacing: 1.4,
      color: AppColors.primary,
    );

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
                'Agregar jugadora · ${widget.team.name}',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Se guarda en la academia y queda en el equipo. Necesitas conexión a internet.',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: AppColors.inkSoft,
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Nombre completo *',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(56),
                        alignment: Alignment.centerLeft,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: _saving ? null : _pickBirthDate,
                      icon: const Icon(
                        Icons.cake_outlined,
                        color: AppColors.primary,
                      ),
                      label: Text(
                        _birthDate == null
                            ? 'Fecha de nacimiento *'
                            : 'Nacimiento: ${_fmtLocal(_birthDate!)}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 100,
                    child: TextField(
                      controller: _jersey,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Dorsal',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _position,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Posición (opcional)',
                  hintText: 'Ej.: Colocadora, Receptora, Central, Líbera',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              const Text('CONTACTO DE EMERGENCIA (OPCIONAL)', style: eyebrow),
              const SizedBox(height: 8),
              TextField(
                controller: _emergencyName,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Nombre del contacto',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _emergencyPhone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Teléfono',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _consentSigned,
                onChanged: _saving
                    ? null
                    : (v) => setState(() => _consentSigned = v),
                title: const Text(
                  'El acudiente ya firmó el consentimiento de datos',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
                ),
                subtitle: const Text(
                  'Si lo marcas, la jugadora queda activa y ya puede aparecer en las sesiones y cuotas. Si no, queda pendiente de que el acudiente lo acepte desde su cuenta.',
                  style: TextStyle(fontSize: 12.5),
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _error!,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.danger,
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(56),
                ),
                onPressed: _saving ? null : _submit,
                icon: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 3,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.person_add_alt_1),
                label: Text(_saving ? 'Agregando…' : 'Agregar jugadora'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
