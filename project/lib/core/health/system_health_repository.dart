import 'dart:convert';

import '../database/synapse_database.dart';

/// Persistent incident history for SYNAPSE's self-healing subsystem.
class SystemHealthRepository {
  SystemHealthRepository({SynapseDatabase? database})
    : _database = database ?? SynapseDatabase.instance;

  final SynapseDatabase _database;

  Future<void> recordIncident({
    required String id,
    required String componentId,
    required String severity,
    required String code,
    required String message,
    Map<String, Object?> details = const {},
  }) async {
    final db = await _database.database;
    final now = DateTime.now().toUtc().toIso8601String();
    await db.insert('system_incidents', {
      'id': id,
      'component_id': componentId,
      'severity': severity,
      'code': code,
      'message': message,
      'details_json': jsonEncode(details),
      'occurred_at': now,
      'recovery_attempts': 0,
      'recovery_status': 'not_attempted',
      'resolved_at': null,
    });
  }

  Future<void> updateRecovery({
    required String id,
    required int attempts,
    required String status,
    bool resolved = false,
  }) async {
    final db = await _database.database;
    await db.update(
      'system_incidents',
      {
        'recovery_attempts': attempts,
        'recovery_status': status,
        'resolved_at': resolved
            ? DateTime.now().toUtc().toIso8601String()
            : null,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<List<Map<String, Object?>>> recentIncidents({int limit = 100}) async {
    final db = await _database.database;
    return db.query(
      'system_incidents',
      orderBy: 'occurred_at DESC',
      limit: limit.clamp(1, 500),
    );
  }
}
