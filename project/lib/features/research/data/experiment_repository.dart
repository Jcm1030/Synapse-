import 'dart:math';

import '../../../core/database/synapse_database.dart';
import '../../../shared/models/experiment_record.dart';

/// Persistence boundary for SYNAPSE research experiments.
class ExperimentRepository {
  ExperimentRepository({SynapseDatabase? database})
      : _database = database ?? SynapseDatabase.instance;

  static const int maximumRecordsPerQuery = 500;
  final SynapseDatabase _database;

  Future<ExperimentRecord> create({
    String? id,
    required String title,
    String researchQuestion = '',
    String protocol = '',
    String status = ExperimentRecord.statusPlanned,
  }) async {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty || cleanTitle.length > 512) {
      throw ArgumentError.value(title, 'title', 'Title must be 1–512 characters.');
    }
    final cleanQuestion = researchQuestion.trim();
    if (cleanQuestion.length > 8000) {
      throw ArgumentError.value(
        researchQuestion,
        'researchQuestion',
        'Research question exceeds 8000 characters.',
      );
    }
    final cleanProtocol = protocol.trim();
    if (cleanProtocol.length > 32000) {
      throw ArgumentError.value(
        protocol,
        'protocol',
        'Protocol exceeds 32000 characters.',
      );
    }
    if (!ExperimentRecord.validStatuses.contains(status)) {
      throw ArgumentError.value(status, 'status', 'Unsupported experiment status.');
    }

    final now = DateTime.now().toUtc();
    final recordId = _resolveId(id, 'exp', now);
    final record = ExperimentRecord(
      id: recordId,
      title: cleanTitle,
      researchQuestion: cleanQuestion,
      protocol: cleanProtocol,
      status: status,
      createdAt: now,
      updatedAt: now,
    );

    final db = await _database.database;
    await db.insert('experiments', record.toMap());
    return record;
  }

  Future<ExperimentRecord?> getById(String id) async {
    final clean = id.trim();
    if (clean.isEmpty) return null;
    final db = await _database.database;
    final rows = await db.query(
      'experiments',
      where: 'id = ?',
      whereArgs: [clean],
      limit: 1,
    );
    return rows.isEmpty ? null : ExperimentRecord.fromMap(rows.first);
  }

  Future<List<ExperimentRecord>> getAll({
    String? status,
    int limit = 100,
  }) async {
    if (status != null && !ExperimentRecord.validStatuses.contains(status)) {
      throw ArgumentError.value(status, 'status', 'Unsupported experiment status.');
    }
    final db = await _database.database;
    final rows = await db.query(
      'experiments',
      where: status == null ? null : 'status = ?',
      whereArgs: status == null ? null : [status],
      orderBy: 'updated_at DESC, id ASC',
      limit: limit.clamp(1, maximumRecordsPerQuery).toInt(),
    );
    return rows.map(ExperimentRecord.fromMap).toList(growable: false);
  }

  Future<ExperimentRecord> updateStatus(String id, String status) async {
    final cleanId = _requiredId(id, 'id');
    if (!ExperimentRecord.validStatuses.contains(status)) {
      throw ArgumentError.value(status, 'status', 'Unsupported experiment status.');
    }
    final db = await _database.database;
    final changed = await db.update(
      'experiments',
      {
        'status': status,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [cleanId],
    );
    if (changed == 0) {
      throw StateError('Experiment not found: $cleanId');
    }
    final updated = await getById(cleanId);
    if (updated == null) {
      throw StateError('Experiment disappeared after update: $cleanId');
    }
    return updated;
  }

  Future<int> count({String? status}) async {
    if (status != null && !ExperimentRecord.validStatuses.contains(status)) {
      throw ArgumentError.value(status, 'status', 'Unsupported experiment status.');
    }
    final db = await _database.database;
    final rows = await db.rawQuery(
      status == null
          ? 'SELECT COUNT(*) AS total FROM experiments'
          : 'SELECT COUNT(*) AS total FROM experiments WHERE status = ?',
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
