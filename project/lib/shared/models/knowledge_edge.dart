/// A typed, confidence-qualified relationship between two knowledge nodes.
///
/// Edges describe recorded relationships, not proof that the relationship is
/// objectively true. Confidence is an explicit assessment from 0.0 to 1.0.
class KnowledgeEdge {
  const KnowledgeEdge({
    required this.id,
    required this.sourceNodeId,
    required this.targetNodeId,
    required this.relationType,
    required this.confidence,
    required this.createdAt,
  });

  final String id;
  final String sourceNodeId;
  final String targetNodeId;
  final String relationType;
  final double confidence;
  final DateTime createdAt;

  factory KnowledgeEdge.fromMap(Map<String, Object?> map) {
    final confidence = (map['confidence'] as num).toDouble();
    if (!confidence.isFinite || confidence < 0 || confidence > 1) {
      throw const FormatException('Invalid knowledge-edge confidence.');
    }
    return KnowledgeEdge(
      id: map['id'] as String,
      sourceNodeId: map['source_node_id'] as String,
      targetNodeId: map['target_node_id'] as String,
      relationType: map['relation_type'] as String,
      confidence: confidence,
      createdAt: DateTime.parse(map['created_at'] as String).toUtc(),
    );
  }

  Map<String, Object?> toMap() => {
    'id': id,
    'source_node_id': sourceNodeId,
    'target_node_id': targetNodeId,
    'relation_type': relationType,
    'confidence': confidence,
    'created_at': createdAt.toUtc().toIso8601String(),
  };
}
