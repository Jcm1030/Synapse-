import 'dart:convert';

/// Immutable audit event for an explicit knowledge-claim review.
class KnowledgeClaimReview {
  const KnowledgeClaimReview({
    required this.id,
    required this.knowledgeNodeId,
    required this.previousStatus,
    required this.newStatus,
    required this.rationale,
    required this.reviewedBy,
    required this.evidenceIds,
    required this.contradictionIds,
    required this.rulesVersion,
    required this.createdAt,
    this.synthesisId,
  });

  static const String proposed = 'proposed';
  static const String supported = 'supported';
  static const String contested = 'contested';
  static const String verified = 'verified';
  static const Set<String> validStatuses = {
    proposed,
    supported,
    contested,
    verified,
  };

  final String id;
  final String knowledgeNodeId;
  final String previousStatus;
  final String newStatus;
  final String rationale;
  final String reviewedBy;
  final String? synthesisId;
  final List<String> evidenceIds;
  final List<String> contradictionIds;
  final String rulesVersion;
  final DateTime createdAt;

  factory KnowledgeClaimReview.fromMap(Map<String, Object?> map) {
    List<String> decodeIds(Object? value, String field) {
      if (value is! String) {
        throw FormatException('Invalid review field: $field.');
      }
      final decoded = jsonDecode(value);
      if (decoded is! List || decoded.any((item) => item is! String)) {
        throw FormatException('Invalid review field: $field.');
      }
      final result = decoded.cast<String>();
      if (result.any((item) => item.trim().isEmpty) ||
          result.toSet().length != result.length) {
        throw FormatException('Invalid review references: $field.');
      }
      return List.unmodifiable(result);
    }

    final previous = map['previous_status'];
    final next = map['new_status'];
    final created = map['created_at'];
    if (previous is! String ||
        !validStatuses.contains(previous) ||
        next is! String ||
        !validStatuses.contains(next) ||
        created is! String ||
        DateTime.tryParse(created) == null) {
      throw const FormatException('Invalid knowledge claim review record.');
    }
    return KnowledgeClaimReview(
      id: map['review_id'] as String,
      knowledgeNodeId: map['knowledge_node_id'] as String,
      previousStatus: previous,
      newStatus: next,
      rationale: map['rationale'] as String,
      reviewedBy: map['reviewed_by'] as String,
      synthesisId: map['synthesis_id'] as String?,
      evidenceIds: decodeIds(map['evidence_ids_json'], 'evidence_ids_json'),
      contradictionIds: decodeIds(
        map['contradiction_ids_json'],
        'contradiction_ids_json',
      ),
      rulesVersion: map['rules_version'] as String,
      createdAt: DateTime.parse(created).toUtc(),
    );
  }

  Map<String, Object?> toMap() => {
    'review_id': id,
    'knowledge_node_id': knowledgeNodeId,
    'previous_status': previousStatus,
    'new_status': newStatus,
    'rationale': rationale,
    'reviewed_by': reviewedBy,
    'synthesis_id': synthesisId,
    'evidence_ids_json': jsonEncode(evidenceIds),
    'contradiction_ids_json': jsonEncode(contradictionIds),
    'rules_version': rulesVersion,
    'created_at': createdAt.toUtc().toIso8601String(),
  };
}

