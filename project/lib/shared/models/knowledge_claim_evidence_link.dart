/// Immutable provenance link from a research conclusion to a knowledge claim.
class KnowledgeClaimEvidenceLink {
  const KnowledgeClaimEvidenceLink({
    required this.id,
    required this.knowledgeNodeId,
    required this.evidenceId,
    required this.synthesisId,
    required this.conclusionId,
    required this.relation,
    required this.createdAt,
  });

  static const supports = 'supports';
  static const refutes = 'refutes';
  static const qualifies = 'qualifies';
  static const unresolved = 'unresolved';
  static const validRelations = {supports, refutes, qualifies, unresolved};

  final String id;
  final String knowledgeNodeId;
  final String evidenceId;
  final String synthesisId;
  final String conclusionId;
  final String relation;
  final DateTime createdAt;

  factory KnowledgeClaimEvidenceLink.fromMap(Map<String, Object?> map) {
    final relation = map['relation'] as String;
    if (!validRelations.contains(relation)) {
      throw const FormatException('Invalid claim-evidence relation.');
    }
    return KnowledgeClaimEvidenceLink(
      id: map['id'] as String,
      knowledgeNodeId: map['knowledge_node_id'] as String,
      evidenceId: map['evidence_id'] as String,
      synthesisId: map['synthesis_id'] as String,
      conclusionId: map['conclusion_id'] as String,
      relation: relation,
      createdAt: DateTime.parse(map['created_at'] as String).toUtc(),
    );
  }

  Map<String, Object?> toMap() => {
    'id': id,
    'knowledge_node_id': knowledgeNodeId,
    'evidence_id': evidenceId,
    'synthesis_id': synthesisId,
    'conclusion_id': conclusionId,
    'relation': relation,
    'created_at': createdAt.toUtc().toIso8601String(),
  };
}
