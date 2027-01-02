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

  /// Se invoca cuando el servidor rechaza el token de refresco (caducado o reutilizado):
  /// la sesión debe cerrarse en el dispositivo sin borrar los cambios pendientes de sincronizar.
  void Function()? onAuthExpired;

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

  bool _refreshRejected = false;

  /// Renovación en curso: varias peticiones simultáneas (sync, avisos en tiempo real, pantallas)
  /// pueden recibir 401 a la vez; todas esperan la MISMA renovación para no reutilizar el token
  /// de refresco (el servidor lo rota y detecta reutilización).
  Future<bool>? _refreshing;

  Future<Response<dynamic>> _run(
    Future<Response<dynamic>> Function() request,
  ) async {
    final tokenUsed = _accessToken;
    try {
      return await request();
    } on DioException catch (e) {
      final path = e.requestOptions.path;
      if (e.response?.statusCode == 401 &&
          _refreshToken != null &&
          !path.contains('/auth/')) {
        // Otra petición ya renovó el token mientras esta viajaba: solo reintenta.
        if (_accessToken != null && _accessToken != tokenUsed) {
          return await request();
        }
        _refreshRejected = false;
        if (await _refreshOnce()) {
          return await request();
        }
        // El servidor rechazó el refresco (token revocado/reutilizado): hay que volver a entrar.
        if (_refreshRejected) {
          onAuthExpired?.call();
        }
      }
      rethrow;
    }
  }

  Future<bool> _refreshOnce() async {
    final inFlight = _refreshing;
    if (inFlight != null) return inFlight;
    final future = _refresh();
    _refreshing = future;
    try {
      return await future;
    } finally {
      if (identical(_refreshing, future)) _refreshing = null;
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
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status == 400 || status == 401) _refreshRejected = true;
      return false;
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

  Future<Map<String, dynamic>> attendanceStats(String playerId) async {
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
        '/api/v1/stats/players/$playerId/attendance',
        queryParameters: {'from': from, 'to': to},
        options: _options(),
      ),
    );
    return resp.data!;
  }

  /// Registra una jugadora nueva (y opcionalmente la asigna a un equipo).
  Future<Map<String, dynamic>> createPlayer(Map<String, dynamic> body) async {
    final resp = await _run(
      () => _dio.post<Map<String, dynamic>>(
        '/api/v1/players',
        data: body,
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

  // ------------------------------------------------------------------ cuotas (Fase 4)

  Future<List<dynamic>> fees() async {
    final resp = await _run(
      () => _dio.get<List<dynamic>>('/api/v1/fees', options: _options()),
    );
    return resp.data ?? const [];
  }

  Future<List<dynamic>> myFees() async {
    final resp = await _run(
      () => _dio.get<List<dynamic>>('/api/v1/fees/mine', options: _options()),
    );
    return resp.data ?? const [];
  }

  Future<Map<String, dynamic>> feeDetail(String feeId) async {
    final resp = await _run(
      () => _dio.get<Map<String, dynamic>>(
        '/api/v1/fees/$feeId',
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<Map<String, dynamic>> myFee(String feeId) async {
    final resp = await _run(
      () => _dio.get<Map<String, dynamic>>(
        '/api/v1/fees/$feeId/my',
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<Map<String, dynamic>> createFee(Map<String, dynamic> body) async {
    final resp = await _run(
      () => _dio.post<Map<String, dynamic>>(
        '/api/v1/fees',
        data: body,
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<Map<String, dynamic>> updateFee(
    String feeId,
    Map<String, dynamic> body,
  ) async {
    final resp = await _run(
      () => _dio.patch<Map<String, dynamic>>(
        '/api/v1/fees/$feeId',
        data: body,
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<void> deleteFee(String feeId) async {
    await _run(
      () => _dio.delete<dynamic>('/api/v1/fees/$feeId', options: _options()),
    );
  }

  Future<Map<String, dynamic>> closeFee(String feeId) async {
    final resp = await _run(
      () => _dio.post<Map<String, dynamic>>(
        '/api/v1/fees/$feeId/close',
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<Map<String, dynamic>> addFeeParticipants(
    String feeId, {
    List<String>? playerIds,
    String? teamId,
    String? startMode,
  }) async {
    final resp = await _run(
      () => _dio.post<Map<String, dynamic>>(
        '/api/v1/fees/$feeId/participants',
        data: {
          'playerIds': ?playerIds,
          'teamId': ?teamId,
          'startMode': ?startMode,
        },
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<Map<String, dynamic>> activateFee(String feeId) async {
    final resp = await _run(
      () => _dio.post<Map<String, dynamic>>(
        '/api/v1/fees/$feeId/activate',
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<Map<String, dynamic>> acceptFeeRules(
    String feeId,
    String participantId, {
    required int ruleVersion,
    required String rulesTextHash,
  }) async {
    final resp = await _run(
      () => _dio.post<Map<String, dynamic>>(
        '/api/v1/fees/$feeId/participants/$participantId/accept-rules',
        data: {'ruleVersion': ruleVersion, 'rulesTextHash': rulesTextHash},
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<Map<String, dynamic>> recordPayment(
    String feeId,
    Map<String, dynamic> body,
  ) async {
    final resp = await _run(
      () => _dio.post<Map<String, dynamic>>(
        '/api/v1/fees/$feeId/payments',
        data: body,
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<Map<String, dynamic>> correctPayment(
    String feeId,
    String paymentId,
    Map<String, dynamic> body,
  ) async {
    final resp = await _run(
      () => _dio.post<Map<String, dynamic>>(
        '/api/v1/fees/$feeId/payments/$paymentId/correct',
        data: body,
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<Map<String, dynamic>> exemptParticipant(
    String feeId,
    String participantId,
    String reason,
  ) async {
    final resp = await _run(
      () => _dio.post<Map<String, dynamic>>(
        '/api/v1/fees/$feeId/participants/$participantId/exempt',
        data: {'reason': reason},
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<Map<String, dynamic>> drawLottery(String feeId, int roundNo) async {
    final resp = await _run(
      () => _dio.post<Map<String, dynamic>>(
        '/api/v1/fees/$feeId/deliveries/draw',
        data: {'roundNo': roundNo},
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<Map<String, dynamic>> recordDelivery(
    String feeId,
    Map<String, dynamic> body,
  ) async {
    final resp = await _run(
      () => _dio.post<Map<String, dynamic>>(
        '/api/v1/fees/$feeId/deliveries',
        data: body,
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<Map<String, dynamic>> confirmDelivery(
    String feeId,
    String deliveryId,
  ) async {
    final resp = await _run(
      () => _dio.post<Map<String, dynamic>>(
        '/api/v1/fees/$feeId/deliveries/$deliveryId/confirm',
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<Map<String, dynamic>> feeDeliveries(String feeId) async {
    final resp = await _run(
      () => _dio.get<Map<String, dynamic>>(
        '/api/v1/fees/$feeId/deliveries',
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<Map<String, dynamic>> withdrawParticipant(
    String feeId,
    String participantId,
    Map<String, dynamic> body,
  ) async {
    final resp = await _run(
      () => _dio.post<Map<String, dynamic>>(
        '/api/v1/fees/$feeId/participants/$participantId/withdraw',
        data: body,
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<Map<String, dynamic>> changeDeliveryMethod(
    String feeId,
    String method,
  ) async {
    final resp = await _run(
      () => _dio.post<Map<String, dynamic>>(
        '/api/v1/fees/$feeId/delivery-method',
        data: {'deliveryMethod': method},
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<List<int>> downloadFeeExport(String feeId, String format) async {
    final resp = await _run(
      () => _dio.get<List<int>>(
        '/api/v1/fees/$feeId/export',
        queryParameters: {'format': format},
        options: _options().copyWith(responseType: ResponseType.bytes),
      ),
    );
    return resp.data ?? const [];
  }

  Future<List<dynamic>> challengeDefinitions() async {
    final resp = await _run(
      () => _dio.get<List<dynamic>>(
        '/api/v1/challenge-definitions',
        options: _options(),
      ),
    );
    return resp.data ?? const [];
  }

  Future<void> reopenSession(String sessionId) async {
    await _run(
      () => _dio.post<dynamic>(
        '/api/v1/sessions/$sessionId/reopen',
        options: _options(),
      ),
    );
  }

  // ------------------------------------------------------------------ prácticas (sesiones) y partidos (agenda)

  Future<List<dynamic>> sessions({
    String? from,
    String? to,
    String? status,
  }) async {
    final resp = await _run(
      () => _dio.get<List<dynamic>>(
        '/api/v1/sessions',
        queryParameters: {'from': ?from, 'to': ?to, 'status': ?status},
        options: _options(),
      ),
    );
    return resp.data ?? const [];
  }

  Future<Map<String, dynamic>> createSession(Map<String, dynamic> body) async {
    final resp = await _run(
      () => _dio.post<Map<String, dynamic>>(
        '/api/v1/sessions',
        data: body,
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<Map<String, dynamic>> updateSession(
    String id,
    Map<String, dynamic> body,
  ) async {
    final resp = await _run(
      () => _dio.patch<Map<String, dynamic>>(
        '/api/v1/sessions/$id',
        data: body,
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<void> startSession(String id) async {
    await _run(
      () =>
          _dio.post<dynamic>('/api/v1/sessions/$id/start', options: _options()),
    );
  }

  Future<void> closeSession(String id) async {
    await _run(
      () =>
          _dio.post<dynamic>('/api/v1/sessions/$id/close', options: _options()),
    );
  }

  Future<void> cancelSession(String id) async {
    await _run(
      () => _dio.delete<dynamic>('/api/v1/sessions/$id', options: _options()),
    );
  }

  Future<List<dynamic>> matches({
    String? from,
    String? to,
    String? status,
  }) async {
    final resp = await _run(
      () => _dio.get<List<dynamic>>(
        '/api/v1/matches',
        queryParameters: {'from': ?from, 'to': ?to, 'status': ?status},
        options: _options(),
      ),
    );
    return resp.data ?? const [];
  }

  Future<Map<String, dynamic>> createMatch(Map<String, dynamic> body) async {
    final resp = await _run(
      () => _dio.post<Map<String, dynamic>>(
        '/api/v1/matches',
        data: body,
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<Map<String, dynamic>> updateMatch(
    String id,
    Map<String, dynamic> body,
  ) async {
    final resp = await _run(
      () => _dio.patch<Map<String, dynamic>>(
        '/api/v1/matches/$id',
        data: body,
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<void> startMatch(String id) async {
    await _run(
      () =>
          _dio.post<dynamic>('/api/v1/matches/$id/start', options: _options()),
    );
  }

  Future<void> closeMatch(String id) async {
    await _run(
      () =>
          _dio.post<dynamic>('/api/v1/matches/$id/close', options: _options()),
    );
  }

  Future<void> reopenMatch(String id) async {
    await _run(
      () =>
          _dio.post<dynamic>('/api/v1/matches/$id/reopen', options: _options()),
    );
  }

  Future<void> cancelMatch(String id) async {
    await _run(
      () => _dio.delete<dynamic>('/api/v1/matches/$id', options: _options()),
    );
  }

  Future<List<int>> downloadPlayerStatsExport(
    String playerId,
    String format,
  ) async {
    final resp = await _run(
      () => _dio.get<List<int>>(
        '/api/v1/players/$playerId/stats/export',
        queryParameters: {'format': format},
        options: _options().copyWith(responseType: ResponseType.bytes),
      ),
    );
    return resp.data ?? const [];
  }

  /// Ficha de progreso de una página (PDF) para compartir con el acudiente.
  Future<List<int>> progressCardPdf(String playerId) async {
    final resp = await _run(
      () => _dio.get<List<int>>(
        '/api/v1/players/$playerId/progress-card',
        options: _options().copyWith(responseType: ResponseType.bytes),
      ),
    );
    return resp.data ?? const [];
  }

  // ------------------------------------------------------------------ planificador de entrenamientos

  Future<List<dynamic>> drills() async {
    final resp = await _run(
      () => _dio.get<List<dynamic>>('/api/v1/drills', options: _options()),
    );
    return resp.data ?? const [];
  }

  Future<Map<String, dynamic>> createDrill(Map<String, dynamic> body) async {
    final resp = await _run(
      () => _dio.post<Map<String, dynamic>>(
        '/api/v1/drills',
        data: body,
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<Map<String, dynamic>> updateDrill(
    String id,
    Map<String, dynamic> body,
  ) async {
    final resp = await _run(
      () => _dio.patch<Map<String, dynamic>>(
        '/api/v1/drills/$id',
        data: body,
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<void> deleteDrill(String id) async {
    await _run(
      () => _dio.delete<dynamic>('/api/v1/drills/$id', options: _options()),
    );
  }

  Future<Map<String, dynamic>> saveSessionPlan(
    String sessionId,
    List<Map<String, dynamic>> items,
  ) async {
    final resp = await _run(
      () => _dio.put<Map<String, dynamic>>(
        '/api/v1/sessions/$sessionId/plan',
        data: {'items': items},
        options: _options(),
      ),
    );
    return resp.data!;
  }

  /// Recupera los ítems del plan de una sesión específica.
  Future<Map<String, dynamic>> sessionPlan(String sessionId) async {
    final resp = await _run(
      () => _dio.get<Map<String, dynamic>>(
        '/api/v1/sessions/$sessionId/plan',
        options: _options(),
      ),
    );
    return resp.data!;
  }

  /// Envía el resultado de ejecutar el plan con el temporizador (hecho / saltado / tiempo real).
  Future<Map<String, dynamic>> saveSessionPlanRun(
    String sessionId,
    List<Map<String, dynamic>> items,
  ) async {
    final resp = await _run(
      () => _dio.post<Map<String, dynamic>>(
        '/api/v1/sessions/$sessionId/plan/run',
        data: {'items': items},
        options: _options(),
      ),
    );
    return resp.data!;
  }

  // ------------------------------------------------------------------ planes de entrenamiento (plantillas)

  Future<List<dynamic>> trainingPlans({
    String? teamId,
    String? activity,
  }) async {
    final resp = await _run(
      () => _dio.get<List<dynamic>>(
        '/api/v1/training-plans',
        queryParameters: {'teamId': ?teamId, 'activity': ?activity},
        options: _options(),
      ),
    );
    return resp.data ?? const [];
  }

  Future<Map<String, dynamic>> trainingPlan(String id) async {
    final resp = await _run(
      () => _dio.get<Map<String, dynamic>>(
        '/api/v1/training-plans/$id',
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<Map<String, dynamic>> createTrainingPlan(
    Map<String, dynamic> body,
  ) async {
    final resp = await _run(
      () => _dio.post<Map<String, dynamic>>(
        '/api/v1/training-plans',
        data: body,
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<Map<String, dynamic>> updateTrainingPlan(
    String id,
    Map<String, dynamic> body,
  ) async {
    final resp = await _run(
      () => _dio.patch<Map<String, dynamic>>(
        '/api/v1/training-plans/$id',
        data: body,
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<Map<String, dynamic>> saveTrainingPlan(
    String? id,
    Map<String, dynamic> body,
  ) async {
    if (id == null) {
      return await createTrainingPlan(body);
    }
    return await updateTrainingPlan(id, body);
  }

  Future<void> deleteTrainingPlan(String id) async {
    await _run(
      () => _dio.delete<dynamic>(
        '/api/v1/training-plans/$id',
        options: _options(),
      ),
    );
  }

  Future<Map<String, dynamic>> duplicateTrainingPlan(String id) async {
    final resp = await _run(
      () => _dio.post<Map<String, dynamic>>(
        '/api/v1/training-plans/$id/duplicate',
        options: _options(),
      ),
    );
    return resp.data!;
  }

  // ------------------------------------------------------------------ retos medibles (definiciones)

  Future<Map<String, dynamic>> createChallengeDefinition(
    Map<String, dynamic> body,
  ) async {
    final resp = await _run(
      () => _dio.post<Map<String, dynamic>>(
        '/api/v1/challenge-definitions',
        data: body,
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<Map<String, dynamic>> updateChallengeDefinition(
    String id,
    Map<String, dynamic> body,
  ) async {
    final resp = await _run(
      () => _dio.patch<Map<String, dynamic>>(
        '/api/v1/challenge-definitions/$id',
        data: body,
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<void> deleteChallengeDefinition(String id) async {
    await _run(
      () => _dio.delete<dynamic>(
        '/api/v1/challenge-definitions/$id',
        options: _options(),
      ),
    );
  }

  // ------------------------------------------------------------------ horario (eventos del calendario)

  Future<Map<String, dynamic>> createEvent(Map<String, dynamic> body) async {
    final resp = await _run(
      () => _dio.post<Map<String, dynamic>>(
        '/api/v1/events',
        data: body,
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<Map<String, dynamic>> updateEvent(
    String id,
    Map<String, dynamic> body,
  ) async {
    final resp = await _run(
      () => _dio.patch<Map<String, dynamic>>(
        '/api/v1/events/$id',
        data: body,
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<void> deleteEvent(String id) async {
    await _run(
      () => _dio.delete<dynamic>('/api/v1/events/$id', options: _options()),
    );
  }

  // ------------------------------------------------------------------ inventario del equipo

  Future<Map<String, dynamic>> teamInventory(String teamId) async {
    final resp = await _run(
      () => _dio.get<Map<String, dynamic>>(
        '/api/v1/teams/$teamId/inventory',
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<Map<String, dynamic>> createInventoryItem(
    String teamId,
    Map<String, dynamic> body,
  ) async {
    final resp = await _run(
      () => _dio.post<Map<String, dynamic>>(
        '/api/v1/teams/$teamId/inventory',
        data: body,
        options: _options(),
      ),
    );
    return resp.data!;
  }

  Future<void> deleteInventoryItem(String id) async {
    await _run(
      () => _dio.delete<dynamic>('/api/v1/inventory/$id', options: _options()),
    );
  }

  Future<Map<String, dynamic>> createInventoryMovement(
    String itemId,
    Map<String, dynamic> body,
  ) async {
    final resp = await _run(
      () => _dio.post<Map<String, dynamic>>(
        '/api/v1/inventory/$itemId/movements',
        data: body,
        options: _options(),
      ),
    );
    return resp.data!;
  }

  // ------------------------------------------------------------------ ranking y avisos en tiempo real

  Future<Map<String, dynamic>> teamRanking(
    String teamId, {
    int days = 90,
  }) async {
    final resp = await _run(
      () => _dio.get<Map<String, dynamic>>(
        '/api/v1/teams/$teamId/ranking',
        queryParameters: {'days': days},
        options: _options(),
      ),
    );
    return resp.data!;
  }

  /// Long-poll de avisos: espera hasta [timeoutSeconds] a que aparezca un aviso nuevo.
  Future<Map<String, dynamic>> waitNotifications({
    DateTime? after,
    int timeoutSeconds = 20,
  }) async {
    final resp = await _run(
      () => _dio.get<Map<String, dynamic>>(
        '/api/v1/notifications/wait',
        queryParameters: {
          if (after != null) 'after': after.toUtc().toIso8601String(),
          'timeoutSeconds': timeoutSeconds,
        },
        options: _options().copyWith(
          receiveTimeout: Duration(seconds: timeoutSeconds + 15),
        ),
      ),
    );
    return resp.data!;
  }
}
