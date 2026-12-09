import 'dart:convert';
import 'dart:io';

import '../../../core/runtime/runtime_message.dart';
import '../../../core/runtime/runtime_orchestrator.dart';
import '../../../core/runtime/synapse_runtime_service.dart';
import '../../python_reader/data/python_intelligence_pipeline.dart';
import 'research_evidence.dart';
import 'research_observation.dart';
import 'research_plan.dart';
import 'research_session_persistence_service.dart';
import 'research_synthesis.dart';

/// Coordinates a research session through an explicitly selected runtime.
///
/// The controller does not implement research itself. A real Python runtime
/// must implement the documented research.session.* protocol operations.
class ResearchRuntimeSessionController {
  ResearchRuntimeSessionController({
    required this.runtimeId,
    required RuntimeOrchestrator orchestrator,
    ResearchSessionPersistenceService? persistence,
  }) : _orchestrator = orchestrator,
       _persistence = persistence ?? ResearchSessionPersistenceService();

  /// Creates a controller wired to the app-scoped, explicitly connected
  /// Python runtime. Operations still fail closed until it reports ready.
  factory ResearchRuntimeSessionController.forAppRuntime({
    ResearchSessionPersistenceService? persistence,
  }) {
    final service = SynapseRuntimeService.instance;
    return ResearchRuntimeSessionController(
      runtimeId: 'python_research',
      orchestrator: service.orchestrator,
      persistence: persistence,
    );
  }

  final String runtimeId;
  final RuntimeOrchestrator _orchestrator;
  final ResearchSessionPersistenceService _persistence;
  int _requestSequence = 0;

  /// Starts a session and persists the checkpoint returned by the runtime.
  Future<RuntimeResponse> startSession({
    required String requestId,
    required Map<String, Object?> researchRequest,
    List<Map<String, Object?>> observations = const [],
    List<Map<String, Object?>> evidence = const [],
  }) {
    return _executeCheckpointOperation(
      requestId: requestId,
      operation: 'research.session.start',
      payload: {
        'session_id': requestId,
        'request': researchRequest,
        'observations': observations,
        'evidence': evidence,
      },
    );
  }

  /// Starts research from a validated, bounded plan.
  ///
  /// The plan is included in the initial runtime request. The runtime remains
  /// responsible for execution and must return its normal checkpoint envelope.
  Future<RuntimeResponse> startPlannedResearch({
    required String requestId,
    required ResearchPlan plan,
    Map<String, Object?> researchRequest = const {},
    List<Map<String, Object?>> observations = const [],
    List<Map<String, Object?>> evidence = const [],
    List<ResearchEvidence> evidenceRecords = const [],
    List<ResearchObservation> observationRecords = const [],
    List<HypothesisEvaluation> hypothesisEvaluations = const [],
  }) async {
    late final ResearchPlan validatedPlan;
    late final List<Map<String, Object?>> validatedEvidence;
    late final List<Map<String, Object?>> validatedObservations;
    late final List<Map<String, Object?>> validatedEvaluations;
    try {
      validatedPlan = ResearchPlan.fromJson(
        Map<String, Object?>.from(plan.toJson()),
      );
      final planJson = jsonEncode(validatedPlan.toJson());
      if (utf8.encode(planJson).length > 256 * 1024) {
        throw const FormatException('Research plan exceeds the 256 KiB limit.');
      }

      if (evidenceRecords.length > 128) {
        throw const FormatException(
          'A session can include at most 128 evidence records.',
        );
      }
      final evidenceIds = <String>{};
      validatedEvidence = evidenceRecords
          .map((record) {
            final validated = ResearchEvidence.fromJson(
              Map<String, Object?>.from(record.toJson()),
            );
            if (!evidenceIds.add(validated.id)) {
              throw FormatException('Duplicate evidence ID: ${validated.id}.');
            }
            return validated.toJson();
          })
          .toList(growable: false);
      if (utf8.encode(jsonEncode(validatedEvidence)).length > 1024 * 1024) {
        throw const FormatException('Evidence records exceed the 1 MiB limit.');
      }

      if (observationRecords.length > 256) {
        throw const FormatException(
          'A session can include at most 256 typed observations.',
        );
      }
      final stepIds = validatedPlan.steps.map((step) => step.id).toSet();
      final validatedObservationIds = <String>{};
      validatedObservations = observationRecords
          .map((record) {
            final validated = ResearchObservation.fromJson(
              Map<String, Object?>.from(record.toJson()),
            );
            if (!validatedObservationIds.add(validated.id)) {
              throw FormatException(
                'Duplicate observation ID: ${validated.id}.',
              );
            }
            if (!stepIds.containsAll(validated.relatedStepIds) ||
                !evidenceIds.containsAll(validated.relatedEvidenceIds)) {
              throw FormatException(
                'Observation ${validated.id} references an unknown step or evidence ID.',
              );
            }
            return validated.toJson();
          })
          .toList(growable: false);
      if (utf8.encode(jsonEncode(validatedObservations)).length > 1024 * 1024) {
        throw const FormatException(
          'Observation records exceed the 1 MiB limit.',
        );
      }

      if (hypothesisEvaluations.length > ResearchPlan.maximumHypotheses) {
        throw const FormatException(
          'A session cannot evaluate more hypotheses than its plan allows.',
        );
      }
      final hypothesisIds = validatedPlan.hypotheses
          .map((hypothesis) => hypothesis.id)
          .toSet();
      final evaluatedIds = <String>{};
      validatedEvaluations = hypothesisEvaluations
          .map((record) {
            final validated = HypothesisEvaluation.fromJson(
              Map<String, Object?>.from(record.toJson()),
            );
            if (!hypothesisIds.contains(validated.hypothesisId) ||
                !evaluatedIds.add(validated.hypothesisId)) {
              throw FormatException(
                'Unknown or duplicate hypothesis evaluation: ${validated.hypothesisId}.',
              );
            }
            if (!evidenceIds.containsAll(validated.supportingEvidenceIds) ||
                !evidenceIds.containsAll(validated.refutingEvidenceIds)) {
              throw FormatException(
                'Evaluation ${validated.hypothesisId} references unknown evidence.',
              );
            }
            return validated.toJson();
          })
          .toList(growable: false);
      if (utf8.encode(jsonEncode(validatedEvaluations)).length > 256 * 1024) {
        throw const FormatException(
          'Hypothesis evaluations exceed the 256 KiB limit.',
        );
      }
    } on Object catch (error) {
      return _failure(requestId, 'RESEARCH_INPUT_INVALID', error.toString());
    }

    final request = <String, Object?>{
      ...researchRequest,
      'research_plan': validatedPlan.toJson(),
    };
    return startSession(
      requestId: requestId,
      researchRequest: request,
      observations: [
        ...observations,
        ...validatedObservations.map(
          (observation) => {
            'record_type': 'research_observation',
            ...observation,
          },
        ),
        ...validatedEvidence.map(
          (record) => {'record_type': 'research_evidence', ...record},
        ),
        ...validatedEvaluations.map(
          (evaluation) => {
            'record_type': 'hypothesis_evaluation',
            ...evaluation,
          },
        ),
      ],
      // Raw evidence maps remain available for callers already using the
      // Python engine's native evidence contract. Typed Dart evidence is
      // passed as provenance observations because it has no hypothesis link.
      evidence: evidence,
    );
  }

  /// Reads and validates the structured synthesis returned by the runtime.
  ///
  /// Returns null when the response contains no synthesis. A present synthesis
  /// must cite only hypotheses and evidence supplied to this research session.
  ResearchSynthesis? parseSynthesis(
    RuntimeResponse response, {
    required ResearchPlan plan,
    required Set<String> evidenceIds,
  }) {
    final rawSynthesis = response.result['research_synthesis'];
    if (rawSynthesis == null) return null;
    if (rawSynthesis is! Map) {
      throw const FormatException(
        'Runtime research_synthesis must be an object.',
      );
    }

    final synthesis = ResearchSynthesis.fromJson(
      Map<String, Object?>.from(rawSynthesis),
    );
    final validatedPlan = ResearchPlan.fromJson(
      Map<String, Object?>.from(plan.toJson()),
    );
    synthesis.validateReferences(
      hypothesisIds: validatedPlan.hypotheses
          .map((hypothesis) => hypothesis.id)
          .toSet(),
      evidenceIds: evidenceIds,
    );
    return synthesis;
  }

  /// Analyzes an approved Python project, then starts research with its
  /// bounded static-analysis summary. Source contents are never sent.
  Future<RuntimeResponse> startProjectResearch({
    required String requestId,
    required Directory approvedRoot,
    required Map<String, Object?> researchRequest,
    PythonIntelligencePipeline pipeline = const PythonIntelligencePipeline(),
  }) async {
    try {
      final report = await pipeline.analyzeProject(approvedRoot: approvedRoot);
      final enrichedRequest = <String, Object?>{
        ...researchRequest,
        'project_context': {
          'kind': 'python_static_analysis',
          'analysis': report.toSummaryJson(),
          'source_contents_included': false,
        },
      };
      return await startSession(
        requestId: requestId,
        researchRequest: enrichedRequest,
      );
    } on Object catch (error) {
      return _failure(requestId, 'PROJECT_ANALYSIS_FAILED', error.toString());
    }
  }

  /// Advances one bounded operation and persists its resulting checkpoint.
  Future<RuntimeResponse> advance(String sessionId) {
    return _executeCheckpointOperation(
      requestId: sessionId,
      operation: 'research.session.advance',
      payload: {'session_id': sessionId},
    );
  }

  /// Pauses the runtime session and persists its checkpoint.
  Future<RuntimeResponse> pause(String sessionId) {
    return _executeCheckpointOperation(
      requestId: sessionId,
      operation: 'research.session.pause',
      payload: {'session_id': sessionId},
    );
  }

  /// Explicitly resumes a session. Resume is never implicit during recovery.
  Future<RuntimeResponse> resume(String sessionId) {
    return _executeCheckpointOperation(
      requestId: sessionId,
      operation: 'research.session.resume',
      payload: {'session_id': sessionId},
    );
  }

  /// Cancels a session while preserving the runtime's final checkpoint.
  Future<RuntimeResponse> cancel(String sessionId) {
    return _executeCheckpointOperation(
      requestId: sessionId,
      operation: 'research.session.cancel',
      payload: {'session_id': sessionId},
    );
  }

  /// Restores the newest host-persisted checkpoint into the selected runtime.
  ///
  /// The restored session remains paused. Call [resume] separately when ready.
  Future<RuntimeResponse> recover(
    String sessionId, {
    DateTime? now,
    Duration? maxAge,
  }) async {
    final checkpoint = await _persistence.loadLatestForRecovery(
      sessionId,
      now: now,
      maxAge: maxAge,
    );
    if (checkpoint == null) {
      return _failure(
        _nextRequestId(sessionId),
        'CHECKPOINT_NOT_FOUND',
        'No saved checkpoint exists for session $sessionId.',
      );
    }

    return _executeCheckpointOperation(
      requestId: sessionId,
      operation: 'research.session.restore',
      payload: {
        'session_id': sessionId,
        'checkpoint_json': checkpoint.checkpointJson,
        'expected_request_id': sessionId,
      },
    );
  }

  Future<RuntimeResponse> _executeCheckpointOperation({
    required String requestId,
    required String operation,
    required Map<String, Object?> payload,
  }) async {
    final transportRequestId = _nextRequestId(requestId);
    if (!_orchestrator.isReady(runtimeId)) {
      return _failure(
        transportRequestId,
        'PYTHON_RUNTIME_NOT_READY',
        'Research cannot start or advance because the selected Python runtime is not connected and ready.',
      );
    }
    final response = await _orchestrator.executeOn(
      runtimeId,
      RuntimeRequest(
        requestId: transportRequestId,
        operation: operation,
        payload: payload,
      ),
    );

    if (!response.success) return response;

    final checkpointJson = response.result['checkpoint_json'];
    if (checkpointJson is! String || checkpointJson.isEmpty) {
      return _failure(
        transportRequestId,
        'CHECKPOINT_MISSING',
        'Runtime operation $operation succeeded without a checkpoint.',
      );
    }

    try {
      final decoded = jsonDecode(checkpointJson);
      if (decoded is! Map) {
        throw const FormatException('Checkpoint envelope must be an object.');
      }
      final envelopeRequestId = decoded['request_id'];
      if (envelopeRequestId != requestId) {
        throw const FormatException(
          'Checkpoint request_id does not match the session.',
        );
      }
      await _persistence.saveCheckpoint(checkpointJson);
    } on FormatException catch (error) {
      return _failure(transportRequestId, 'CHECKPOINT_INVALID', error.message);
    } on Object catch (error) {
      return _failure(
        transportRequestId,
        'CHECKPOINT_PERSISTENCE_FAILED',
        error.toString(),
      );
    }

    return response;
  }

  String _nextRequestId(String sessionId) {
    _requestSequence++;
    return '$sessionId:runtime:$_requestSequence';
  }

  RuntimeResponse _failure(String requestId, String code, String message) {
    return RuntimeResponse(
      requestId: requestId,
      success: false,
      error: RuntimeError(code: code, message: message),
    );
  }
}
