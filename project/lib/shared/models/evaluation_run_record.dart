import 'dart:convert';

/// Persistent record of one Stage 10 benchmark/calibration evaluation run.
class EvaluationRunRecord {
  const EvaluationRunRecord({
    required this.id,
    required this.suiteName,
    required this.runtimeId,
    required this.totalCases,
    required this.passedCases,
    required this.calibrationScore,
    required this.detailsJson,
    required this.createdAt,
  });

  final String id;
  final String suiteName;
  final String runtimeId;
  final int totalCases;
  final int passedCases;
  final double calibrationScore;
  final String detailsJson;
  final DateTime createdAt;

  double get passRate => totalCases == 0 ? 0.0 : passedCases / totalCases;

  Map<String, Object?> get details {
    final decoded = jsonDecode(detailsJson);
    if (decoded is! Map) {
      throw const FormatException('Evaluation details must be a JSON object.');
    }
    return Map<String, Object?>.from(decoded);
  }

  factory EvaluationRunRecord.fromMap(Map<String, Object?> map) {
    final score = (map['calibration_score'] as num).toDouble();
    final total = map['total_cases'] as int;
    final passed = map['passed_cases'] as int;
    if (!score.isFinite || score < 0 || score > 1 || total < 0 || passed < 0) {
      throw const FormatException('Invalid evaluation run metrics.');
    }
    return EvaluationRunRecord(
      id: map['id'] as String,
      suiteName: map['suite_name'] as String,
      runtimeId: map['runtime_id'] as String,
      totalCases: total,
      passedCases: passed,
      calibrationScore: score,
      detailsJson: map['details_json'] as String,
      createdAt: DateTime.parse(map['created_at'] as String).toUtc(),
    );
  }

  Map<String, Object?> toMap() => {
    'id': id,
    'suite_name': suiteName,
    'runtime_id': runtimeId,
    'total_cases': totalCases,
    'passed_cases': passedCases,
    'calibration_score': calibrationScore,
    'details_json': detailsJson,
    'created_at': createdAt.toUtc().toIso8601String(),
  };
}
