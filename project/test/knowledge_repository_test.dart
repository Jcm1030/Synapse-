import 'package:flutter_test/flutter_test.dart';
import 'package:synapse/features/knowledge/data/knowledge_repository.dart';

void main() {
  group('KnowledgeRepository', () {
    test('rejects a blank title before accessing the database', () async {
      final repository = KnowledgeRepository();

      await expectLater(
        repository.create(title: '   '),
        throwsArgumentError,
      );
    });
  });

  group('SqfliteCount', () {
    test('reads the total count from a SQLite result row', () {
      expect(
        SqfliteCount.read([
          {'total': 7},
        ]),
        7,
      );
    });

    test('returns zero when the total field is null', () {
      expect(
        SqfliteCount.read([
          {'total': null},
        ]),
        0,
      );
    });
  });
}
