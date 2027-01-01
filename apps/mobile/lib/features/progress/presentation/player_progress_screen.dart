import 'dart:io';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../app/theme.dart';
import '../../../core/api/api_client.dart';
import '../../../core/auth/auth_controller.dart';
import '../../../core/models/progress_models.dart';
import '../../../core/utils/downloads.dart';
import '../../../core/utils/format.dart';
import '../../notifications/notifications_controller.dart';
import '../progress_series.dart';

const Map<String, String> _shortIndicatorLabels = {
  'serveQuality': 'Saque',
  'serveAcesPct': 'Aces %',
  'serveErrorPct': 'Error saque %',
  'receptionAverage': 'Recepción',
  'receptionPerfectPct': 'Recepción perfecta %',
  'attackEfficiency': 'Ataque',
  'defenseEffectiveness': 'Defensa',
};

class _ProgressData {
  _ProgressData({
    required this.practice,
    required this.match,
    required this.goals,
    required this.badges,
    required this.definitions,
    required this.attendance,
  });

  final PlayerStatsResult practice;
  final PlayerStatsResult match;
  final List<GoalItem> goals;
  final List<PlayerBadgeItem> badges;
  final List<BadgeDefinitionItem> definitions;
  final PlayerAttendanceStats attendance;
}

/// Progreso de una jugadora: gráficas por semana (práctica y partido por separado, con intentos y «Sin datos»),
/// metas de jugadora con avance automático, e insignias ganadas y por conseguir.
class PlayerProgressScreen extends ConsumerStatefulWidget {
  const PlayerProgressScreen({
    super.key,
    required this.playerId,
    required this.playerName,
  });

  final String playerId;
  final String playerName;

  @override
  ConsumerState<PlayerProgressScreen> createState() =>
      _PlayerProgressScreenState();
}

class _PlayerProgressScreenState extends ConsumerState<PlayerProgressScreen> {
  Future<_ProgressData>? _future;
  String _sessionType = 'practice';
  String _indicator = 'serveQuality';
  bool _evaluating = false;
  bool _sharing = false;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  bool get _canManage {
    final m = ref.read(authControllerProvider).membership;
    return m != null && (m.isAdmin || m.roles.contains('Coach'));
  }

  Future<_ProgressData> _load() async {
    final api = ref.read(apiClientProvider);
    final raws = await Future.wait<dynamic>([
      api.playerStats(widget.playerId, sessionType: 'practice'),
      api.playerStats(widget.playerId, sessionType: 'match'),
      api.playerGoals(widget.playerId),
      api.playerBadges(widget.playerId),
      api.badgeDefinitions(),
      api.attendanceStats(widget.playerId),
    ]);

    return _ProgressData(
      practice: PlayerStatsResult.fromJson(
        Map<String, dynamic>.from(raws[0] as Map),
        'practice',
      ),
      match: PlayerStatsResult.fromJson(
        Map<String, dynamic>.from(raws[1] as Map),
        'match',
      ),
      goals: (raws[2] as List)
          .map((e) => GoalItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      badges: (raws[3] as List)
          .map(
            (e) =>
                PlayerBadgeItem.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .toList(),
      definitions: (raws[4] as List)
          .map(
            (e) => BadgeDefinitionItem.fromJson(
              Map<String, dynamic>.from(e as Map),
            ),
          )
          .toList(),
      attendance: PlayerAttendanceStats.fromJson(
        Map<String, dynamic>.from(raws[5] as Map),
      ),
    );
  }

  void _reload() {
    setState(() => _future = _load());
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _export(String format) async {
    try {
      final bytes = await ref
          .read(apiClientProvider)
          .downloadPlayerStatsExport(widget.playerId, format);
      if (bytes.isEmpty) {
        _showMessage('El exporte llegó vacío.');
        return;
      }

      await saveAndOpenExport(
        bytes,
        'estadisticas-${fileSlug(widget.playerName)}.$format',
      );
    } catch (e) {
      _showMessage(ApiClient.messageOf(e));
    }
  }

  /// Descarga la ficha de progreso (PDF) y abre el menú de compartir (WhatsApp, correo, etc.).
  Future<void> _shareCard() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    try {
      final bytes = await ref
          .read(apiClientProvider)
          .progressCardPdf(widget.playerId);
      if (bytes.isEmpty) {
        _showMessage('La ficha llegó vacía.');
        return;
      }

      final dir = await getTemporaryDirectory();
      final slug = widget.playerName
          .trim()
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
          .replaceAll(RegExp(r'^-+|-+$'), '');
      final file = File(
        '${dir.path}/ficha-${slug.isEmpty ? 'jugadora' : slug}.pdf',
      );
      await file.writeAsBytes(bytes, flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'application/pdf')],
          subject: 'Ficha de progreso · ${widget.playerName}',
          text:
              'Ficha de progreso de ${widget.playerName} (VoleyApp): indicadores, asistencia e insignias.',
        ),
      );
    } catch (e) {
      _showMessage(ApiClient.messageOf(e));
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  Future<void> _evaluate() async {
    setState(() => _evaluating = true);
    try {
      final result = await ref.read(apiClientProvider).evaluateProgress();
      _showMessage(
        'Metas logradas: ${result['goalsAchieved']} · Insignias nuevas: ${result['badgesAwarded']}',
      );
      unawaitedRefreshNotifications();
    } catch (e) {
      _showMessage(ApiClient.messageOf(e));
    } finally {
      if (mounted) {
        setState(() => _evaluating = false);
        _reload();
      }
    }
  }

  void unawaitedRefreshNotifications() {
    // Las notificaciones nuevas (meta/insignia) se reflejan al abrir la pestaña Avisos; aquí solo refrescamos el contador.
    ref.read(notificationsControllerProvider.notifier).refresh();
  }

  Future<void> _createGoal() async {
    final api = ref.read(apiClientProvider);
    var metricCode = 'reception_avg';
    final baselineController = TextEditingController();
    final targetController = TextEditingController();
    var dueDate = DateTime.now().add(const Duration(days: 30));
    String? formError;
    var saving = false;

    String fmtDate(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

    final created = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Nueva meta'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  key: ValueKey('goal-metric-$metricCode'),
                  initialValue: metricCode,
                  decoration: const InputDecoration(
                    labelText: 'Indicador',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final entry in goalMetricLabels.entries)
                      DropdownMenuItem(
                        value: entry.key,
                        child: Text(
                          entry.value,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: saving
                      ? null
                      : (value) => setDialogState(
                          () => metricCode = value ?? metricCode,
                        ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: baselineController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Valor inicial (opcional)',
                    helperText:
                        'Si lo dejas vacío se calcula con los datos actuales.',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: targetController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Valor esperado',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Fecha límite: ${fmtDate(dueDate)}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    TextButton(
                      onPressed: saving
                          ? null
                          : () async {
                              final picked = await showDatePicker(
                                context: dialogContext,
                                initialDate: dueDate,
                                firstDate: DateTime.now(),
                                lastDate: DateTime.now().add(
                                  const Duration(days: 365),
                                ),
                              );
                              if (picked != null) {
                                setDialogState(() => dueDate = picked);
                              }
                            },
                      child: const Text('Cambiar'),
                    ),
                  ],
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
                      final target = double.tryParse(
                        targetController.text.trim().replaceAll(',', '.'),
                      );
                      final baselineText = baselineController.text.trim();
                      final baseline = baselineText.isEmpty
                          ? null
                          : double.tryParse(baselineText.replaceAll(',', '.'));
                      if (target == null ||
                          (baselineText.isNotEmpty && baseline == null)) {
                        setDialogState(
                          () => formError =
                              'Escribe números válidos en los valores.',
                        );
                        return;
                      }

                      setDialogState(() {
                        saving = true;
                        formError = null;
                      });
                      try {
                        await api.createGoal(widget.playerId, {
                          'metricCode': metricCode,
                          'targetValue': target,
                          'dueDate': fmtDate(dueDate),
                          'baselineValue': ?baseline,
                        });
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
              child: Text(saving ? 'Guardando…' : 'Crear meta'),
            ),
          ],
        ),
      ),
    );

    if (created == true) {
      _showMessage('Meta creada.');
      _reload();
    }
  }

  Future<void> _cancelGoal(GoalItem goal) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cancelar meta'),
        content: Text(
          '¿Cancelar la meta de ${goal.metricLabel}? El historial de la meta se conserva.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Volver'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Cancelar meta'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await ref.read(apiClientProvider).cancelGoal(widget.playerId, goal.id);
      _showMessage('Meta cancelada.');
      _reload();
    } catch (e) {
      _showMessage(ApiClient.messageOf(e));
    }
  }

  Future<void> _awardManual(BadgeDefinitionItem definition) async {
    final reasonController = TextEditingController();
    String? formError;
    var saving = false;

    final awarded = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text('Otorgar «${definition.name}»'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: reasonController,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Motivo (obligatorio)',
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
                          () => formError = 'Escribe el motivo de la insignia.',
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
                            .awardBadge(definition.id, widget.playerId, reason);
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
              child: Text(saving ? 'Otorgando…' : 'Otorgar'),
            ),
          ],
        ),
      ),
    );

    if (awarded == true) {
      _showMessage('Insignia otorgada.');
      unawaitedRefreshNotifications();
      _reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.playerName)),
      body: FutureBuilder<_ProgressData>(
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
                      'No se pudo cargar el progreso.\n${ApiClient.messageOf(snapshot.error!)}',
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
                _statsCard(data),
                const SizedBox(height: 12),
                _attendanceCard(data),
                const SizedBox(height: 12),
                _goalsCard(data),
                const SizedBox(height: 12),
                _badgesCard(data),
                if (_canManage) ...[
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Ficha de progreso para el acudiente',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'PDF de una página con los indicadores, la asistencia (presentes, tardanzas y ausencias) y las insignias. Compártelo por WhatsApp o correo.',
                            style: TextStyle(fontSize: 13),
                          ),
                          const SizedBox(height: 10),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(52),
                            ),
                            onPressed: _sharing ? null : _shareCard,
                            icon: _sharing
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 3,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.share_outlined),
                            label: Text(
                              _sharing
                                  ? 'Preparando ficha…'
                                  : 'Compartir ficha (PDF)',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Exportar estadísticas',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Excel con totales y semanas (prácticas y partidos) o PDF de resumen. Solo personal autorizado.',
                            style: TextStyle(fontSize: 13),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 48),
                                ),
                                onPressed: () => _export('xlsx'),
                                icon: const Icon(Icons.table_view_outlined),
                                label: const Text('Exportar XLSX'),
                              ),
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 48),
                                ),
                                onPressed: () => _export('pdf'),
                                icon: const Icon(Icons.picture_as_pdf_outlined),
                                label: const Text('Exportar PDF'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 24),
              ],
            ),
          );
        },
      ),
    );
  }

  /// Asistencia de la jugadora: porcentaje, presentes, tardanzas, ausencias y excusas.
  Widget _attendanceCard(_ProgressData data) {
    final a = data.attendance;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Asistencia',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Text(
                  a.pctLabel,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              'Últimos 120 días · ${a.calledUp} convocatoria${a.calledUp == 1 ? '' : 's'}',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppColors.inkSoft,
              ),
            ),
            const SizedBox(height: 10),
            if (a.calledUp == 0)
              const Text(
                'Sin convocatorias registradas todavía.',
                style: TextStyle(fontWeight: FontWeight.w600),
              )
            else ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _attendancePill(
                    'Presentes',
                    a.present,
                    AppColors.success,
                    AppColors.successTint,
                  ),
                  _attendancePill(
                    'Tardanzas',
                    a.late,
                    AppColors.warning,
                    AppColors.warningTint,
                  ),
                  _attendancePill(
                    'Ausencias',
                    a.absent,
                    AppColors.danger,
                    AppColors.dangerTint,
                  ),
                  _attendancePill(
                    'Con excusa',
                    a.excused,
                    AppColors.navy,
                    AppColors.navyTint,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'El % de asistencia = (presentes + tardanzas) ÷ convocatorias sin excusa. Las tardanzas y ausencias quedan contadas aparte.',
                style: TextStyle(fontSize: 12, color: AppColors.inkSoft),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _attendancePill(
    String label,
    int count,
    Color color,
    Color background,
  ) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      '$count $label',
      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: color),
    ),
  );

  Widget _statsCard(_ProgressData data) {
    final stats = _sessionType == 'practice' ? data.practice : data.match;
    final series = buildIndicatorSeries(stats.periods, _indicator);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Gráficas por semana',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'practice', label: Text('Prácticas')),
                ButtonSegment(value: 'match', label: Text('Partidos')),
              ],
              selected: {_sessionType},
              onSelectionChanged: (selection) =>
                  setState(() => _sessionType = selection.first),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final entry in _shortIndicatorLabels.entries)
                  ChoiceChip(
                    label: Text(entry.value),
                    selected: _indicator == entry.key,
                    onSelected: (_) => setState(() => _indicator = entry.key),
                    showCheckmark: false,
                    selectedColor: AppColors.ink,
                    backgroundColor: AppColors.canvas,
                    side: const BorderSide(color: AppColors.hairline),
                    labelStyle: TextStyle(
                      fontFamily: kBodyFont,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: _indicator == entry.key
                          ? AppColors.canvas
                          : AppColors.ink,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    indicatorLabels[_indicator] ?? _indicator,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Text(
                  seriesSummary(stats.total, _indicator),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (!seriesHasData(series))
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  vertical: 28,
                  horizontal: 12,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Column(
                  children: [
                    Icon(
                      Icons.bar_chart_outlined,
                      size: 40,
                      color: AppColors.hairline,
                    ),
                    SizedBox(height: 8),
                    Text(
                      'Sin datos',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'No hay intentos registrados en este periodo para la selección.',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              )
            else ...[
              _chart(series),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final point in series)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        point.hasData
                            ? '${point.label}: ${point.value!.toStringAsFixed(2)} (n=${point.attempts})'
                            : '${point.label}: Sin datos',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: point.hasData
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 14),
            const Divider(height: 1, color: AppColors.hairline),
            const SizedBox(height: 10),
            Text(
              'Totales del periodo (${_sessionType == 'practice' ? 'prácticas' : 'partidos'})',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            for (final entry in indicatorLabels.entries)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        entry.value,
                        style: const TextStyle(fontSize: 14),
                      ),
                    ),
                    Text(
                      seriesSummary(stats.total, entry.key),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _chart(List<ChartPoint> series) {
    final points = series.where((p) => p.hasData).toList();
    final maxValue = points
        .map((p) => p.value!)
        .fold<double>(0, (a, b) => b > a ? b : a);
    final maxY = maxValue <= 0 ? 1.0 : maxValue * 1.25;

    return SizedBox(
      height: 220,
      child: BarChart(
        BarChartData(
          maxY: maxY,
          minY: 0,
          alignment: BarChartAlignment.spaceAround,
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            horizontalInterval: maxY / 4,
            getDrawingHorizontalLine: (value) =>
                const FlLine(color: AppColors.hairline, strokeWidth: 1),
          ),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            rightTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 38,
                getTitlesWidget: (value, meta) => Text(
                  value.toStringAsFixed(maxY < 4 ? 1 : 0),
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 26,
                getTitlesWidget: (value, meta) {
                  final index = value.toInt();
                  if (index < 0 || index >= points.length) {
                    return const SizedBox.shrink();
                  }
                  return SideTitleWidget(
                    meta: meta,
                    child: Text(
                      points[index].label,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          barTouchData: BarTouchData(
            touchTooltipData: BarTouchTooltipData(
              getTooltipItem: (group, groupIndex, rod, rodIndex) {
                final point = points[group.x];
                return BarTooltipItem(
                  '${point.label}\n${point.value!.toStringAsFixed(2)} · n=${point.attempts}',
                  const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                );
              },
            ),
          ),
          barGroups: [
            for (var i = 0; i < points.length; i++)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    toY: points[i].value!,
                    color: AppColors.primary,
                    width: 20,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _goalsCard(_ProgressData data) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Metas',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (_canManage)
                  TextButton.icon(
                    onPressed: _evaluating ? null : _evaluate,
                    icon: _evaluating
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh),
                    label: const Text('Evaluar'),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'El avance se calcula automáticamente con las estadísticas de la jugadora.',
              style: const TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 10),
            if (data.goals.isEmpty)
              const Text(
                'Sin metas activas.',
                style: TextStyle(fontWeight: FontWeight.w600),
              )
            else
              for (final goal in data.goals) _goalTile(goal),
            if (_canManage) ...[
              const SizedBox(height: 6),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: _createGoal,
                icon: const Icon(Icons.flag_outlined),
                label: const Text('Nueva meta'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _goalTile(GoalItem goal) {
    final Color statusColor;
    switch (goal.effectiveStatus) {
      case 'Achieved':
        statusColor = AppColors.success;
      case 'Missed':
        statusColor = AppColors.danger;
      case 'Cancelled':
        statusColor = const Color(0xFF6B7280);
      default:
        statusColor = AppColors.primary;
    }

    final progress = goal.progressPercent;
    final currentText = goal.hasData
        ? 'Actual: ${goal.currentValue!.toStringAsFixed(2)}'
        : 'Actual: Sin datos';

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
                  goal.metricLabel,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  goal.statusLabel,
                  style: TextStyle(
                    color: statusColor,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (progress != null) ...[
            LinearProgressIndicator(
              value: (progress / 100).clamp(0.0, 1.0),
              minHeight: 8,
              borderRadius: BorderRadius.circular(4),
              backgroundColor: AppColors.hairline,
              color: statusColor,
            ),
            const SizedBox(height: 6),
            Text(
              'Avance: ${progress.toStringAsFixed(0)} %',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ] else ...[
            Container(
              height: 8,
              decoration: BoxDecoration(
                color: AppColors.hairline,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Avance: Sin datos (no hay intentos en el periodo)',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
          const SizedBox(height: 4),
          Text(
            '$currentText · Meta: ${goal.targetValue.toStringAsFixed(2)} · Inicial: ${goal.baselineValue.toStringAsFixed(2)}',
          ),
          Text(
            'Fecha límite: ${goal.dueDate}${goal.notes != null && goal.notes!.isNotEmpty ? ' · ${goal.notes}' : ''}',
            style: const TextStyle(fontSize: 13),
          ),
          if (goal.isActive && _canManage)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => _cancelGoal(goal),
                child: const Text('Cancelar meta'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _badgesCard(_ProgressData data) {
    final awardedIds = data.badges.map((b) => b.badgeDefinitionId).toSet();
    final locked = data.definitions
        .where((d) => d.isActive && !awardedIds.contains(d.id))
        .toList();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Insignias',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            if (data.badges.isEmpty)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text(
                  'Aún no tiene insignias. Las insignias ganadas no se pierden.',
                ),
              )
            else
              for (final badge in data.badges)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(
                    Icons.emoji_events,
                    color: Color(0xFFB8860B),
                    size: 34,
                  ),
                  title: Text(
                    badge.name,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  subtitle: Text(
                    '${badge.reason}\nGanada el ${formatDateTime(badge.awardedAt)}',
                  ),
                ),
            if (locked.isNotEmpty) ...[
              const SizedBox(height: 6),
              const Text(
                'Por conseguir',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              for (final definition in locked)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(
                    Icons.lock_outline,
                    color: AppColors.hairline,
                  ),
                  title: Text(definition.name),
                  subtitle: Text(definition.description),
                  trailing: (_canManage && definition.isManual)
                      ? FilledButton(
                          onPressed: () => _awardManual(definition),
                          child: const Text('Otorgar'),
                        )
                      : null,
                ),
            ],
          ],
        ),
      ),
    );
  }
}
