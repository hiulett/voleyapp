import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/api/api_client.dart';
import '../../../core/auth/auth_controller.dart';
import '../../../core/models/fee_models.dart';
import '../../../core/utils/downloads.dart';
import 'create_fee_screen.dart';
import 'fee_widgets.dart';

class _DetailData {
  _DetailData(this.detail, this.deliveries);
  final FeeDetailData detail;
  final FeeDeliveriesData deliveries;
}

/// Detalle de una cuota para el personal (admin o entrenador del equipo):
/// participantes y estado de cuenta derivado, pagos y correcciones, exoneración, sorteo y entregas, retiros, exportes.
class FeeDetailScreen extends ConsumerStatefulWidget {
  const FeeDetailScreen({super.key, required this.feeId});

  final String feeId;

  @override
  ConsumerState<FeeDetailScreen> createState() => _FeeDetailScreenState();
}

class _FeeDetailScreenState extends ConsumerState<FeeDetailScreen> {
  Future<_DetailData>? _future;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_DetailData> _load() async {
    final api = ref.read(apiClientProvider);
    final res = await Future.wait<dynamic>([
      api.feeDetail(widget.feeId),
      api.feeDeliveries(widget.feeId),
    ]);
    return _DetailData(
      FeeDetailData.fromJson(Map<String, dynamic>.from(res[0] as Map)),
      FeeDeliveriesData.fromJson(Map<String, dynamic>.from(res[1] as Map)),
    );
  }

  void _reload() => setState(() => _future = _load());

  void _msg(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      _reload();
    } catch (e) {
      _msg(ApiClient.messageOf(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static String _fmt(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  String _nameOfPlayer(_DetailData data, String playerId) {
    for (final account in data.detail.accounts) {
      if (account.playerId == playerId) return account.playerName;
    }
    return playerId.length >= 8 ? '${playerId.substring(0, 8)}…' : playerId;
  }

  // ------------------------------------------------------------------ acciones

  Future<void> _addParticipants(FeeSummaryItem fee) async {
    final teams = await ref.read(localDbProvider).teams();
    if (!mounted) return;
    if (teams.isEmpty) {
      _msg('No hay equipos sincronizados en este dispositivo.');
      return;
    }

    var teamId = fee.teamId ?? teams.first.id;
    var startMode = 'CatchUp';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Agregar participantes'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Se agregan las jugadoras activas del equipo que aún no participan en la cuota.',
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                key: ValueKey('add-team-$teamId-${teams.length}'),
                initialValue: teams.any((t) => t.id == teamId)
                    ? teamId
                    : teams.first.id,
                decoration: const InputDecoration(
                  labelText: 'Equipo',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final team in teams)
                    DropdownMenuItem(value: team.id, child: Text(team.name)),
                ],
                onChanged: (value) =>
                    setDialogState(() => teamId = value ?? teamId),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                key: ValueKey('add-mode-$startMode'),
                initialValue: startMode,
                decoration: const InputDecoration(
                  labelText: 'Ingreso con la cuota en curso',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final entry in lateJoinLabels.entries)
                    DropdownMenuItem(
                      value: entry.key,
                      child: Text(entry.value),
                    ),
                ],
                onChanged: (value) =>
                    setDialogState(() => startMode = value ?? startMode),
              ),
              const SizedBox(height: 6),
              const Text(
                '«Ponerse al día» cobra desde el inicio de la cuota; «desde su ingreso» solo desde hoy.',
                style: TextStyle(fontSize: 12),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Agregar'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;

    await _run(() async {
      final res = await ref
          .read(apiClientProvider)
          .addFeeParticipants(
            widget.feeId,
            teamId: teamId,
            startMode: startMode,
          );
      _msg(
        'Participantes agregadas: ${res['added']} · ya estaban: ${res['skipped']}',
      );
    });
  }

  Future<void> _activate(FeeSummaryItem fee) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Activar cuota'),
        content: Text(
          '¿Activar «${fee.name}»? Los acudientes podrán aceptar las reglas desde la app y se generarán los cargos al aceptarlas.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Activar'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await _run(() async {
      await ref.read(apiClientProvider).activateFee(widget.feeId);
      _msg('Cuota activada. Los acudientes ya pueden aceptar las reglas.');
    });
  }

  /// Solo las cuotas de balón muestran entrega, método, precio y sorteos.
  bool _isBallFee(FeeSummaryItem fee, _DetailData data) =>
      fee.isBallFee ||
      data.deliveries.deliveries.isNotEmpty ||
      data.deliveries.draws.isNotEmpty;

  Future<void> _edit(FeeSummaryItem fee) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => CreateFeeScreen(fee: fee)),
    );
    if (saved == true) _reload();
  }

  Future<void> _closeFee(FeeSummaryItem fee) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cerrar cuota'),
        content: Text(
          '¿Cerrar «${fee.name}»? Pasará al historial de cuotas y ya no admitirá nuevos pagos, participantes ni cambios.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Cerrar cuota'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await _run(() async {
      await ref.read(apiClientProvider).closeFee(widget.feeId);
      _msg('Cuota cerrada: ahora está en el historial.');
    });
  }

  Future<void> _deleteFee(FeeSummaryItem fee) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Eliminar cuota'),
        content: Text(
          '¿Eliminar «${fee.name}»? Dejará de aparecer en la lista de cuotas y no se podrá recuperar desde la app. Si tiene pagos o entregas, el historial económico se conserva internamente.',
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
    if (confirmed != true || !mounted || _busy) return;

    setState(() => _busy = true);
    try {
      await ref.read(apiClientProvider).deleteFee(widget.feeId);
      if (!mounted) return;
      _msg('Cuota eliminada.');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _msg(ApiClient.messageOf(e));
    }
  }

  Future<void> _changeMethod(FeeSummaryItem fee, _DetailData data) async {
    var method = fee.deliveryMethod;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Método de entrega de balones'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'El cambio se registra y se notifica a los acudientes de las participantes activas.',
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                key: ValueKey('method-$method'),
                initialValue: method,
                decoration: const InputDecoration(
                  labelText: 'Método',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final entry in deliveryMethodLabels.entries)
                    DropdownMenuItem(
                      value: entry.key,
                      child: Text(entry.value),
                    ),
                ],
                onChanged: (value) =>
                    setDialogState(() => method = value ?? method),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Guardar'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;

    await _run(() async {
      await ref
          .read(apiClientProvider)
          .changeDeliveryMethod(widget.feeId, method);
      _msg(
        'Método de entrega actualizado a «${deliveryMethodLabels[method]}».',
      );
    });
  }

  Future<void> _draw(FeeSummaryItem fee, _DetailData data) async {
    final nextRound = data.deliveries.draws.isEmpty
        ? 1
        : data.deliveries.draws
                  .map((d) => d.roundNo)
                  .reduce((a, b) => a > b ? a : b) +
              1;
    final roundController = TextEditingController(text: '$nextRound');
    String? error;
    var saving = false;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Sorteo de entrega'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Método actual: ${fee.methodLabel}. El sorteo se hace una vez por ronda y queda con semilla auditable.',
              ),
              const SizedBox(height: 10),
              TextField(
                controller: roundController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Ronda',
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
          actions: [
            TextButton(
              onPressed: saving
                  ? null
                  : () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      final round = int.tryParse(roundController.text.trim());
                      if (round == null || round <= 0) {
                        setDialogState(() => error = 'Ronda inválida.');
                        return;
                      }

                      setDialogState(() {
                        saving = true;
                        error = null;
                      });
                      try {
                        await ref
                            .read(apiClientProvider)
                            .drawLottery(widget.feeId, round);
                        if (dialogContext.mounted) {
                          Navigator.of(dialogContext).pop(true);
                        }
                      } catch (e) {
                        setDialogState(() {
                          saving = false;
                          error = ApiClient.messageOf(e);
                        });
                      }
                    },
              child: Text(saving ? 'Sorteando…' : 'Sortear'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true) {
      _msg('Sorteo realizado. El orden quedó registrado en la cuota.');
      _reload();
    }
  }

  Future<void> _export(FeeSummaryItem fee, String format) async {
    await _run(() async {
      final bytes = await ref
          .read(apiClientProvider)
          .downloadFeeExport(widget.feeId, format);
      if (bytes.isEmpty) {
        _msg('El exporte llegó vacío.');
        return;
      }

      await saveAndOpenExport(bytes, 'cuota-${fileSlug(fee.name)}.$format');
    });
  }

  Future<void> _recordPayment(
    FeeSummaryItem fee,
    FeeAccountItem account,
  ) async {
    final amountController = TextEditingController(
      text: (account.outstanding > 0 ? account.outstanding : fee.amount)
          .toStringAsFixed(2),
    );
    final referenceController = TextEditingController();
    final notesController = TextEditingController();
    var method = 'cash';
    var paidOn = DateTime.now();
    String? error;
    var saving = false;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text('Registrar pago · ${account.playerName}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Saldo pendiente: ${formatBalboa(account.outstanding)}${account.creditBalance > 0 ? ' · a favor: ${formatBalboa(account.creditBalance)}' : ''}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: amountController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Monto en B/.',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  key: ValueKey('pay-method-$method'),
                  initialValue: method,
                  decoration: const InputDecoration(
                    labelText: 'Método',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final entry in paymentMethodLabels.entries)
                      DropdownMenuItem(
                        value: entry.key,
                        child: Text(entry.value),
                      ),
                  ],
                  onChanged: saving
                      ? null
                      : (value) =>
                            setDialogState(() => method = value ?? method),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Fecha: ${_fmt(paidOn)}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    TextButton(
                      onPressed: saving
                          ? null
                          : () async {
                              final picked = await showDatePicker(
                                context: dialogContext,
                                initialDate: paidOn,
                                firstDate: DateTime(2020),
                                lastDate: DateTime.now().add(
                                  const Duration(days: 30),
                                ),
                              );
                              if (picked != null) {
                                setDialogState(() => paidOn = picked);
                              }
                            },
                      child: const Text('Cambiar'),
                    ),
                  ],
                ),
                TextField(
                  controller: referenceController,
                  decoration: const InputDecoration(
                    labelText: 'Referencia (opcional)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: notesController,
                  decoration: const InputDecoration(
                    labelText: 'Notas (opcional)',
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
              onPressed: saving
                  ? null
                  : () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      final amount = double.tryParse(
                        amountController.text.trim().replaceAll(',', '.'),
                      );
                      if (amount == null || amount <= 0) {
                        setDialogState(
                          () => error = 'Escribe un monto mayor que 0.',
                        );
                        return;
                      }

                      setDialogState(() {
                        saving = true;
                        error = null;
                      });
                      try {
                        await ref.read(apiClientProvider).recordPayment(
                          widget.feeId,
                          {
                            'playerId': account.playerId,
                            'amount': amount,
                            'paidOn': _fmt(paidOn),
                            'method': method,
                            'reference': referenceController.text.trim().isEmpty
                                ? null
                                : referenceController.text.trim(),
                            'notes': notesController.text.trim().isEmpty
                                ? null
                                : notesController.text.trim(),
                          },
                        );
                        if (dialogContext.mounted) {
                          Navigator.of(dialogContext).pop(true);
                        }
                      } catch (e) {
                        setDialogState(() {
                          saving = false;
                          error = ApiClient.messageOf(e);
                        });
                      }
                    },
              child: Text(saving ? 'Registrando…' : 'Registrar pago'),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true) {
      _msg('Pago registrado. El acudiente recibió un aviso.');
      _reload();
    }
  }

  Future<void> _correctPayment(
    FeeSummaryItem fee,
    PaymentItem payment,
    _DetailData data,
  ) async {
    final amountController = TextEditingController(
      text: payment.amount.toStringAsFixed(2),
    );
    final referenceController = TextEditingController(
      text: payment.reference ?? '',
    );
    final notesController = TextEditingController(text: payment.notes ?? '');
    final reasonController = TextEditingController();
    var method = payment.method;
    var paidOn = DateTime.now();
    String? error;
    var saving = false;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(
            'Corregir pago · ${_nameOfPlayer(data, payment.playerId)}',
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Pago original: ${formatBalboa(payment.amount)} · ${payment.paidOn} · ${payment.methodLabel}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                const Text(
                  'El original no se borra: queda reversado en el historial y se registra el pago corregido.',
                  style: TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: amountController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Monto corregido en B/.',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  key: ValueKey('corr-method-$method'),
                  initialValue: paymentMethodLabels.containsKey(method)
                      ? method
                      : 'other',
                  decoration: const InputDecoration(
                    labelText: 'Método',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final entry in paymentMethodLabels.entries)
                      DropdownMenuItem(
                        value: entry.key,
                        child: Text(entry.value),
                      ),
                  ],
                  onChanged: saving
                      ? null
                      : (value) =>
                            setDialogState(() => method = value ?? method),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Fecha: ${_fmt(paidOn)}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    TextButton(
                      onPressed: saving
                          ? null
                          : () async {
                              final picked = await showDatePicker(
                                context: dialogContext,
                                initialDate: paidOn,
                                firstDate: DateTime(2020),
                                lastDate: DateTime.now().add(
                                  const Duration(days: 30),
                                ),
                              );
                              if (picked != null) {
                                setDialogState(() => paidOn = picked);
                              }
                            },
                      child: const Text('Cambiar'),
                    ),
                  ],
                ),
                TextField(
                  controller: referenceController,
                  decoration: const InputDecoration(
                    labelText: 'Referencia (opcional)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: notesController,
                  decoration: const InputDecoration(
                    labelText: 'Notas (opcional)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: reasonController,
                  decoration: const InputDecoration(
                    labelText: 'Motivo de la corrección (obligatorio)',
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
              onPressed: saving
                  ? null
                  : () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      final amount = double.tryParse(
                        amountController.text.trim().replaceAll(',', '.'),
                      );
                      final reason = reasonController.text.trim();
                      if (amount == null || amount <= 0) {
                        setDialogState(
                          () => error = 'Escribe un monto mayor que 0.',
                        );
                        return;
                      }

                      if (reason.isEmpty) {
                        setDialogState(
                          () => error = 'Escribe el motivo de la corrección.',
                        );
                        return;
                      }

                      setDialogState(() {
                        saving = true;
                        error = null;
                      });
                      try {
                        await ref.read(apiClientProvider).correctPayment(
                          widget.feeId,
                          payment.id,
                          {
                            'amount': amount,
                            'paidOn': _fmt(paidOn),
                            'method': method,
                            'reference': referenceController.text.trim().isEmpty
                                ? null
                                : referenceController.text.trim(),
                            'notes': notesController.text.trim().isEmpty
                                ? null
                                : notesController.text.trim(),
                            'reason': reason,
                          },
                        );
                        if (dialogContext.mounted) {
                          Navigator.of(dialogContext).pop(true);
                        }
                      } catch (e) {
                        setDialogState(() {
                          saving = false;
                          error = ApiClient.messageOf(e);
                        });
                      }
                    },
              child: Text(saving ? 'Corrigiendo…' : 'Corregir pago'),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true) {
      _msg('Pago corregido: el original queda reversado en el historial.');
      _reload();
    }
  }

  Future<void> _exempt(FeeAccountItem account) async {
    final reasonController = TextEditingController();
    String? error;
    var saving = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text('Exonerar saldo · ${account.playerName}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Se exonera el saldo pendiente actual: ${formatBalboa(account.outstanding)}. La caja de la cuota no cambia.',
              ),
              const SizedBox(height: 10),
              TextField(
                controller: reasonController,
                decoration: const InputDecoration(
                  labelText: 'Motivo (obligatorio)',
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
          actions: [
            TextButton(
              onPressed: saving
                  ? null
                  : () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      final reason = reasonController.text.trim();
                      if (reason.isEmpty) {
                        setDialogState(
                          () => error = 'Escribe el motivo de la exoneración.',
                        );
                        return;
                      }

                      setDialogState(() {
                        saving = true;
                        error = null;
                      });
                      try {
                        await ref
                            .read(apiClientProvider)
                            .exemptParticipant(
                              widget.feeId,
                              account.participantId,
                              reason,
                            );
                        if (dialogContext.mounted) {
                          Navigator.of(dialogContext).pop(true);
                        }
                      } catch (e) {
                        setDialogState(() {
                          saving = false;
                          error = ApiClient.messageOf(e);
                        });
                      }
                    },
              child: Text(saving ? 'Exonerando…' : 'Exonerar'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true) {
      _msg('Saldo exonerado.');
      _reload();
    }
  }

  Future<void> _deliver(
    FeeSummaryItem fee,
    FeeAccountItem account,
    _DetailData data,
  ) async {
    final nextRound =
        data.deliveries.deliveries
            .where((d) => d.playerId == account.playerId)
            .fold<int>(0, (max, d) => d.roundNo > max ? d.roundNo : max) +
        1;
    final roundController = TextEditingController(text: '$nextRound');
    final costController = TextEditingController(
      text: fee.ballPrice != null ? fee.ballPrice!.toStringAsFixed(2) : '',
    );
    final notesController = TextEditingController();
    String? error;
    var saving = false;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text('Entrega de balón · ${account.playerName}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Método: ${fee.methodLabel} · Caja disponible: ${formatBalboa(data.deliveries.potBalance)}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Se valida el fondo disponible, la regla de rondas y el orden del método. El costo se descuenta de la caja de la cuota.',
                  style: TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: roundController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Ronda',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: costController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Costo del balón en B/.',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: notesController,
                  decoration: const InputDecoration(
                    labelText: 'Notas (opcional)',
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
              onPressed: saving
                  ? null
                  : () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      final round = int.tryParse(roundController.text.trim());
                      final cost = costController.text.trim().isEmpty
                          ? null
                          : double.tryParse(
                              costController.text.trim().replaceAll(',', '.'),
                            );
                      if (round == null || round <= 0) {
                        setDialogState(() => error = 'Ronda inválida.');
                        return;
                      }

                      if (costController.text.trim().isNotEmpty &&
                          (cost == null || cost <= 0)) {
                        setDialogState(() => error = 'Costo inválido.');
                        return;
                      }

                      setDialogState(() {
                        saving = true;
                        error = null;
                      });
                      try {
                        final res = await ref
                            .read(apiClientProvider)
                            .recordDelivery(widget.feeId, {
                              'playerId': account.playerId,
                              'roundNo': round,
                              'unitCost': cost,
                              'notes': notesController.text.trim().isEmpty
                                  ? null
                                  : notesController.text.trim(),
                            });
                        if (dialogContext.mounted) {
                          Navigator.of(dialogContext).pop(true);
                        }
                        _msg(
                          'Entrega registrada. Caja de la cuota: ${formatBalboa((res['potBalance'] as num?)?.toDouble())}',
                        );
                      } catch (e) {
                        setDialogState(() {
                          saving = false;
                          error = ApiClient.messageOf(e);
                        });
                      }
                    },
              child: Text(saving ? 'Registrando…' : 'Registrar entrega'),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true) {
      _reload();
    }
  }

  Future<void> _withdraw(FeeSummaryItem fee, FeeAccountItem account) async {
    var decision = 'KeepForTeam';
    final reasonController = TextEditingController();
    var withdrawnOn = DateTime.now();
    String? error;
    var saving = false;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text('Retiro · ${account.playerName}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Antes del balón: se decide devolver o dejar para el equipo. Después del balón: se muestra la diferencia entre lo aportado y el valor de los balones.',
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  key: ValueKey('wd-decision-$decision'),
                  initialValue: decision,
                  decoration: const InputDecoration(
                    labelText: 'Decisión sobre el dinero',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final entry in withdrawalDecisionLabels.entries)
                      DropdownMenuItem(
                        value: entry.key,
                        child: Text(entry.value),
                      ),
                  ],
                  onChanged: saving
                      ? null
                      : (value) =>
                            setDialogState(() => decision = value ?? decision),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Fecha: ${_fmt(withdrawnOn)}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    TextButton(
                      onPressed: saving
                          ? null
                          : () async {
                              final picked = await showDatePicker(
                                context: dialogContext,
                                initialDate: withdrawnOn,
                                firstDate: DateTime(2020),
                                lastDate: DateTime.now().add(
                                  const Duration(days: 30),
                                ),
                              );
                              if (picked != null) {
                                setDialogState(() => withdrawnOn = picked);
                              }
                            },
                      child: const Text('Cambiar'),
                    ),
                  ],
                ),
                TextField(
                  controller: reasonController,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Motivo (obligatorio)',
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
              onPressed: saving
                  ? null
                  : () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      final reason = reasonController.text.trim();
                      if (reason.isEmpty) {
                        setDialogState(
                          () => error = 'Escribe el motivo del retiro.',
                        );
                        return;
                      }

                      setDialogState(() {
                        saving = true;
                        error = null;
                      });
                      try {
                        final res = await ref
                            .read(apiClientProvider)
                            .withdrawParticipant(
                              widget.feeId,
                              account.participantId,
                              {
                                'decision': decision,
                                'reason': reason,
                                'withdrawnOn': _fmt(withdrawnOn),
                              },
                            );
                        final hasBall = res['hasReceivedBall'] == true;
                        final refunded =
                            (res['amount'] as num?)?.toDouble() ?? 0;
                        final difference =
                            (res['differenceShown'] as num?)?.toDouble() ?? 0;
                        if (dialogContext.mounted) {
                          Navigator.of(dialogContext).pop(true);
                        }
                        _msg(
                          hasBall
                              ? 'Retiro registrado. Diferencia aportado − balones: ${formatBalboa(difference)}${refunded > 0 ? ' · devuelto ${formatBalboa(refunded)}' : ''}'
                              : (res['decision'] == 'Refund'
                                    ? 'Retiro registrado. Devuelto: ${formatBalboa(refunded)}'
                                    : 'Retiro registrado. El dinero queda para el equipo.'),
                        );
                      } catch (e) {
                        setDialogState(() {
                          saving = false;
                          error = ApiClient.messageOf(e);
                        });
                      }
                    },
              child: Text(saving ? 'Registrando…' : 'Registrar retiro'),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true) {
      _reload();
    }
  }

  // ------------------------------------------------------------------ interfaz

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Cuota')),
      body: FutureBuilder<_DetailData>(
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
                      'No se pudo cargar la cuota.\n${ApiClient.messageOf(snapshot.error!)}',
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

          final data = snapshot.data!;
          final fee = data.detail.fee;
          final ballFee = _isBallFee(fee, data);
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
                _headerCard(fee, ballFee),
                const SizedBox(height: 12),
                _actionsCard(fee, data, ballFee),
                const SizedBox(height: 12),
                _participantsSection(fee, data),
                const SizedBox(height: 12),
                _paymentsSection(fee, data),
                if (ballFee) ...[
                  const SizedBox(height: 12),
                  _deliveriesSection(fee, data),
                ],
                const SizedBox(height: 24),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _headerCard(FeeSummaryItem fee, bool ballFee) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              fee.isDraft
                  ? 'CUOTA EN BORRADOR'
                  : (fee.isActive ? 'CUOTA ACTIVA' : 'CUOTA CERRADA'),
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.4,
                color: fee.isActive ? AppColors.primary : AppColors.inkSoft,
              ),
            ),
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    fee.name,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: FeeStatusChip(
                    fee.statusLabel,
                    color: feeStatusColor(fee.status),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              fee.purpose,
              style: const TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 8),
            InfoRow(
              'Aporte',
              '${formatBalboa(fee.amount)} · ${fee.frequencyLabel}',
            ),
            InfoRow(
              'Fechas',
              fee.startsOn + (fee.endsOn != null ? ' → ${fee.endsOn}' : ''),
            ),
            InfoRow('Reglas', 'versión ${fee.ruleVersion}'),
            if (ballFee)
              InfoRow(
                'Entrega de balón',
                fee.methodLabel +
                    (fee.ballPrice != null
                        ? ' · precio ${formatBalboa(fee.ballPrice)}'
                        : ''),
              ),
            if (fee.goalAmount != null) ...[
              InfoRow(
                'Meta de la cuota',
                '${formatBalboa(fee.collected)} de ${formatBalboa(fee.goalAmount)}${fee.goalDescription != null ? ' · ${fee.goalDescription}' : ''}',
              ),
              const SizedBox(height: 4),
              LinearProgressIndicator(
                value: (fee.goalProgressPct ?? 0) / 100,
                minHeight: 8,
                borderRadius: BorderRadius.circular(4),
                backgroundColor: AppColors.hairline,
              ),
              const SizedBox(height: 3),
              Text(
                '${(fee.goalProgressPct ?? 0).toStringAsFixed(0)} % de la meta',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: AppColors.primary,
                ),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                MiniStat('Recaudado neto', formatBalboa(fee.collected)),
                MiniStat('Caja de la cuota', formatBalboa(fee.potBalance)),
                MiniStat('Gastos / entregas', formatBalboa(fee.spent)),
                MiniStat('Activas', '${fee.participantsActive}'),
                MiniStat('Reglas pendientes', '${fee.participantsPending}'),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              'Caja = pagos − compras/entregas − devoluciones. Los pagos y asientos no se borran: se corrigen con reversa.',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Widget _actionsCard(FeeSummaryItem fee, _DetailData data, bool ballFee) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Acciones',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontSize: 23,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            if (fee.isDraft) ...[
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: _busy ? null : () => _addParticipants(fee),
                icon: const Icon(Icons.group_add_outlined),
                label: const Text('Agregar participantes'),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: _busy ? null : () => _activate(fee),
                icon: const Icon(Icons.verified_outlined),
                label: const Text('Activar cuota'),
              ),
            ] else if (fee.isActive)
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 2.55,
                children: [
                  _actionTile(
                    'Participantes',
                    Icons.group_add_outlined,
                    () => _addParticipants(fee),
                  ),
                  if (ballFee) ...[
                    _actionTile(
                      'Método: ${fee.methodLabel}',
                      Icons.swap_horiz,
                      () => _changeMethod(fee, data),
                    ),
                    _actionTile(
                      'Sorteo',
                      Icons.casino_outlined,
                      () => _draw(fee, data),
                    ),
                  ],
                  _actionTile(
                    'Exportar XLSX',
                    Icons.table_view_outlined,
                    () => _export(fee, 'xlsx'),
                  ),
                  _actionTile(
                    'Exportar PDF',
                    Icons.picture_as_pdf_outlined,
                    () => _export(fee, 'pdf'),
                  ),
                ],
              )
            else
              const Text('La cuota está cerrada: solo consulta y exportes.'),
            const SizedBox(height: 12),
            Text(
              'Administrar cuota',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (!fee.isClosed)
                  _actionButton(
                    'Editar cuota',
                    Icons.edit_outlined,
                    () => _edit(fee),
                  ),
                if (fee.isActive)
                  _actionButton(
                    'Cerrar cuota',
                    Icons.lock_outline,
                    () => _closeFee(fee),
                  ),
                _actionButton(
                  'Eliminar cuota',
                  Icons.delete_outline,
                  () => _deleteFee(fee),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _actionButton(String label, IconData icon, VoidCallback onTap) =>
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 46),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        onPressed: _busy ? null : onTap,
        icon: Icon(icon, size: 18, color: AppColors.primary),
        label: Text(
          label,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
      );

  /// Tile de acción (rejilla de 2 columnas), en línea con el panel de cancha.
  Widget _actionTile(
    String label,
    IconData icon,
    VoidCallback onTap,
  ) => OutlinedButton(
    style: OutlinedButton.styleFrom(
      minimumSize: const Size.fromHeight(60),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      alignment: Alignment.centerLeft,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    onPressed: _busy ? null : onTap,
    child: Row(
      children: [
        Icon(icon, size: 22, color: AppColors.primary),
        const SizedBox(width: 8),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              label,
              maxLines: 1,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _participantsSection(FeeSummaryItem fee, _DetailData data) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Participantes y estado de cuenta',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontSize: 23,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Estados derivados del libro mayor (pendiente, pagado, atrasado, exonerado).',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 8),
            if (data.detail.accounts.isEmpty)
              const Text(
                'Aún no hay participantes. Agrégalas para poder activar la cuota.',
              )
            else
              for (final account in data.detail.accounts)
                _accountCard(fee, account, data),
          ],
        ),
      ),
    );
  }

  Widget _accountCard(
    FeeSummaryItem fee,
    FeeAccountItem account,
    _DetailData data,
  ) {
    final pending = account.participantStatus == 'PendingAcceptance';
    final isActive = account.participantStatus == 'Active';
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  account.playerName,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              FeeStatusChip(
                participantStatusLabels[account.participantStatus] ??
                    account.participantStatus,
                color: participantStatusColor(account.participantStatus),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Ingreso: ${lateJoinLabels[account.startMode] ?? account.startMode} · Reglas ${account.rulesAccepted ? 'aceptadas (v${fee.ruleVersion})' : 'pendientes'}',
            style: const TextStyle(fontSize: 13),
          ),
          if (!pending) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                MiniStat('Aportado', formatBalboa(account.totalPaid)),
                MiniStat('Saldo', formatBalboa(account.outstanding)),
                if (account.creditBalance > 0)
                  MiniStat('A favor', formatBalboa(account.creditBalance)),
              ],
            ),
            if (account.charges.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final charge in account.charges)
                    FeeStatusChip(
                      '${charge.periodKey} · ${charge.statusLabel}',
                      color: chargeStatusColor(charge.status),
                    ),
                ],
              ),
            ],
          ] else
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Esperando que el acudiente acepte las reglas (v${fee.ruleVersion}) desde la app.',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          if (isActive && fee.isActive) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _actionButton(
                  'Pago',
                  Icons.payments_outlined,
                  () => _recordPayment(fee, account),
                ),
                if (account.outstanding > 0)
                  _actionButton(
                    'Exonerar',
                    Icons.money_off_outlined,
                    () => _exempt(account),
                  ),
                _actionButton(
                  'Entrega',
                  Icons.sports_volleyball_outlined,
                  () => _deliver(fee, account, data),
                ),
                _actionButton(
                  'Retiro',
                  Icons.person_remove_outlined,
                  () => _withdraw(fee, account),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _paymentsSection(FeeSummaryItem fee, _DetailData data) {
    final payments = data.detail.payments;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Pagos registrados (${payments.length})',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontSize: 23,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            if (payments.isEmpty)
              const Text('Aún no hay pagos registrados.')
            else
              for (final payment in payments)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${_nameOfPlayer(data, payment.playerId)} · ${formatBalboa(payment.amount)}',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                                color: payment.reversed
                                    ? const Color(0xFF6B7280)
                                    : AppColors.ink,
                                decoration: payment.reversed
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                            ),
                            Text(
                              '${payment.paidOn} · ${payment.methodLabel}${payment.reference != null ? ' · ${payment.reference}' : ''}'
                              '${payment.reversed ? ' · REVERSADO (corregido)' : ''}${payment.correctsPaymentId != null ? ' · corrige un pago anterior' : ''}',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      if (!payment.reversed && fee.isActive)
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => _correctPayment(fee, payment, data),
                          child: const Text('Corregir'),
                        ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }

  Widget _deliveriesSection(FeeSummaryItem fee, _DetailData data) {
    final deliveries = data.deliveries.deliveries;
    final draws = data.deliveries.draws;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Entregas de balón',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontSize: 23,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Caja disponible: ${formatBalboa(data.deliveries.potBalance)} · Método: ${fee.methodLabel}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            if (deliveries.isEmpty)
              const Text('Sin entregas registradas.')
            else
              for (final delivery in deliveries)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Ronda ${delivery.roundNo} · ${delivery.playerName} · ${formatBalboa(delivery.unitCost)} · ${delivery.deliveredOn}',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      FeeStatusChip(
                        delivery.guardianConfirmed
                            ? 'Confirmada'
                            : 'Sin confirmar',
                        color: delivery.guardianConfirmed
                            ? AppColors.success
                            : const Color(0xFF8A4B00),
                      ),
                    ],
                  ),
                ),
            if (draws.isNotEmpty) ...[
              const SizedBox(height: 10),
              const Text(
                'Sorteos',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              for (final draw in draws)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(
                    'Ronda ${draw.roundNo} · semilla ${draw.seed.length > 10 ? '${draw.seed.substring(0, 10)}…' : draw.seed} · orden: ${draw.order.map((id) => _nameOfPlayer(data, id)).join(', ')}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
