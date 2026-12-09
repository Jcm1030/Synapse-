/// An isolated, reviewable Stage 11 self-evolution / repair proposal.
///
/// Proposals never alter live code or database schema automatically; they
/// preserve diagnosis, rollback steps, and explicit human approval state.
class RepairProposal {
  const RepairProposal({
    required this.id,
    required this.componentId,
    this.incidentId,
    required this.title,
    required this.diagnosis,
    required this.proposedAction,
    this.targetPath,
    required this.rollbackPlan,
    required this.riskLevel,
    required this.status,
    required this.createdAt,
    this.reviewedAt,
    this.reviewNote,
  });

  static const String riskLow = 'low';
  static const String riskMedium = 'medium';
  static const String riskHigh = 'high';

  static const Set<String> validRiskLevels = {riskLow, riskMedium, riskHigh};

  static const String statusPendingApproval = 'pending_approval';
  static const String statusApproved = 'approved';
  static const String statusRejected = 'rejected';
  static const String statusApplied = 'applied';
  static const String statusRolledBack = 'rolled_back';

  static const Set<String> validStatuses = {
    statusPendingApproval,
    statusApproved,
    statusRejected,
    statusApplied,
    statusRolledBack,
  };

  final String id;
  final String componentId;
  final String? incidentId;
  final String title;
  final String diagnosis;
  final String proposedAction;
  final String? targetPath;
  final String rollbackPlan;
  final String riskLevel;
  final String status;
  final DateTime createdAt;
  final DateTime? reviewedAt;
  final String? reviewNote;

  factory RepairProposal.fromMap(Map<String, Object?> map) {
    final riskLevel = map['risk_level'] as String;
    final status = map['status'] as String;
    if (!validRiskLevels.contains(riskLevel) || !validStatuses.contains(status)) {
      throw const FormatException('Invalid repair proposal risk or status.');
    }
    final reviewedRaw = map['reviewed_at'] as String?;
    return RepairProposal(
      id: map['id'] as String,
      componentId: map['component_id'] as String,
      incidentId: map['incident_id'] as String?,
      title: map['title'] as String,
      diagnosis: map['diagnosis'] as String,
      proposedAction: map['proposed_action'] as String,
      targetPath: map['target_path'] as String?,
      rollbackPlan: map['rollback_plan'] as String,
      riskLevel: riskLevel,
      status: status,
      createdAt: DateTime.parse(map['created_at'] as String).toUtc(),
      reviewedAt: reviewedRaw == null
          ? null
          : DateTime.parse(reviewedRaw).toUtc(),
      reviewNote: map['review_note'] as String?,
    );
  }

  Map<String, Object?> toMap() => {
    'id': id,
    'component_id': componentId,
    'incident_id': incidentId,
    'title': title,
    'diagnosis': diagnosis,
    'proposed_action': proposedAction,
    'target_path': targetPath,
    'rollback_plan': rollbackPlan,
    'risk_level': riskLevel,
    'status': status,
    'created_at': createdAt.toUtc().toIso8601String(),
    'reviewed_at': reviewedAt?.toUtc().toIso8601String(),
    'review_note': reviewNote,
  };
}
