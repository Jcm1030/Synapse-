import 'dart:convert';

/// Append-only comparison between an original synthesis and later inputs.
class ResearchReproducibilityReview {
  const ResearchReproducibilityReview({
    required this.id,
    required this.synthesisId,
    required this.sessionId,
    required this.methodVersion,
    required this.outcome,
    required this.comparisonJson,
    required this.createdAt,
  });

  static const outcomes = {'unchanged', 'changed', 'incomplete', 'inconclusive'};

  final String id;
  final String synthesisId;
  final String sessionId;
  final String methodVersion;
  final String outcome;
  final String comparisonJson;
  final DateTime createdAt;

  Map<String, Object?> get comparison {
    final value = jsonDecode(comparisonJson);
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Reproducibility comparison must be an object.');
    }
    return Map<String, Object?>.from(value);
  }

  factory ResearchReproducibilityReview.fromMap(Map<String, Object?> map) {
    final outcome = map['outcome'];
    final created = map['created_at'];
    if (outcome is! String ||
        !outcomes.contains(outcome) ||
        created is! String ||
        DateTime.tryParse(created) == null) {
      throw const FormatException('Invalid reproducibility review.');
    }
    final review = ResearchReproducibilityReview(
      id: map['review_id'] as String,
      synthesisId: map['synthesis_id'] as String,
      sessionId: map['session_id'] as String,
      methodVersion: map['method_version'] as String,
      outcome: outcome,
      comparisonJson: map['comparison_json'] as String,
      createdAt: DateTime.parse(created).toUtc(),
    );
    review.comparison;
    return review;
  }

  Map<String, Object?> toMap() => {
    'review_id': id,
    'synthesis_id': synthesisId,
    'session_id': sessionId,
    'method_version': methodVersion,
    'outcome': outcome,
    'comparison_json': comparisonJson,
    'created_at': createdAt.toUtc().toIso8601String(),
  };
}
