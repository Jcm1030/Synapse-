import 'dart:math';

import '../../../core/database/synapse_database.dart';
import '../../../shared/models/hypothesis_record.dart';

/// Persistence boundary for testable research hypotheses.
class HypothesisRepository {
  HypothesisRepository({SynapseDatabase? database})
      : _database = database ?? SynapseDatabase.instance;

  static const int maximumRecordsPerQuery = 500;
  final SynapseDatabase _database;

  Future<HypothesisRecord> create({
    String? id,
    String? experimentId,
    required String title,
    required String statement,
    String status = HypothesisRecord.statusProposed,
  }) async {
    final cleanTitle = title.trim();
    final cleanStatement = statement.trim();
    if (cleanTitle.isEmpty || cleanTitle.length > 512) {
      throw ArgumentError.value(title, 'title', 'Title must be 1–512 characters.');
    }
    if (cleanStatement.isEmpty || cleanStatement.length > 16000) {
      throw ArgumentError.value(
        statement,
        'statement',
        'Statement must be 1–16000 characters.',
      );
    }
    if (!HypothesisRecord.validStatuses.contains(status)) {
      throw ArgumentError.value(status, 'status', 'Unsupported hypothesis status.');
    }
    final cleanExperimentId = experimentId == null
        ? null
        : _requiredId(experimentId, 'experimentId');

    final now = DateTime.now().toUtc();
    final recordId = _resolveId(id, 'hyp', now);
    final record = HypothesisRecord(
      id: recordId,
      experimentId: cleanExperimentId,
      title: cleanTitle,
      statement: cleanStatement,
      status: status,
      createdAt: now,
      updatedAt: now,
    );

    final db = await _database.database;
    await db.transaction((txn) async {
      if (cleanExperimentId != null) {
        final exp = await txn.query(
          'experiments',
          columns: ['id'],
          where: 'id = ?',
          whereArgs: [cleanExperimentId],
          limit: 1,
        );
        if (exp.isEmpty) {
          throw StateError('Linked experiment does not exist: $cleanExperimentId');
        }
      }
      await txn.insert('hypotheses', record.toMap());
    });
    return record;
  }

  /// Inserts a hypothesis if its ID does not yet exist, or updates its status
  /// while preserving original title/statement/creation time.
  Future<HypothesisRecord> ensurePersisted({
    required String id,
    String? experimentId,
    required String title,
    required String statement,
    required String status,
  }) async {
    final cleanId = _requiredId(id, 'id');
    if (!HypothesisRecord.validStatuses.contains(status)) {
      throw ArgumentError.value(status, 'status', 'Unsupported hypothesis status.');
    }
    final existing = await getById(cleanId);
    if (existing == null) {
      return create(
        id: cleanId,
        experimentId: experimentId,
        title: title,
        statement: statement,
        status: status,
      );
    }
    if (existing.status == status) return existing;
    return updateStatus(cleanId, status);
  }

  Future<HypothesisRecord?> getById(String id) async {
    final clean = id.trim();
    if (clean.isEmpty) return null;
    final db = await _database.database;
    final rows = await db.query(
      'hypotheses',
      where: 'id = ?',
      whereArgs: [clean],
      limit: 1,
    );
    return rows.isEmpty ? null : HypothesisRecord.fromMap(rows.first);
  }

  Future<List<HypothesisRecord>> getForExperiment(
    String experimentId, {
    int limit = 100,
  }) async {
    final clean = experimentId.trim();
    if (clean.isEmpty) return const [];
    final db = await _database.database;
    final rows = await db.query(
      'hypotheses',
      where: 'experiment_id = ?',
      whereArgs: [clean],
      orderBy: 'updated_at DESC, id ASC',
      limit: limit.clamp(1, maximumRecordsPerQuery).toInt(),
    );
    return rows.map(HypothesisRecord.fromMap).toList(growable: false);
  }

  Future<List<HypothesisRecord>> getAll({
    String? status,
    int limit = 100,
  }) async {
    if (status != null && !HypothesisRecord.validStatuses.contains(status)) {
      throw ArgumentError.value(status, 'status', 'Unsupported hypothesis status.');
    }
    final db = await _database.database;
    final rows = await db.query(
      'hypotheses',
      where: status == null ? null : 'status = ?',
      whereArgs: status == null ? null : [status],
      orderBy: 'updated_at DESC, id ASC',
      limit: limit.clamp(1, maximumRecordsPerQuery).toInt(),
    );
    return rows.map(HypothesisRecord.fromMap).toList(growable: false);
  }

  Future<HypothesisRecord> updateStatus(String id, String status) async {
    final cleanId = _requiredId(id, 'id');
    if (!HypothesisRecord.validStatuses.contains(status)) {
      throw ArgumentError.value(status, 'status', 'Unsupported hypothesis status.');
    }
    final db = await _database.database;
    final changed = await db.update(
      'hypotheses',
      {
        'status': status,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [cleanId],
    );
    if (changed == 0) {
      throw StateError('Hypothesis not found: $cleanId');
    }
    final updated = await getById(cleanId);
    if (updated == null) {
      throw StateError('Hypothesis disappeared after update: $cleanId');
    }
    return updated;
  }

  Future<int> count({String? status}) async {
    if (status != null && !HypothesisRecord.validStatuses.contains(status)) {
      throw ArgumentError.value(status, 'status', 'Unsupported hypothesis status.');
    }
    final db = await _database.database;
    final rows = await db.rawQuery(
      status == null
          ? 'SELECT COUNT(*) AS total FROM hypotheses'
          : 'SELECT COUNT(*) AS total FROM hypotheses WHERE status = ?',
      status == null ? null : [status],
    );
    return (rows.first['total'] as int?) ?? 0;
  }

  String _resolveId(String? supplied, String prefix, DateTime now) {
    if (supplied == null) {
      return '${prefix}_${now.microsecondsSinceEpoch}_'
          '${Random.secure().nextInt(1 << 32).toRadixString(16)}';
    }
    return _requiredId(supplied, 'id');
  }

  String _requiredId(String value, String field) {
    final clean = value.trim();
    if (clean.isEmpty || clean.length > 128) {
      throw ArgumentError.value(value, field);
    }
    return clean;
  }
}
