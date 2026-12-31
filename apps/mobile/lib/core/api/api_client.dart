import 'package:dio/dio.dart';

import '../config/app_config.dart';
import '../models/models.dart';

class ApiFailure implements Exception {
  ApiFailure(this.message);
  final String message;

  @override
  String toString() => message;
}

class ApiClient {
  ApiClient({Dio? dio, String? baseUrl})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: baseUrl ?? AppConfig.apiBaseUrl,
              connectTimeout: const Duration(seconds: 15),
              sendTimeout: const Duration(seconds: 30),
              receiveTimeout: const Duration(seconds: 30),
              headers: {'Content-Type': 'application/json'},
            ),
          );

  final Dio _dio;
  String? _accessToken;
  String? _refreshToken;
  String? _academyId;

  /// Se invoca cuando el token de acceso se renueva automáticamente.
  void Function(String accessToken, String refreshToken)? onTokensUpdated;

  void setSession({
    required String accessToken,
    required String refreshToken,
    required String academyId,
  }) {
    _accessToken = accessToken;
    _refreshToken = refreshToken;
    _academyId = academyId;
  }

  void clear() {
    _accessToken = null;
    _refreshToken = null;
    _academyId = null;
  }

  static String messageOf(Object error) {
    if (error is ApiFailure) return error.message;
    if (error is DioException) {
      final data = error.response?.data;
      if (data is Map) {
        final detail = data['detail'];
        if (detail is String && detail.isNotEmpty) return detail;
        final title = data['title'];
        if (title is String && title.isNotEmpty) return title;
      }
      switch (error.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.connectionError:
        case DioExceptionType.receiveTimeout:
        case DioExceptionType.sendTimeout:
          return 'Sin conexión con el servidor. Los cambios quedan guardados para sincronizar luego.';
        default:
          return 'Error de red. Intenta de nuevo.';
      }
    }
    return error.toString();
  }

  Options _options() => Options(
    headers: {
      if (_accessToken != null) 'Authorization': 'Bearer $_accessToken',
      if (_academyId != null) 'X-Academy-Id': _academyId,
    },
  );

  Future<Response<dynamic>> _run(
    Future<Response<dynamic>> Function() request,
  ) async {
    try {
      return await request();
    } on DioException catch (e) {
      final path = e.requestOptions.path;
      if (e.response?.statusCode == 401 &&
          _refreshToken != null &&
          !path.contains('/auth/')) {
        if (await _refresh()) {
          return await request();
        }
      }
      rethrow;
    }
  }

  Future<bool> _refresh() async {
    try {
      final resp = await _dio.post<Map<String, dynamic>>(
        '/api/v1/auth/refresh',
        data: {'refreshToken': _refreshToken},
      );
      final data = resp.data!;
      _accessToken = data['accessToken'] as String;
      _refreshToken = data['refreshToken'] as String;
      onTokensUpdated?.call(_accessToken!, _refreshToken!);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<AuthSession> login({
    required String email,
    required String password,
    required String deviceId,
  }) async {
    try {
      final resp = await _dio.post<Map<String, dynamic>>(
        '/api/v1/auth/login',
        data: {'email': email, 'password': password, 'deviceId': deviceId},
      );
      return AuthSession.fromJson(resp.data!);
    } on DioException catch (e) {
      throw ApiFailure(messageOf(e));
    }
  }

  Future<Map<String, dynamic>> bootstrap() async {
    final resp = await _run(
      () => _dio.get<Map<String, dynamic>>(
        '/api/v1/sync/bootstrap',
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<Map<String, dynamic>> push(
    String deviceId,
    List<Map<String, dynamic>> mutations,
  ) async {
    final resp = await _run(
      () => _dio.post<Map<String, dynamic>>(
        '/api/v1/sync/push',
        data: {'deviceId': deviceId, 'mutations': mutations},
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<Map<String, dynamic>> pull(int cursor, {int limit = 500}) async {
    final resp = await _run(
      () => _dio.get<Map<String, dynamic>>(
        '/api/v1/sync/pull',
        queryParameters: {'cursor': cursor, 'limit': limit},
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<List<dynamic>> listConflicts() async {
    final resp = await _run(
      () => _dio.get<List<dynamic>>(
        '/api/v1/sync/conflicts',
        options: _options(),
      ),
    );
    return resp.data ?? const [];
  }

  Future<void> resolveConflict(String conflictId, String resolution) async {
    await _run(
      () => _dio.post<dynamic>(
        '/api/v1/sync/conflicts/$conflictId/resolve',
        data: {'resolution': resolution},
        options: _options(),
      ),
    );
  }

  // ------------------------------------------------------------------ progreso (Fase 3)

  Future<Map<String, dynamic>> playerStats(
    String playerId, {
    required String sessionType,
    String groupBy = 'week',
  }) async {
    final from = DateTime.now()
        .toUtc()
        .subtract(const Duration(days: 120))
        .toIso8601String();
    final to = DateTime.now()
        .toUtc()
        .add(const Duration(days: 2))
        .toIso8601String();
    final resp = await _run(
      () => _dio.get<Map<String, dynamic>>(
        '/api/v1/stats/players/$playerId',
        queryParameters: {
          'sessionType': sessionType,
          'groupBy': groupBy,
          'from': from,
          'to': to,
        },
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<List<dynamic>> playerGoals(String playerId) async {
    final resp = await _run(
      () => _dio.get<List<dynamic>>(
        '/api/v1/players/$playerId/goals',
        options: _options(),
      ),
    );
    return resp.data ?? const [];
  }

  Future<Map<String, dynamic>> createGoal(
    String playerId,
    Map<String, dynamic> body,
  ) async {
    final resp = await _run(
      () => _dio.post<Map<String, dynamic>>(
        '/api/v1/players/$playerId/goals',
        data: body,
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<void> cancelGoal(String playerId, String goalId) async {
    await _run(
      () => _dio.post<dynamic>(
        '/api/v1/players/$playerId/goals/$goalId/cancel',
        options: _options(),
      ),
    );
  }

  Future<List<dynamic>> badgeDefinitions() async {
    final resp = await _run(
      () => _dio.get<List<dynamic>>('/api/v1/badges', options: _options()),
    );
    return resp.data ?? const [];
  }

  Future<List<dynamic>> playerBadges(String playerId) async {
    final resp = await _run(
      () => _dio.get<List<dynamic>>(
        '/api/v1/players/$playerId/badges',
        options: _options(),
      ),
    );
    return resp.data ?? const [];
  }

  Future<Map<String, dynamic>> evaluateProgress() async {
    final resp = await _run(
      () => _dio.post<Map<String, dynamic>>(
        '/api/v1/badges/evaluate',
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<Map<String, dynamic>> awardBadge(
    String badgeDefinitionId,
    String playerId,
    String reason,
  ) async {
    final resp = await _run(
      () => _dio.post<Map<String, dynamic>>(
        '/api/v1/badges/$badgeDefinitionId/award',
        data: {'playerId': playerId, 'reason': reason},
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<Map<String, dynamic>> potwSuggestions(
    String teamId,
    String weekStart,
  ) async {
    final resp = await _run(
      () => _dio.get<Map<String, dynamic>>(
        '/api/v1/teams/$teamId/player-of-week/suggestions',
        queryParameters: {'weekStart': weekStart},
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<List<dynamic>> potwList(String teamId) async {
    final resp = await _run(
      () => _dio.get<List<dynamic>>(
        '/api/v1/teams/$teamId/player-of-week',
        options: _options(),
      ),
    );
    return resp.data ?? const [];
  }

  Future<List<dynamic>> potwHistory(String teamId) async {
    final resp = await _run(
      () => _dio.get<List<dynamic>>(
        '/api/v1/teams/$teamId/player-of-week/history',
        options: _options(),
      ),
    );
    return resp.data ?? const [];
  }

  Future<Map<String, dynamic>> selectPotw(
    String teamId, {
    String? weekStart,
    required String playerId,
    required String reason,
  }) async {
    final resp = await _run(
      () => _dio.post<Map<String, dynamic>>(
        '/api/v1/teams/$teamId/player-of-week',
        data: {'weekStart': weekStart, 'playerId': playerId, 'reason': reason},
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<List<dynamic>> notifications({int limit = 50}) async {
    final resp = await _run(
      () => _dio.get<List<dynamic>>(
        '/api/v1/notifications',
        queryParameters: {'limit': limit},
        options: _options(),
      ),
    );
    return resp.data ?? const [];
  }

  Future<void> markNotificationRead(String id) async {
    await _run(
      () => _dio.post<dynamic>(
        '/api/v1/notifications/$id/read',
        options: _options(),
      ),
    );
  }

  Future<void> markAllNotificationsRead() async {
    await _run(
      () => _dio.post<dynamic>(
        '/api/v1/notifications/read-all',
        options: _options(),
      ),
    );
  }
}
