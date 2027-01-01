import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/api/api_client.dart';
import '../../../core/auth/auth_controller.dart';
import '../../../core/models/fee_models.dart';
import 'fee_widgets.dart';

/// Vista del acudiente o de la jugadora: reglas y aceptación, estado de sus cargos, sus pagos,
/// sus entregas (con confirmación) y el avance total de la meta de la cuota.
class MyFeeScreen extends ConsumerStatefulWidget {
  const MyFeeScreen({super.key, required this.feeId});

  final String feeId;

  @override
  ConsumerState<MyFeeScreen> createState() => _MyFeeScreenState();
}

class _MyFeeScreenState extends ConsumerState<MyFeeScreen> {
  Future<MyFeeData>? _future;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<MyFeeData> _load() async {
    final raw = await ref.read(apiClientProvider).myFee(widget.feeId);
    return MyFeeData.fromJson(Map<String, dynamic>.from(raw));
  }

  void _reload() => setState(() => _future = _load());

  void _msg(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  bool get _isGuardian =>
      ref.read(authControllerProvider).membership?.roles.contains('Guardian') ==
      true;

  Future<void> _acceptRules(
    MyFeeData fee,
    MyParticipationItem participation,
  ) async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Aceptar reglas de la cuota'),
        content: Text(
          'Al aceptar, ${participation.playerName} podrá participar en «${fee.name}» y se generarán los cargos que correspondan.\n\n'
          'Versión de las reglas: v${fee.ruleVersion}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Aceptar reglas'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _busy = true);
    try {
      final hash = sha256.convert(utf8.encode(fee.rulesText)).toString();
      final res = await ref
          .read(apiClientProvider)
          .acceptFeeRules(
            widget.feeId,
            participation.participantId,
            ruleVersion: fee.ruleVersion,
            rulesTextHash: hash,
          );
      _msg('Reglas aceptadas. Cargos generados: ${res['chargesCreated']}');
      _reload();
    } catch (e) {
      _msg(ApiClient.messageOf(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmDelivery(DeliveryItem delivery) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(apiClientProvider)
          .confirmDelivery(widget.feeId, delivery.id);
      _msg('Entrega confirmada.');
      _reload();
    } catch (e) {
      _msg(ApiClient.messageOf(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Mi cuota')),
      body: FutureBuilder<MyFeeData>(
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

          final fee = snapshot.data!;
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
                _headerCard(fee),
                const SizedBox(height: 12),
                _rulesCard(fee),
                const SizedBox(height: 12),
                for (final participation in fee.myParticipations)
                  _participationCard(fee, participation),
                const SizedBox(height: 24),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _headerCard(MyFeeData fee) {
    final pct = fee.goalProgressPct;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              fee.status == 'Active'
                  ? 'CUOTA ACTIVA'
                  : 'CUOTA ${fee.statusLabel.toUpperCase()}',
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.4,
                color: AppColors.primary,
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
              'Inicio',
              fee.startsOn + (fee.endsOn != null ? ' · fin ${fee.endsOn}' : ''),
            ),
            if (fee.isBallFee)
              InfoRow(
                'Entrega de balón',
                fee.methodLabel +
                    (fee.ballPrice != null
                        ? ' · ${formatBalboa(fee.ballPrice)}'
                        : ''),
              ),
            if (fee.goalAmount != null) ...[
              const SizedBox(height: 10),
              LinearProgressIndicator(
                value: (pct ?? 0) / 100,
                minHeight: 8,
                borderRadius: BorderRadius.circular(4),
                backgroundColor: AppColors.hairline,
              ),
              const SizedBox(height: 4),
              Text(
                'Avance de la meta: ${formatBalboa(fee.collected)} de ${formatBalboa(fee.goalAmount)}${pct != null ? ' (${pct.toStringAsFixed(0)} %)' : ''}',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              if (fee.goalDescription != null)
                Text(
                  fee.goalDescription!,
                  style: const TextStyle(fontSize: 13),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _rulesCard(MyFeeData fee) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Reglas de la cuota (v${fee.ruleVersion})',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              fontSize: 23,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(fee.rulesText, style: const TextStyle(fontSize: 14)),
        ],
      ),
    ),
  );

  Widget _participationCard(MyFeeData fee, MyParticipationItem p) {
    final pendingRules = p.status == 'PendingAcceptance';
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    p.playerName,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontSize: 23,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                FeeStatusChip(
                  p.statusLabel,
                  color: participantStatusColor(p.status),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Ingreso: ${p.joinedOn} · ${lateJoinLabels[p.startMode] ?? p.startMode}',
              style: const TextStyle(fontSize: 13),
            ),
            if (pendingRules) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF4E5),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Para participar debes aceptar las reglas vigentes. Hasta entonces no se generan cargos.',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF6B3A00),
                      ),
                    ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                      ),
                      onPressed: _busy || !_isGuardian
                          ? null
                          : () => _acceptRules(fee, p),
                      icon: const Icon(Icons.check_circle_outline),
                      label: Text('Aceptar reglas (v${fee.ruleVersion})'),
                    ),
                    if (!_isGuardian)
                      const Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: Text(
                          'Solo el acudiente vinculado puede aceptar las reglas.',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                  ],
                ),
              ),
            ] else ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  MiniStat('Aportado', formatBalboa(p.totalPaid)),
                  MiniStat('Saldo pendiente', formatBalboa(p.outstanding)),
                  MiniStat('Cargos', '${p.charges.length}'),
                ],
              ),
            ],
            if (p.charges.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text(
                'Cargos',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              for (final charge in p.charges) _chargeRow(charge),
            ],
            const SizedBox(height: 12),
            const Text(
              'Mis pagos',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            if (p.payments.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  'Sin pagos registrados.',
                  style: TextStyle(fontSize: 14),
                ),
              )
            else
              for (final payment in p.payments) _paymentRow(payment),
            if (fee.isBallFee || p.deliveries.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text(
                'Entregas de balón',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              if (p.deliveries.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 4),
                  child: Text(
                    'Sin entregas registradas.',
                    style: TextStyle(fontSize: 14),
                  ),
                )
              else
                for (final delivery in p.deliveries) _deliveryRow(delivery),
            ],
          ],
        ),
      ),
    );
  }

  Widget _chargeRow(FeeChargeItem charge) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(
          child: Text(
            '${charge.periodKey} · vence ${charge.dueDate} · ${formatBalboa(charge.amount)}${charge.outstanding > 0 ? ' · saldo ${formatBalboa(charge.outstanding)}' : ''}',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(width: 8),
        FeeStatusChip(
          charge.statusLabel,
          color: chargeStatusColor(charge.status),
        ),
      ],
    ),
  );

  Widget _paymentRow(PaymentItem payment) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(
          child: Text(
            '${payment.paidOn} · ${payment.methodLabel}${payment.reference != null ? ' · ${payment.reference}' : ''}${payment.reversed ? ' · reversado (corregido)' : ''}',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: payment.reversed ? const Color(0xFF6B7280) : AppColors.ink,
              decoration: payment.reversed ? TextDecoration.lineThrough : null,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          formatBalboa(payment.amount),
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
        ),
      ],
    ),
  );

  Widget _deliveryRow(DeliveryItem delivery) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(
          child: Text(
            'Ronda ${delivery.roundNo} · ${delivery.deliveredOn} · ${formatBalboa(delivery.unitCost)}',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
        if (delivery.guardianConfirmed)
          const FeeStatusChip('Confirmada', color: AppColors.success)
        else ...[
          const FeeStatusChip('Por confirmar', color: Color(0xFF8A4B00)),
          if (_isGuardian) ...[
            const SizedBox(width: 6),
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              onPressed: _busy ? null : () => _confirmDelivery(delivery),
              child: const Text('Confirmar'),
            ),
          ],
        ],
      ],
    ),
  );
}
