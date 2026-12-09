import 'package:flutter_test/flutter_test.dart';
import 'package:synapse/shared/models/knowledge_claim_hypothesis_link.dart';

void main() {
  test('KnowledgeClaimHypothesisLink round-trips evaluation provenance', () {
    final createdAt = DateTime.utc(2026, 12, 8, 13);
    final link = KnowledgeClaimHypothesisLink(
      id: 'hyp-link-1',
      knowledgeNodeId: 'claim-1',
      hypothesisId: 'hypothesis-1',
      synthesisId: 'synthesis-1',
      conclusionId: 'conclusion-1',
      relation: KnowledgeClaimHypothesisLink.evaluates,
      createdAt: createdAt,
    );

    final restored = KnowledgeClaimHypothesisLink.fromMap(link.toMap());

    expect(restored.knowledgeNodeId, 'claim-1');
    expect(restored.hypothesisId, 'hypothesis-1');
    expect(restored.synthesisId, 'synthesis-1');
    expect(restored.conclusionId, 'conclusion-1');
    expect(restored.relation, 'evaluates');
    expect(restored.createdAt, createdAt);
  });

  test('rejects an unsupported hypothesis relationship', () {
    expect(
      () => KnowledgeClaimHypothesisLink.fromMap({
        'id': 'hyp-link-1',
        'knowledge_node_id': 'claim-1',
        'hypothesis_id': 'hypothesis-1',
        'synthesis_id': 'synthesis-1',
        'conclusion_id': 'conclusion-1',
        'relation': 'proves',
        'created_at': DateTime.utc(2026).toIso8601String(),
      }),
      throwsFormatException,
    );
  });
}
