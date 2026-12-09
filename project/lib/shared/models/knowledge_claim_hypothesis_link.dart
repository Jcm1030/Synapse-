/// Immutable trace from a knowledge claim to a hypothesis evaluated by a
/// particular synthesis conclusion.
class KnowledgeClaimHypothesisLink {
  const KnowledgeClaimHypothesisLink({
    required this.id,
    required this.knowledgeNodeId,
    required this.hypothesisId,
    required this.synthesisId,
    required this.conclusionId,
    required this.relation,
    required this.createdAt,
  });

  static const String evaluates = 'evaluates';
  final String id;
  final String knowledgeNodeId;
  final String hypothesisId;
  final String synthesisId;
  final String conclusionId;
  final String relation;
  final DateTime createdAt;

  factory KnowledgeClaimHypothesisLink.fromMap(Map<String, Object?> map) {
    if (map['relation'] != evaluates) {
      throw const FormatException('Invalid claim-hypothesis relation.');
    }
    return KnowledgeClaimHypothesisLink(
      id: map['id'] as String,
      knowledgeNodeId: map['knowledge_node_id'] as String,
      hypothesisId: map['hypothesis_id'] as String,
      synthesisId: map['synthesis_id'] as String,
      conclusionId: map['conclusion_id'] as String,
      relation: evaluates,
      createdAt: DateTime.parse(map['created_at'] as String).toUtc(),
    );
  }

  Map<String, Object?> toMap() => {
    'id': id,
    'knowledge_node_id': knowledgeNodeId,
    'hypothesis_id': hypothesisId,
    'synthesis_id': synthesisId,
    'conclusion_id': conclusionId,
    'relation': relation,
    'created_at': createdAt.toUtc().toIso8601String(),
  };
}
