import 'package:flutter_test/flutter_test.dart';
import 'package:synapse/shared/models/knowledge_node.dart';

void main() {
  group('KnowledgeNode', () {
    test('serializes to a map and restores the same values', () {
      final createdAt = DateTime.utc(2026, 12, 8, 1, 0);
      final updatedAt = DateTime.utc(2026, 12, 8, 1, 15);
      final node = KnowledgeNode(
        id: 'kn_test_1',
        title: 'Autonomous Research',
        content: 'A research concept.',
        nodeType: 'concept',
        verificationStatus: 'unverified',
        createdAt: createdAt,
        updatedAt: updatedAt,
      );

      final map = node.toMap();

      expect(
        map.keys.toSet(),
        {
          'id',
          'title',
          'content',
          'node_type',
          'verification_status',
          'created_at',
          'updated_at',
        },
      );
      expect(map['created_at'], createdAt.toIso8601String());
      expect(map['updated_at'], updatedAt.toIso8601String());

      final restored = KnowledgeNode.fromMap(map);

      expect(restored.id, node.id);
      expect(restored.title, node.title);
      expect(restored.content, node.content);
      expect(restored.nodeType, node.nodeType);
      expect(restored.verificationStatus, node.verificationStatus);
      expect(restored.createdAt, createdAt);
      expect(restored.updatedAt, updatedAt);
    });
  });
}
