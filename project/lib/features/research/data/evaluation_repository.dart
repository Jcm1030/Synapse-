import 'dart:convert';
import 'dart:math';

import '../../../core/database/synapse_database.dart';
import '../../../shared/models/evaluation_run_record.dart';

/// Persists longitudinal Stage 10 evaluation runs for regression tracking.
class EvaluationRepository {
  EvaluationRepository({SynapseDatabase? database})
      : _database = database ?? SynapseDatabase.instance;

  final SynapseDatabase _database;

  Future<EvaluationRunRecord> save({
    required String suiteName,
    required String runtimeId,
    required int totalCases,
    required int passedCases,
    required double calibrationScore,
    required Map<String, Object?> details,
  }) async {
    final cleanSuite = suiteName.trim();
    final cleanRuntime = runtimeId.trim();
    if (cleanSuite.isEmpty || cleanRuntime.isEmpty) {
      throw ArgumentError('suiteName and runtimeId are required.');
    }
    if (totalCases < 0 || passedCases < 0 || passedCases > totalCases) {
      throw ArgumentError('Invalid passedCases/totalCases counts.');
    }
    if (!calibrationScore.isFinite ||
        calibrationScore < 0 ||
        calibrationScore > 1) {
      throw ArgumentError.value(
        calibrationScore,
        'calibrationScore',
        'Must be between 0 and 1.',
      );
    }

    final now = DateTime.now().toUtc();
    final id = 'eval_${now.microsecondsSinceEpoch}_'
        '${Random.secure().nextInt(1 << 32).toRadixString(16)}';
    final record = EvaluationRunRecord(
      id: id,
      suiteName: cleanSuite,
      runtimeId: cleanRuntime,
      totalCases: totalCases,
      passedCases: passedCases,
      calibrationScore: calibrationScore,
      detailsJson: jsonEncode(details),
      createdAt: now,
    );

    final db = await _database.database;
    await db.insert('evaluation_runs', record.toMap());
    return record;
  }

  Future<List<EvaluationRunRecord>> getRecent({
    String? suiteName,
    int limit = 50,
  }) async {
    final db = await _database.database;
    final rows = await db.query(
      'evaluation_runs',
      where: suiteName == null ? null : 'suite_name = ?',
      whereArgs: suiteName == null ? null : [suiteName.trim()],
      orderBy: 'created_at DESC, id ASC',
      limit: limit.clamp(1, 200).toInt(),
    );
    return rows.map(EvaluationRunRecord.fromMap).toList(growable: false);
  }
}
