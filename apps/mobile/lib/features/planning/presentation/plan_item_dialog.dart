import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../core/models/planning_models.dart';

/// Diálogo para editar/crear un ejercicio de un plan: nombre, descripción, duración (min + seg),
/// descanso recomendado y número de series. Devuelve el [PlanItem] editado o null si se cancela.
Future<PlanItem?> showPlanItemDialog(
  BuildContext context, {
  PlanItem? initial,
  String title = 'Ejercicio del plan',
}) async {
  final name = TextEditingController(text: initial?.name ?? '');
  final description = TextEditingController(text: initial?.description ?? '');
  final minutes = TextEditingController(
    text: '${(initial?.durationSeconds ?? 600) ~/ 60}',
  );
  final seconds = TextEditingController(
    text: '${(initial?.durationSeconds ?? 600) % 60}',
  );
  final rest = TextEditingController(text: '${initial?.restSeconds ?? 0}');
  final sets = TextEditingController(text: '${initial?.sets ?? 1}');
  String? error;

  final result = await showDialog<PlanItem>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setDialogState) {
        void submit() {
          final n = name.text.trim();
          final min = int.tryParse(
            minutes.text.trim().isEmpty ? '0' : minutes.text.trim(),
          );
          final sec = int.tryParse(
            seconds.text.trim().isEmpty ? '0' : seconds.text.trim(),
          );
          final r = int.tryParse(
            rest.text.trim().isEmpty ? '0' : rest.text.trim(),
          );
          final s = int.tryParse(
            sets.text.trim().isEmpty ? '1' : sets.text.trim(),
          );
          final duration = (min ?? -1) * 60 + (sec ?? -1);
          if (n.isEmpty) {
            setDialogState(() => error = 'Escribe el nombre del ejercicio.');
            return;
          }
          if (min == null || sec == null || duration < 1 || duration > 36000) {
            setDialogState(
              () => error = 'Indica una duración válida (minutos y segundos).',
            );
            return;
          }
          if (r == null || r < 0 || r > 3600) {
            setDialogState(
              () => error = 'El descanso debe estar entre 0 y 3600 segundos.',
            );
            return;
          }
          if (s == null || s < 1 || s > 30) {
            setDialogState(
              () => error = 'Las series deben estar entre 1 y 30.',
            );
            return;
          }
          final desc = description.text.trim();
          Navigator.of(dialogContext).pop(
            PlanItem(
              id: initial?.id,
              drillId: initial?.drillId,
              name: n,
              description: desc.isEmpty ? null : desc,
              durationSeconds: duration,
              restSeconds: r,
              sets: s,
            ),
          );
        }

        return AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: name,
                  autofocus: initial == null,
                  textCapitalization: TextCapitalization.sentences,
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
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: minutes,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Minutos',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: seconds,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Segundos',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: sets,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Series',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: rest,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Descanso (seg)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  'El descanso se cuenta al terminar cada serie (incluida la última).',
                  style: TextStyle(fontSize: 12, color: AppColors.inkSoft),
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
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancelar'),
            ),
            FilledButton(onPressed: submit, child: const Text('Guardar')),
          ],
        );
      },
    ),
  );

  name.dispose();
  description.dispose();
  minutes.dispose();
  seconds.dispose();
  rest.dispose();
  sets.dispose();
  return result;
}
