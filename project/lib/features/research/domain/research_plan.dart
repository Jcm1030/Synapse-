/// Immutable, bounded plan exchanged with the SYNAPSE research runtime.
///
/// This model describes intended work; it does not claim that evidence has
/// been collected or that hypotheses have been verified.
class ResearchPlan {
  const ResearchPlan({
    required this.researchQuestion,
    required this.objective,
    required this.hypotheses,
    required this.evidenceRequirements,
    required this.steps,
    this.constraints = const [],
  });

  static const int maximumHypotheses = 12;
  static const int maximumEvidenceRequirements = 24;
  static const int maximumSteps = 32;
  static const int maximumConstraints = 24;

  final String researchQuestion;
  final String objective;
  final List<ResearchHypothesis> hypotheses;
  final List<String> evidenceRequirements;
  final List<ResearchPlanStep> steps;
  final List<String> constraints;

  Map<String, Object?> toJson() => {
    'schema_version': 1,
    'research_question': researchQuestion,
    'objective': objective,
    'hypotheses': hypotheses.map((item) => item.toJson()).toList(),
    'evidence_requirements': evidenceRequirements,
    'steps': steps.map((item) => item.toJson()).toList(),
    'constraints': constraints,
  };

  factory ResearchPlan.fromJson(Map<String, Object?> json) {
    if (json['schema_version'] != 1) {
      throw const FormatException('Unsupported research plan schema.');
    }

    String requiredText(String key, {int maxLength = 2000}) {
      final value = json[key];
      if (value is! String ||
          value.trim().isEmpty ||
          value.length > maxLength) {
        throw FormatException('Invalid research plan field: $key.');
      }
      return value.trim();
    }

    List<String> stringList(String key, int maximum) {
      final value = json[key];
      if (value is! List || value.length > maximum) {
        throw FormatException('Invalid research plan list: $key.');
      }
      final result = <String>[];
      for (final item in value) {
        if (item is! String || item.trim().isEmpty || item.length > 1000) {
          throw FormatException('Invalid entry in research plan list: $key.');
        }
        result.add(item.trim());
      }
      return List.unmodifiable(result);
    }

    final rawHypotheses = json['hypotheses'];
    final rawSteps = json['steps'];
    if (rawHypotheses is! List ||
        rawHypotheses.length > maximumHypotheses ||
        rawSteps is! List ||
        rawSteps.isEmpty ||
        rawSteps.length > maximumSteps) {
      throw const FormatException('Research plan exceeds structural limits.');
    }

    final hypotheses = rawHypotheses
        .map((item) {
          if (item is! Map) {
            throw const FormatException('Each hypothesis must be an object.');
          }
          return ResearchHypothesis.fromJson(Map<String, Object?>.from(item));
        })
        .toList(growable: false);

    final steps = rawSteps
        .map((item) {
          if (item is! Map) {
            throw const FormatException(
              'Each research step must be an object.',
            );
          }
          return ResearchPlanStep.fromJson(Map<String, Object?>.from(item));
        })
        .toList(growable: false);

    _requireUnique(hypotheses.map((item) => item.id), 'hypothesis');
    _requireUnique(steps.map((item) => item.id), 'step');

    return ResearchPlan(
      researchQuestion: requiredText('research_question'),
      objective: requiredText('objective'),
      hypotheses: List.unmodifiable(hypotheses),
      evidenceRequirements: stringList(
        'evidence_requirements',
        maximumEvidenceRequirements,
      ),
      steps: List.unmodifiable(steps),
      constraints: stringList('constraints', maximumConstraints),
    );
  }

  static void _requireUnique(Iterable<String> values, String label) {
    final seen = <String>{};
    for (final value in values) {
      if (!seen.add(value)) {
        throw FormatException('Duplicate $label ID: $value.');
      }
    }
  }
}

/// A testable explanation, not a verified conclusion.
class ResearchHypothesis {
  const ResearchHypothesis({
    required this.id,
    required this.statement,
    this.rationale = '',
  });

  final String id;
  final String statement;
  final String rationale;

  Map<String, Object?> toJson() => {
    'id': id,
    'statement': statement,
    'rationale': rationale,
  };

  factory ResearchHypothesis.fromJson(Map<String, Object?> json) {
    String text(String key, {bool allowEmpty = false}) {
      final value = json[key];
      if (value is! String ||
          value.length > 2000 ||
          (!allowEmpty && value.trim().isEmpty)) {
        throw FormatException('Invalid hypothesis field: $key.');
      }
      return value.trim();
    }

    final id = text('id');
    if (id.length > 128) {
      throw const FormatException('Hypothesis ID is too long.');
    }
    return ResearchHypothesis(
      id: id,
      statement: text('statement'),
      rationale: text('rationale', allowEmpty: true),
    );
  }
}

/// One bounded unit of research work.
class ResearchPlanStep {
  const ResearchPlanStep({
    required this.id,
    required this.objective,
    required this.requiredEvidence,
    this.status = pending,
  });

  static const String pending = 'pending';
  static const String running = 'running';
  static const String completed = 'completed';
  static const String blocked = 'blocked';

  static const Set<String> validStatuses = {
    pending,
    running,
    completed,
    blocked,
  };

  final String id;
  final String objective;
  final List<String> requiredEvidence;
  final String status;

  Map<String, Object?> toJson() => {
    'id': id,
    'objective': objective,
    'required_evidence': requiredEvidence,
    'status': status,
  };

  factory ResearchPlanStep.fromJson(Map<String, Object?> json) {
    final id = json['id'];
    final objective = json['objective'];
    final rawEvidence = json['required_evidence'];
    final status = json['status'] ?? pending;

    if (id is! String ||
        id.trim().isEmpty ||
        id.length > 128 ||
        objective is! String ||
        objective.trim().isEmpty ||
        objective.length > 2000 ||
        rawEvidence is! List ||
        rawEvidence.length > 24 ||
        status is! String ||
        !validStatuses.contains(status)) {
      throw const FormatException('Invalid research plan step.');
    }

    final evidence = <String>[];
    for (final item in rawEvidence) {
      if (item is! String || item.trim().isEmpty || item.length > 1000) {
        throw const FormatException('Invalid step evidence requirement.');
      }
      evidence.add(item.trim());
    }

    return ResearchPlanStep(
      id: id.trim(),
      objective: objective.trim(),
      requiredEvidence: List.unmodifiable(evidence),
      status: status,
    );
  }
}
