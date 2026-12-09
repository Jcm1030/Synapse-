import 'package:flutter_test/flutter_test.dart';
import 'package:synapse/shared/models/research_reproducibility_review.dart';

void main() {
  group('ResearchReproducibilityReview', () {
    test('round-trips immutable comparison result', () {
      final review = ResearchReproducibilityReview(
        id: 'rrv_1',
        synthesisId: 'syn_1',
        sessionId: 'session_1',
        methodVersion: 'reproducibility-compare-v1',
        outcome: 'changed',
        comparisonJson: '{"changed_assessment_ids":["e1"]}',
        createdAt: DateTime.utc(2026, 12, 8),
      );

      final restored = ResearchReproducibilityReview.fromMap(review.toMap());

      expect(restored.id, review.id);
      expect(restored.synthesisId, review.synthesisId);
      expect(restored.sessionId, review.sessionId);
      expect(restored.outcome, 'changed');
      expect(restored.comparison['changed_assessment_ids'], ['e1']);
    });

    test('rejects unknown outcome', () {
      final review = ResearchReproducibilityReview(
        id: 'rrv_2',
        synthesisId: 'syn_1',
        sessionId: 'session_1',
        methodVersion: 'reproducibility-compare-v1',
        outcome: 'proven',
        comparisonJson: '{}',
        createdAt: DateTime.utc(2026, 12, 8),
      );

      expect(
        () => ResearchReproducibilityReview.fromMap(review.toMap()),
        throwsFormatException,
      );
    });

    test('rejects a non-object comparison payload', () {
      final review = ResearchReproducibilityReview(
        id: 'rrv_3',
        synthesisId: 'syn_1',
        sessionId: 'session_1',
        methodVersion: 'reproducibility-compare-v1',
        outcome: 'inconclusive',
        comparisonJson: '[]',
        createdAt: DateTime.utc(2026, 12, 8),
      );

      expect(
        () => ResearchReproducibilityReview.fromMap(review.toMap()),
        throwsFormatException,
      );
    });
  });
}
