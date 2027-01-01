import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite_sqlcipher/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../models/models.dart';
import '../models/planning_models.dart';

/// Base local cifrada con SQLCipher (misma API que sqflite). Es la fuente de verdad de la interfaz:
/// la app escribe aquí primero y el motor de sincronización empuja el outbox y trae cambios.
class LocalDatabase {
  LocalDatabase._(this._db);

  final Database _db;
  static const _uuid = Uuid();

  static Future<LocalDatabase> open(String encryptionKey) async {
    final dir = await getDatabasesPath();
    final path = p.join(dir, 'voleyapp.db');
    final db = await openDatabase(
      path,
      password: encryptionKey,
      version: 4,
      onCreate: (db, version) async {
        for (final statement in _schema) {
          await db.execute(statement);
        }
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          // v2: tipo de reto y rival del partido en la sesión local (creación offline de partidos y retos).
          await db.execute(
            'ALTER TABLE sessions ADD COLUMN challenge_definition_id TEXT',
          );
          await db.execute('ALTER TABLE sessions ADD COLUMN opponent TEXT');
        }
        if (oldVersion < 3) {
          // v3: definiciones de reto para mostrar nombre/intentos/fundamento del reto en cancha.
          await db.execute(_challengeTable);
        }
        if (oldVersion < 4) {
          // v4: horario semanal (recurrencia y plan sugerido en eventos) y planificador de entrenamientos.
          await db.execute('ALTER TABLE events ADD COLUMN plan_id TEXT');
          await db.execute(
            'ALTER TABLE events ADD COLUMN recurrence_type TEXT',
          );
          await db.execute(
            'ALTER TABLE events ADD COLUMN recurrence_days TEXT',
          );
          await db.execute(
            'ALTER TABLE events ADD COLUMN recurrence_until TEXT',
          );
          for (final statement in _planningTables) {
            await db.execute(statement);
          }
        }
      },
    );
    return LocalDatabase._(db);
  }

  static const List<String> _schema = [
    'CREATE TABLE IF NOT EXISTS kv (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
    'CREATE TABLE IF NOT EXISTS teams (id TEXT PRIMARY KEY, name TEXT NOT NULL, season_label TEXT)',
    'CREATE TABLE IF NOT EXISTS players (id TEXT PRIMARY KEY, full_name TEXT NOT NULL, jersey_number INTEGER, birth_date TEXT, position TEXT)',
    'CREATE TABLE IF NOT EXISTS team_players (id TEXT PRIMARY KEY, team_id TEXT NOT NULL, player_id TEXT NOT NULL, joined_on TEXT, left_on TEXT)',
    'CREATE TABLE IF NOT EXISTS events (id TEXT PRIMARY KEY, team_id TEXT, type TEXT, title TEXT, location TEXT, starts_at TEXT, ends_at TEXT, status TEXT, plan_id TEXT, recurrence_type TEXT, recurrence_days TEXT, recurrence_until TEXT)',
    'CREATE TABLE IF NOT EXISTS occurrences (id TEXT PRIMARY KEY, event_id TEXT, team_id TEXT, starts_at TEXT, ends_at TEXT, status TEXT)',
    'CREATE TABLE IF NOT EXISTS sessions (id TEXT PRIMARY KEY, team_id TEXT NOT NULL, occurrence_id TEXT, session_type TEXT NOT NULL, status TEXT NOT NULL, started_at TEXT NOT NULL, ended_at TEXT, version INTEGER NOT NULL DEFAULT 0, notes TEXT, challenge_definition_id TEXT, opponent TEXT)',
    'CREATE TABLE IF NOT EXISTS session_players (session_id TEXT NOT NULL, player_id TEXT NOT NULL, called_up INTEGER NOT NULL DEFAULT 1, version INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (session_id, player_id))',
    'CREATE TABLE IF NOT EXISTS attendance (id TEXT PRIMARY KEY, session_id TEXT NOT NULL, player_id TEXT NOT NULL, status TEXT NOT NULL, note TEXT, source TEXT NOT NULL DEFAULT \'Staff\', version INTEGER NOT NULL DEFAULT 0)',
    'CREATE TABLE IF NOT EXISTS action_entries (id TEXT PRIMARY KEY, session_id TEXT NOT NULL, player_id TEXT NOT NULL, fundamental TEXT NOT NULL, rating INTEGER NOT NULL, zone TEXT, client_created_at TEXT NOT NULL, voided_at TEXT)',
    'CREATE TABLE IF NOT EXISTS effort_entries (session_id TEXT NOT NULL, player_id TEXT NOT NULL, effort INTEGER NOT NULL, version INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (session_id, player_id))',
    'CREATE TABLE IF NOT EXISTS outbox (mutation_id TEXT PRIMARY KEY, entity TEXT NOT NULL, entity_id TEXT NOT NULL, op TEXT NOT NULL, base_version INTEGER, payload TEXT NOT NULL, client_recorded_at TEXT NOT NULL, status TEXT NOT NULL DEFAULT \'pending\', error TEXT, created_at TEXT NOT NULL)',
    'CREATE TABLE IF NOT EXISTS conflicts (id TEXT PRIMARY KEY, entity_type TEXT, entity_id TEXT, base_version INTEGER, server_version INTEGER, client_payload TEXT, server_payload TEXT, created_at TEXT)',
    _challengeTable,
    ..._planningTables,
  ];

  static const String _challengeTable =
      'CREATE TABLE IF NOT EXISTS challenge_definitions (id TEXT PRIMARY KEY, name TEXT NOT NULL, description TEXT, fundamental TEXT, attempts INTEGER NOT NULL, protocol TEXT, unit TEXT, is_active INTEGER NOT NULL DEFAULT 1)';

  /// Caché local del planificador: plantillas de plan, biblioteca de ejercicios y plan de cada sesión.
  static const List<String> _planningTables = [
    'CREATE TABLE IF NOT EXISTS plan_templates (id TEXT PRIMARY KEY, team_id TEXT, name TEXT NOT NULL, activity TEXT NOT NULL, description TEXT, target_minutes INTEGER, challenge_definition_id TEXT)',
    'CREATE TABLE IF NOT EXISTS plan_template_items (id TEXT PRIMARY KEY, plan_id TEXT NOT NULL, drill_id TEXT, name TEXT NOT NULL, description TEXT, duration_seconds INTEGER NOT NULL, rest_seconds INTEGER NOT NULL DEFAULT 0, sets INTEGER NOT NULL DEFAULT 1, sort_order INTEGER NOT NULL)',
    'CREATE TABLE IF NOT EXISTS drills_cache (id TEXT PRIMARY KEY, name TEXT NOT NULL, description TEXT, category TEXT NOT NULL, focus TEXT, duration_seconds INTEGER NOT NULL, rest_seconds INTEGER NOT NULL DEFAULT 0, sets INTEGER NOT NULL DEFAULT 1, repetitions TEXT, players_needed INTEGER)',
    'CREATE TABLE IF NOT EXISTS session_plan_items (id TEXT PRIMARY KEY, session_id TEXT NOT NULL, drill_id TEXT, name TEXT NOT NULL, description TEXT, duration_seconds INTEGER NOT NULL, rest_seconds INTEGER NOT NULL DEFAULT 0, sets INTEGER NOT NULL DEFAULT 1, sort_order INTEGER NOT NULL, status TEXT NOT NULL DEFAULT \'Pending\', started_at TEXT, completed_at TEXT, elapsed_seconds INTEGER)',
  ];

  Future<void> close() => _db.close();

  // ------------------------------------------------------------------ kv

  Future<String?> kvGet(String key) async {
    final rows = await _db.query(
      'kv',
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  Future<void> kvSet(String key, String value) async {
    await _db.insert('kv', {
      'key': key,
      'value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<String> deviceId() async {
    var id = await kvGet('deviceId');
    if (id == null) {
      id = _uuid.v4();
      await kvSet('deviceId', id);
    }
    return id;
  }

  bool get isBootstrapped => false;

  Future<bool> bootstrapped() async => (await kvGet('bootstrapped')) == '1';

  Future<int> cursor() async => int.tryParse(await kvGet('cursor') ?? '0') ?? 0;

  Future<int> pendingCount() async {
    final rows = await _db.rawQuery(
      "SELECT COUNT(*) AS c FROM outbox WHERE status = 'pending'",
    );
    return (rows.first['c'] as int?) ?? 0;
  }

  Future<void> clearAll() async {
    for (final table in [
      'teams',
      'players',
      'team_players',
      'events',
      'occurrences',
      'sessions',
      'session_players',
      'attendance',
      'action_entries',
      'effort_entries',
      'challenge_definitions',
      'plan_templates',
      'plan_template_items',
      'drills_cache',
      'session_plan_items',
      'outbox',
      'conflicts',
    ]) {
      await _db.delete(table);
    }
    await _db.delete('kv', where: 'key != ?', whereArgs: ['deviceId']);
  }

  // ------------------------------------------------------------------ upserts desde el servidor

  Future<void> _upsert(String table, Map<String, Object?> values) =>
      _db.insert(table, values, conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> upsertTeam(Map<String, dynamic> j) => _upsert('teams', {
    'id': j['id'],
    'name': j['name'] ?? '',
    'season_label': j['seasonLabel'] ?? '',
  });

  Future<void> upsertPlayer(Map<String, dynamic> j) => _upsert('players', {
    'id': j['id'],
    'full_name': j['fullName'] ?? '',
    'jersey_number': j['jerseyNumber'],
    'birth_date': j['birthDate'],
    'position': j['position'],
  });

  Future<void> upsertTeamPlayer(Map<String, dynamic> j) =>
      _upsert('team_players', {
        'id': j['id'],
        'team_id': j['teamId'],
        'player_id': j['playerId'],
        'joined_on': j['joinedOn'],
        'left_on': j['leftOn'],
      });

  Future<void> upsertEvent(Map<String, dynamic> j) => _upsert('events', {
    'id': j['id'],
    'team_id': j['teamId'],
    'type': j['type'],
    'title': j['title'],
    'location': j['location'],
    'starts_at': j['startsAt'],
    'ends_at': j['endsAt'],
    'status': j['status'],
    'plan_id': j['planId'],
    'recurrence_type': j['recurrenceType'],
    'recurrence_days': j['recurrenceDays'],
    'recurrence_until': j['recurrenceUntil'],
  });

  Future<void> upsertOccurrence(Map<String, dynamic> j) =>
      _upsert('occurrences', {
        'id': j['id'],
        'event_id': j['eventId'],
        'team_id': j['teamId'],
        'starts_at': j['startsAt'],
        'ends_at': j['endsAt'],
        'status': j['status'],
      });

  Future<void> upsertSession(Map<String, dynamic> j) => _upsert('sessions', {
    'id': j['id'],
    'team_id': j['teamId'],
    'occurrence_id': j['occurrenceId'],
    'session_type': j['sessionType'],
    'status': j['status'],
    'started_at': j['startedAt'],
    'ended_at': j['endedAt'],
    'version': j['version'] ?? 0,
    'notes': j['notes'],
    'challenge_definition_id': j['challengeDefinitionId'],
    'opponent': j['opponent'],
  });

  Future<void> upsertSessionPlayer(Map<String, dynamic> j) =>
      _upsert('session_players', {
        'session_id': j['sessionId'],
        'player_id': j['playerId'],
        'called_up': (j['calledUp'] == true) ? 1 : 0,
        'version': j['version'] ?? 0,
      });

  Future<void> upsertAttendance(Map<String, dynamic> j) =>
      _upsert('attendance', {
        'id': j['id'],
        'session_id': j['sessionId'],
        'player_id': j['playerId'],
        'status': j['status'],
        'note': j['note'],
        'source': j['source'] ?? 'Staff',
        'version': j['version'] ?? 0,
      });

  Future<void> upsertAction(Map<String, dynamic> j) =>
      _upsert('action_entries', {
        'id': j['id'],
        'session_id': j['sessionId'],
        'player_id': j['playerId'],
        'fundamental': j['fundamental'],
        'rating': j['rating'],
        'zone': j['zone'],
        'client_created_at':
            j['clientCreatedAt'] ?? DateTime.now().toUtc().toIso8601String(),
        'voided_at': j['voidedAt'],
      });

  Future<void> upsertEffort(Map<String, dynamic> j) =>
      _upsert('effort_entries', {
        'session_id': j['sessionId'],
        'player_id': j['playerId'],
        'effort': j['effort'],
        'version': j['version'] ?? 0,
      });

  Future<void> upsertChallengeDefinition(Map<String, dynamic> j) =>
      _upsert('challenge_definitions', {
        'id': j['id'],
        'name': j['name'] ?? '',
        'description': j['description'],
        'fundamental': j['fundamental'],
        'attempts': j['attempts'] ?? 0,
        'protocol': j['protocol'],
        'unit': j['unit'],
        'is_active': (j['isActive'] == false) ? 0 : 1,
      });

  Future<void> applyBootstrap(Map<String, dynamic> data, int cursor) async {
    for (final item in (data['teams'] as List? ?? const [])) {
      await upsertTeam(Map<String, dynamic>.from(item as Map));
    }
    for (final item in (data['players'] as List? ?? const [])) {
      await upsertPlayer(Map<String, dynamic>.from(item as Map));
    }
    for (final item in (data['teamPlayers'] as List? ?? const [])) {
      await upsertTeamPlayer(Map<String, dynamic>.from(item as Map));
    }
    for (final item in (data['events'] as List? ?? const [])) {
      await upsertEvent(Map<String, dynamic>.from(item as Map));
    }
    for (final item in (data['occurrences'] as List? ?? const [])) {
      await upsertOccurrence(Map<String, dynamic>.from(item as Map));
    }
    for (final item in (data['sessions'] as List? ?? const [])) {
      await upsertSession(Map<String, dynamic>.from(item as Map));
    }
    for (final item in (data['sessionPlayers'] as List? ?? const [])) {
      await upsertSessionPlayer(Map<String, dynamic>.from(item as Map));
    }
    for (final item in (data['attendance'] as List? ?? const [])) {
      await upsertAttendance(Map<String, dynamic>.from(item as Map));
    }
    for (final item in (data['actions'] as List? ?? const [])) {
      await upsertAction(Map<String, dynamic>.from(item as Map));
    }
    for (final item in (data['efforts'] as List? ?? const [])) {
      await upsertEffort(Map<String, dynamic>.from(item as Map));
    }
    for (final item in (data['challengeDefinitions'] as List? ?? const [])) {
      await upsertChallengeDefinition(Map<String, dynamic>.from(item as Map));
    }
    await kvSet('cursor', cursor.toString());
    await kvSet('bootstrapped', '1');
  }

  Future<void> applyChanges(List<dynamic> changes) async {
    for (final raw in changes) {
      final change = Map<String, dynamic>.from(raw as Map);
      final entity = change['entity'] as String? ?? '';
      final data = Map<String, dynamic>.from(
        (change['data'] as Map?) ?? const {},
      );
      switch (entity) {
        case 'team':
          await upsertTeam(data);
        case 'player':
          await upsertPlayer(data);
        case 'team_player':
          await upsertTeamPlayer(data);
        case 'event':
          await upsertEvent(data);
        case 'event_occurrence':
          await upsertOccurrence(data);
        case 'session':
          await upsertSession(data);
        case 'session_player':
          await upsertSessionPlayer(data);
        case 'attendance':
          // Si otra persona creó la asistencia de la misma jugadora (otro id), la fila del servidor
          // reemplaza a la copia local para no dejar dos asistencias de la misma jugadora.
          await _db.delete(
            'attendance',
            where: 'session_id = ? AND player_id = ? AND id <> ?',
            whereArgs: [data['sessionId'], data['playerId'], data['id']],
          );
          await upsertAttendance(data);
        case 'action_entry':
          await upsertAction(data);
        case 'effort':
          await upsertEffort(data);
        case 'challenge_definition':
          await upsertChallengeDefinition(data);
        default:
          break; // catálogos no usados por la app de cancha
      }
    }
  }

  // ------------------------------------------------------------------ outbox

  Future<String> enqueueMutation({
    required String entity,
    required String entityId,
    required String op,
    required Map<String, dynamic> payload,
    int? baseVersion,
  }) async {
    final id = _uuid.v4();
    final now = DateTime.now().toUtc().toIso8601String();
    await _db.insert('outbox', {
      'mutation_id': id,
      'entity': entity,
      'entity_id': entityId,
      'op': op,
      'base_version': baseVersion,
      'payload': jsonEncode(payload),
      'client_recorded_at': now,
      'status': 'pending',
      'error': null,
      'created_at': now,
    });
    return id;
  }

  /// Upsert offline: si ya hay una mutación pendiente para el mismo registro se reemplaza (coalescencia)
  /// para no acumular versiones obsoletas antes de sincronizar.
  Future<String> enqueueUpsert({
    required String entity,
    required String entityId,
    required Map<String, dynamic> payload,
    int? baseVersion,
  }) async {
    await _db.delete(
      'outbox',
      where:
          "entity = ? AND entity_id = ? AND op = 'upsert' AND status = 'pending' AND base_version IS ?",
      whereArgs: [entity, entityId, baseVersion],
    );
    return enqueueMutation(
      entity: entity,
      entityId: entityId,
      op: 'upsert',
      payload: payload,
      baseVersion: baseVersion,
    );
  }

  Future<List<Map<String, dynamic>>> pendingOutbox({int limit = 100}) async {
    final rows = await _db.query(
      'outbox',
      where: "status = 'pending'",
      orderBy: 'created_at ASC',
      limit: limit,
    );
    return rows.map((r) => Map<String, dynamic>.from(r)).toList();
  }

  Future<List<Map<String, dynamic>>> failedOutbox() async {
    final rows = await _db.query(
      'outbox',
      where: "status = 'failed'",
      orderBy: 'created_at DESC',
    );
    return rows.map((r) => Map<String, dynamic>.from(r)).toList();
  }

  Future<void> markOutboxFailed(String mutationId, String? error) async {
    await _db.update(
      'outbox',
      {'status': 'failed', 'error': error},
      where: 'mutation_id = ?',
      whereArgs: [mutationId],
    );
  }

  Future<void> deleteOutbox(String mutationId) async {
    await _db.delete(
      'outbox',
      where: 'mutation_id = ?',
      whereArgs: [mutationId],
    );
  }

  // ------------------------------------------------------------------ conflictos

  Future<void> replaceConflicts(List<dynamic> items) async {
    await _db.delete('conflicts');
    for (final raw in items) {
      final c = Map<String, dynamic>.from(raw as Map);
      await _db.insert('conflicts', {
        'id': c['id'],
        'entity_type': c['entityType'],
        'entity_id': c['entityId'],
        'base_version': c['baseVersion'],
        'server_version': c['serverVersion'],
        'client_payload': jsonEncode(c['clientPayload']),
        'server_payload': jsonEncode(c['serverPayload']),
        'created_at': c['createdAt'],
      });
    }
  }

  Future<List<Map<String, dynamic>>> conflicts() async {
    final rows = await _db.query('conflicts', orderBy: 'created_at DESC');
    return rows.map((r) => Map<String, dynamic>.from(r)).toList();
  }

  Future<int> conflictCount() async {
    final rows = await _db.rawQuery('SELECT COUNT(*) AS c FROM conflicts');
    return (rows.first['c'] as int?) ?? 0;
  }

  // ------------------------------------------------------------------ operaciones de cancha (offline)

  /// Crea una sesión de práctica localmente (aún sin servidor) y encola su creación.
  Future<String> startLocalSession(
    String teamId, {
    String sessionType = 'PracticeFree',
    String? occurrenceId,
    String? challengeDefinitionId,
    String? opponent,
  }) async {
    final id = _uuid.v4();
    final now = DateTime.now().toUtc().toIso8601String();
    await _upsert('sessions', {
      'id': id,
      'team_id': teamId,
      'occurrence_id': occurrenceId,
      'session_type': sessionType,
      'status': 'Open',
      'started_at': now,
      'ended_at': null,
      'version': 0,
      'notes': null,
      'challenge_definition_id': challengeDefinitionId,
      'opponent': opponent,
    });
    await enqueueMutation(
      entity: 'session',
      entityId: id,
      op: 'create',
      payload: {
        'teamId': teamId,
        'sessionType': sessionType,
        'occurrenceId': ?occurrenceId,
        'startedAt': now,
        'challengeDefinitionId': ?challengeDefinitionId,
        'opponent': ?opponent,
      },
    );
    return id;
  }

  Future<void> closeLocalSession(SessionRow session) async {
    final now = DateTime.now().toUtc().toIso8601String();
    await _db.update(
      'sessions',
      {'status': 'Closed', 'ended_at': now},
      where: 'id = ?',
      whereArgs: [session.id],
    );
    await enqueueMutation(
      entity: 'session',
      entityId: session.id,
      op: 'close',
      payload: const {'reason': 'fin de sesión'},
      baseVersion: session.version > 0 ? session.version : null,
    );
  }

  /// Reabre una sesión cerrada (solo entrenador del equipo o administrador; el servidor lo vuelve a validar).
  Future<void> reopenLocalSession(SessionRow session) async {
    await _db.update(
      'sessions',
      {'status': 'Open', 'ended_at': null},
      where: 'id = ?',
      whereArgs: [session.id],
    );
    await enqueueMutation(
      entity: 'session',
      entityId: session.id,
      op: 'reopen',
      payload: const {'reason': 'reabrir para corregir'},
      baseVersion: session.version > 0 ? session.version : null,
    );
  }

  Future<ChallengeDefRow?> challengeDefinitionById(String id) async {
    final rows = await _db.query(
      'challenge_definitions',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final r = rows.first;
    return ChallengeDefRow(
      id: r['id'] as String,
      name: r['name'] as String,
      fundamental: r['fundamental'] as String?,
      attempts: (r['attempts'] as int?) ?? 0,
      protocol: r['protocol'] as String?,
      unit: r['unit'] as String?,
    );
  }

  Future<List<ChallengeDefRow>> challengeDefinitions() async {
    final rows = await _db.query(
      'challenge_definitions',
      where: 'is_active = 1',
      orderBy: 'name ASC',
    );
    return rows
        .map(
          (r) => ChallengeDefRow(
            id: r['id'] as String,
            name: r['name'] as String,
            fundamental: r['fundamental'] as String?,
            attempts: (r['attempts'] as int?) ?? 0,
            protocol: r['protocol'] as String?,
            unit: r['unit'] as String?,
          ),
        )
        .toList();
  }

  /// Deshace una acción: si aún no se ha enviado al servidor se elimina localmente junto con su mutación;
  /// si ya viajó, se encola su anulación (void) — nunca se borra evidencia en el servidor.
  Future<void> voidActionLocal(String actionId) async {
    final pendingCreate = await _db.query(
      'outbox',
      where:
          "entity = 'action_entry' AND entity_id = ? AND op = 'create' AND status = 'pending'",
      whereArgs: [actionId],
    );
    if (pendingCreate.isNotEmpty) {
      await _db.delete(
        'outbox',
        where:
            "entity = 'action_entry' AND entity_id = ? AND op = 'create' AND status = 'pending'",
        whereArgs: [actionId],
      );
      await _db.delete(
        'action_entries',
        where: 'id = ?',
        whereArgs: [actionId],
      );
      return;
    }

    final now = DateTime.now().toUtc().toIso8601String();
    await _db.update(
      'action_entries',
      {'voided_at': now},
      where: 'id = ?',
      whereArgs: [actionId],
    );
    await enqueueMutation(
      entity: 'action_entry',
      entityId: actionId,
      op: 'void',
      payload: const {'reason': 'deshacer'},
    );
  }

  /// Asistencia: reemplaza cualquier mutación pendiente de esa fila (p. ej. la llegada marcada en el
  /// kiosco que el entrenador confirma antes de que se sincronice) para no encolar dos versiones.
  Future<String> enqueueAttendanceUpsert({
    required String entityId,
    required String sessionId,
    required String playerId,
    required String status,
    String? note,
    String source = 'Staff',
    int? baseVersion,
  }) async {
    await _db.delete(
      'outbox',
      where:
          "entity = 'attendance' AND entity_id = ? AND op = 'upsert' AND status = 'pending'",
      whereArgs: [entityId],
    );
    return enqueueMutation(
      entity: 'attendance',
      entityId: entityId,
      op: 'upsert',
      payload: {
        'sessionId': sessionId,
        'playerId': playerId,
        'status': status,
        'note': note,
        'source': source,
      },
      baseVersion: baseVersion,
    );
  }

  /// El esfuerzo se identifica por (sesión, jugadora): se reemplaza la mutación pendiente de esa jugadora.
  Future<String> enqueueEffortUpsert({
    required String sessionId,
    required String playerId,
    required int effort,
    int? baseVersion,
  }) async {
    await _db.delete(
      'outbox',
      where:
          "entity = 'effort' AND op = 'upsert' AND status = 'pending' AND json_extract(payload, '\$.sessionId') = ? AND json_extract(payload, '\$.playerId') = ?",
      whereArgs: [sessionId, playerId],
    );
    return enqueueMutation(
      entity: 'effort',
      entityId: playerId,
      op: 'upsert',
      payload: {'sessionId': sessionId, 'playerId': playerId, 'effort': effort},
      baseVersion: baseVersion,
    );
  }

  // ------------------------------------------------------------------ lecturas para la interfaz

  Future<List<TeamRow>> teams() async {
    final rows = await _db.query('teams', orderBy: 'name ASC');
    return rows
        .map(
          (r) => TeamRow(
            id: r['id'] as String,
            name: r['name'] as String,
            seasonLabel: (r['season_label'] as String?) ?? '',
          ),
        )
        .toList();
  }

  Future<String> teamName(String teamId) async {
    final rows = await _db.query(
      'teams',
      where: 'id = ?',
      whereArgs: [teamId],
      limit: 1,
    );
    return rows.isEmpty ? '' : rows.first['name'] as String;
  }

  Future<List<PlayerRow>> playersOfTeam(String teamId, {String? today}) async {
    final day =
        today ?? DateTime.now().toUtc().toIso8601String().substring(0, 10);
    final rows = await _db.rawQuery(
      '''
      SELECT p.id, p.full_name, p.jersey_number
      FROM team_players tp JOIN players p ON p.id = tp.player_id
      WHERE tp.team_id = ? AND tp.left_on IS NULL AND (tp.joined_on IS NULL OR tp.joined_on <= ?)
      ORDER BY COALESCE(p.jersey_number, 999), p.full_name
      ''',
      [teamId, day],
    );
    return rows
        .map(
          (r) => PlayerRow(
            id: r['id'] as String,
            fullName: (r['full_name'] as String?) ?? '',
            jerseyNumber: r['jersey_number'] as int?,
          ),
        )
        .toList();
  }

  Future<int> activePlayerCount(String teamId) async =>
      (await playersOfTeam(teamId)).length;

  Future<List<SessionRow>> openSessions() async {
    final rows = await _db.rawQuery('''
      SELECT s.*, COALESCE(t.name, '') AS team_name
      FROM sessions s LEFT JOIN teams t ON t.id = s.team_id
      WHERE s.status = 'Open' ORDER BY s.started_at DESC
      ''');
    return rows.map(_toSession).toList();
  }

  Future<SessionRow?> sessionById(String id) async {
    final rows = await _db.rawQuery(
      '''
      SELECT s.*, COALESCE(t.name, '') AS team_name
      FROM sessions s LEFT JOIN teams t ON t.id = s.team_id WHERE s.id = ?
      ''',
      [id],
    );
    return rows.isEmpty ? null : _toSession(rows.first);
  }

  SessionRow _toSession(Map<String, Object?> r) => SessionRow(
    id: r['id'] as String,
    teamId: r['team_id'] as String,
    sessionType: r['session_type'] as String,
    status: r['status'] as String,
    startedAt: r['started_at'] as String,
    endedAt: r['ended_at'] as String?,
    version: (r['version'] as int?) ?? 0,
    notes: r['notes'] as String?,
    teamName: (r['team_name'] as String?) ?? '',
    challengeDefinitionId: r['challenge_definition_id'] as String?,
    opponent: r['opponent'] as String?,
  );

  /// Sesiones iniciadas en un rango UTC (p. ej. el día local del dispositivo), abiertas y cerradas.
  Future<List<SessionRow>> sessionsBetween(String fromUtc, String toUtc) async {
    final rows = await _db.rawQuery(
      '''
      SELECT s.*, COALESCE(t.name, '') AS team_name
      FROM sessions s LEFT JOIN teams t ON t.id = s.team_id
      WHERE julianday(s.started_at) >= julianday(?) AND julianday(s.started_at) < julianday(?)
      ORDER BY julianday(s.started_at) DESC
      ''',
      [fromUtc, toUtc],
    );
    return rows.map(_toSession).toList();
  }

  /// ¿Ya existe una sesión (abierta o cerrada) vinculada a esta ocurrencia del calendario?
  Future<bool> hasSessionForOccurrence(String occurrenceId) async {
    final rows = await _db.query(
      'sessions',
      where: 'occurrence_id = ?',
      whereArgs: [occurrenceId],
      limit: 1,
      columns: ['id'],
    );
    return rows.isNotEmpty;
  }

  /// Ocurrencias próximas de un equipo (para vincular una sesión nueva a un evento del calendario).
  Future<List<OccurrenceRow>> teamOccurrences(
    String teamId, {
    int limit = 8,
    int horizonDays = 14,
  }) async {
    final from = DateTime.now()
        .toUtc()
        .subtract(const Duration(hours: 2))
        .toIso8601String();
    final to = DateTime.now()
        .toUtc()
        .add(Duration(days: horizonDays))
        .toIso8601String();
    final rows = await _db.rawQuery(
      '''
      SELECT o.id, o.team_id, COALESCE(e.title, 'Evento') AS title, COALESCE(e.type, 'Event') AS type,
             o.starts_at, o.ends_at, o.status, e.plan_id AS plan_id
      FROM occurrences o LEFT JOIN events e ON e.id = o.event_id
      WHERE o.team_id = ? AND o.starts_at >= ? AND o.starts_at <= ? AND o.status != 'Cancelled'
      ORDER BY o.starts_at ASC LIMIT ?
      ''',
      [teamId, from, to, limit],
    );
    return rows
        .map(
          (r) => OccurrenceRow(
            id: r['id'] as String,
            teamId: r['team_id'] as String,
            title: r['title'] as String,
            type: r['type'] as String,
            startsAt: r['starts_at'] as String,
            endsAt: r['ends_at'] as String,
            status: r['status'] as String,
            planId: r['plan_id'] as String?,
          ),
        )
        .toList();
  }

  /// Jugadoras convocadas a la sesión con su nombre y número.
  Future<List<PlayerRow>> sessionPlayers(String sessionId) async {
    final rows = await _db.rawQuery(
      '''
      SELECT p.id, p.full_name, p.jersey_number
      FROM session_players sp JOIN players p ON p.id = sp.player_id
      WHERE sp.session_id = ? AND sp.called_up = 1
      ORDER BY COALESCE(p.jersey_number, 999), p.full_name
      ''',
      [sessionId],
    );
    return rows
        .map(
          (r) => PlayerRow(
            id: r['id'] as String,
            fullName: (r['full_name'] as String?) ?? '',
            jerseyNumber: r['jersey_number'] as int?,
          ),
        )
        .toList();
  }

  Future<Map<String, AttendanceRow>> attendanceMap(String sessionId) async {
    final rows = await _db.query(
      'attendance',
      where: 'session_id = ?',
      whereArgs: [sessionId],
    );
    final result = <String, AttendanceRow>{};
    for (final r in rows) {
      final row = AttendanceRow(
        id: r['id'] as String,
        playerId: r['player_id'] as String,
        status: r['status'] as String,
        note: r['note'] as String?,
        source: (r['source'] as String?) ?? 'Staff',
        version: (r['version'] as int?) ?? 0,
      );
      result[row.playerId] = row;
    }
    return result;
  }

  Future<AttendanceRow?> attendanceRow(String id) async {
    final rows = await _db.query(
      'attendance',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final r = rows.first;
    return AttendanceRow(
      id: r['id'] as String,
      playerId: r['player_id'] as String,
      status: r['status'] as String,
      note: r['note'] as String?,
      source: (r['source'] as String?) ?? 'Staff',
      version: (r['version'] as int?) ?? 0,
    );
  }

  Future<List<ActionRow>> actions(String sessionId) async {
    final rows = await _db.query(
      'action_entries',
      where: 'session_id = ?',
      whereArgs: [sessionId],
      orderBy: 'client_created_at ASC',
    );
    return rows
        .map(
          (r) => ActionRow(
            id: r['id'] as String,
            sessionId: r['session_id'] as String,
            playerId: r['player_id'] as String,
            fundamental: r['fundamental'] as String,
            rating: r['rating'] as int,
            voidedAt: r['voided_at'] as String?,
          ),
        )
        .toList();
  }

  Future<Map<String, int>> effortMap(String sessionId) async {
    final rows = await _db.query(
      'effort_entries',
      where: 'session_id = ?',
      whereArgs: [sessionId],
    );
    return {for (final r in rows) r['player_id'] as String: r['effort'] as int};
  }

  Future<Map<String, dynamic>?> effortRow(
    String sessionId,
    String playerId,
  ) async {
    final rows = await _db.query(
      'effort_entries',
      where: 'session_id = ? AND player_id = ?',
      whereArgs: [sessionId, playerId],
      limit: 1,
    );
    return rows.isEmpty ? null : Map<String, dynamic>.from(rows.first);
  }

  Future<List<OccurrenceRow>> upcomingOccurrences({int limit = 10}) async {
    final now = DateTime.now()
        .toUtc()
        .subtract(const Duration(hours: 2))
        .toIso8601String();
    final rows = await _db.rawQuery(
      '''
      SELECT o.id, o.team_id, COALESCE(e.title, 'Evento') AS title, COALESCE(e.type, 'Event') AS type,
             o.starts_at, o.ends_at, o.status, e.plan_id AS plan_id
      FROM occurrences o LEFT JOIN events e ON e.id = o.event_id
      WHERE o.starts_at >= ? AND o.status != 'Cancelled'
      ORDER BY o.starts_at ASC LIMIT ?
      ''',
      [now, limit],
    );
    return rows
        .map(
          (r) => OccurrenceRow(
            id: r['id'] as String,
            teamId: r['team_id'] as String,
            title: r['title'] as String,
            type: r['type'] as String,
            startsAt: r['starts_at'] as String,
            endsAt: r['ends_at'] as String,
            status: r['status'] as String,
            planId: r['plan_id'] as String?,
          ),
        )
        .toList();
  }

  // ------------------------------------------------------------------ planificador (caché local offline)

  /// Guarda la última lista de plantillas de plan recibida del servidor (para usarlas sin conexión).
  Future<void> replacePlanTemplates(
    List<dynamic> plans,
    List<dynamic> items,
  ) async {
    await _db.delete('plan_templates');
    await _db.delete('plan_template_items');
    for (final raw in plans) {
      final p = Map<String, dynamic>.from(raw as Map);
      await _db.insert('plan_templates', {
        'id': p['id'],
        'team_id': p['teamId'],
        'name': p['name'] ?? '',
        'activity': p['activity'] ?? 'Training',
        'description': p['description'],
        'target_minutes': p['targetMinutes'],
        'challenge_definition_id': p['challengeDefinitionId'],
      });
    }
    for (final raw in items) {
      final i = Map<String, dynamic>.from(raw as Map);
      await _db.insert('plan_template_items', {
        'id': i['id'],
        'plan_id': i['planId'],
        'drill_id': i['drillId'],
        'name': i['name'] ?? '',
        'description': i['description'],
        'duration_seconds': i['durationSeconds'] ?? 600,
        'rest_seconds': i['restSeconds'] ?? 0,
        'sets': i['sets'] ?? 1,
        'sort_order': i['sortOrder'] ?? 0,
      });
    }
  }

  Future<List<TrainingPlanSummary>> planTemplates() async {
    final rows = await _db.query('plan_templates', orderBy: 'activity, name');
    final result = <TrainingPlanSummary>[];
    for (final r in rows) {
      final id = r['id'] as String;
      final items = await planTemplateItems(id);
      result.add(
        TrainingPlanSummary(
          id: id,
          teamId: r['team_id'] as String?,
          name: (r['name'] as String?) ?? '',
          activity: (r['activity'] as String?) ?? 'Training',
          description: r['description'] as String?,
          targetMinutes: r['target_minutes'] as int?,
          challengeDefinitionId: r['challenge_definition_id'] as String?,
          totalSeconds: items.fold(0, (s, i) => s + i.totalSeconds),
          itemCount: items.length,
        ),
      );
    }
    return result;
  }

  Future<List<PlanItem>> planTemplateItems(String planId) async {
    final rows = await _db.query(
      'plan_template_items',
      where: 'plan_id = ?',
      whereArgs: [planId],
      orderBy: 'sort_order ASC',
    );
    return rows
        .map(
          (r) => PlanItem(
            id: r['id'] as String,
            drillId: r['drill_id'] as String?,
            name: (r['name'] as String?) ?? '',
            description: r['description'] as String?,
            durationSeconds: (r['duration_seconds'] as int?) ?? 600,
            restSeconds: (r['rest_seconds'] as int?) ?? 0,
            sets: (r['sets'] as int?) ?? 1,
          ),
        )
        .toList();
  }

  Future<void> replaceDrillsCache(List<dynamic> drills) async {
    await _db.delete('drills_cache');
    for (final raw in drills) {
      final d = Map<String, dynamic>.from(raw as Map);
      await _db.insert('drills_cache', {
        'id': d['id'],
        'name': d['name'] ?? '',
        'description': d['description'],
        'category': d['category'] ?? 'Tecnica',
        'focus': d['focus'],
        'duration_seconds': d['durationSeconds'] ?? 600,
        'rest_seconds': d['restSeconds'] ?? 0,
        'sets': d['sets'] ?? 1,
        'repetitions': d['repetitions'],
        'players_needed': d['playersNeeded'],
      });
    }
  }

  Future<List<DrillItem>> cachedDrills() async {
    final rows = await _db.query('drills_cache', orderBy: 'category, name');
    return rows
        .map(
          (r) => DrillItem(
            id: r['id'] as String,
            name: (r['name'] as String?) ?? '',
            description: r['description'] as String?,
            category: (r['category'] as String?) ?? 'Tecnica',
            focus: r['focus'] as String?,
            durationSeconds: (r['duration_seconds'] as int?) ?? 600,
            restSeconds: (r['rest_seconds'] as int?) ?? 0,
            sets: (r['sets'] as int?) ?? 1,
            repetitions: r['repetitions'] as String?,
            playersNeeded: r['players_needed'] as int?,
          ),
        )
        .toList();
  }

  /// Reemplaza el plan local de una sesión (se usa al aplicar una plantilla o editar el plan).
  Future<void> replaceSessionPlanItems(
    String sessionId,
    List<PlanItem> items,
  ) async {
    await _db.delete(
      'session_plan_items',
      where: 'session_id = ?',
      whereArgs: [sessionId],
    );
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      await _db.insert('session_plan_items', {
        'id': item.id ?? _uuid.v4(),
        'session_id': sessionId,
        'drill_id': item.drillId,
        'name': item.name,
        'description': item.description,
        'duration_seconds': item.durationSeconds,
        'rest_seconds': item.restSeconds,
        'sets': item.sets,
        'sort_order': i,
        'status': item.status,
        'started_at': item.startedAt,
        'completed_at': item.completedAt,
        'elapsed_seconds': item.elapsedSeconds,
      });
    }
  }

  Future<List<PlanItem>> sessionPlanItems(String sessionId) async {
    final rows = await _db.query(
      'session_plan_items',
      where: 'session_id = ?',
      whereArgs: [sessionId],
      orderBy: 'sort_order ASC',
    );
    return rows
        .map(
          (r) => PlanItem(
            id: r['id'] as String,
            drillId: r['drill_id'] as String?,
            name: (r['name'] as String?) ?? '',
            description: r['description'] as String?,
            durationSeconds: (r['duration_seconds'] as int?) ?? 600,
            restSeconds: (r['rest_seconds'] as int?) ?? 0,
            sets: (r['sets'] as int?) ?? 1,
            status: (r['status'] as String?) ?? 'Pending',
            startedAt: r['started_at'] as String?,
            completedAt: r['completed_at'] as String?,
            elapsedSeconds: r['elapsed_seconds'] as int?,
          ),
        )
        .toList();
  }

  Future<void> updateSessionPlanItemRun(
    String itemId, {
    required String status,
    String? startedAt,
    String? completedAt,
    int? elapsedSeconds,
  }) async {
    await _db.update(
      'session_plan_items',
      {
        'status': status,
        'started_at': startedAt,
        'completed_at': completedAt,
        'elapsed_seconds': elapsedSeconds,
      },
      where: 'id = ?',
      whereArgs: [itemId],
    );
  }

  /// Franjas semanales activas del horario (eventos con repetición semanal).
  Future<List<ScheduleSlot>> weeklyScheduleSlots({String? teamId}) async {
    final rows = await _db.rawQuery('''
      SELECT e.id, e.team_id, COALESCE(t.name, '') AS team_name, e.type, e.title, e.location,
             e.starts_at, e.ends_at, e.recurrence_days, e.recurrence_until, e.plan_id
      FROM events e LEFT JOIN teams t ON t.id = e.team_id
      WHERE e.recurrence_type = 'Weekly' AND e.status = 'Active'
        ${teamId == null ? '' : 'AND e.team_id = ?'}
      ORDER BY e.starts_at ASC
      ''', teamId == null ? const [] : [teamId]);
    return rows.map(ScheduleSlot.fromLocalRow).toList();
  }
}
