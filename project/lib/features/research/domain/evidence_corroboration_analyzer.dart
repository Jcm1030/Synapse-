import 'research_evidence.dart';

class DuplicateEvidenceGroup {
  const DuplicateEvidenceGroup({
    required this.canonicalReference,
    required this.evidenceIds,
  });
  final String canonicalReference;
  final List<String> evidenceIds;
}

/// A similarity flag for human review, not proof of syndication.
class PossibleSyndication {
  const PossibleSyndication({
    required this.firstEvidenceId,
    required this.secondEvidenceId,
    required this.titleSimilarity,
  });
  final String firstEvidenceId;
  final String secondEvidenceId;
  final double titleSimilarity;
}

/// Conservative source-overlap report. Distinct references are not proof
/// that the underlying research or reporting is independent.
class EvidenceCorroborationReport {
  const EvidenceCorroborationReport({
    required this.inputRecordCount,
    required this.recordsWithUsableReferences,
    required this.duplicateGroups,
    required this.possibleSyndications,
    required this.untraceableEvidenceIds,
  });

  final int inputRecordCount;
  final int recordsWithUsableReferences;
  final List<DuplicateEvidenceGroup> duplicateGroups;
  final List<PossibleSyndication> possibleSyndications;
  final List<String> untraceableEvidenceIds;

  int get distinctReferenceCount =>
      recordsWithUsableReferences -
      duplicateGroups.fold<int>(
        0,
        (sum, group) => sum + group.evidenceIds.length - 1,
      );
}

/// Deterministic, offline analysis. It never labels evidence as verified.
class EvidenceCorroborationAnalyzer {
  const EvidenceCorroborationAnalyzer({
    this.syndicationSimilarityThreshold = 0.82,
  });

  final double syndicationSimilarityThreshold;

  EvidenceCorroborationReport analyze(List<ResearchEvidence> evidence) {
    if (!syndicationSimilarityThreshold.isFinite ||
        syndicationSimilarityThreshold < 0.5 ||
        syndicationSimilarityThreshold > 1.0) {
      throw ArgumentError.value(
        syndicationSimilarityThreshold,
        'syndicationSimilarityThreshold',
      );
    }

    final byReference = <String, List<String>>{};
    final untraceable = <String>[];
    final titleTokens = <String, Set<String>>{};

    for (final item in evidence) {
      final reference = _canonicalizeReference(item.source);
      if (reference == null) {
        untraceable.add(item.id);
      } else {
        byReference.putIfAbsent(reference, () => []).add(item.id);
      }
      titleTokens[item.id] = _tokens(item.title);
    }

    final duplicateGroups = byReference.entries
        .where((entry) => entry.value.length > 1)
        .map((entry) => DuplicateEvidenceGroup(
              canonicalReference: entry.key,
              evidenceIds: List.unmodifiable(entry.value),
            ))
        .toList(growable: false);

    final syndications = <PossibleSyndication>[];
    for (var i = 0; i < evidence.length; i++) {
      for (var j = i + 1; j < evidence.length; j++) {
        final first = evidence[i];
        final second = evidence[j];
        if (first.id == second.id) continue;
        final firstRef = _canonicalizeReference(first.source);
        final secondRef = _canonicalizeReference(second.source);
        if (firstRef == null || secondRef == null || firstRef == secondRef) {
          continue;
        }
        final similarity = _jaccard(
          titleTokens[first.id]!,
          titleTokens[second.id]!,
        );
        if (similarity >= syndicationSimilarityThreshold) {
          syndications.add(PossibleSyndication(
            firstEvidenceId: first.id,
            secondEvidenceId: second.id,
            titleSimilarity: similarity,
          ));
        }
      }
    }

    return EvidenceCorroborationReport(
      inputRecordCount: evidence.length,
      recordsWithUsableReferences: evidence.length - untraceable.length,
      duplicateGroups: List.unmodifiable(duplicateGroups),
      possibleSyndications: List.unmodifiable(syndications),
      untraceableEvidenceIds: List.unmodifiable(untraceable),
    );
  }

  String? _canonicalizeReference(String raw) {
    final value = raw.trim();
    if (value.isEmpty) return null;

    final doiMatch = RegExp(
      r'^(?:https?://(?:dx\.)?doi\.org/|doi:\s*)?(10\.\d{4,9}/\S+)$',
      caseSensitive: false,
    ).firstMatch(value);
    if (doiMatch != null) {
      return 'doi:' + doiMatch.group(1)!.toLowerCase();
    }

    final uri = Uri.tryParse(value);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      final normalized = value.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      return normalized.isEmpty ? null : 'ref:' + normalized;
    }
    if (uri.scheme != 'http' && uri.scheme != 'https') return null;

    final host = uri.host.toLowerCase().replaceFirst(RegExp(r'^www\.'), '');
    final path = uri.path.replaceAll(RegExp(r'/+'), '/').replaceFirst(
          RegExp(r'/$'),
          '',
        );
    final kept = uri.queryParametersAll.entries.where((entry) {
      final key = entry.key.toLowerCase();
      return !key.startsWith('utm_') &&
          !const {'fbclid', 'gclid', 'mc_cid', 'mc_eid', 'ref', 'source'}
              .contains(key);
    }).toList()
      ..sort((a, b) => a.key.compareTo(b.key));

    final query = <String>[];
    for (final entry in kept) {
      final values = [...entry.value]..sort();
      for (final item in values) {
        query.add(Uri.encodeQueryComponent(entry.key) +
            '=' +
            Uri.encodeQueryComponent(item));
      }
    }
    final suffix = query.isEmpty ? '' : '?' + query.join('&');
    return 'url:' + host + path + suffix;
  }

  Set<String> _tokens(String title) => title
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
      .split(RegExp(r'\s+'))
      .where((token) => token.length > 2)
      .toSet();

  double _jaccard(Set<String> first, Set<String> second) {
    if (first.isEmpty || second.isEmpty) return 0;
    final intersection = first.intersection(second).length;
    final union = first.union(second).length;
    return union == 0 ? 0 : intersection / union;
  }
}
