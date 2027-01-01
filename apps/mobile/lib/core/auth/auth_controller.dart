import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../api/api_client.dart';
import '../db/local_database.dart';
import '../models/models.dart';
import '../sync/sync_controller.dart';

/// Base local abierta en `main()` (cifrada con SQLCipher) e inyectada por override.
final localDbProvider = Provider<LocalDatabase>(
  (ref) => throw UnimplementedError('LocalDatabase no inicializada'),
);

final apiClientProvider = Provider<ApiClient>((ref) => ApiClient());

final secureStorageProvider = Provider<FlutterSecureStorage>(
  (ref) => const FlutterSecureStorage(),
);

final authControllerProvider = StateNotifierProvider<AuthController, AuthState>(
  (ref) => AuthController(ref),
);

enum AuthStatus { restoring, unauthenticated, authenticated }

class AuthState {
  const AuthState({
    required this.status,
    this.session,
    this.membership,
    this.loading = false,
    this.error,
  });

  final AuthStatus status;
  final AuthSession? session;
  final Membership? membership;
  final bool loading;
  final String? error;

  AuthState copyWith({
    AuthStatus? status,
    AuthSession? session,
    Membership? membership,
    bool? loading,
    String? error,
    bool clearError = false,
  }) => AuthState(
    status: status ?? this.status,
    session: session ?? this.session,
    membership: membership ?? this.membership,
    loading: loading ?? this.loading,
    error: clearError ? null : (error ?? this.error),
  );
}

class AuthController extends StateNotifier<AuthState> {
  AuthController(this._ref)
    : super(const AuthState(status: AuthStatus.restoring)) {
    _api.onTokensUpdated = _handleTokenRefresh;
    _api.onAuthExpired = _handleAuthExpired;
  }

  /// El servidor rechazó el refresco de sesión: se pide iniciar sesión de nuevo SIN borrar
  /// la base local, para no perder los cambios pendientes de sincronizar.
  void _handleAuthExpired() {
    if (state.status != AuthStatus.authenticated) return;
    _api.clear();
    unawaited(_storage.delete(key: _sessionKey));
    unawaited(_storage.delete(key: _academyKey));
    state = const AuthState(
      status: AuthStatus.unauthenticated,
      error:
          'Tu sesión expiró. Inicia sesión de nuevo; tus cambios pendientes siguen guardados en el teléfono.',
    );
    _ref.read(syncControllerProvider.notifier).reset();
  }

  final Ref _ref;

  ApiClient get _api => _ref.read(apiClientProvider);
  LocalDatabase get _db => _ref.read(localDbProvider);
  FlutterSecureStorage get _storage => _ref.read(secureStorageProvider);

  static const _sessionKey = 'voley_session';
  static const _academyKey = 'voley_academy';

  void _handleTokenRefresh(String accessToken, String refreshToken) {
    final current = state.session;
    if (current == null) return;
    final updated = current.copyWith(
      accessToken: accessToken,
      refreshToken: refreshToken,
    );
    state = state.copyWith(session: updated);
    unawaited(_storage.write(key: _sessionKey, value: jsonEncode(updated)));
  }

  Future<void> restore() async {
    try {
      final raw = await _storage.read(key: _sessionKey);
      final academyId = await _storage.read(key: _academyKey);
      if (raw == null || academyId == null) {
        state = const AuthState(status: AuthStatus.unauthenticated);
        return;
      }

      final session = AuthSession.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
      Membership? membership;
      for (final m in session.memberships) {
        if (m.academyId == academyId && m.isStaff) {
          membership = m;
          break;
        }
      }

      if (membership == null) {
        state = const AuthState(status: AuthStatus.unauthenticated);
        return;
      }

      _api.setSession(
        accessToken: session.accessToken,
        refreshToken: session.refreshToken,
        academyId: membership.academyId,
      );
      state = AuthState(
        status: AuthStatus.authenticated,
        session: session,
        membership: membership,
      );
    } catch (_) {
      state = const AuthState(status: AuthStatus.unauthenticated);
    }
  }

  Future<bool> login(String email, String password) async {
    state = AuthState(status: state.status, loading: true);
    try {
      final deviceId = await _db.deviceId();
      final session = await _api.login(
        email: email.trim(),
        password: password,
        deviceId: deviceId,
      );

      Membership? chosen;
      for (final m in session.memberships) {
        if (m.isStaff) {
          chosen = m;
          break;
        }
      }

      if (chosen == null) {
        state = const AuthState(
          status: AuthStatus.unauthenticated,
          error:
              'Esta app de cancha requiere un rol de entrenador, asistente o administrador de academia.',
        );
        return false;
      }

      _api.setSession(
        accessToken: session.accessToken,
        refreshToken: session.refreshToken,
        academyId: chosen.academyId,
      );
      await _storage.write(key: _sessionKey, value: jsonEncode(session));
      await _storage.write(key: _academyKey, value: chosen.academyId);
      state = AuthState(
        status: AuthStatus.authenticated,
        session: session,
        membership: chosen,
      );

      unawaited(_ref.read(syncControllerProvider.notifier).refreshAll());
      return true;
    } catch (e) {
      state = AuthState(
        status: AuthStatus.unauthenticated,
        error: ApiClient.messageOf(e),
      );
      return false;
    }
  }

  Future<void> logout() async {
    _api.clear();
    await _storage.delete(key: _sessionKey);
    await _storage.delete(key: _academyKey);
    await _db.clearAll();
    state = const AuthState(status: AuthStatus.unauthenticated);
    _ref.read(syncControllerProvider.notifier).reset();
  }
}
