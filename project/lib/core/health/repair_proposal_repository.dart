import 'dart:math';

import '../../shared/models/repair_proposal.dart';
import '../database/synapse_database.dart';

/// Persistence and lifecycle gate for controlled Stage 11 repair proposals.
class RepairProposalRepository {
  RepairProposalRepository({SynapseDatabase? database})
      : _database = database ?? SynapseDatabase.instance;

  final SynapseDatabase _database;

  Future<RepairProposal> create({
    required String componentId,
    String? incidentId,
    required String title,
    required String diagnosis,
    required String proposedAction,
    String? targetPath,
    required String rollbackPlan,
    String riskLevel = RepairProposal.riskMedium,
  }) async {
    final cleanComponent = componentId.trim();
    final cleanTitle = title.trim();
    final cleanDiagnosis = diagnosis.trim();
    final cleanAction = proposedAction.trim();
    final cleanRollback = rollbackPlan.trim();
    if (cleanComponent.isEmpty ||
        cleanTitle.isEmpty ||
        cleanDiagnosis.isEmpty ||
        cleanAction.isEmpty ||
        cleanRollback.isEmpty) {
      throw ArgumentError('Repair proposal fields cannot be empty.');
    }
    if (!RepairProposal.validRiskLevels.contains(riskLevel)) {
      throw ArgumentError.value(riskLevel, 'riskLevel');
    }

    final now = DateTime.now().toUtc();
    final id = 'rep_${now.microsecondsSinceEpoch}_'
        '${Random.secure().nextInt(1 << 32).toRadixString(16)}';
    final proposal = RepairProposal(
      id: id,
      componentId: cleanComponent,
      incidentId: incidentId?.trim().isEmpty ?? true ? null : incidentId!.trim(),
      title: cleanTitle,
      diagnosis: cleanDiagnosis,
      proposedAction: cleanAction,
      targetPath: targetPath?.trim().isEmpty ?? true ? null : targetPath!.trim(),
      rollbackPlan: cleanRollback,
      riskLevel: riskLevel,
      status: RepairProposal.statusPendingApproval,
      createdAt: now,
    );

    final db = await _database.database;
    await db.insert('repair_proposals', proposal.toMap());
    return proposal;
  }

  Future<RepairProposal?> getById(String id) async {
    final clean = id.trim();
    if (clean.isEmpty) return null;
    final db = await _database.database;
    final rows = await db.query(
      'repair_proposals',
      where: 'id = ?',
      whereArgs: [clean],
      limit: 1,
    );
    return rows.isEmpty ? null : RepairProposal.fromMap(rows.first);
  }

  Future<List<RepairProposal>> getAll({String? status, int limit = 100}) async {
    if (status != null && !RepairProposal.validStatuses.contains(status)) {
      throw ArgumentError.value(status, 'status');
    }
    final db = await _database.database;
    final rows = await db.query(
      'repair_proposals',
      where: status == null ? null : 'status = ?',
      whereArgs: status == null ? null : [status],
      orderBy: 'created_at DESC, id ASC',
      limit: limit.clamp(1, 200).toInt(),
    );
    return rows.map(RepairProposal.fromMap).toList(growable: false);
  }

  Future<RepairProposal> transitionStatus({
    required String id,
    required String expectedFrom,
    required String toStatus,
    required String note,
  }) async {
    final cleanId = id.trim();
    final cleanNote = note.trim();
    if (cleanId.isEmpty || cleanNote.isEmpty) {
      throw ArgumentError('id and review note are required.');
    }
    if (!RepairProposal.validStatuses.contains(toStatus)) {
      throw ArgumentError.value(toStatus, 'toStatus');
    }

    final db = await _database.database;
    final changed = await db.update(
      'repair_proposals',
      {
        'status': toStatus,
        'reviewed_at': DateTime.now().toUtc().toIso8601String(),
        'review_note': cleanNote,
      },
      where: 'id = ? AND status = ?',
      whereArgs: [cleanId, expectedFrom],
    );
    if (changed == 0) {
      throw StateError(
        'Proposal $cleanId not found or not in expected status $expectedFrom.',
      );
    }
    final updated = await getById(cleanId);
    if (updated == null) {
      throw StateError('Proposal disappeared after update: $cleanId');
    }
    return updated;
  }
}
