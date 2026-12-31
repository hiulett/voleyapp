import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/models/progress_models.dart';

final notificationsControllerProvider =
    StateNotifierProvider<NotificationsController, NotificationsState>(
      (ref) => NotificationsController(ref),
    );

class NotificationsState {
  const NotificationsState({
    this.loading = false,
    this.error,
    this.items = const [],
  });

  final bool loading;
  final String? error;
  final List<NotificationItem> items;

  int get unreadCount => items.where((n) => n.isUnread).length;

  NotificationsState copyWith({
    bool? loading,
    String? error,
    bool clearError = false,
    List<NotificationItem>? items,
  }) => NotificationsState(
    loading: loading ?? this.loading,
    error: clearError ? null : (error ?? this.error),
    items: items ?? this.items,
  );
}

/// Bandeja interna de notificaciones (metas logradas, insignias, jugadora de la semana, recordatorios).
class NotificationsController extends StateNotifier<NotificationsState> {
  NotificationsController(this._ref) : super(const NotificationsState());

  final Ref _ref;

  ApiClient get _api => _ref.read(apiClientProvider);

  void reset() => state = const NotificationsState();

  Future<void> refresh() async {
    state = state.copyWith(loading: true, clearError: true);
    try {
      final raw = await _api.notifications(limit: 50);
      final items = raw
          .map(
            (e) =>
                NotificationItem.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .toList();
      state = NotificationsState(items: items);
    } catch (e) {
      state = state.copyWith(loading: false, error: ApiClient.messageOf(e));
    }
  }

  Future<void> markRead(String id) async {
    final target = state.items.where((n) => n.id == id).firstOrNull;
    if (target == null || !target.isUnread) return;
    try {
      await _api.markNotificationRead(id);
      state = state.copyWith(
        clearError: true,
        items: state.items
            .map(
              (n) => n.id == id
                  ? n.copyWith(readAt: DateTime.now().toUtc().toIso8601String())
                  : n,
            )
            .toList(),
      );
    } catch (e) {
      state = state.copyWith(error: ApiClient.messageOf(e));
    }
  }

  Future<void> markAllRead() async {
    try {
      await _api.markAllNotificationsRead();
      final now = DateTime.now().toUtc().toIso8601String();
      state = state.copyWith(
        clearError: true,
        items: state.items
            .map((n) => n.isUnread ? n.copyWith(readAt: now) : n)
            .toList(),
      );
    } catch (e) {
      state = state.copyWith(error: ApiClient.messageOf(e));
    }
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
