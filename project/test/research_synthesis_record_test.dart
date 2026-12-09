import 'package:flutter_test/flutter_test.dart';
import 'package:synapse/shared/models/research_synthesis_record.dart';

void main() {
  group('ResearchSynthesisRecord', () {
    test('round-trips immutable synthesis and input snapshots', () {
      final createdAt = DateTime.utc(2026, 12, 8, 10);
      final record = ResearchSynthesisRecord(
        id: 'syn_1',
        sessionId: 'request_1',
        checkpointId: 'checkpoint_1',
        knowledgeNodeId: 'claim_1',
        methodVersion: 'synthesis-v1',
        synthesisJson: '{"schema_version":1,"status":"partial"}',
        inputSnapshotJson:
            '{"snapshot_schema_version":1,"evidence":[{"id":"e1"}]}',
        createdAt: createdAt,
      );

      final restored = ResearchSynthesisRecord.fromMap(record.toMap());

      expect(restored.id, record.id);
      expect(restored.sessionId, record.sessionId);
      expect(restored.checkpointId, record.checkpointId);
      expect(restored.knowledgeNodeId, record.knowledgeNodeId);
      expect(restored.methodVersion, record.methodVersion);
      expect(restored.synthesis['status'], 'partial');
      expect(restored.inputSnapshot['snapshot_schema_version'], 1);
      expect(restored.createdAt, createdAt);
    });

    test('rejects a non-object persisted snapshot', () {
      final record = ResearchSynthesisRecord(
        id: 'syn_2',
        sessionId: 'request_1',
        methodVersion: 'synthesis-v1',
        synthesisJson: '[]',
        inputSnapshotJson: '{}',
        createdAt: DateTime.utc(2026, 12, 8),
      );

      expect(
        () => ResearchSynthesisRecord.fromMap(record.toMap()),
        throwsFormatException,
      );
    });
  });
}
