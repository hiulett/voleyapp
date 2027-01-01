import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/auth/auth_controller.dart';
import '../../../core/models/models.dart';
import '../../../core/sync/sync_controller.dart';
import 'player_progress_screen.dart';
import 'potw_screen.dart';
import 'team_ranking_screen.dart';

/// Pestaña «Progreso»: elige equipo y jugadora para ver gráficas, metas e insignias; acceso a jugadora de la semana.
class ProgressHubScreen extends ConsumerStatefulWidget {
  const ProgressHubScreen({super.key});

  @override
  ConsumerState<ProgressHubScreen> createState() => _ProgressHubScreenState();
}

class _ProgressHubScreenState extends ConsumerState<ProgressHubScreen> {
  List<TeamRow> _teams = [];
  List<PlayerRow> _players = [];
  String? _teamId;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = ref.read(localDbProvider);
    final teams = await db.teams();
    var selected = _teamId;
    if (selected == null || !teams.any((t) => t.id == selected)) {
      selected = teams.isEmpty ? null : teams.first.id;
    }
    final players = selected == null
        ? <PlayerRow>[]
        : await db.playersOfTeam(selected);
    if (!mounted) return;
    setState(() {
      _teams = teams;
      _teamId = selected;
      _players = players;
      _loading = false;
    });
  }

  Future<void> _selectTeam(String? teamId) async {
    if (teamId == null) return;
    final players = await ref.read(localDbProvider).playersOfTeam(teamId);
    if (!mounted) return;
    setState(() {
      _teamId = teamId;
      _players = players;
    });
  }

  String _nameOfTeam(String? id) {
    for (final team in _teams) {
      if (team.id == id) return team.name;
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    // Si la sincronización termina después de abrir la pestaña, se recargan equipos y jugadoras locales.
    ref.listen<SyncState>(syncControllerProvider, (previous, next) {
      if (previous?.syncing == true && !next.syncing) {
        _load();
      }
    });

    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          Text(
            'Progreso',
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          const Text(
            'Gráficas por semana, metas de jugadora e insignias. Requiere conexión con el servidor.',
          ),
          const SizedBox(height: 16),
          if (_teams.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Text(
                'No hay equipos en este dispositivo. Sincroniza desde la pestaña «Cancha».',
              ),
            )
          else ...[
            DropdownButtonFormField<String>(
              key: ValueKey('team-$_teamId'),
              initialValue: _teamId,
              decoration: const InputDecoration(
                labelText: 'Equipo',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final team in _teams)
                  DropdownMenuItem(value: team.id, child: Text(team.name)),
              ],
              onChanged: _selectTeam,
            ),
            const SizedBox(height: 16),
            Card(
              child: ListTile(
                minTileHeight: 68,
                leading: const Icon(
                  Icons.emoji_events_outlined,
                  color: AppColors.primary,
                  size: 32,
                ),
                title: const Text(
                  'Jugadora de la semana',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                subtitle: const Text(
                  'Sugerencias por mejora, asistencia y actitud · historial',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: _teamId == null
                    ? null
                    : () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => PotwScreen(
                              teamId: _teamId!,
                              teamName: _nameOfTeam(_teamId),
                            ),
                          ),
                        );
                      },
              ),
            ),
            const SizedBox(height: 10),
            Card(
              child: ListTile(
                minTileHeight: 68,
                leading: const Icon(
                  Icons.leaderboard_outlined,
                  color: AppColors.primary,
                  size: 32,
                ),
                title: const Text(
                  'Ranking y percentiles del equipo',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                subtitle: const Text(
                  'Mejores por fundamento, puesto entre compañeras y avance vs. el mes anterior',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: _teamId == null
                    ? null
                    : () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => TeamRankingScreen(
                              teamId: _teamId!,
                              teamName: _nameOfTeam(_teamId),
                            ),
                          ),
                        );
                      },
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Jugadoras del equipo',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            if (_players.isEmpty)
              const Text(
                'Este equipo no tiene jugadoras sincronizadas todavía.',
              )
            else
              for (final player in _players)
                Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    minTileHeight: 64,
                    leading: CircleAvatar(
                      backgroundColor: AppColors.ink,
                      foregroundColor: AppColors.canvas,
                      child: Text(
                        player.jerseyNumber?.toString() ?? '–',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    title: Text(
                      player.fullName,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text('Ver gráficas, metas e insignias'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => PlayerProgressScreen(
                            playerId: player.id,
                            playerName: player.fullName,
                          ),
                        ),
                      );
                    },
                  ),
                ),
          ],
        ],
      ),
    );
  }
}
