import 'package:flutter_test/flutter_test.dart';
import 'package:synapse/shared/models/knowledge_claim_review.dart';

void main() {
  group('KnowledgeClaimReview', () {
    test('round trips immutable review decision and evidence references', () {
      final original = KnowledgeClaimReview(
        id: 'kcr_1',
        knowledgeNodeId: 'claim_1',
        previousStatus: KnowledgeClaimReview.proposed,
        newStatus: KnowledgeClaimReview.supported,
        rationale: 'A reviewed synthesis supports this claim.',
        reviewedBy: 'researcher',
        synthesisId: 'syn_1',
        evidenceIds: const ['evidence_a', 'evidence_b'],
        contradictionIds: const [],
        rulesVersion: 'claim-review-v1',
        createdAt: DateTime.utc(2026, 12, 8),
      );

      final restored = KnowledgeClaimReview.fromMap(original.toMap());

      expect(restored.id, original.id);
      expect(restored.knowledgeNodeId, original.knowledgeNodeId);
      expect(restored.previousStatus, KnowledgeClaimReview.proposed);
      expect(restored.newStatus, KnowledgeClaimReview.supported);
      expect(restored.reviewedBy, original.reviewedBy);
      expect(restored.synthesisId, original.synthesisId);
      expect(restored.evidenceIds, original.evidenceIds);
      expect(restored.rulesVersion, original.rulesVersion);
    });

    test('rejects unsupported status in persisted review', () {
      expect(
        () => KnowledgeClaimReview.fromMap({
          'review_id': 'kcr_bad',
          'knowledge_node_id': 'claim_1',
          'previous_status': 'unverified',
          'new_status': 'approved',
          'rationale': 'Invalid state',
          'reviewed_by': 'reviewer',
          'synthesis_id': null,
          'evidence_ids_json': '[]',
          'contradiction_ids_json': '[]',
          'rules_version': 'claim-review-v1',
          'created_at': '2026-12-08T00:00:00.000Z',
        }),
        throwsFormatException,
      );
    });

    test('rejects duplicate evidence references in persisted review', () {
      expect(
        () => KnowledgeClaimReview.fromMap({
          'review_id': 'kcr_duplicate',
          'knowledge_node_id': 'claim_1',
          'previous_status': 'proposed',
          'new_status': 'supported',
          'rationale': 'Duplicate references',
          'reviewed_by': 'reviewer',
          'synthesis_id': null,
          'evidence_ids_json': '["evidence_a","evidence_a"]',
          'contradiction_ids_json': '[]',
          'rules_version': 'claim-review-v1',
          'created_at': '2026-12-08T00:00:00.000Z',
        }),
        throwsFormatException,
      );
    });
  });
}
