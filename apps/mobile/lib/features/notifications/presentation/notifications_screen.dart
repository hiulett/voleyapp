import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/models/progress_models.dart';
import '../../../core/utils/format.dart';
import '../notifications_controller.dart';

/// Bandeja de avisos: metas logradas, insignias, jugadora de la semana y recordatorios.
class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(notificationsControllerProvider.notifier).refresh();
    });
  }

  IconData _iconFor(String type) => switch (type) {
    'badge_awarded' => Icons.emoji_events_outlined,
    'goal_achieved' => Icons.flag_outlined,
    'player_of_week' => Icons.star_outline_rounded,
    'reminder' => Icons.event_outlined,
    _ => Icons.notifications_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(notificationsControllerProvider);
    final controller = ref.read(notificationsControllerProvider.notifier);

    if (state.loading && state.items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    return RefreshIndicator(
      onRefresh: controller.refresh,
      child: ListView(
        padding: const EdgeInsets.all(16),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Avisos',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              TextButton(
                onPressed: state.unreadCount == 0
                    ? null
                    : controller.markAllRead,
                child: const Text('Marcar todas como leídas'),
              ),
            ],
          ),
          if (state.error != null)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF4E5),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    state.error!,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF6B3A00),
                    ),
                  ),
                  if (state.items.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: TextButton(
                        onPressed: controller.refresh,
                        child: const Text('Reintentar'),
                      ),
                    ),
                ],
              ),
            ),
          if (state.items.isEmpty && state.error == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(
                child: Text(
                  'No tienes notificaciones.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          for (final item in state.items) _notificationCard(item, controller),
        ],
      ),
    );
  }

  Widget _notificationCard(
    NotificationItem item,
    NotificationsController controller,
  ) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: item.isUnread ? const Color(0xFFE8EEF9) : null,
      child: ListTile(
        minTileHeight: 64,
        leading: Icon(_iconFor(item.type), color: AppColors.primary, size: 30),
        title: Text(
          item.title,
          style: TextStyle(
            fontWeight: item.isUnread ? FontWeight.w800 : FontWeight.w500,
          ),
        ),
        subtitle: Text('${item.body}\n${formatDateTime(item.createdAt)}'),
        trailing: item.isUnread
            ? Container(
                width: 12,
                height: 12,
                decoration: const BoxDecoration(
                  color: AppColors.primary,
                  shape: BoxShape.circle,
                ),
              )
            : null,
        onTap: item.isUnread ? () => controller.markRead(item.id) : null,
      ),
    );
  }
}
