import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/api/api_client.dart';
import '../../../core/auth/auth_controller.dart';
import '../../../core/models/progress_models.dart';
import '../../notifications/notifications_controller.dart';

class _PotwData {
  _PotwData({
    required this.weekStart,
    required this.suggestions,
    required this.published,
    required this.history,
  });

  final String weekStart;
  final List<PotwSuggestionItem> suggestions;
  final List<PotwItem> published;
  final List<PotwHistoryItem> history;
}

/// Jugadora de la semana: sugerencias de la app (mejora personal, asistencia y actitud),
/// elección del entrenador con motivo obligatorio, publicación para el equipo e historial.
class PotwScreen extends ConsumerStatefulWidget {
  const PotwScreen({super.key, required this.teamId, required this.teamName});

  final String teamId;
  final String teamName;

  @override
  ConsumerState<PotwScreen> createState() => _PotwScreenState();
}

class _PotwScreenState extends ConsumerState<PotwScreen> {
  late String _weekStart;
  Future<_PotwData>? _future;

  @override
  void initState() {
    super.initState();
    _weekStart = _mondayOf(DateTime.now());
    _future = _load();
  }

  static String _fmtDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String _mondayOf(DateTime d) {
    final day = DateTime.utc(d.year, d.month, d.day);
    return _fmtDate(day.subtract(Duration(days: day.weekday - 1)));
  }

  bool get _canSelect {
    final m = ref.read(authControllerProvider).membership;
    return m != null && (m.isAdmin || m.roles.contains('Coach'));
  }

  Future<_PotwData> _load() async {
    final api = ref.read(apiClientProvider);
    final week = _weekStart;
    final results = await Future.wait<dynamic>([
      api.potwSuggestions(widget.teamId, week),
      api.potwList(widget.teamId),
      api.potwHistory(widget.teamId),
    ]);
    final suggestionRaw =
        ((results[0] as Map)['suggestions'] as List?) ?? const [];
    return _PotwData(
      weekStart: week,
      suggestions: suggestionRaw
          .map(
            (e) => PotwSuggestionItem.fromJson(
              Map<String, dynamic>.from(e as Map),
            ),
          )
          .toList(),
      published: (results[1] as List)
          .map((e) => PotwItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      history: (results[2] as List)
          .map(
            (e) =>
                PotwHistoryItem.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .toList(),
    );
  }

  void _reload() => setState(() => _future = _load());

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _select(PotwSuggestionItem suggestion) async {
    final reasonController = TextEditingController();
    String? formError;
    var saving = false;

    final selected = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text('Elegir a ${suggestion.fullName}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('La razón se publica en el equipo junto a su nombre.'),
              const SizedBox(height: 10),
              TextField(
                controller: reasonController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Razón (obligatoria)',
                  border: OutlineInputBorder(),
                ),
              ),
              if (formError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    formError!,
                    style: const TextStyle(
                      color: AppColors.danger,
                      fontWeight: FontWeight.w600,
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
                          () => formError = 'Escribe la razón de la elección.',
                        );
                        return;
                      }

                      setDialogState(() {
                        saving = true;
                        formError = null;
                      });
                      try {
                        await ref
                            .read(apiClientProvider)
                            .selectPotw(
                              widget.teamId,
                              weekStart: _weekStart,
                              playerId: suggestion.playerId,
                              reason: reason,
                            );
                        if (dialogContext.mounted) {
                          Navigator.of(dialogContext).pop(true);
                        }
                      } catch (e) {
                        setDialogState(() {
                          saving = false;
                          formError = ApiClient.messageOf(e);
                        });
                      }
                    },
              child: Text(saving ? 'Publicando…' : 'Elegir y publicar'),
            ),
          ],
        ),
      ),
    );

    if (selected == true) {
      _showMessage('Jugadora de la semana publicada para el equipo.');
      ref.read(notificationsControllerProvider.notifier).refresh();
      _reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Jugadora de la semana · ${widget.teamName}')),
      body: FutureBuilder<_PotwData>(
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
                      'No se pudieron cargar las sugerencias.\n${ApiClient.messageOf(snapshot.error!)}',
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
          final current = data.published
              .where((p) => p.weekStart == data.weekStart)
              .toList();
          final electedPlayerId = current.isEmpty
              ? null
              : current.first.playerId;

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
                Text(
                  'Semana del ${data.weekStart}',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                if (current.isNotEmpty)
                  Card(
                    color: const Color(0xFFFFF6DC),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.star_rounded,
                            color: Color(0xFFB8860B),
                            size: 40,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Jugadora de la semana: ${current.first.playerName}',
                                  style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  current.first.reason,
                                  style: const TextStyle(fontSize: 15),
                                ),
                                const SizedBox(height: 4),
                                const Text(
                                  'Publicada solo dentro del equipo.',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Aún no hay jugadora de la semana elegida para esta semana.',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                const SizedBox(height: 12),
                Text(
                  'Sugerencias de la app',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                const Text(
                  'Puntaje = 50 % mejora personal + 30 % asistencia + 20 % actitud registrada. La decisión es del entrenador.',
                  style: TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 8),
                if (data.suggestions.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('Sin jugadoras activas en el equipo.'),
                  ),
                for (var i = 0; i < data.suggestions.length; i++)
                  _suggestionCard(i, data.suggestions[i], electedPlayerId),
                const SizedBox(height: 16),
                Text(
                  'Historial de reconocimientos',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                if (data.history.isEmpty)
                  const Text(
                    'Todavía no hay elecciones registradas en este equipo.',
                  )
                else
                  for (final item in data.history)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        backgroundColor: AppColors.primary,
                        foregroundColor: AppColors.onPrimary,
                        child: Text(
                          '${item.timesSelected}',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                      title: Text(
                        item.fullName,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        '${item.timesSelected} vez/veces elegida · última: ${item.lastWeekStart ?? '—'}',
                      ),
                    ),
                const SizedBox(height: 24),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _suggestionCard(
    int index,
    PotwSuggestionItem suggestion,
    String? electedPlayerId,
  ) {
    final alreadyElected = electedPlayerId != null;
    final isElected = electedPlayerId == suggestion.playerId;
    final persona =
        suggestion.fullName +
        (suggestion.jerseyNumber != null
            ? ' · #${suggestion.jerseyNumber}'
            : '');

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: isElected
                      ? const Color(0xFFB8860B)
                      : AppColors.ink,
                  foregroundColor: AppColors.canvas,
                  child: Text(
                    '${index + 1}',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    persona,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Text(
                  'Puntaje ${suggestion.score.toStringAsFixed(2)}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(suggestion.rationale, style: const TextStyle(fontSize: 14)),
            const SizedBox(height: 2),
            Text(
              'Mejora ${suggestion.improvement >= 0 ? '+' : ''}${suggestion.improvement.toStringAsFixed(2)} · '
              'Asistencia ${suggestion.attendancePct != null ? '${suggestion.attendancePct!.toStringAsFixed(0)} %' : 'sin datos'} · '
              'Actitud ${suggestion.attitudeAvg != null ? '${suggestion.attitudeAvg!.toStringAsFixed(1)}/5' : 'sin registro'} · '
              'Sesiones en la semana: ${suggestion.sessionsInWeek}',
              style: const TextStyle(fontSize: 12),
            ),
            if (_canSelect) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(140, 48),
                  ),
                  onPressed: alreadyElected ? null : () => _select(suggestion),
                  icon: Icon(isElected ? Icons.star : Icons.star_outline),
                  label: Text(
                    alreadyElected
                        ? (isElected ? 'Elegida' : 'Semana ya elegida')
                        : 'Elegir',
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
