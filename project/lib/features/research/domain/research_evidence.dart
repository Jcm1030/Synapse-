/// A traceable research source and the evidence extracted from it.
///
/// Evidence records preserve provenance separately from interpretation.
/// Reliability and relevance are assessments, not objective guarantees.
class ResearchEvidence {
  const ResearchEvidence({
    required this.id,
    required this.title,
    required this.summary,
    required this.source,
    required this.sourceType,
    required this.retrievedAt,
    this.author,
    this.publishedAt,
    this.assessment,
  });

  static const int maximumTextLength = 4000;
  static const int maximumSourceLength = 2048;

  final String id;
  final String title;
  final String summary;
  final String source;
  final String sourceType;
  final DateTime retrievedAt;
  final String? author;
  final DateTime? publishedAt;
  final EvidenceAssessment? assessment;

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'summary': summary,
    'source': source,
    'source_type': sourceType,
    'author': author,
    'published_at': publishedAt?.toUtc().toIso8601String(),
    'retrieved_at': retrievedAt.toUtc().toIso8601String(),
    'assessment': assessment?.toJson(),
  };

  factory ResearchEvidence.fromJson(Map<String, Object?> json) {
    String requiredText(String key, {int maxLength = maximumTextLength}) {
      final value = json[key];
      if (value is! String ||
          value.trim().isEmpty ||
          value.length > maxLength) {
        throw FormatException('Invalid evidence field: $key.');
      }
      return value.trim();
    }

    DateTime parseDate(Object? value, String field) {
      if (value is! String) {
        throw FormatException('Invalid evidence date: $field.');
      }
      final parsed = DateTime.tryParse(value);
      if (parsed == null) {
        throw FormatException('Invalid evidence date: $field.');
      }
      return parsed.toUtc();
    }

    final id = requiredText('id', maxLength: 128);
    final sourceType = requiredText('source_type', maxLength: 64);
    final authorValue = json['author'];
    if (authorValue != null &&
        (authorValue is! String || authorValue.length > 256)) {
      throw const FormatException('Invalid evidence author.');
    }

    final publishedValue = json['published_at'];
    final assessmentValue = json['assessment'];
    if (assessmentValue != null && assessmentValue is! Map) {
      throw const FormatException('Evidence assessment must be an object.');
    }

    return ResearchEvidence(
      id: id,
      title: requiredText('title'),
      summary: requiredText('summary'),
      source: requiredText('source', maxLength: maximumSourceLength),
      sourceType: sourceType,
      author: (authorValue as String?)?.trim(),
      publishedAt: publishedValue == null
          ? null
          : parseDate(publishedValue, 'published_at'),
      retrievedAt: parseDate(json['retrieved_at'], 'retrieved_at'),
      assessment: assessmentValue == null
          ? null
          : EvidenceAssessment.fromJson(
              Map<String, Object?>.from(assessmentValue as Map),
            ),
    );
  }
}

/// A reasoned evaluation of one evidence item.
///
/// The scores use a 0.0–1.0 scale. They must not be interpreted as
/// statistically calibrated probabilities.
class EvidenceAssessment {
  const EvidenceAssessment({
    required this.disposition,
    required this.rationale,
    required this.reliability,
    required this.relevance,
    required this.assessedAt,
    this.limitations = const [],
  });

  static const String supports = 'supports';
  static const String refutes = 'refutes';
  static const String neutral = 'neutral';
  static const String insufficient = 'insufficient';

  static const Set<String> validDispositions = {
    supports,
    refutes,
    neutral,
    insufficient,
  };

  final String disposition;
  final String rationale;
  final double reliability;
  final double relevance;
  final DateTime assessedAt;
  final List<String> limitations;

  Map<String, Object?> toJson() => {
    'disposition': disposition,
    'rationale': rationale,
    'reliability': reliability,
    'relevance': relevance,
    'assessed_at': assessedAt.toUtc().toIso8601String(),
    'limitations': limitations,
  };

  factory EvidenceAssessment.fromJson(Map<String, Object?> json) {
    final disposition = json['disposition'];
    final rationale = json['rationale'];
    final reliability = json['reliability'];
    final relevance = json['relevance'];
    final assessedAtValue = json['assessed_at'];
    final rawLimitations = json['limitations'] ?? const <Object?>[];

    if (disposition is! String ||
        !validDispositions.contains(disposition) ||
        rationale is! String ||
        rationale.trim().isEmpty ||
        rationale.length > 4000 ||
        reliability is! num ||
        !reliability.isFinite ||
        reliability < 0 ||
        reliability > 1 ||
        relevance is! num ||
        !relevance.isFinite ||
        relevance < 0 ||
        relevance > 1 ||
        assessedAtValue is! String ||
        rawLimitations is! List ||
        rawLimitations.length > 24) {
      throw const FormatException('Invalid evidence assessment.');
    }

    final assessedAt = DateTime.tryParse(assessedAtValue);
    if (assessedAt == null) {
      throw const FormatException('Invalid evidence assessment timestamp.');
    }

    final limitations = <String>[];
    for (final item in rawLimitations) {
      if (item is! String || item.trim().isEmpty || item.length > 1000) {
        throw const FormatException('Invalid evidence limitation.');
      }
      limitations.add(item.trim());
    }

    return EvidenceAssessment(
      disposition: disposition,
      rationale: rationale.trim(),
      reliability: reliability.toDouble(),
      relevance: relevance.toDouble(),
      assessedAt: assessedAt.toUtc(),
      limitations: List.unmodifiable(limitations),
    );
  }
}
