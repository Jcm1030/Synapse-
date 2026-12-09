import 'package:flutter_test/flutter_test.dart';
import 'package:synapse/shared/models/evidence_contradiction.dart';

void main() {
  group('EvidenceContradiction', () {
    test('round trips both source identities and review state', () {
      final original = EvidenceContradiction(
        id: 'ec_1',
        firstEvidenceId: 'evidence_a',
        secondEvidenceId: 'evidence_b',
        knowledgeNodeId: 'claim_1',
        description: 'The sources report incompatible outcomes.',
        status: EvidenceContradiction.contested,
        createdAt: DateTime.utc(2026, 12, 8),
        reviewedAt: DateTime.utc(2026, 12, 9),
        resolutionNote: 'Further replication is required.',
      );

      final restored = EvidenceContradiction.fromMap(
        original.toMap(),
      );

      expect(restored.id, original.id);
      expect(restored.firstEvidenceId, original.firstEvidenceId);
      expect(restored.secondEvidenceId, original.secondEvidenceId);
      expect(restored.knowledgeNodeId, original.knowledgeNodeId);
      expect(restored.status, EvidenceContradiction.contested);
      expect(restored.resolutionNote, original.resolutionNote);
    });

    test('rejects unknown status from stored data', () {
      expect(
        () => EvidenceContradiction.fromMap({
          'id': 'ec_2',
          'first_evidence_id': 'a',
          'second_evidence_id': 'b',
          'knowledge_node_id': null,
          'description': 'Conflict',
          'status': 'approved',
          'created_at': '2026-12-08T00:00:00.000Z',
          'reviewed_at': null,
          'resolution_note': null,
        }),
        throwsFormatException,
      );
    });
  });
}
