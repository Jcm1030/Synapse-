import 'dart:convert';

/// Immutable, reproducible record of a research synthesis and its inputs.
class ResearchSynthesisRecord {
  const ResearchSynthesisRecord({
    required this.id,
    required this.sessionId,
    required this.methodVersion,
    required this.synthesisJson,
    required this.inputSnapshotJson,
    required this.createdAt,
    this.checkpointId,
    this.knowledgeNodeId,
    this.supersedesId,
  });

  final String id;
  final String sessionId;
  final String? checkpointId;
  final String? knowledgeNodeId;
  final String? supersedesId;
  final String methodVersion;
  final String synthesisJson;
  final String inputSnapshotJson;
  final DateTime createdAt;

  Map<String, Object?> get synthesis => _decodeObject(synthesisJson);
  Map<String, Object?> get inputSnapshot => _decodeObject(inputSnapshotJson);

  factory ResearchSynthesisRecord.fromMap(Map<String, Object?> map) {
    final record = ResearchSynthesisRecord(
      id: map['synthesis_id'] as String,
      sessionId: map['session_id'] as String,
      checkpointId: map['checkpoint_id'] as String?,
      knowledgeNodeId: map['knowledge_node_id'] as String?,
      supersedesId: map['supersedes_id'] as String?,
      methodVersion: map['method_version'] as String,
      synthesisJson: map['synthesis_json'] as String,
      inputSnapshotJson: map['input_snapshot_json'] as String,
      createdAt: DateTime.parse(map['created_at'] as String).toUtc(),
    );
    // Reject corrupted persisted JSON when loading the record.
    record.synthesis;
    record.inputSnapshot;
    return record;
  }

  Map<String, Object?> toMap() => {
    'synthesis_id': id,
    'session_id': sessionId,
    'checkpoint_id': checkpointId,
    'knowledge_node_id': knowledgeNodeId,
    'supersedes_id': supersedesId,
    'method_version': methodVersion,
    'synthesis_json': synthesisJson,
    'input_snapshot_json': inputSnapshotJson,
    'created_at': createdAt.toUtc().toIso8601String(),
  };

  static Map<String, Object?> _decodeObject(String serialized) {
    final decoded = jsonDecode(serialized);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Synthesis snapshot must be a JSON object.');
    }
    return Map<String, Object?>.from(decoded);
  }
}
