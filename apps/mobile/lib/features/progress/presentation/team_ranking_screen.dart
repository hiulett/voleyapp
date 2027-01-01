import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/api/api_client.dart';
import '../../../core/auth/auth_controller.dart';
import '../../../core/models/ranking_models.dart';
import 'player_progress_screen.dart';

/// Ranking y percentiles del equipo: por indicador muestra el promedio del equipo, el puesto
/// de cada jugadora entre sus compañeras y la variación contra el mes anterior.
class TeamRankingScreen extends ConsumerStatefulWidget {
  const TeamRankingScreen({
    super.key,
    required this.teamId,
    required this.teamName,
  });

  final String teamId;
  final String teamName;

  @override
  ConsumerState<TeamRankingScreen> createState() => _TeamRankingScreenState();
}

class _TeamRankingScreenState extends ConsumerState<TeamRankingScreen> {
  Future<TeamRankingData>? _future;
  String _metric = 'serveQuality';

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<TeamRankingData> _load() async {
    final raw = await ref.read(apiClientProvider).teamRanking(widget.teamId);
    return TeamRankingData.fromJson(raw);
  }

  void _reload() {
    if (mounted) setState(() => _future = _load());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'RANKING DEL EQUIPO',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5,
                color: AppColors.inkSoft,
                fontFamily: kBodyFont,
              ),
            ),
            Text(
              widget.teamName.isEmpty ? 'Equipo' : widget.teamName,
              style: const TextStyle(
                fontFamily: kDisplayFont,
                fontSize: 26,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
      body: FutureBuilder<TeamRankingData>(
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
                      'No se pudo cargar el ranking.\n${ApiClient.messageOf(snapshot.error!)}',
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
          final players = [...data.players]
            ..sort((a, b) {
              final va = a.metrics[_metric]?.value;
              final vb = b.metrics[_metric]?.value;
              if (va == null && vb == null) {
                return a.fullName.compareTo(b.fullName);
              }
              if (va == null) return 1;
              if (vb == null) return -1;
              final cmp = vb.compareTo(va);
              return cmp != 0 ? cmp : a.fullName.compareTo(b.fullName);
            });
          final withData = players
              .where((p) => p.metrics[_metric]?.value != null)
              .length;
          final avg = data.teamAverage[_metric];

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
                  'Últimos 90 días. La variación compara los últimos 30 días contra los 30 anteriores.',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: AppColors.inkSoft,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final key in rankingMetricOrder)
                      ChoiceChip(
                        label: Text(rankingMetricShortLabels[key] ?? key),
                        selected: _metric == key,
                        showCheckmark: false,
                        onSelected: (_) => setState(() => _metric = key),
                        selectedColor: AppColors.ink,
                        backgroundColor: AppColors.canvas,
                        side: const BorderSide(color: AppColors.hairline),
                        labelStyle: TextStyle(
                          fontFamily: kBodyFont,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: _metric == key
                              ? AppColors.canvas
                              : AppColors.ink,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                rankingMetricLongLabels[_metric] ?? _metric,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Promedio del equipo · $withData jugadora${withData == 1 ? '' : 's'} con datos',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.inkSoft,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          formatRankingValue(_metric, avg),
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                if (data.players.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      'Este equipo no tiene jugadoras sincronizadas todavía.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                for (var i = 0; i < players.length; i++)
                  _playerCard(players[i], i + 1, withData),
                const SizedBox(height: 24),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _playerCard(RankingPlayerData player, int position, int withData) {
    final metric = player.metrics[_metric];
    final value = metric?.value;
    final rank = metric?.rank;
    final delta = metric?.delta;

    Color rankColor;
    if (rank == 1) {
      rankColor = AppColors.gold;
    } else if (rank == 2) {
      rankColor = const Color(0xFF6B7280);
    } else if (rank == 3) {
      rankColor = const Color(0xFF9A5B2E);
    } else {
      rankColor = AppColors.ink;
    }

    Widget deltaChip() {
      if (delta == null) {
        return const Text(
          'Sin comparación',
          style: TextStyle(fontSize: 12, color: AppColors.inkSoft),
        );
      }
      final up = delta > 0;
      final down = delta < 0;
      final color = up
          ? AppColors.success
          : (down ? AppColors.danger : AppColors.inkSoft);
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            up
                ? Icons.trending_up
                : (down ? Icons.trending_down : Icons.trending_flat),
            size: 16,
            color: color,
          ),
          const SizedBox(width: 3),
          Text(
            formatRankingDelta(_metric, delta),
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      );
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => PlayerProgressScreen(
                playerId: player.playerId,
                playerName: player.fullName,
              ),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: rank != null && rank <= 3
                      ? rankColor.withValues(alpha: 0.16)
                      : AppColors.surface,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: rank != null && rank <= 3
                        ? rankColor
                        : AppColors.hairline,
                  ),
                ),
                child: Text(
                  rank != null && rank <= 3 ? '$rankº' : '#$position',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: rank != null && rank <= 3
                        ? rankColor
                        : AppColors.inkSoft,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${player.jerseyNumber != null ? '#${player.jerseyNumber} ' : ''}${player.fullName}',
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '${player.actions} acciones'
                      '${rank != null ? ' · puesto $rank de $withData' : ''}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.inkSoft,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    formatRankingValue(_metric, value),
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: value == null ? AppColors.inkSoft : AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  deltaChip(),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
