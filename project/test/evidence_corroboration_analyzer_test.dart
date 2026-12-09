import 'package:flutter_test/flutter_test.dart';
import 'package:synapse/features/research/domain/evidence_corroboration_analyzer.dart';
import 'package:synapse/features/research/domain/research_evidence.dart';

ResearchEvidence evidence({
  required String id,
  required String source,
  required String title,
}) {
  return ResearchEvidence(
    id: id,
    title: title,
    summary: 'Captured summary for $id',
    source: source,
    sourceType: 'article',
    retrievedAt: DateTime.utc(2026, 12, 8),
  );
}

void main() {
  const analyzer = EvidenceCorroborationAnalyzer();

  group('EvidenceCorroborationAnalyzer', () {
    test('normalizes tracking parameters for duplicate source detection', () {
      final report = analyzer.analyze([
        evidence(
          id: 'a',
          source: 'https://www.example.org/report?utm_source=newsletter',
          title: 'First report',
        ),
        evidence(
          id: 'b',
          source: 'https://example.org/report',
          title: 'A different title',
        ),
      ]);

      expect(report.duplicateGroups, hasLength(1));
      expect(report.duplicateGroups.single.evidenceIds, ['a', 'b']);
      expect(report.distinctReferenceCount, 1);
    });

    test('normalizes DOI references', () {
      final report = analyzer.analyze([
        evidence(
          id: 'a',
          source: 'doi:10.1234/ABC.56',
          title: 'Research article',
        ),
        evidence(
          id: 'b',
          source: 'https://doi.org/10.1234/abc.56',
          title: 'Research article',
        ),
      ]);

      expect(report.duplicateGroups, hasLength(1));
    });

    test('flags highly similar titles across different sources for review', () {
      final report = analyzer.analyze([
        evidence(
          id: 'a',
          source: 'https://publisher-one.example/story',
          title: 'Scientists discover new material for clean energy storage',
        ),
        evidence(
          id: 'b',
          source: 'https://publisher-two.example/news',
          title: 'Scientists discover new material for clean energy storage',
        ),
      ]);

      expect(report.possibleSyndications, hasLength(1));
      expect(report.possibleSyndications.single.titleSimilarity, 1);
    });

    test('does not call distinct references independent confirmations', () {
      final report = analyzer.analyze([
        evidence(
          id: 'a',
          source: 'https://one.example/article-a',
          title: 'First unrelated headline',
        ),
        evidence(
          id: 'b',
          source: 'https://two.example/article-b',
          title: 'Second unrelated headline',
        ),
      ]);

      expect(report.distinctReferenceCount, 2);
      expect(report.possibleSyndications, isEmpty);
    });

    test('reports missing source references instead of counting them', () {
      final report = analyzer.analyze([
        evidence(id: 'a', source: '', title: 'Untraceable source'),
      ]);

      expect(report.untraceableEvidenceIds, ['a']);
      expect(report.recordsWithUsableReferences, 0);
      expect(report.distinctReferenceCount, 0);
    });
  });
}
