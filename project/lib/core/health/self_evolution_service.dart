import 'dart:io';

import '../../features/python_reader/data/python_intelligence_pipeline.dart';
import '../../shared/models/repair_proposal.dart';
import 'repair_proposal_repository.dart';
import 'system_health_repository.dart';

/// Diagnoses persistent health incidents and static Python-source issues into
/// isolated, rollback-documented repair proposals requiring human approval.
///
/// It never edits application source code or modifies SQLite schema directly.
class SelfEvolutionService {
  SelfEvolutionService({
    SystemHealthRepository? healthRepository,
    RepairProposalRepository? proposalRepository,
    PythonIntelligencePipeline? intelligencePipeline,
  }) : _healthRepository = healthRepository ?? SystemHealthRepository(),
       _proposalRepository = proposalRepository ?? RepairProposalRepository(),
       _intelligencePipeline =
           intelligencePipeline ?? const PythonIntelligencePipeline();

  final SystemHealthRepository _healthRepository;
  final RepairProposalRepository _proposalRepository;
  final PythonIntelligencePipeline _intelligencePipeline;

  /// Generates pending repair proposals from unresolved incidents and optional
  /// static analysis of an approved Python directory.
  Future<List<RepairProposal>> diagnoseAndPropose({
    Directory? approvedPythonRoot,
  }) async {
    final existingPending = await _proposalRepository.getAll(
      status: RepairProposal.statusPendingApproval,
      limit: 200,
    );
    final pendingIncidentIds = existingPending
        .map((item) => item.incidentId)
        .whereType<String>()
        .toSet();
    final pendingKeys = existingPending
        .map((item) => '${item.componentId}|${item.targetPath ?? ''}|${item.title}')
        .toSet();

    final created = <RepairProposal>[];

    final incidents = await _healthRepository.recentIncidents(limit: 50);
    for (final row in incidents) {
      if (row['resolved_at'] != null) continue;
      final incidentId = row['id'] as String;
      if (pendingIncidentIds.contains(incidentId)) continue;

      final componentId = row['component_id'] as String;
      final message = row['message'] as String;
      final risk = componentId == 'local_database'
          ? RepairProposal.riskHigh
          : RepairProposal.riskMedium;

      final proposal = await _proposalRepository.create(
        componentId: componentId,
        incidentId: incidentId,
        title: 'Diagnose $componentId health failure',
        diagnosis: message,
        proposedAction: _recommendedActionForComponent(componentId),
        rollbackPlan:
            'Preserve SQLite backup before retry; revert configuration or close '
            'failing runtime gateway without altering stored records.',
        riskLevel: risk,
      );
      pendingIncidentIds.add(incidentId);
      created.add(proposal);
    }

    if (approvedPythonRoot != null) {
      final report = await _intelligencePipeline.analyzeProject(
        approvedRoot: approvedPythonRoot,
      );
      for (final issue in report.sourceIssues.take(10)) {
        const component = 'python_source';
        final title = 'Inspect Python source read/parse issue';
        final key = '$component|${issue.path}|$title';
        if (pendingKeys.contains(key)) continue;

        final proposal = await _proposalRepository.create(
          componentId: component,
          title: title,
          diagnosis: issue.message,
          targetPath: issue.path,
          proposedAction:
              'Review ${issue.path} in an isolated workspace and resolve the '
              'lexical/encoding error before running tests.',
          rollbackPlan: 'Revert isolated patch to prior file snapshot.',
          riskLevel: RepairProposal.riskLow,
        );
        pendingKeys.add(key);
        created.add(proposal);
      }

      if (report.dependencies.circularComponents.isNotEmpty) {
        const component = 'python_architecture';
        const title = 'Break circular Python module dependency';
        const key = '$component||$title';
        if (!pendingKeys.contains(key)) {
          final cycle = report.dependencies.circularComponents.first.join(' -> ');
          final proposal = await _proposalRepository.create(
            componentId: component,
            title: title,
            diagnosis: 'Detected strongly connected import cycle: $cycle',
            proposedAction:
                'Extract shared contracts into a leaf module in an isolated '
                'branch and re-run static dependency checks.',
            rollbackPlan: 'Restore module imports from pre-refactor commit.',
            riskLevel: RepairProposal.riskHigh,
          );
          pendingKeys.add(key);
          created.add(proposal);
        }
      }
    }

    return List.unmodifiable(created);
  }

  Future<RepairProposal> approveProposal(String id, String note) {
    return _proposalRepository.transitionStatus(
      id: id,
      expectedFrom: RepairProposal.statusPendingApproval,
      toStatus: RepairProposal.statusApproved,
      note: note,
    );
  }

  Future<RepairProposal> rejectProposal(String id, String note) {
    return _proposalRepository.transitionStatus(
      id: id,
      expectedFrom: RepairProposal.statusPendingApproval,
      toStatus: RepairProposal.statusRejected,
      note: note,
    );
  }

  Future<RepairProposal> markApplied(String id, String note) {
    return _proposalRepository.transitionStatus(
      id: id,
      expectedFrom: RepairProposal.statusApproved,
      toStatus: RepairProposal.statusApplied,
      note: note,
    );
  }

  Future<RepairProposal> markRolledBack(String id, String note) {
    return _proposalRepository.transitionStatus(
      id: id,
      expectedFrom: RepairProposal.statusApplied,
      toStatus: RepairProposal.statusRolledBack,
      note: note,
    );
  }

  Future<List<RepairProposal>> listProposals({String? status, int limit = 100}) {
    return _proposalRepository.getAll(status: status, limit: limit);
  }

  String _recommendedActionForComponent(String componentId) {
    return switch (componentId) {
      'local_database' =>
        'Export a read-only SQLite copy, verify PRAGMA integrity_check, and '
            'avoid destructive schema changes without explicit user approval.',
      'python_runtime' =>
        'Inspect transport logs/timeouts, restart the Python runtime gateway, '
            'and verify handshake protocol v1.',
      'cpp_compute' =>
        'Verify packaged ABI library presence and re-run CppComputeService '
            'initialization probe.',
      _ =>
        'Inspect component diagnostics and validate safe recovery in isolation.',
    };
  }
}
