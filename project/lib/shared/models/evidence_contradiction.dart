/// A recorded conflict between two evidence items, optionally attached to
/// the knowledge claim they address. Both source records remain unchanged.
class EvidenceContradiction {
  const EvidenceContradiction({
    required this.id,
    required this.firstEvidenceId,
    required this.secondEvidenceId,
    required this.description,
    required this.status,
    required this.createdAt,
    this.knowledgeNodeId,
    this.reviewedAt,
    this.resolutionNote,
  });

  static const String open = 'open';
  static const String contested = 'contested';
  static const String resolved = 'resolved';
  static const Set<String> validStatuses = {open, contested, resolved};

  final String id;
  final String firstEvidenceId;
  final String secondEvidenceId;
  final String? knowledgeNodeId;
  final String description;
  final String status;
  final DateTime createdAt;
  final DateTime? reviewedAt;
  final String? resolutionNote;

  factory EvidenceContradiction.fromMap(Map<String, Object?> map) {
    final status = map['status'] as String;
    if (!validStatuses.contains(status)) {
      throw const FormatException('Invalid contradiction status.');
    }
    DateTime? optionalDate(Object? value) {
      if (value == null) return null;
      if (value is! String) {
        throw const FormatException('Invalid contradiction date.');
      }
      final parsed = DateTime.tryParse(value);
      if (parsed == null) {
        throw const FormatException('Invalid contradiction date.');
      }
      return parsed.toUtc();
    }

    return EvidenceContradiction(
      id: map['id'] as String,
      firstEvidenceId: map['first_evidence_id'] as String,
      secondEvidenceId: map['second_evidence_id'] as String,
      knowledgeNodeId: map['knowledge_node_id'] as String?,
      description: map['description'] as String,
      status: status,
      createdAt: DateTime.parse(map['created_at'] as String).toUtc(),
      reviewedAt: optionalDate(map['reviewed_at']),
      resolutionNote: map['resolution_note'] as String?,
    );
  }

  Map<String, Object?> toMap() => {
    'id': id,
    'first_evidence_id': firstEvidenceId,
    'second_evidence_id': secondEvidenceId,
    'knowledge_node_id': knowledgeNodeId,
    'description': description,
    'status': status,
    'created_at': createdAt.toUtc().toIso8601String(),
    'reviewed_at': reviewedAt?.toUtc().toIso8601String(),
    'resolution_note': resolutionNote,
  };
}
