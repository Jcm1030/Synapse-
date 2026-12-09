import 'dart:convert';

import '../../../core/database/synapse_database.dart';
import '../../../shared/models/research_checkpoint_record.dart';

/// Validates and persists Python research checkpoint envelopes in SQLite.
class ResearchCheckpointRepository {
  ResearchCheckpointRepository({SynapseDatabase? database})
      : _database = database ?? SynapseDatabase.instance;

  static const int schemaVersion = 1;
  static const int maximumCheckpointBytes = 1048576;
  static const Set<String> _phases = {
    'question_generation',
    'hypothesis_generation',
    'evidence_assessment',
    'completed',
  };

  final SynapseDatabase _database;

  /// Stores a complete Python checkpoint JSON envelope.
  ///
  /// Re-saving an existing ID is allowed only for the same request and only
  /// when its updated_at timestamp does not move backwards.
  Future<ResearchCheckpointRecord> save(String checkpointJson) async {
    final record = _decodeAndValidate(checkpointJson);
    final db = await _database.database;

    await db.transaction((txn) async {
      final existing = await txn.query(
        'research_checkpoints',
        where: 'checkpoint_id = ?',
        whereArgs: [record.checkpointId],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        final previous = ResearchCheckpointRecord.fromMap(existing.first);
        if (previous.requestId != record.requestId) {
          throw StateError('Checkpoint ID is already assigned to another request.');
        }
        if (record.updatedAt.isBefore(previous.updatedAt)) {
          throw StateError('A checkpoint cannot overwrite newer saved progress.');
        }
        await txn.update(
          'research_checkpoints',
          record.toMap(),
          where: 'checkpoint_id = ?',
          whereArgs: [record.checkpointId],
        );
      } else {
        await txn.insert('research_checkpoints', record.toMap());
      }
    });
    return record;
  }

  Future<ResearchCheckpointRecord?> getById(String checkpointId) async {
    final db = await _database.database;
    final rows = await db.query(
      'research_checkpoints',
      where: 'checkpoint_id = ?',
      whereArgs: [checkpointId],
      limit: 1,
    );
    return rows.isEmpty ? null : ResearchCheckpointRecord.fromMap(rows.first);
  }

  Future<List<ResearchCheckpointRecord>> getByRequestId(
    String requestId, {
    int limit = 20,
  }) async {
    final db = await _database.database;
    final rows = await db.query(
      'research_checkpoints',
      where: 'request_id = ?',
      whereArgs: [requestId],
      orderBy: 'updated_at DESC',
      limit: limit.clamp(1, 100).toInt(),
    );
    return rows.map(ResearchCheckpointRecord.fromMap).toList();
  }

  Future<bool> delete(String checkpointId) async {
    final db = await _database.database;
    final deleted = await db.delete(
      'research_checkpoints',
      where: 'checkpoint_id = ?',
      whereArgs: [checkpointId],
    );
    return deleted > 0;
  }

  ResearchCheckpointRecord _decodeAndValidate(String serialized) {
    if (utf8.encode(serialized).length > maximumCheckpointBytes) {
      throw ArgumentError.value(
        serialized.length,
        'checkpointJson',
        'Checkpoint exceeds the 1 MiB limit.',
      );
    }

    final decoded = jsonDecode(serialized);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Checkpoint must be a JSON object.');
    }
    const required = {
      'schema_version',
      'checkpoint_id',
      'request_id',
      'phase',
      'next_question_index',
      'steps_used',
      'created_at',
      'updated_at',
      'state',
    };
    if (decoded.keys.toSet().difference(required).isNotEmpty ||
        required.difference(decoded.keys.toSet()).isNotEmpty) {
      throw const FormatException('Checkpoint has missing or unknown fields.');
    }

    final version = decoded['schema_version'];
    if (version is! int || version != schemaVersion) {
      throw const FormatException('Unsupported checkpoint schema version.');
    }
    String requiredString(String key, {int maxLength = 256}) {
      final value = decoded[key];
      if (value is! String || value.trim().isEmpty || value.length > maxLength) {
        throw FormatException('Invalid checkpoint field: $key.');
      }
      return value;
    }

    final checkpointId = requiredString('checkpoint_id');
    final requestId = requiredString('request_id');
    final phase = requiredString('phase', maxLength: 64);
    if (!_phases.contains(phase)) {
      throw const FormatException('Unknown checkpoint phase.');
    }
    for (final key in ['next_question_index', 'steps_used']) {
      final value = decoded[key];
      if (value is! int || value < 0) {
        throw FormatException('Invalid checkpoint counter: $key.');
      }
    }

    final createdAt = DateTime.tryParse(requiredString('created_at'));
    final updatedAt = DateTime.tryParse(requiredString('updated_at'));
    if (createdAt == null || updatedAt == null ||
        updatedAt.isBefore(createdAt)) {
      throw const FormatException('Invalid checkpoint timestamps.');
    }
    final state = decoded['state'];
    if (state is! Map<String, dynamic>) {
      throw const FormatException('Checkpoint state must be a JSON object.');
    }
    if (phase == 'completed' && state['complete'] != true) {
      throw const FormatException('Completed checkpoint must set complete=true.');
    }

    return ResearchCheckpointRecord(
      checkpointId: checkpointId,
      requestId: requestId,
      phase: phase,
      schemaVersion: version,
      createdAt: createdAt.toUtc(),
      updatedAt: updatedAt.toUtc(),
      checkpointJson: serialized,
    );
  }
}