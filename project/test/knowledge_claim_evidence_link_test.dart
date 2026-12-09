import 'package:flutter_test/flutter_test.dart';
import 'package:synapse/shared/models/knowledge_claim_evidence_link.dart';

void main() {
  group('KnowledgeClaimEvidenceLink', () {
    test('round-trips immutable provenance fields', () {
      final createdAt = DateTime.utc(2026, 12, 8, 12);
      final link = KnowledgeClaimEvidenceLink(
        id: 'link-1',
        knowledgeNodeId: 'claim-1',
        evidenceId: 'evidence-1',
        synthesisId: 'synthesis-1',
        conclusionId: 'conclusion-1',
        relation: KnowledgeClaimEvidenceLink.refutes,
        createdAt: createdAt,
      );

      final restored = KnowledgeClaimEvidenceLink.fromMap(link.toMap());

      expect(restored.id, link.id);
      expect(restored.knowledgeNodeId, link.knowledgeNodeId);
      expect(restored.evidenceId, link.evidenceId);
      expect(restored.synthesisId, link.synthesisId);
      expect(restored.conclusionId, link.conclusionId);
      expect(restored.relation, KnowledgeClaimEvidenceLink.refutes);
      expect(restored.createdAt, createdAt);
    });

    test('rejects unknown relationship semantics', () {
      expect(
        () => KnowledgeClaimEvidenceLink.fromMap({
          'id': 'link-1',
          'knowledge_node_id': 'claim-1',
          'evidence_id': 'evidence-1',
          'synthesis_id': 'synthesis-1',
          'conclusion_id': 'conclusion-1',
          'relation': 'proves',
          'created_at': DateTime.utc(2026).toIso8601String(),
        }),
        throwsFormatException,
      );
    });
  });
}
