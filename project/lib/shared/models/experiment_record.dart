/// Persistent experiment record stored in SQLite (`experiments` table).
class ExperimentRecord {
  const ExperimentRecord({
    required this.id,
    required this.title,
    required this.researchQuestion,
    required this.protocol,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
  });

  static const String statusPlanned = 'planned';
  static const String statusActive = 'active';
  static const String statusCompleted = 'completed';
  static const String statusCancelled = 'cancelled';
  static const String statusArchived = 'archived';

  static const Set<String> validStatuses = {
    statusPlanned,
    statusActive,
    statusCompleted,
    statusCancelled,
    statusArchived,
  };

  final String id;
  final String title;
  final String researchQuestion;
  final String protocol;
  final String status;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory ExperimentRecord.fromMap(Map<String, Object?> map) {
    final status = map['status'] as String;
    if (!validStatuses.contains(status)) {
      throw FormatException('Unsupported experiment status: $status');
    }
    return ExperimentRecord(
      id: map['id'] as String,
      title: map['title'] as String,
      researchQuestion: map['research_question'] as String,
      protocol: map['protocol'] as String,
      status: status,
      createdAt: DateTime.parse(map['created_at'] as String).toUtc(),
      updatedAt: DateTime.parse(map['updated_at'] as String).toUtc(),
    );
  }

  Map<String, Object?> toMap() => {
    'id': id,
    'title': title,
    'research_question': researchQuestion,
    'protocol': protocol,
    'status': status,
    'created_at': createdAt.toUtc().toIso8601String(),
    'updated_at': updatedAt.toUtc().toIso8601String(),
  };
}
