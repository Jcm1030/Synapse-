/// A validated checkpoint envelope stored by the Dart/SQLite host.
class ResearchCheckpointRecord {
  const ResearchCheckpointRecord({
    required this.checkpointId,
    required this.requestId,
    required this.phase,
    required this.schemaVersion,
    required this.createdAt,
    required this.updatedAt,
    required this.checkpointJson,
  });

  final String checkpointId;
  final String requestId;
  final String phase;
  final int schemaVersion;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String checkpointJson;

  factory ResearchCheckpointRecord.fromMap(Map<String, Object?> map) {
    return ResearchCheckpointRecord(
      checkpointId: map['checkpoint_id'] as String,
      requestId: map['request_id'] as String,
      phase: map['phase'] as String,
      schemaVersion: map['schema_version'] as int,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      checkpointJson: map['checkpoint_json'] as String,
    );
  }

  Map<String, Object?> toMap() => {
        'checkpoint_id': checkpointId,
        'request_id': requestId,
        'phase': phase,
        'schema_version': schemaVersion,
        'created_at': createdAt.toUtc().toIso8601String(),
        'updated_at': updatedAt.toUtc().toIso8601String(),
        'checkpoint_json': checkpointJson,
      };
}
