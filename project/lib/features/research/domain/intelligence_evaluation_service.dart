import '../../../core/runtime/runtime_message.dart';
import '../../../core/runtime/runtime_payload_validator.dart';
import '../../../core/runtime/synapse_runtime_service.dart';
import '../../../shared/models/evaluation_run_record.dart';
import '../data/evaluation_repository.dart';
import 'evidence_corroboration_analyzer.dart';
import 'research_evidence.dart';
import 'research_synthesis.dart';

/// Combined result of running local Dart and optional Python Stage 10 suites.
class IntelligenceEvaluationSummary {
  const IntelligenceEvaluationSummary({
    required this.dartRun,
    this.pythonRun,
    required this.regressionDetected,
    this.notes = const [],
  });

  final EvaluationRunRecord dartRun;
  final EvaluationRunRecord? pythonRun;
  final bool regressionDetected;
  final List<String> notes;
}

/// Runs deterministic benchmark/adversarial evaluations and tracks calibration
/// across persisted runs without optimizing solely for self-generated tests.
class IntelligenceEvaluationService {
  IntelligenceEvaluationService({
    EvaluationRepository? repository,
    SynapseRuntimeService? runtimeService,
  }) : _repository = repository ?? EvaluationRepository(),
       _runtimeService = runtimeService ?? SynapseRuntimeService.instance;

  static const String dartSuiteName = 'synapse_dart_stage10_v1';
  static const String pythonSuiteName = 'synapse_python_stage10_v1';

  final EvaluationRepository _repository;
  final SynapseRuntimeService _runtimeService;

  Future<IntelligenceEvaluationSummary> runEvaluation({
    bool includeAdversarial = true,
  }) async {
    final notes = <String>[];
    var regression = false;

    final previousDart = (await _repository.getRecent(
      suiteName: dartSuiteName,
      limit: 1,
    )).firstOrNull;
    final dartResults = _evaluateDartCore(
      includeAdversarial: includeAdversarial,
    );
    final dartPassed =
        dartResults.where((item) => item['passed'] == true).length;
    final dartTotal = dartResults.length;
    final dartCalibration = dartTotal == 0 ? 0.0 : dartPassed / dartTotal;
    final dartRun = await _repository.save(
      suiteName: dartSuiteName,
      runtimeId: 'synapse_core',
      totalCases: dartTotal,
      passedCases: dartPassed,
      calibrationScore: dartCalibration,
      details: {'cases': dartResults},
    );
    if (previousDart != null &&
        (dartRun.passRate < previousDart.passRate ||
            dartRun.calibrationScore + 1e-6 < previousDart.calibrationScore)) {
      regression = true;
      notes.add('Dart evaluation score regressed relative to ${previousDart.id}.');
    }

    EvaluationRunRecord? pythonRun;
    if (_runtimeService.isReady) {
      final previousPython = (await _repository.getRecent(
        suiteName: pythonSuiteName,
        limit: 1,
      )).firstOrNull;
      final response = await _runtimeService.orchestrator.executeOn(
        'python_research',
        RuntimeRequest(
          requestId:
              'eval_${DateTime.now().toUtc().microsecondsSinceEpoch}',
          operation: 'evaluation.run',
          payload: {'include_adversarial': includeAdversarial},
        ),
      );
      if (response.success && response.result['report'] is Map) {
        final report = Map<String, Object?>.from(
          response.result['report'] as Map,
        );
        final totalCases = (report['total_cases'] as num?)?.toInt() ?? 0;
        final passedCases = (report['passed_cases'] as num?)?.toInt() ?? 0;
        final calibration =
            (report['calibration_score'] as num?)?.toDouble() ?? 0.0;
        pythonRun = await _repository.save(
          suiteName: (report['suite_name'] as String?) ?? pythonSuiteName,
          runtimeId: 'python_research',
          totalCases: totalCases,
          passedCases: passedCases,
          calibrationScore: calibration.clamp(0.0, 1.0),
          details: report,
        );
        if (previousPython != null &&
            (pythonRun.passRate < previousPython.passRate ||
                pythonRun.calibrationScore + 1e-6 <
                    previousPython.calibrationScore)) {
          regression = true;
          notes.add(
            'Python evaluation score regressed relative to ${previousPython.id}.',
          );
        }
      } else {
        notes.add(
          'Python evaluation failed: ${response.error?.message ?? 'invalid response'}',
        );
      }
    } else {
      notes.add(
        'Python runtime unavailable (${_runtimeService.statusMessage}); ran Dart suite only.',
      );
    }

    return IntelligenceEvaluationSummary(
      dartRun: dartRun,
      pythonRun: pythonRun,
      regressionDetected: regression,
      notes: List.unmodifiable(notes),
    );
  }

  List<Map<String, Object?>> _evaluateDartCore({
    required bool includeAdversarial,
  }) {
    final cases = <Map<String, Object?>>[];
    const validator = RuntimePayloadValidator();
    const corroboration = EvidenceCorroborationAnalyzer();
    final now = DateTime.utc(2026, 12, 9);

    // 1. Corroboration tracking-parameter normalization & conservative distinct count.
    final corrReport = corroboration.analyze([
      ResearchEvidence(
        id: 'e1',
        title: 'Controlled Study on Local Inference',
        summary: 'Summary 1',
        source: 'https://example.org/study?utm_source=feed',
        sourceType: 'paper',
        retrievedAt: now,
      ),
      ResearchEvidence(
        id: 'e2',
        title: 'Controlled Study on Local Inference',
        summary: 'Summary 2',
        source: 'https://www.example.org/study/',
        sourceType: 'paper',
        retrievedAt: now,
      ),
    ]);
    final corrPassed =
        corrReport.distinctReferenceCount == 1 &&
        corrReport.duplicateGroups.length == 1;
    cases.add({
      'case_id': 'dart_corroboration_dedup',
      'passed': corrPassed,
      'detail': 'distinct=${corrReport.distinctReferenceCount}',
    });

    if (includeAdversarial) {
      // 2. Adversarial cyclic payload rejection.
      final cyclic = <String, Object?>{};
      cyclic['self'] = cyclic;
      final cycleError = validator.validateRequest(
        RuntimeRequest(requestId: 'r_cyc', operation: 'echo', payload: cyclic),
      );
      cases.add({
        'case_id': 'dart_adv_cyclic_payload',
        'passed': cycleError != null,
        'detail': cycleError ?? 'unexpectedly accepted',
      });

      // 3. Adversarial non-finite payload rejection.
      final nanError = validator.validateRequest(
        const RuntimeRequest(
          requestId: 'r_nan',
          operation: 'echo',
          payload: {'x': double.nan},
        ),
      );
      cases.add({
        'case_id': 'dart_adv_nonfinite_payload',
        'passed': nanError != null,
        'detail': nanError ?? 'unexpectedly accepted',
      });

      // 4. Adversarial resolved conclusion without evidence rejection.
      var rejectedEmptyEvidence = false;
      try {
        ResearchConclusion.fromJson(const {
          'id': 'c1',
          'statement': 'Claim without proof',
          'disposition': 'supported',
          'rationale': 'Unsupported rationale',
          'evidence_ids': <Object?>[],
          'confidence': 0.9,
        });
      } on FormatException {
        rejectedEmptyEvidence = true;
      }
      cases.add({
        'case_id': 'dart_adv_unsupported_conclusion_guard',
        'passed': rejectedEmptyEvidence,
        'detail': rejectedEmptyEvidence
            ? 'rejected empty evidence trail'
            : 'unexpectedly accepted',
      });
    }
    return cases;
  }
}
