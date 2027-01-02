import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite_sqlcipher/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../models/models.dart';
import '../models/planning_models.dart';

export '../models/models.dart' show SessionRow, OccurrenceRow;

/// Base local cifrada con SQLCipher (misma API que sqflite). Es la fuente de verdad de la interfaz:
/// la app escribe aquí primero y el motor de sincronización empuja el outbox y trae cambios.
class LocalDatabase {
  LocalDatabase._(this._db);

  final Database _db;
  static const _uuid = Uuid();

  static const List<String> _activityTables = [
    'events',
    'occurrences',
    'sessions',
    'matches',
    'session_players',
    'attendance',
    'action_entries',
    'effort_entries',
    'session_plan_items',
    'session_plan_item_players',
    'plan_templates',
    'plan_template_items',
    'outbox',
    'conflicts',
  ];

  static Future<LocalDatabase> open(String encryptionKey) async {
    final dir = await getDatabasesPath();
    final path = p.join(dir, 'voleyapp.db');
    final db = await openDatabase(
      path,
      password: encryptionKey,
      version: 5,
      onCreate: (db, version) async {
        for (final statement in _schema) {
          await db.execute(statement);
        }
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 5) {
          // v5: partidos como entidad propia, prácticas programadas, retos dentro de la práctica,
          // biblioteca unificada y sin horario semanal. Se recrean las tablas de actividad y se
          // re-sincroniza desde el servidor (bootstrap + pull).
          for (final table in _activityTables) {
            await db.execute('DROP TABLE IF EXISTS $table');
          }
          for (final statement in _schema) {
            await db.execute(statement);
          }
          await db.delete('kv', where: "key IN ('cursor', 'bootstrapped')");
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
    'CREATE TABLE IF NOT EXISTS sessions (id TEXT PRIMARY KEY, team_id TEXT NOT NULL, status TEXT NOT NULL, scheduled_start TEXT NOT NULL, scheduled_end TEXT NOT NULL, started_at TEXT, ended_at TEXT, plan_template_id TEXT, notes TEXT, version INTEGER NOT NULL DEFAULT 0)',
    'CREATE TABLE IF NOT EXISTS matches (id TEXT PRIMARY KEY, team_id TEXT NOT NULL, opponent TEXT NOT NULL, location TEXT, status TEXT NOT NULL, scheduled_start TEXT NOT NULL, scheduled_end TEXT NOT NULL, started_at TEXT, ended_at TEXT, sets_json TEXT, team_score INTEGER, opponent_score INTEGER, notes TEXT, version INTEGER NOT NULL DEFAULT 0)',
    'CREATE TABLE IF NOT EXISTS session_players (id TEXT PRIMARY KEY, session_id TEXT, match_id TEXT, player_id TEXT NOT NULL, called_up INTEGER NOT NULL DEFAULT 1, version INTEGER NOT NULL DEFAULT 0)',
    "CREATE TABLE IF NOT EXISTS attendance (id TEXT PRIMARY KEY, session_id TEXT, match_id TEXT, player_id TEXT NOT NULL, status TEXT NOT NULL, note TEXT, source TEXT NOT NULL DEFAULT 'Staff', version INTEGER NOT NULL DEFAULT 0)",
    'CREATE TABLE IF NOT EXISTS action_entries (id TEXT PRIMARY KEY, session_id TEXT, match_id TEXT, session_plan_item_id TEXT, player_id TEXT NOT NULL, fundamental TEXT NOT NULL, rating INTEGER NOT NULL, zone TEXT, client_created_at TEXT NOT NULL, voided_at TEXT)',
    'CREATE TABLE IF NOT EXISTS effort_entries (id TEXT PRIMARY KEY, session_id TEXT, match_id TEXT, player_id TEXT NOT NULL, effort INTEGER NOT NULL, version INTEGER NOT NULL DEFAULT 0)',
    'CREATE TABLE IF NOT EXISTS outbox (mutation_id TEXT PRIMARY KEY, entity TEXT NOT NULL, entity_id TEXT NOT NULL, op TEXT NOT NULL, base_version INTEGER, payload TEXT NOT NULL, client_recorded_at TEXT NOT NULL, status TEXT NOT NULL DEFAULT \'pending\', error TEXT, created_at TEXT NOT NULL)',
    'CREATE TABLE IF NOT EXISTS conflicts (id TEXT PRIMARY KEY, entity_type TEXT, entity_id TEXT, base_version INTEGER, server_version INTEGER, client_payload TEXT, server_payload TEXT, created_at TEXT)',
    'CREATE TABLE IF NOT EXISTS challenge_definitions (id TEXT PRIMARY KEY, name TEXT NOT NULL, description TEXT, fundamental TEXT, attempts INTEGER NOT NULL, protocol TEXT, unit TEXT, is_active INTEGER NOT NULL DEFAULT 1)',
    'CREATE TABLE IF NOT EXISTS plan_templates (id TEXT PRIMARY KEY, team_id TEXT, name TEXT NOT NULL, activity TEXT NOT NULL, description TEXT, target_minutes INTEGER)',
    'CREATE TABLE IF NOT EXISTS plan_template_items (id TEXT PRIMARY KEY, plan_id TEXT NOT NULL, kind TEXT NOT NULL DEFAULT \'Exercise\', drill_id TEXT, challenge_definition_id TEXT, name TEXT NOT NULL, description TEXT, duration_seconds INTEGER NOT NULL, rest_seconds INTEGER NOT NULL DEFAULT 0, sets INTEGER NOT NULL DEFAULT 1, sort_order INTEGER NOT NULL)',
    'CREATE TABLE IF NOT EXISTS drills_cache (id TEXT PRIMARY KEY, name TEXT NOT NULL, description TEXT, category TEXT NOT NULL, focus TEXT, duration_seconds INTEGER NOT NULL, rest_seconds INTEGER NOT NULL DEFAULT 0, sets INTEGER NOT NULL DEFAULT 1, repetitions TEXT, players_needed INTEGER)',
    "CREATE TABLE IF NOT EXISTS session_plan_items (id TEXT PRIMARY KEY, session_id TEXT NOT NULL, kind TEXT NOT NULL DEFAULT 'Exercise', drill_id TEXT, challenge_definition_id TEXT, name TEXT NOT NULL, description TEXT, duration_seconds INTEGER NOT NULL, rest_seconds INTEGER NOT NULL DEFAULT 0, sets INTEGER NOT NULL DEFAULT 1, sort_order INTEGER NOT NULL, status TEXT NOT NULL DEFAULT 'Pending', started_at TEXT, completed_at TEXT, elapsed_seconds INTEGER)",
    'CREATE TABLE IF NOT EXISTS session_plan_item_players (item_id TEXT NOT NULL, player_id TEXT NOT NULL, PRIMARY KEY (item_id, player_id))',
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
      'challenge_definitions',
      ..._activityTables,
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

  Future<void> upsertSession(Map<String, dynamic> j) => _upsert('sessions', {
    'id': j['id'],
    'team_id': j['teamId'],
    'status': j['status'] ?? 'Planned',
    'scheduled_start': j['scheduledStart'],
    'scheduled_end': j['scheduledEnd'],
    'started_at': j['startedAt'],
    'ended_at': j['endedAt'],
    'plan_template_id': j['planTemplateId'],
    'notes': j['notes'],
    'version': j['version'] ?? 0,
  });

  Future<void> upsertMatch(Map<String, dynamic> j) => _upsert('matches', {
    'id': j['id'],
    'team_id': j['teamId'],
    'opponent': j['opponent'] ?? '',
    'location': j['location'],
    'status': j['status'] ?? 'Planned',
    'scheduled_start': j['scheduledStart'],
    'scheduled_end': j['scheduledEnd'],
    'started_at': j['startedAt'],
    'ended_at': j['endedAt'],
    'sets_json': j['setsJson'],
    'team_score': j['teamScore'],
    'opponent_score': j['opponentScore'],
    'notes': j['notes'],
    'version': j['version'] ?? 0,
  });

  Future<void> upsertSessionPlayer(Map<String, dynamic> j) async {
    final id = (j['id'] as String?) ?? _uuid.v4();
    final sessionId = j['sessionId'] as String?;
    final matchId = j['matchId'] as String?;
    if (sessionId != null || matchId != null) {
      await _db.delete(
        'session_players',
        where: 'id <> ? AND player_id = ? AND (session_id = ? OR match_id = ?)',
        whereArgs: [id, j['playerId'], sessionId, matchId],
      );
    }
    await _upsert('session_players', {
      'id': id,
      'session_id': sessionId,
      'match_id': matchId,
      'player_id': j['playerId'],
      'called_up': (j['calledUp'] == true) ? 1 : 0,
      'version': j['version'] ?? 0,
    });
  }

  Future<Map<String, Object?>> _activityColumns(Map<String, dynamic> j) async =>
      {'session_id': j['sessionId'], 'match_id': j['matchId']};

  Future<void> upsertAttendance(Map<String, dynamic> j) async {
    await _db.delete(
      'attendance',
      where: 'id <> ? AND player_id = ? AND (session_id = ? OR match_id = ?)',
      whereArgs: [j['id'], j['playerId'], j['sessionId'], j['matchId']],
    );
    await _upsert('attendance', {
      'id': j['id'],
      ...await _activityColumns(j),
      'player_id': j['playerId'],
      'status': j['status'],
      'note': j['note'],
      'source': j['source'] ?? 'Staff',
      'version': j['version'] ?? 0,
    });
  }

  Future<void> upsertAction(Map<String, dynamic> j) async {
    await _upsert('action_entries', {
      'id': j['id'],
      ...await _activityColumns(j),
      'session_plan_item_id': j['sessionPlanItemId'],
      'player_id': j['playerId'],
      'fundamental': j['fundamental'],
      'rating': j['rating'],
      'zone': j['zone'],
      'client_created_at':
          j['clientCreatedAt'] ?? DateTime.now().toUtc().toIso8601String(),
      'voided_at': j['voidedAt'],
    });
  }

  Future<void> upsertEffort(Map<String, dynamic> j) async {
    final id = (j['id'] as String?) ?? _uuid.v4();
    await _db.delete(
      'effort_entries',
      where: 'id <> ? AND player_id = ? AND (session_id = ? OR match_id = ?)',
      whereArgs: [id, j['playerId'], j['sessionId'], j['matchId']],
    );
    await _upsert('effort_entries', {
      'id': id,
      ...await _activityColumns(j),
      'player_id': j['playerId'],
      'effort': j['effort'],
      'version': j['version'] ?? 0,
    });
  }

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

  Future<void> upsertTrainingPlan(Map<String, dynamic> j) =>
      _upsert('plan_templates', {
        'id': j['id'],
        'team_id': j['teamId'],
        'name': j['name'] ?? '',
        'activity': j['activity'] ?? 'Training',
        'description': j['description'],
        'target_minutes': j['targetMinutes'],
      });

  Future<void> upsertTrainingPlanItem(Map<String, dynamic> j) =>
      _upsert('plan_template_items', {
        'id': j['id'],
        'plan_id': j['planId'],
        'kind': j['kind'] ?? 'Exercise',
        'drill_id': j['drillId'],
        'challenge_definition_id': j['challengeDefinitionId'],
        'name': j['name'] ?? '',
        'description': j['description'],
        'duration_seconds': j['durationSeconds'] ?? 600,
        'rest_seconds': j['restSeconds'] ?? 0,
        'sets': j['sets'] ?? 1,
        'sort_order': j['sortOrder'] ?? 0,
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
    for (final item in (data['challengeDefinitions'] as List? ?? const [])) {
      await upsertChallengeDefinition(Map<String, dynamic>.from(item as Map));
    }
    for (final item in (data['sessions'] as List? ?? const [])) {
      await upsertSession(Map<String, dynamic>.from(item as Map));
    }
    for (final item in (data['matches'] as List? ?? const [])) {
      await upsertMatch(Map<String, dynamic>.from(item as Map));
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
    for (final item in (data['trainingPlans'] as List? ?? const [])) {
      await upsertTrainingPlan(Map<String, dynamic>.from(item as Map));
    }
    for (final item in (data['trainingPlanItems'] as List? ?? const [])) {
      await upsertTrainingPlanItem(Map<String, dynamic>.from(item as Map));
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
        case 'session':
          await upsertSession(data);
        case 'match':
          await upsertMatch(data);
        case 'session_player':
          await upsertSessionPlayer(data);
        case 'attendance':
          await upsertAttendance(data);
        case 'action_entry':
          await upsertAction(data);
        case 'effort':
          await upsertEffort(data);
        case 'challenge_definition':
          await upsertChallengeDefinition(data);
        case 'training_plan':
          await upsertTrainingPlan(data);
        case 'training_plan_item':
          await upsertTrainingPlanItem(data);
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

  /// Crea una práctica o un partido localmente para AHORA (aún sin servidor) y encola su creación.
  Future<String> startLocalActivity({
    required String teamId,
    required bool isMatch,
    String? opponent,
    String? location,
    String? notes,
  }) async {
    final id = _uuid.v4();
    final now = DateTime.now().toUtc();
    final start = now.toIso8601String();
    final end = now.add(const Duration(minutes: 90)).toIso8601String();
    if (isMatch) {
      await _upsert('matches', {
        'id': id,
        'team_id': teamId,
        'opponent': opponent ?? '',
        'location': location,
        'status': 'InProgress',
        'scheduled_start': start,
        'scheduled_end': end,
        'started_at': start,
        'ended_at': null,
        'sets_json': null,
        'team_score': null,
        'opponent_score': null,
        'notes': notes,
        'version': 0,
      });
      await enqueueMutation(
        entity: 'match',
        entityId: id,
        op: 'create',
        payload: {
          'teamId': teamId,
          'opponent': opponent ?? '',
          'location': location,
          'scheduledStart': start,
          'scheduledEnd': end,
          'startNow': true,
          'notes': notes,
        },
      );
    } else {
      await _upsert('sessions', {
        'id': id,
        'team_id': teamId,
        'status': 'InProgress',
        'scheduled_start': start,
        'scheduled_end': end,
        'started_at': start,
        'ended_at': null,
        'plan_template_id': null,
        'notes': notes,
        'version': 0,
      });
      await enqueueMutation(
        entity: 'session',
        entityId: id,
        op: 'create',
        payload: {
          'teamId': teamId,
          'scheduledStart': start,
          'scheduledEnd': end,
          'startNow': true,
          'notes': notes,
        },
      );
    }
    return id;
  }

  /// Inicia una actividad programada (offline: encola `start`).
  Future<void> startLocalActivityNow(ActivityRow activity) async {
    final now = DateTime.now().toUtc().toIso8601String();
    final table = activity.isMatch ? 'matches' : 'sessions';
    await _db.update(
      table,
      {'status': 'InProgress', 'started_at': now},
      where: 'id = ?',
      whereArgs: [activity.id],
    );
    await enqueueMutation(
      entity: activity.isMatch ? 'match' : 'session',
      entityId: activity.id,
      op: 'start',
      payload: const {},
      baseVersion: activity.version > 0 ? activity.version : null,
    );
  }

  Future<void> closeLocalActivity(ActivityRow activity) async {
    final now = DateTime.now().toUtc().toIso8601String();
    final table = activity.isMatch ? 'matches' : 'sessions';
    await _db.update(
      table,
      {'status': activity.isMatch ? 'Played' : 'Completed', 'ended_at': now},
      where: 'id = ?',
      whereArgs: [activity.id],
    );
    await enqueueMutation(
      entity: activity.isMatch ? 'match' : 'session',
      entityId: activity.id,
      op: 'close',
      payload: const {'reason': 'fin de la actividad'},
      baseVersion: activity.version > 0 ? activity.version : null,
    );
  }

  /// Reabre una práctica/partido finalizado (solo entrenador del equipo o administrador; el servidor lo revalida).
  Future<void> reopenLocalActivity(ActivityRow activity) async {
    final table = activity.isMatch ? 'matches' : 'sessions';
    await _db.update(
      table,
      {'status': 'InProgress'},
      where: 'id = ?',
      whereArgs: [activity.id],
    );
    await enqueueMutation(
      entity: activity.isMatch ? 'match' : 'session',
      entityId: activity.id,
      op: 'reopen',
      payload: const {'reason': 'reabrir para corregir'},
      baseVersion: activity.version > 0 ? activity.version : null,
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
    return _toChallenge(rows.first);
  }

  ChallengeDefRow _toChallenge(Map<String, Object?> r) => ChallengeDefRow(
    id: r['id'] as String,
    name: r['name'] as String,
    fundamental: r['fundamental'] as String?,
    attempts: (r['attempts'] as int?) ?? 0,
    protocol: r['protocol'] as String?,
    unit: r['unit'] as String?,
  );

  Future<List<ChallengeDefRow>> challengeDefinitions() async {
    final rows = await _db.query(
      'challenge_definitions',
      where: 'is_active = 1',
      orderBy: 'name ASC',
    );
    return rows.map(_toChallenge).toList();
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
    String? sessionId,
    String? matchId,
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
        'matchId': matchId,
        'playerId': playerId,
        'status': status,
        'note': note,
        'source': source,
      },
      baseVersion: baseVersion,
    );
  }

  /// El esfuerzo se identifica por (actividad, jugadora): se reemplaza la mutación pendiente de esa jugadora.
  Future<String> enqueueEffortUpsert({
    String? sessionId,
    String? matchId,
    required String entityId,
    required String playerId,
    required int effort,
    int? baseVersion,
  }) async {
    await _db.delete(
      'outbox',
      where:
          "entity = 'effort' AND op = 'upsert' AND status = 'pending' AND json_extract(payload, '\$.playerId') = ? AND (json_extract(payload, '\$.sessionId') = ? OR json_extract(payload, '\$.matchId') = ?)",
      whereArgs: [playerId, sessionId, matchId],
    );
    return enqueueMutation(
      entity: 'effort',
      entityId: entityId,
      op: 'upsert',
      payload: {
        'sessionId': sessionId,
        'matchId': matchId,
        'playerId': playerId,
        'effort': effort,
      },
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

  ActivityRow _toActivity(Map<String, Object?> r, bool isMatch) => ActivityRow(
    id: r['id'] as String,
    isMatch: isMatch,
    teamId: r['team_id'] as String,
    teamName: (r['team_name'] as String?) ?? '',
    status: r['status'] as String,
    scheduledStart: r['scheduled_start'] as String,
    scheduledEnd: r['scheduled_end'] as String,
    startedAt: r['started_at'] as String?,
    endedAt: r['ended_at'] as String?,
    version: (r['version'] as int?) ?? 0,
    notes: r['notes'] as String?,
    planTemplateId: isMatch ? null : r['plan_template_id'] as String?,
    opponent: isMatch ? r['opponent'] as String? : null,
    location: isMatch ? r['location'] as String? : null,
    setsJson: isMatch ? r['sets_json'] as String? : null,
    teamScore: isMatch ? r['team_score'] as int? : null,
    opponentScore: isMatch ? r['opponent_score'] as int? : null,
  );

  Future<ActivityRow?> _activityFromTable(
    String table,
    bool isMatch,
    String id,
  ) async {
    final rows = await _db.rawQuery(
      'SELECT a.*, COALESCE(t.name, \'\') AS team_name FROM $table a LEFT JOIN teams t ON t.id = a.team_id WHERE a.id = ?',
      [id],
    );
    return rows.isEmpty ? null : _toActivity(rows.first, isMatch);
  }

  Future<ActivityRow?> activityById(String id, {bool? isMatch}) async {
    if (isMatch != false) {
      final match = await _activityFromTable('matches', true, id);
      if (match != null) return match;
    }
    if (isMatch != true) {
      return _activityFromTable('sessions', false, id);
    }
    return null;
  }

  Future<List<ActivityRow>> openActivities() async {
    final sessions = await _db.rawQuery('''
      SELECT a.*, COALESCE(t.name, '') AS team_name
      FROM sessions a LEFT JOIN teams t ON t.id = a.team_id
      WHERE a.status = 'InProgress'
      ''');
    final matches = await _db.rawQuery('''
      SELECT a.*, COALESCE(t.name, '') AS team_name
      FROM matches a LEFT JOIN teams t ON t.id = a.team_id
      WHERE a.status = 'InProgress'
      ''');
    final list = [
      ...sessions.map((r) => _toActivity(r, false)),
      ...matches.map((r) => _toActivity(r, true)),
    ]..sort((a, b) => b.effectiveStart.compareTo(a.effectiveStart));
    return list;
  }

  /// Actividades programadas o en curso ordenadas por fecha de inicio (para la agenda y el inicio).
  Future<List<ActivityRow>> upcomingActivities({
    String? fromUtc,
    int limit = 50,
  }) async {
    final from =
        fromUtc ??
        DateTime.now()
            .toUtc()
            .subtract(const Duration(hours: 6))
            .toIso8601String();
    final sessions = await _db.rawQuery('''
      SELECT a.*, COALESCE(t.name, '') AS team_name
      FROM sessions a LEFT JOIN teams t ON t.id = a.team_id
      WHERE a.status IN ('Planned', 'InProgress')
      ORDER BY julianday(COALESCE(a.started_at, a.scheduled_start)) ASC
      ''');
    final matches = await _db.rawQuery('''
      SELECT a.*, COALESCE(t.name, '') AS team_name
      FROM matches a LEFT JOIN teams t ON t.id = a.team_id
      WHERE a.status IN ('Planned', 'InProgress')
      ORDER BY julianday(COALESCE(a.started_at, a.scheduled_start)) ASC
      ''');
    final list =
        [
            ...sessions.map((r) => _toActivity(r, false)),
            ...matches.map((r) => _toActivity(r, true)),
          ].where((a) {
            final end = a.endedAt ?? a.scheduledEnd;
            return a.isOpen || end.compareTo(from) >= 0;
          }).toList()
          ..sort((a, b) {
            // En curso primero, luego por hora de inicio programada.
            if (a.isOpen != b.isOpen) return a.isOpen ? -1 : 1;
            return a.scheduledStart.compareTo(b.scheduledStart);
          });
    return list.take(limit).toList();
  }

  /// Actividades iniciadas en un rango UTC (p. ej. el día local del dispositivo), abiertas y cerradas.
  Future<List<ActivityRow>> sessionsBetween(
    String fromUtc,
    String toUtc,
  ) async {
    final sessions = await _db.rawQuery(
      '''
      SELECT a.*, COALESCE(t.name, '') AS team_name
      FROM sessions a LEFT JOIN teams t ON t.id = a.team_id
      WHERE julianday(COALESCE(a.started_at, a.scheduled_start)) >= julianday(?) AND julianday(COALESCE(a.started_at, a.scheduled_start)) < julianday(?)
      ''',
      [fromUtc, toUtc],
    );
    final matches = await _db.rawQuery(
      '''
      SELECT a.*, COALESCE(t.name, '') AS team_name
      FROM matches a LEFT JOIN teams t ON t.id = a.team_id
      WHERE julianday(COALESCE(a.started_at, a.scheduled_start)) >= julianday(?) AND julianday(COALESCE(a.started_at, a.scheduled_start)) < julianday(?)
      ''',
      [fromUtc, toUtc],
    );
    final list = [
      ...sessions.map((r) => _toActivity(r, false)),
      ...matches.map((r) => _toActivity(r, true)),
    ]..sort((a, b) => b.effectiveStart.compareTo(a.effectiveStart));
    return list;
  }

  /// Actividades finalizadas recientes (historial para la agenda).
  Future<List<ActivityRow>> recentFinishedActivities({int limit = 20}) async {
    final sessions = await _db.rawQuery(
      '''
      SELECT a.*, COALESCE(t.name, '') AS team_name
      FROM sessions a LEFT JOIN teams t ON t.id = a.team_id
      WHERE a.status = 'Completed'
      ORDER BY julianday(COALESCE(a.ended_at, a.scheduled_start)) DESC LIMIT ?
      ''',
      [limit],
    );
    final matches = await _db.rawQuery(
      '''
      SELECT a.*, COALESCE(t.name, '') AS team_name
      FROM matches a LEFT JOIN teams t ON t.id = a.team_id
      WHERE a.status = 'Played'
      ORDER BY julianday(COALESCE(a.ended_at, a.scheduled_start)) DESC LIMIT ?
      ''',
      [limit],
    );
    final list =
        [
          ...sessions.map((r) => _toActivity(r, false)),
          ...matches.map((r) => _toActivity(r, true)),
        ]..sort((a, b) {
          final ea = a.endedAt ?? a.scheduledStart;
          final eb = b.endedAt ?? b.scheduledStart;
          return eb.compareTo(ea);
        });
    return list.take(limit).toList();
  }

  Future<void> upsertActivityFromApi(
    Map<String, dynamic> j, {
    required bool isMatch,
  }) => isMatch ? upsertMatch(j) : upsertSession(j);

  /// Jugadoras convocadas a una práctica o partido, con su nombre y número.
  Future<List<PlayerRow>> activityPlayers({
    String? sessionId,
    String? matchId,
  }) async {
    final rows = await _db.rawQuery(
      '''
      SELECT p.id, p.full_name, p.jersey_number
      FROM session_players sp JOIN players p ON p.id = sp.player_id
      WHERE (sp.session_id = ? OR sp.match_id = ?) AND sp.called_up = 1
      ORDER BY COALESCE(p.jersey_number, 999), p.full_name
      ''',
      [sessionId, matchId],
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

  Future<Map<String, AttendanceRow>> attendanceMap({
    String? sessionId,
    String? matchId,
  }) async {
    final rows = await _db.query(
      'attendance',
      where: 'session_id = ? OR match_id = ?',
      whereArgs: [sessionId, matchId],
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

  Future<List<ActionRow>> actions({String? sessionId, String? matchId}) async {
    final rows = await _db.query(
      'action_entries',
      where: 'session_id = ? OR match_id = ?',
      whereArgs: [sessionId, matchId],
      orderBy: 'client_created_at ASC',
    );
    return rows
        .map(
          (r) => ActionRow(
            id: r['id'] as String,
            sessionId: r['session_id'] as String?,
            matchId: r['match_id'] as String?,
            sessionPlanItemId: r['session_plan_item_id'] as String?,
            playerId: r['player_id'] as String,
            fundamental: r['fundamental'] as String,
            rating: r['rating'] as int,
            voidedAt: r['voided_at'] as String?,
          ),
        )
        .toList();
  }

  Future<Map<String, int>> effortMap({
    String? sessionId,
    String? matchId,
  }) async {
    final rows = await _db.query(
      'effort_entries',
      where: 'session_id = ? OR match_id = ?',
      whereArgs: [sessionId, matchId],
    );
    return {for (final r in rows) r['player_id'] as String: r['effort'] as int};
  }

  Future<Map<String, dynamic>?> effortRow({
    String? sessionId,
    String? matchId,
    required String playerId,
  }) async {
    final rows = await _db.query(
      'effort_entries',
      where: '(session_id = ? OR match_id = ?) AND player_id = ?',
      whereArgs: [sessionId, matchId, playerId],
      limit: 1,
    );
    return rows.isEmpty ? null : Map<String, dynamic>.from(rows.first);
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
      });
    }
    for (final raw in items) {
      final i = Map<String, dynamic>.from(raw as Map);
      await _db.insert('plan_template_items', {
        'id': i['id'],
        'plan_id': i['planId'],
        'kind': i['kind'] ?? 'Exercise',
        'drill_id': i['drillId'],
        'challenge_definition_id': i['challengeDefinitionId'],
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
          totalSeconds: items.fold(0, (s, i) => s + i.totalSeconds),
          itemCount: items.length,
          challengeCount: items.where((i) => i.isChallenge).length,
        ),
      );
    }
    return result;
  }

  Future<Map<String, int>> _attemptsByChallengeId() async {
    final rows = await _db.query('challenge_definitions');
    return {
      for (final r in rows) r['id'] as String: (r['attempts'] as int?) ?? 0,
    };
  }

  Future<List<PlanItem>> planTemplateItems(String planId) async {
    final rows = await _db.query(
      'plan_template_items',
      where: 'plan_id = ?',
      whereArgs: [planId],
      orderBy: 'sort_order ASC',
    );
    final attempts = await _attemptsByChallengeId();
    return rows
        .map(
          (r) => PlanItem(
            id: r['id'] as String,
            drillId: r['drill_id'] as String?,
            kind: (r['kind'] as String?) ?? 'Exercise',
            challengeDefinitionId: r['challenge_definition_id'] as String?,
            challengeAttempts: attempts[r['challenge_definition_id']],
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
    final oldIds = await _db.query(
      'session_plan_items',
      columns: ['id'],
      where: 'session_id = ?',
      whereArgs: [sessionId],
    );
    for (final r in oldIds) {
      await _db.delete(
        'session_plan_item_players',
        where: 'item_id = ?',
        whereArgs: [r['id']],
      );
    }
    await _db.delete(
      'session_plan_items',
      where: 'session_id = ?',
      whereArgs: [sessionId],
    );
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      final id = item.id ?? _uuid.v4();
      await _db.insert('session_plan_items', {
        'id': id,
        'session_id': sessionId,
        'kind': item.kind,
        'drill_id': item.drillId,
        'challenge_definition_id': item.challengeDefinitionId,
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
      for (final playerId in item.restrictedPlayerIds) {
        await _db.insert('session_plan_item_players', {
          'item_id': id,
          'player_id': playerId,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    }
  }

  Future<List<PlanItem>> sessionPlanItems(String sessionId) async {
    final rows = await _db.query(
      'session_plan_items',
      where: 'session_id = ?',
      whereArgs: [sessionId],
      orderBy: 'sort_order ASC',
    );
    final attempts = await _attemptsByChallengeId();
    final result = <PlanItem>[];
    for (final r in rows) {
      final id = r['id'] as String;
      final restricted = await _db.query(
        'session_plan_item_players',
        columns: ['player_id'],
        where: 'item_id = ?',
        whereArgs: [id],
      );
      result.add(
        PlanItem(
          id: id,
          drillId: r['drill_id'] as String?,
          kind: (r['kind'] as String?) ?? 'Exercise',
          challengeDefinitionId: r['challenge_definition_id'] as String?,
          challengeAttempts: attempts[r['challenge_definition_id']],
          restrictedPlayerIds: [
            for (final p in restricted) p['player_id'] as String,
          ],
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
      );
    }
    return result;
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

  // ------------------------------------------------------------------ Métodos auxiliares para compatibilidad con pantallas viejas

  /// Lista de sesiones/partidos abiertos (InProgress), ordenados por inicio (más recientes primero).
  Future<List<SessionRow>> openSessions() async {
    final activities = await openActivities();
    return activities
        .map(
          (a) => SessionRow(
            id: a.id,
            teamId: a.teamId,
            status: a.status,
            scheduledStart: a.scheduledStart,
            scheduledEnd: a.scheduledEnd,
            teamName: a.teamName,
            startedAt: a.startedAt,
            endedAt: a.endedAt,
            version: a.version,
          ),
        )
        .toList();
  }

  /// Occurrences (horario eliminado en Fase 8): devuelve lista vacía ya que no se usa.
  Future<List<OccurrenceRow>> teamOccurrences(
    String teamId, {
    int limit = 10,
    int horizonDays = 7,
  }) async => [];

  /// Verifica si hay sesión para una occurrence (siempre false, horario eliminado).
  Future<bool> hasSessionForOccurrence(String occurrenceId) async => false;

  /// Crea una sesión local para ahora (legacy: solo práctica, no partido).
  Future<String> startLocalSession({
    required String teamId,
    String? notes,
  }) async {
    return await startLocalActivity(
      teamId: teamId,
      isMatch: false,
      notes: notes,
    );
  }

  /// Inicia una sesión programada (legacy).
  Future<void> startLocalSessionNow(String sessionId) async {
    final activity = await activityById(sessionId, isMatch: false);
    if (activity != null) {
      await startLocalActivityNow(activity);
    }
  }

  /// Cierra una sesión (legacy).
  Future<void> closeLocalSession(String sessionId) async {
    final activity = await activityById(sessionId, isMatch: false);
    if (activity != null) {
      await closeLocalActivity(activity);
    }
  }

  /// Reabre una sesión (legacy).
  Future<void> reopenLocalSession(String sessionId) async {
    final activity = await activityById(sessionId, isMatch: false);
    if (activity != null) {
      await reopenLocalActivity(activity);
    }
  }

  /// Obtiene sesión por ID (legacy).
  Future<SessionRow?> sessionById(String id) async {
    final activity = await activityById(id, isMatch: false);
    if (activity == null) return null;
    return SessionRow(
      id: activity.id,
      teamId: activity.teamId,
      status: activity.status,
      scheduledStart: activity.scheduledStart,
      scheduledEnd: activity.scheduledEnd,
      teamName: activity.teamName,
      startedAt: activity.startedAt,
      endedAt: activity.endedAt,
      version: activity.version,
    );
  }

  /// Jugadoras convocadas a una sesión (legacy).
  Future<List<PlayerRow>> sessionPlayers(String sessionId) async {
    return await activityPlayers(sessionId: sessionId);
  }

  /// Verifica si hay un partido pendiente para hoy (para new_session_sheet).
  Future<bool> hasPendingMatchToday(String teamId) async {
    final from = DateTime.now()
        .toUtc()
        .subtract(const Duration(hours: 6))
        .toIso8601String();
    final to = DateTime.now()
        .toUtc()
        .add(const Duration(days: 1))
        .toIso8601String();
    final activities = await sessionsBetween(from, to);
    return activities.any((a) => a.isMatch && a.isPlanned);
  }
}
