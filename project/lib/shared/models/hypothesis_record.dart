/// Persistent hypothesis record stored in SQLite (`hypotheses` table).
///
/// Hypotheses are testable explanations, not verified claims in the
/// knowledge graph.
class HypothesisRecord {
  const HypothesisRecord({
    required this.id,
    this.experimentId,
    required this.title,
    required this.statement,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
  });

  static const String statusProposed = 'proposed';
  static const String statusUnderTest = 'under_test';
  static const String statusSupported = 'supported';
  static const String statusContradicted = 'contradicted';
  static const String statusInconclusive = 'inconclusive';
  static const String statusRetired = 'retired';

  static const Set<String> validStatuses = {
    statusProposed,
    statusUnderTest,
    statusSupported,
    statusContradicted,
    statusInconclusive,
    statusRetired,
  };

  final String id;
  final String? experimentId;
  final String title;
  final String statement;
  final String status;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory HypothesisRecord.fromMap(Map<String, Object?> map) {
    final status = map['status'] as String;
    if (!validStatuses.contains(status)) {
      throw FormatException('Unsupported hypothesis status: $status');
    }
    return HypothesisRecord(
      id: map['id'] as String,
      experimentId: map['experiment_id'] as String?,
      title: map['title'] as String,
      statement: map['statement'] as String,
      status: status,
      createdAt: DateTime.parse(map['created_at'] as String).toUtc(),
      updatedAt: DateTime.parse(map['updated_at'] as String).toUtc(),
    );
  }

  Map<String, Object?> toMap() => {
    'id': id,
    'experiment_id': experimentId,
    'title': title,
    'statement': statement,
    'status': status,
    'created_at': createdAt.toUtc().toIso8601String(),
    'updated_at': updatedAt.toUtc().toIso8601String(),
  };
}
