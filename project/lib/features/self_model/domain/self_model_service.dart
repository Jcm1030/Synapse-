import '../../../core/health/system_health_repository.dart';
import '../../../core/runtime/runtime_status.dart';
import '../../../core/runtime/synapse_runtime_service.dart';
import '../../../shared/models/self_model_record.dart';
import '../../../shared/models/self_model_snapshot.dart';
import '../data/self_model_repository.dart';

/// Application-facing service for SYNAPSE's persistent self-understanding.
class SelfModelService {
  SelfModelService({SelfModelRepository? repository})
      : _repository = repository ?? SelfModelRepository();

  final SelfModelRepository _repository;

  /// Seeds a conservative, repeatable baseline without overwriting user records.
  ///
  /// Returns the number of records created. These entries describe the
  /// currently implemented project, not the full long-term SYNAPSE vision.
  Future<int> initializeBaseline() async {
    final baseline = <({
      String category,
      String content,
      double confidence,
      String status,
      String source,
    })>[
      (
        category: 'identity',
        content:
            'SYNAPSE is an experimental, local-first research intelligence application.',
        confidence: 1.0,
        status: 'design_approved',
        source: 'approved_architecture_v0.2',
      ),
      (
        category: 'architecture',
        content:
            'The Android application is built with Flutter and Dart, and uses SQLite for persistent local data.',
        confidence: 0.95,
        status: 'implemented',
        source: 'project_configuration_and_runtime_verification',
      ),
      (
        category: 'capability',
        content:
            'SYNAPSE can store, retrieve, search, update, and delete knowledge records using its SQLite repository.',
        confidence: 0.95,
        status: 'implemented',
        source: 'knowledge_repository_code_inspection',
      ),
      (
        category: 'capability',
        content:
            'SYNAPSE can queue research tasks and execute one task when its coordinator is explicitly invoked and a handler is registered.',
        confidence: 0.95,
        status: 'implemented_with_limits',
        source: 'research_task_repository_and_coordinator_code_inspection',
      ),
      (
        category: 'limitation',
        content:
            'Autonomous background scheduling and continuous research execution are not implemented yet.',
        confidence: 1.0,
        status: 'known_limitation',
        source: 'current_implementation_review',
      ),
      (
        category: 'limitation',
        content:
            'Python and C++ runtimes are approved architectural plans but are not yet integrated into the Android application.',
        confidence: 1.0,
        status: 'known_limitation',
        source: 'architecture_v0.2_and_current_project_configuration',
      ),
      (
        category: 'limitation',
        content:
            'Autonomous research-question generation, internet research, and scientific experiment execution are not yet implemented.',
        confidence: 1.0,
        status: 'known_limitation',
        source: 'current_implementation_review',
      ),
      (
        category: 'objective',
        content:
            'Complete the self-model foundation and make SYNAPSE distinguish implemented capabilities from planned capabilities.',
        confidence: 1.0,
        status: 'active',
        source: 'implementation_plan_v0.2_stage_3a',
      ),
      (
        category: 'objective',
        content:
            'Define language-neutral runtime contracts and verify Android packaging feasibility before integrating Python or C++.',
        confidence: 1.0,
        status: 'planned',
        source: 'implementation_plan_v0.2_stages_4_and_5',
      ),
    ];

    var created = 0;
    for (final item in baseline) {
      final existing = await _repository.getAll(
        category: item.category,
        limit: 1000,
      );
      final alreadyPresent = existing.any(
        (record) => record.content == item.content,
      );
      if (alreadyPresent) continue;

      await _repository.create(
        category: item.category,
        content: item.content,
        confidence: item.confidence,
        verificationStatus: item.status,
        source: item.source,
      );
      created++;
    }
    return created;
  }

  /// Returns a consistent snapshot of currently stored self-knowledge.
  Future<SelfModelSnapshot> inspect() async {
    final records = await _repository.getAll(limit: 1000);
    return SelfModelSnapshot(records: records);
  }

  Future<SelfModelRecord> recordObservation({
    required String category,
    required String content,
    double confidence = 0.5,
    String verificationStatus = 'unverified',
    String source = 'self_observation',
  }) {
    return _repository.create(
      category: category,
      content: content,
      confidence: confidence,
      verificationStatus: verificationStatus,
      source: source,
    );
  }

  /// Updates a stored record without changing its original creation time.
  Future<void> revise(SelfModelRecord record) =>
      _repository.update(record);

  Future<void> forgetRecord(String id) => _repository.delete(id);

  /// Returns records that still need evidence-based verification.
  Future<List<SelfModelRecord>> reviewQueue() async {
    final snapshot = await inspect();
    return snapshot.records
        .where((record) =>
            record.verificationStatus == 'unverified' ||
            record.verificationStatus == 'needs_review')
        .toList(growable: false);
  }

  /// Synchronizes dynamic capability/limitation records with the currently
  /// observed runtime and health-monitor state without duplicating rows.
  Future<void> syncRuntimeCapabilities({
    required SynapseRuntimeService runtimeService,
    SystemHealthRepository? healthRepository,
  }) async {
    final pythonReady = runtimeService.pythonStatus == RuntimeStatus.ready;
    final pythonTransport = runtimeService.activePythonTransportKind;
    final pythonEntry = (
      category: pythonReady ? 'capability' : 'limitation',
      content: pythonReady
          ? 'Python research engine is connected and ready via $pythonTransport.'
          : 'Python research engine is unavailable (${runtimeService.connectionError ?? runtimeService.statusMessage}).',
      confidence: 1.0,
      status: pythonReady
          ? (pythonTransport == 'method_channel'
                ? 'verified'
                : 'implemented_with_limits')
          : 'known_limitation',
      source: 'runtime_capability_sync:python',
    );

    final cppReady = runtimeService.cppStatus == RuntimeStatus.ready;
    final cppEntry = (
      category: cppReady ? 'capability' : 'limitation',
      content: cppReady
          ? 'C++ native compute engine is loaded (ABI v${runtimeService.cppCompute.abiVersion}).'
          : 'C++ native compute engine is unavailable (${runtimeService.cppCompute.unavailableReason ?? runtimeService.cppStatus.name}).',
      confidence: 1.0,
      status: cppReady ? 'verified' : 'known_limitation',
      source: 'runtime_capability_sync:cpp',
    );

    final incidents = await (healthRepository ?? SystemHealthRepository())
        .recentIncidents(limit: 50);
    final unresolvedCount =
        incidents.where((row) => row['resolved_at'] == null).length;
    final healthEntry = (
      category: 'health',
      content: unresolvedCount == 0
          ? 'All monitored SYNAPSE components have zero unresolved health incidents.'
          : '$unresolvedCount unresolved system health incident(s) recorded in system_incidents.',
      confidence: 1.0,
      status: unresolvedCount == 0 ? 'verified' : 'needs_review',
      source: 'runtime_capability_sync:health',
    );

    final existing = await _repository.getAll(limit: 1000);
    for (final entry in [pythonEntry, cppEntry, healthEntry]) {
      SelfModelRecord? match;
      for (final record in existing) {
        if (record.source == entry.source) {
          match = record;
          break;
        }
      }
      if (match == null) {
        await _repository.create(
          category: entry.category,
          content: entry.content,
          confidence: entry.confidence,
          verificationStatus: entry.status,
          source: entry.source,
        );
      } else if (match.category != entry.category ||
          match.content != entry.content ||
          match.verificationStatus != entry.status) {
        await _repository.update(
          SelfModelRecord(
            id: match.id,
            category: entry.category,
            content: entry.content,
            confidence: entry.confidence,
            verificationStatus: entry.status,
            source: match.source,
            createdAt: match.createdAt,
            updatedAt: DateTime.now().toUtc(),
          ),
        );
      }
    }
  }
}
