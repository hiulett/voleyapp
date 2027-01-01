/// Modelos ligeros compartidos por la app de cancha.
library;

class Membership {
  const Membership({
    required this.academyId,
    required this.academyName,
    required this.academyStatus,
    required this.roles,
  });

  final String academyId;
  final String academyName;
  final String academyStatus;
  final List<String> roles;

  bool get isStaff =>
      roles.any((r) => r == 'Coach' || r == 'Assistant' || r == 'AcademyAdmin');
  bool get isAdmin => roles.contains('AcademyAdmin');

  String get roleLabel {
    if (isAdmin) return 'Administrador';
    if (roles.contains('Coach')) return 'Entrenador';
    if (roles.contains('Assistant')) return 'Asistente';
    if (roles.contains('Guardian')) return 'Acudiente';
    if (roles.contains('Player')) return 'Jugadora';
    return roles.join(', ');
  }

  factory Membership.fromJson(Map<String, dynamic> json) => Membership(
    academyId: json['academyId'] as String,
    academyName: (json['academyName'] as String?) ?? '',
    academyStatus: (json['academyStatus'] as String?) ?? '',
    roles: ((json['roles'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList(),
  );

  Map<String, dynamic> toJson() => {
    'academyId': academyId,
    'academyName': academyName,
    'academyStatus': academyStatus,
    'roles': roles,
  };
}

class AuthSession {
  const AuthSession({
    required this.accessToken,
    required this.refreshToken,
    required this.userId,
    required this.fullName,
    required this.email,
    required this.isPlatformAdmin,
    required this.memberships,
  });

  final String accessToken;
  final String refreshToken;
  final String userId;
  final String fullName;
  final String email;
  final bool isPlatformAdmin;
  final List<Membership> memberships;

  AuthSession copyWith({String? accessToken, String? refreshToken}) =>
      AuthSession(
        accessToken: accessToken ?? this.accessToken,
        refreshToken: refreshToken ?? this.refreshToken,
        userId: userId,
        fullName: fullName,
        email: email,
        isPlatformAdmin: isPlatformAdmin,
        memberships: memberships,
      );

  factory AuthSession.fromJson(Map<String, dynamic> json) => AuthSession(
    accessToken: json['accessToken'] as String,
    refreshToken: json['refreshToken'] as String,
    userId: json['userId'] as String,
    fullName: (json['fullName'] as String?) ?? '',
    email: (json['email'] as String?) ?? '',
    isPlatformAdmin: json['isPlatformAdmin'] == true,
    memberships: ((json['memberships'] as List?) ?? const [])
        .map((e) => Membership.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList(),
  );

  Map<String, dynamic> toJson() => {
    'accessToken': accessToken,
    'refreshToken': refreshToken,
    'userId': userId,
    'fullName': fullName,
    'email': email,
    'isPlatformAdmin': isPlatformAdmin,
    'memberships': memberships.map((m) => m.toJson()).toList(),
  };
}

class TeamRow {
  const TeamRow({
    required this.id,
    required this.name,
    required this.seasonLabel,
  });
  final String id;
  final String name;
  final String seasonLabel;
}

class PlayerRow {
  const PlayerRow({
    required this.id,
    required this.fullName,
    this.jerseyNumber,
  });
  final String id;
  final String fullName;
  final int? jerseyNumber;

  String get shortName {
    final parts = fullName.trim().split(RegExp(r'\s+'));
    if (parts.length <= 1) return fullName;
    return '${parts.first} ${parts.last.substring(0, 1)}.';
  }
}

class SessionRow {
  const SessionRow({
    required this.id,
    required this.teamId,
    required this.sessionType,
    required this.status,
    required this.startedAt,
    required this.version,
    this.endedAt,
    this.notes,
    this.teamName = '',
    this.challengeDefinitionId,
    this.opponent,
  });

  final String id;
  final String teamId;
  final String sessionType;
  final String status;
  final String startedAt;
  final String? endedAt;
  final int version;
  final String? notes;
  final String teamName;
  final String? challengeDefinitionId;
  final String? opponent;

  bool get isOpen => status == 'Open';

  String get typeLabel => switch (sessionType) {
    'Match' => 'Partido',
    'MeasurableChallenge' => 'Reto medible',
    _ => 'Práctica libre',
  };
}

class OccurrenceRow {
  const OccurrenceRow({
    required this.id,
    required this.teamId,
    required this.title,
    required this.type,
    required this.startsAt,
    required this.endsAt,
    required this.status,
    this.planId,
  });

  final String id;
  final String teamId;
  final String title;
  final String type;
  final String startsAt;
  final String endsAt;
  final String status;

  /// Plan sugerido en la franja del horario (si la ocurrencia viene de un evento con plan).
  final String? planId;

  String get typeLabel => switch (type) {
    'Match' => 'Partido',
    'MeasurableChallenge' => 'Reto medible',
    'Training' => 'Entrenamiento',
    'Individual' => 'Ejercicio individual',
    'Practice' => 'Práctica libre',
    _ => 'Evento',
  };
}

class ActionRow {
  const ActionRow({
    required this.id,
    required this.sessionId,
    required this.playerId,
    required this.fundamental,
    required this.rating,
    this.voidedAt,
  });

  final String id;
  final String sessionId;
  final String playerId;
  final String fundamental;
  final int rating;
  final String? voidedAt;

  bool get isVoided => voidedAt != null;
}

/// Definición de reto medible (nombre, fundamento e intentos) guardada en el dispositivo.
class ChallengeDefRow {
  const ChallengeDefRow({
    required this.id,
    required this.name,
    required this.attempts,
    this.fundamental,
    this.protocol,
    this.unit,
  });

  final String id;
  final String name;
  final String? fundamental;
  final int attempts;
  final String? protocol;
  final String? unit;
}

class AttendanceRow {
  const AttendanceRow({
    required this.id,
    required this.playerId,
    required this.status,
    required this.version,
    this.note,
    this.source = 'Staff',
  });

  final String id;
  final String playerId;
  final String status;
  final String? note;
  final String source;
  final int version;
}
