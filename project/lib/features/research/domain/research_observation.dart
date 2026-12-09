/// A timestamped finding recorded during a bounded research step.
class ResearchObservation {
  const ResearchObservation({
    required this.id,
    required this.content,
    required this.observedAt,
    required this.observationType,
    this.source,
    this.relatedStepIds = const [],
    this.relatedEvidenceIds = const [],
    this.limitations = const [],
  });

  static const int maximumContentLength = 4000;
  static const int maximumRelatedIds = 64;
  static const int maximumLimitations = 24;

  final String id;
  final String content;
  final DateTime observedAt;
  final String observationType;
  final String? source;
  final List<String> relatedStepIds;
  final List<String> relatedEvidenceIds;
  final List<String> limitations;

  Map<String, Object?> toJson() => {
    'id': id,
    'content': content,
    'observed_at': observedAt.toUtc().toIso8601String(),
    'observation_type': observationType,
    'source': source,
    'related_step_ids': relatedStepIds,
    'related_evidence_ids': relatedEvidenceIds,
    'limitations': limitations,
  };

  factory ResearchObservation.fromJson(Map<String, Object?> json) {
    String requiredText(String key, {int maxLength = 4000}) {
      final value = json[key];
      if (value is! String ||
          value.trim().isEmpty ||
          value.length > maxLength) {
        throw FormatException('Invalid observation field: $key.');
      }
      return value.trim();
    }

    List<String> stringList(String key, int maximum) {
      final value = json[key] ?? const <Object?>[];
      if (value is! List || value.length > maximum) {
        throw FormatException('Invalid observation list: $key.');
      }
      final items = <String>[];
      for (final item in value) {
        if (item is! String || item.trim().isEmpty || item.length > 128) {
          throw FormatException('Invalid observation list entry: $key.');
        }
        items.add(item.trim());
      }
      if (items.toSet().length != items.length) {
        throw FormatException('Duplicate IDs in observation list: $key.');
      }
      return List.unmodifiable(items);
    }

    final sourceValue = json['source'];
    if (sourceValue != null &&
        (sourceValue is! String || sourceValue.length > 2048)) {
      throw const FormatException('Invalid observation source.');
    }
    final observedAtValue = json['observed_at'];
    if (observedAtValue is! String) {
      throw const FormatException('Invalid observation timestamp.');
    }
    final observedAt = DateTime.tryParse(observedAtValue);
    if (observedAt == null) {
      throw const FormatException('Invalid observation timestamp.');
    }

    return ResearchObservation(
      id: requiredText('id', maxLength: 128),
      content: requiredText('content', maxLength: maximumContentLength),
      observedAt: observedAt.toUtc(),
      observationType: requiredText('observation_type', maxLength: 64),
      source: (sourceValue as String?)?.trim(),
      relatedStepIds: stringList('related_step_ids', maximumRelatedIds),
      relatedEvidenceIds: stringList('related_evidence_ids', maximumRelatedIds),
      limitations: stringList('limitations', maximumLimitations),
    );
  }
}

/// A reasoned, revisable status for one research hypothesis.
class HypothesisEvaluation {
  const HypothesisEvaluation({
    required this.hypothesisId,
    required this.status,
    required this.confidence,
    required this.rationale,
    required this.assessedAt,
    this.supportingEvidenceIds = const [],
    this.refutingEvidenceIds = const [],
    this.unresolvedQuestions = const [],
  });

  static const String untested = 'untested';
  static const String supported = 'supported';
  static const String refuted = 'refuted';
  static const String inconclusive = 'inconclusive';

  static const Set<String> validStatuses = {
    untested,
    supported,
    refuted,
    inconclusive,
  };

  final String hypothesisId;
  final String status;

  /// A qualitative confidence score, not a calibrated probability.
  final double confidence;
  final String rationale;
  final DateTime assessedAt;
  final List<String> supportingEvidenceIds;
  final List<String> refutingEvidenceIds;
  final List<String> unresolvedQuestions;

  Map<String, Object?> toJson() => {
    'hypothesis_id': hypothesisId,
    'status': status,
    'confidence': confidence,
    'rationale': rationale,
    'assessed_at': assessedAt.toUtc().toIso8601String(),
    'supporting_evidence_ids': supportingEvidenceIds,
    'refuting_evidence_ids': refutingEvidenceIds,
    'unresolved_questions': unresolvedQuestions,
  };

  factory HypothesisEvaluation.fromJson(Map<String, Object?> json) {
    List<String> stringList(String key, int maximum) {
      final value = json[key] ?? const <Object?>[];
      if (value is! List || value.length > maximum) {
        throw FormatException('Invalid evaluation list: $key.');
      }
      final items = <String>[];
      for (final item in value) {
        if (item is! String || item.trim().isEmpty || item.length > 1000) {
          throw FormatException('Invalid evaluation list entry: $key.');
        }
        items.add(item.trim());
      }
      if (items.toSet().length != items.length) {
        throw FormatException('Duplicate entries in evaluation list: $key.');
      }
      return List.unmodifiable(items);
    }

    final hypothesisId = json['hypothesis_id'];
    final status = json['status'];
    final confidence = json['confidence'];
    final rationale = json['rationale'];
    final assessedAtValue = json['assessed_at'];
    if (hypothesisId is! String ||
        hypothesisId.trim().isEmpty ||
        hypothesisId.length > 128 ||
        status is! String ||
        !validStatuses.contains(status) ||
        confidence is! num ||
        !confidence.isFinite ||
        confidence < 0 ||
        confidence > 1 ||
        rationale is! String ||
        rationale.trim().isEmpty ||
        rationale.length > 4000 ||
        assessedAtValue is! String) {
      throw const FormatException('Invalid hypothesis evaluation.');
    }
    final assessedAt = DateTime.tryParse(assessedAtValue);
    if (assessedAt == null) {
      throw const FormatException('Invalid evaluation timestamp.');
    }

    final supporting = stringList('supporting_evidence_ids', 128);
    final refuting = stringList('refuting_evidence_ids', 128);
    if (supporting.toSet().intersection(refuting.toSet()).isNotEmpty) {
      throw const FormatException(
        'Evidence cannot both support and refute the same evaluation.',
      );
    }

    return HypothesisEvaluation(
      hypothesisId: hypothesisId.trim(),
      status: status,
      confidence: confidence.toDouble(),
      rationale: rationale.trim(),
      assessedAt: assessedAt.toUtc(),
      supportingEvidenceIds: supporting,
      refutingEvidenceIds: refuting,
      unresolvedQuestions: stringList('unresolved_questions', 24),
    );
  }
}
