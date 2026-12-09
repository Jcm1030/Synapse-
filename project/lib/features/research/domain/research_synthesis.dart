/// Structured, traceable output produced by the research runtime.
class ResearchSynthesis {
  const ResearchSynthesis({
    required this.status,
    required this.executiveSummary,
    required this.conclusions,
    required this.generatedAt,
    this.unresolvedQuestions = const [],
    this.methodologyNotes = const [],
  });

  static const String completed = 'completed';
  static const String partial = 'partial';
  static const String inconclusive = 'inconclusive';
  static const String failed = 'failed';

  static const Set<String> validStatuses = {
    completed,
    partial,
    inconclusive,
    failed,
  };

  final String status;
  final String executiveSummary;
  final List<ResearchConclusion> conclusions;
  final DateTime generatedAt;
  final List<String> unresolvedQuestions;
  final List<String> methodologyNotes;

  Map<String, Object?> toJson() => {
    'schema_version': 1,
    'status': status,
    'executive_summary': executiveSummary,
    'conclusions': conclusions.map((item) => item.toJson()).toList(),
    'generated_at': generatedAt.toUtc().toIso8601String(),
    'unresolved_questions': unresolvedQuestions,
    'methodology_notes': methodologyNotes,
  };

  factory ResearchSynthesis.fromJson(Map<String, Object?> json) {
    if (json['schema_version'] != 1) {
      throw const FormatException('Unsupported research synthesis schema.');
    }
    final status = json['status'];
    final summary = json['executive_summary'];
    final generatedAtValue = json['generated_at'];
    final rawConclusions = json['conclusions'];
    if (status is! String ||
        !validStatuses.contains(status) ||
        summary is! String ||
        summary.trim().isEmpty ||
        summary.length > 12000 ||
        generatedAtValue is! String ||
        rawConclusions is! List ||
        rawConclusions.length > 32) {
      throw const FormatException('Invalid research synthesis.');
    }
    final generatedAt = DateTime.tryParse(generatedAtValue);
    if (generatedAt == null) {
      throw const FormatException('Invalid synthesis timestamp.');
    }

    List<String> parseTextList(String key, int maximum) {
      final value = json[key] ?? const <Object?>[];
      if (value is! List || value.length > maximum) {
        throw FormatException('Invalid synthesis list: $key.');
      }
      final result = <String>[];
      for (final item in value) {
        if (item is! String || item.trim().isEmpty || item.length > 2000) {
          throw FormatException('Invalid synthesis entry: $key.');
        }
        result.add(item.trim());
      }
      return List.unmodifiable(result);
    }

    final conclusions = rawConclusions
        .map((item) {
          if (item is! Map) {
            throw const FormatException('Each conclusion must be an object.');
          }
          return ResearchConclusion.fromJson(Map<String, Object?>.from(item));
        })
        .toList(growable: false);

    final conclusionIds = conclusions.map((item) => item.id).toSet();
    if (conclusionIds.length != conclusions.length) {
      throw const FormatException('Duplicate research conclusion IDs.');
    }
    if (status == completed && conclusions.isEmpty) {
      throw const FormatException(
        'A completed synthesis must contain at least one conclusion.',
      );
    }

    return ResearchSynthesis(
      status: status,
      executiveSummary: summary.trim(),
      conclusions: List.unmodifiable(conclusions),
      generatedAt: generatedAt.toUtc(),
      unresolvedQuestions: parseTextList('unresolved_questions', 48),
      methodologyNotes: parseTextList('methodology_notes', 32),
    );
  }

  /// Confirms every cited hypothesis and evidence record belongs to the input.
  void validateReferences({
    required Set<String> hypothesisIds,
    required Set<String> evidenceIds,
  }) {
    for (final conclusion in conclusions) {
      if (conclusion.hypothesisId != null &&
          !hypothesisIds.contains(conclusion.hypothesisId)) {
        throw FormatException(
          'Conclusion ${conclusion.id} references an unknown hypothesis.',
        );
      }
      if (!evidenceIds.containsAll(conclusion.evidenceIds)) {
        throw FormatException(
          'Conclusion ${conclusion.id} references unknown evidence.',
        );
      }
    }
  }
}

/// One conclusion with an explicit evidence trail and qualification.
class ResearchConclusion {
  const ResearchConclusion({
    required this.id,
    required this.statement,
    required this.disposition,
    required this.rationale,
    required this.evidenceIds,
    required this.confidence,
    this.hypothesisId,
    this.limitations = const [],
  });

  static const String supported = 'supported';
  static const String refuted = 'refuted';
  static const String mixed = 'mixed';
  static const String unresolved = 'unresolved';

  static const Set<String> validDispositions = {
    supported,
    refuted,
    mixed,
    unresolved,
  };

  final String id;
  final String statement;
  final String disposition;
  final String rationale;
  final List<String> evidenceIds;

  /// Qualitative confidence from 0 to 1, not a calibrated probability.
  final double confidence;
  final String? hypothesisId;
  final List<String> limitations;

  Map<String, Object?> toJson() => {
    'id': id,
    'statement': statement,
    'disposition': disposition,
    'rationale': rationale,
    'evidence_ids': evidenceIds,
    'confidence': confidence,
    'hypothesis_id': hypothesisId,
    'limitations': limitations,
  };

  factory ResearchConclusion.fromJson(Map<String, Object?> json) {
    final id = json['id'];
    final statement = json['statement'];
    final disposition = json['disposition'];
    final rationale = json['rationale'];
    final confidence = json['confidence'];
    final hypothesisId = json['hypothesis_id'];
    if (id is! String ||
        id.trim().isEmpty ||
        id.length > 128 ||
        statement is! String ||
        statement.trim().isEmpty ||
        statement.length > 4000 ||
        disposition is! String ||
        !validDispositions.contains(disposition) ||
        rationale is! String ||
        rationale.trim().isEmpty ||
        rationale.length > 4000 ||
        confidence is! num ||
        !confidence.isFinite ||
        confidence < 0 ||
        confidence > 1 ||
        (hypothesisId != null &&
            (hypothesisId is! String ||
                hypothesisId.trim().isEmpty ||
                hypothesisId.length > 128))) {
      throw const FormatException('Invalid research conclusion.');
    }

    List<String> parseIds(String key, int maximum) {
      final value = json[key];
      if (value is! List || value.length > maximum) {
        throw FormatException('Invalid conclusion references: $key.');
      }
      final result = <String>[];
      for (final item in value) {
        if (item is! String || item.trim().isEmpty || item.length > 128) {
          throw FormatException('Invalid conclusion reference: $key.');
        }
        result.add(item.trim());
      }
      if (result.toSet().length != result.length) {
        throw FormatException('Duplicate conclusion references: $key.');
      }
      return List.unmodifiable(result);
    }

    final rawLimitations = json['limitations'] ?? const <Object?>[];
    if (rawLimitations is! List || rawLimitations.length > 24) {
      throw const FormatException('Invalid conclusion limitations.');
    }
    final limitations = <String>[];
    for (final item in rawLimitations) {
      if (item is! String || item.trim().isEmpty || item.length > 1000) {
        throw const FormatException('Invalid conclusion limitation.');
      }
      limitations.add(item.trim());
    }

    final evidenceIds = parseIds('evidence_ids', 128);
    if (disposition != unresolved && evidenceIds.isEmpty) {
      throw const FormatException(
        'A resolved conclusion must cite at least one evidence record.',
      );
    }

    return ResearchConclusion(
      id: id.trim(),
      statement: statement.trim(),
      disposition: disposition,
      rationale: rationale.trim(),
      evidenceIds: evidenceIds,
      confidence: confidence.toDouble(),
      hypothesisId: (hypothesisId as String?)?.trim(),
      limitations: List.unmodifiable(limitations),
    );
  }
}
