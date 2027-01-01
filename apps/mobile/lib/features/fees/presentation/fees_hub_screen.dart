import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/api/api_client.dart';
import '../../../core/auth/auth_controller.dart';
import '../../../core/models/fee_models.dart';
import 'create_fee_screen.dart';
import 'fee_detail_screen.dart';
import 'fee_widgets.dart';
import 'my_fee_screen.dart';

class _FeesData {
  _FeesData({required this.staffView, required this.fees, required this.mine});

  final bool staffView;
  final List<FeeSummaryItem> fees;
  final List<MyFeeItem> mine;
}

/// Pestaña «Cuotas»: el personal ve todas las cuotas de sus equipos; acudientes y jugadoras ven sus cuotas.
class FeesHubScreen extends ConsumerStatefulWidget {
  const FeesHubScreen({super.key});

  @override
  ConsumerState<FeesHubScreen> createState() => _FeesHubScreenState();
}

class _FeesHubScreenState extends ConsumerState<FeesHubScreen> {
  Future<_FeesData>? _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  bool get _canManage {
    final m = ref.read(authControllerProvider).membership;
    return m != null && (m.isAdmin || m.roles.contains('Coach'));
  }

  Future<_FeesData> _load() async {
    final api = ref.read(apiClientProvider);
    if (_canManage) {
      final raw = await api.fees();
      return _FeesData(
        staffView: true,
        fees: raw
            .map(
              (e) =>
                  FeeSummaryItem.fromJson(Map<String, dynamic>.from(e as Map)),
            )
            .toList(),
        mine: const [],
      );
    }

    final raw = await api.myFees();
    return _FeesData(
      staffView: false,
      fees: const [],
      mine: raw
          .map((e) => MyFeeItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
    );
  }

  void _reload() => setState(() => _future = _load());

  Future<void> _newFee() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const CreateFeeScreen()));
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: () async {
        final future = _load();
        setState(() => _future = future);
        await future;
      },
      child: FutureBuilder<_FeesData>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snapshot.hasError) {
            return ListView(
              padding: const EdgeInsets.all(16),
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                const SizedBox(height: 48),
                const Icon(
                  Icons.cloud_off_outlined,
                  size: 56,
                  color: AppColors.hairline,
                ),
                const SizedBox(height: 12),
                Text(
                  'No se pudieron cargar las cuotas.\n${ApiClient.messageOf(snapshot.error!)}',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                Center(
                  child: FilledButton(
                    onPressed: _reload,
                    child: const Text('Reintentar'),
                  ),
                ),
              ],
            );
          }

          final data = snapshot.data!;
          return ListView(
            padding: const EdgeInsets.all(16),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Cuotas',
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ),
                  if (data.staffView)
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(150, 50),
                      ),
                      onPressed: _newFee,
                      icon: const Icon(Icons.add),
                      label: const Text('Nueva cuota'),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                data.staffView
                    ? 'Cuotas con propósito del equipo: pagos, saldo de la cuota, entregas de balón y exportes.'
                    : 'Tus cuotas, tus pagos y el avance de la meta del equipo.',
              ),
              const SizedBox(height: 16),
              if (data.staffView) ...[
                if (data.fees.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      'Aún no hay cuotas. Crea la primera con «Nueva cuota».',
                    ),
                  ),
                for (final fee in data.fees) _staffFeeCard(fee),
              ] else ...[
                if (data.mine.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Text('No tienes cuotas asignadas por ahora.'),
                  ),
                for (final item in data.mine) _myFeeCard(item),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _staffFeeCard(FeeSummaryItem fee) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          await Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => FeeDetailScreen(feeId: fee.id),
            ),
          );
          if (mounted) _reload();
        },
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      fee.name,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontSize: 23,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  FeeStatusChip(
                    fee.statusLabel,
                    color: feeStatusColor(fee.status),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(fee.purpose, style: const TextStyle(fontSize: 14)),
              const SizedBox(height: 6),
              Text(
                '${fee.frequencyLabel} · ${formatBalboa(fee.amount)}${fee.ballPrice != null ? ' · Balón ${formatBalboa(fee.ballPrice)}' : ''}',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  MiniStat('Recaudado', formatBalboa(fee.collected)),
                  MiniStat('Caja de la cuota', formatBalboa(fee.potBalance)),
                  MiniStat('Activas', '${fee.participantsActive}'),
                  MiniStat('Reglas pendientes', '${fee.participantsPending}'),
                ],
              ),
              if (fee.goalAmount != null) ...[
                const SizedBox(height: 10),
                LinearProgressIndicator(
                  value: (fee.goalProgressPct ?? 0) / 100,
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(3),
                  backgroundColor: const Color(0xFFE3E8F0),
                ),
                const SizedBox(height: 3),
                Text(
                  'Meta: ${formatBalboa(fee.collected)} de ${formatBalboa(fee.goalAmount)}${fee.goalDescription != null ? ' · ${fee.goalDescription}' : ''}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _myFeeCard(MyFeeItem item) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          await Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => MyFeeScreen(feeId: item.feeId),
            ),
          );
          if (mounted) _reload();
        },
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      item.name,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontSize: 23,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  FeeStatusChip(
                    item.statusLabel,
                    color: participantStatusColor(item.participantStatus),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Jugadora: ${item.playerName}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              Text(item.purpose, maxLines: 2, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Saldo pendiente: ${formatBalboa(item.outstanding)}',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                  if (!item.rulesAccepted)
                    const Text(
                      'Debes aceptar las reglas',
                      style: TextStyle(
                        color: Color(0xFF8A4B00),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
