import 'dart:convert';

import '../../../core/runtime/runtime_message.dart';
import '../../../shared/models/hypothesis_record.dart';
import '../../../shared/models/knowledge_claim_evidence_link.dart';
import '../../../shared/models/research_synthesis_record.dart';
import '../../../shared/models/research_task.dart';
import '../../knowledge/data/knowledge_claim_evidence_link_repository.dart';
import '../../self_model/data/memory_repository.dart';
import '../data/hypothesis_repository.dart';
import '../data/research_evidence_repository.dart';
import '../data/research_synthesis_repository.dart';
import 'research_runtime_session_controller.dart';
import 'research_session_persistence_service.dart';
import 'research_synthesis.dart';

/// Structured summary returned when a bounded research cycle task executes.
class ResearchCycleExecutionResult {
  const ResearchCycleExecutionResult({
    required this.sessionId,
    required this.terminalStatus,
    required this.stepsUsed,
    this.checkpointId,
    this.persistedHypotheses = const [],
    this.synthesisRecord,
    this.claimLinks = const [],
    this.limitations = const [],
  });

  final String sessionId;
  final String terminalStatus;
  final int stepsUsed;
  final String? checkpointId;
  final List<HypothesisRecord> persistedHypotheses;
  final ResearchSynthesisRecord? synthesisRecord;
  final List<KnowledgeClaimEvidenceLink> claimLinks;
  final List<String> limitations;

  Map<String, Object?> toSummaryJson() => {
    'session_id': sessionId,
    'terminal_status': terminalStatus,
    'steps_used': stepsUsed,
    'checkpoint_id': checkpointId,
    'persisted_hypothesis_ids':
        persistedHypotheses.map((item) => item.id).toList(growable: false),
    'synthesis_id': synthesisRecord?.id,
    'claim_link_count': claimLinks.length,
    'limitations': limitations,
  };
}

/// Bridges [ResearchTask] execution, incremental Python research sessions,
/// checkpoint recovery, and Stage 8 SQLite synthesis/provenance persistence.
class ResearchCycleExecutionBridge {
  ResearchCycleExecutionBridge({
    ResearchRuntimeSessionController? sessionController,
    ResearchSessionPersistenceService? persistence,
    HypothesisRepository? hypothesisRepository,
    ResearchSynthesisRepository? synthesisRepository,
    KnowledgeClaimEvidenceLinkRepository? claimEvidenceLinkRepository,
    ResearchEvidenceRepository? evidenceRepository,
    MemoryRepository? memoryRepository,
  }) : _sessionController =
           sessionController ??
           ResearchRuntimeSessionController.forAppRuntime(
             persistence: persistence,
           ),
       _persistence = persistence ?? ResearchSessionPersistenceService(),
       _hypothesisRepository = hypothesisRepository ?? HypothesisRepository(),
       _synthesisRepository =
           synthesisRepository ?? ResearchSynthesisRepository(),
       _claimEvidenceLinkRepository =
           claimEvidenceLinkRepository ??
           KnowledgeClaimEvidenceLinkRepository(),
       _evidenceRepository = evidenceRepository ?? ResearchEvidenceRepository(),
       _memoryRepository = memoryRepository ?? MemoryRepository();

  static const Set<String> _terminalStatuses = {
    'completed',
    'cancelled',
    'insufficient_budget',
  };

  final ResearchRuntimeSessionController _sessionController;
  final ResearchSessionPersistenceService _persistence;
  final HypothesisRepository _hypothesisRepository;
  final ResearchSynthesisRepository _synthesisRepository;
  final KnowledgeClaimEvidenceLinkRepository _claimEvidenceLinkRepository;
  final ResearchEvidenceRepository _evidenceRepository;
  final MemoryRepository _memoryRepository;

  /// Runs or resumes a bounded Python research session for [task] and persists
  /// its generated hypotheses, synthesis snapshot, and optional claim links.
  Future<ResearchCycleExecutionResult> executeTask(
    ResearchTask task, {
    String? knowledgeNodeId,
    String? experimentId,
    List<Map<String, Object?>> observations = const [],
    List<Map<String, Object?>> nativeEvidence = const [],
    List<String> contradictionIds = const [],
    int maxSteps = 20,
    int budgetSeconds = 300,
    String methodVersion = 'python-cycle-v1',
  }) async {
    if (maxSteps < 1 || maxSteps > 10000) {
      throw ArgumentError.value(maxSteps, 'maxSteps', 'Must be 1–10000.');
    }
    if (budgetSeconds < 1 || budgetSeconds > 86400) {
      throw ArgumentError.value(
        budgetSeconds,
        'budgetSeconds',
        'Must be 1–86400.',
      );
    }

    final sessionId = task.id;
    final objective = task.description.trim().isEmpty
        ? task.title.trim()
        : '${task.title.trim()}: ${task.description.trim()}';

    var response = await _startOrRecoverSession(
      sessionId: sessionId,
      objective: objective,
      observations: observations,
      nativeEvidence: nativeEvidence,
      maxSteps: maxSteps,
      budgetSeconds: budgetSeconds,
    );

    final maxAdvances = maxSteps + 8;
    var advanceCount = 0;
    while (!_isTerminalSnapshot(response)) {
      if (advanceCount >= maxAdvances) {
        await _sessionController.pause(sessionId);
        throw StateError(
          'RESEARCH_STEP_LIMIT_EXCEEDED: Session $sessionId did not terminate '
          'within $maxAdvances operations.',
        );
      }
      response = _requireSuccess(
        await _sessionController.advance(sessionId),
        'research.session.advance',
      );
      advanceCount++;
    }

    final snapshot = _readSnapshot(response);
    final terminalStatus = (snapshot['status'] as String?) ?? 'completed';
    final stepsUsed = (snapshot['steps_used'] as int?) ?? 0;
    final checkpointId = _extractCheckpointId(response);

    final persistedHypotheses = await _persistGeneratedHypotheses(
      response,
      experimentId: experimentId,
    );

    final limitations = _extractLimitations(response);
    ResearchSynthesisRecord? synthesisRecord;
    final claimLinks = <KnowledgeClaimEvidenceLink>[];

    final rawSynthesis = response.result['research_synthesis'];
    if (rawSynthesis is Map) {
      final enrichedSynthesis = _enrichSynthesisHypotheses(
        ResearchSynthesis.fromJson(Map<String, Object?>.from(rawSynthesis)),
        persistedHypotheses.map((item) => item.id).toSet(),
      );
      final citedEvidenceIds = enrichedSynthesis.conclusions
          .expand((conclusion) => conclusion.evidenceIds)
          .toSet();
      final missingEvidenceIds = await _findMissingEvidenceIds(
        citedEvidenceIds,
      );

      if (missingEvidenceIds.isNotEmpty) {
        if (knowledgeNodeId != null) {
          throw StateError(
            'Cannot persist claim-linked synthesis with evidence absent from '
            'SQLite: ${missingEvidenceIds.join(', ')}',
          );
        }
        limitations.add(
          'Synthesis snapshot was not saved to research_syntheses because '
          'cited evidence IDs are not stored in SQLite: '
          '${missingEvidenceIds.join(', ')}',
        );
      } else {
        synthesisRecord = await _synthesisRepository.create(
          sessionId: sessionId,
          synthesis: enrichedSynthesis,
          methodVersion: methodVersion,
          contradictionIds: contradictionIds,
          checkpointId: checkpointId,
          knowledgeNodeId: knowledgeNodeId,
        );
        if (knowledgeNodeId != null) {
          final createdLinks = await _claimEvidenceLinkRepository
              .linkSynthesisToClaim(
                knowledgeNodeId: knowledgeNodeId,
                synthesisId: synthesisRecord.id,
              );
          claimLinks.addAll(createdLinks);
        }
      }
    }

    await _memoryRepository.create(
      category: 'research_cycle',
      source: 'research_cycle_execution_bridge',
      content:
          'Session $sessionId finished with status=$terminalStatus, '
          'steps=$stepsUsed, hypotheses=${persistedHypotheses.length}, '
          'synthesis=${synthesisRecord?.id ?? 'none'}.',
    );

    return ResearchCycleExecutionResult(
      sessionId: sessionId,
      terminalStatus: terminalStatus,
      stepsUsed: stepsUsed,
      checkpointId: checkpointId,
      persistedHypotheses: List.unmodifiable(persistedHypotheses),
      synthesisRecord: synthesisRecord,
      claimLinks: List.unmodifiable(claimLinks),
      limitations: List.unmodifiable(limitations),
    );
  }

  Future<RuntimeResponse> _startOrRecoverSession({
    required String sessionId,
    required String objective,
    required List<Map<String, Object?>> observations,
    required List<Map<String, Object?>> nativeEvidence,
    required int maxSteps,
    required int budgetSeconds,
  }) async {
    final existingCheckpoint = await _persistence.loadLatestForRecovery(
      sessionId,
    );
    if (existingCheckpoint != null) {
      var recovered = _requireSuccess(
        await _sessionController.recover(sessionId),
        'research.session.restore',
      );
      final snapshot = _readSnapshot(recovered);
      if (snapshot['status'] == 'paused') {
        recovered = _requireSuccess(
          await _sessionController.resume(sessionId),
          'research.session.resume',
        );
      }
      return recovered;
    }

    return _requireSuccess(
      await _sessionController.startSession(
        requestId: sessionId,
        researchRequest: {
          'objective': objective,
          'max_steps': maxSteps,
          'budget_seconds': budgetSeconds,
        },
        observations: observations,
        evidence: nativeEvidence,
      ),
      'research.session.start',
    );
  }

  Future<List<HypothesisRecord>> _persistGeneratedHypotheses(
    RuntimeResponse response, {
    String? experimentId,
  }) async {
    final report = response.result['report'];
    if (report is! Map) return const [];
    final rawHypotheses = report['hypotheses'];
    if (rawHypotheses is! List) return const [];

    final persisted = <HypothesisRecord>[];
    for (final item in rawHypotheses) {
      if (item is! Map) continue;
      final id = item['hypothesis_id'];
      final statement = item['statement'];
      final status = item['status'];
      if (id is! String ||
          id.trim().isEmpty ||
          statement is! String ||
          statement.trim().isEmpty ||
          status is! String ||
          !HypothesisRecord.validStatuses.contains(status)) {
        continue;
      }
      final cleanStatement = statement.trim();
      final title = cleanStatement.length <= 160
          ? cleanStatement
          : '${cleanStatement.substring(0, 157)}...';
      final record = await _hypothesisRepository.ensurePersisted(
        id: id.trim(),
        experimentId: experimentId,
        title: title,
        statement: cleanStatement,
        status: status,
      );
      persisted.add(record);
    }
    return persisted;
  }

  ResearchSynthesis _enrichSynthesisHypotheses(
    ResearchSynthesis synthesis,
    Set<String> persistedHypothesisIds,
  ) {
    final updatedConclusions = synthesis.conclusions
        .map((conclusion) {
          final linkedHypothesisId =
              conclusion.hypothesisId ??
              (persistedHypothesisIds.contains(conclusion.id)
                  ? conclusion.id
                  : null);
          return ResearchConclusion(
            id: conclusion.id,
            statement: conclusion.statement,
            disposition: conclusion.disposition,
            rationale: conclusion.rationale,
            evidenceIds: conclusion.evidenceIds,
            confidence: conclusion.confidence,
            hypothesisId: linkedHypothesisId,
            limitations: conclusion.limitations,
          );
        })
        .toList(growable: false);
    return ResearchSynthesis(
      status: synthesis.status,
      executiveSummary: synthesis.executiveSummary,
      conclusions: List.unmodifiable(updatedConclusions),
      generatedAt: synthesis.generatedAt,
      unresolvedQuestions: synthesis.unresolvedQuestions,
      methodologyNotes: synthesis.methodologyNotes,
    );
  }

  Future<List<String>> _findMissingEvidenceIds(Set<String> evidenceIds) async {
    if (evidenceIds.isEmpty) return const [];
    final missing = <String>[];
    for (final id in evidenceIds) {
      if (await _evidenceRepository.getById(id) == null) {
        missing.add(id);
      }
    }
    missing.sort();
    return missing;
  }

  RuntimeResponse _requireSuccess(RuntimeResponse response, String operation) {
    if (response.success) return response;
    final error = response.error;
    throw StateError(
      '${error?.code ?? 'RUNTIME_FAILED'} during $operation: '
      '${error?.message ?? 'Runtime returned an unsuccessful response.'}',
    );
  }

  Map<String, Object?> _readSnapshot(RuntimeResponse response) {
    final snapshot = response.result['snapshot'];
    if (snapshot is! Map) {
      throw const FormatException('Runtime response is missing snapshot.');
    }
    return Map<String, Object?>.from(snapshot);
  }

  bool _isTerminalSnapshot(RuntimeResponse response) {
    final snapshot = _readSnapshot(response);
    return _terminalStatuses.contains(snapshot['status']);
  }

  String? _extractCheckpointId(RuntimeResponse response) {
    final raw = response.result['checkpoint_json'];
    if (raw is! String || raw.isEmpty) return null;
    final decoded = jsonDecode(raw);
    if (decoded is Map && decoded['checkpoint_id'] is String) {
      return decoded['checkpoint_id'] as String;
    }
    return null;
  }

  List<String> _extractLimitations(RuntimeResponse response) {
    final report = response.result['report'];
    if (report is! Map) return <String>[];
    final raw = report['limitations'];
    if (raw is! List) return <String>[];
    return raw.whereType<String>().toList();
  }
}
