import '../../../core/runtime/synapse_runtime_service.dart';
import '../../../shared/models/evidence_contradiction.dart';
import '../../../shared/models/knowledge_node.dart';
import '../../../shared/models/research_task.dart';
import '../../../shared/models/self_model_record.dart';
import '../../knowledge/data/knowledge_edge_repository.dart';
import '../../knowledge/data/knowledge_repository.dart';
import '../../self_model/data/self_model_repository.dart';
import '../../tasks/data/research_task_repository.dart';
import '../../tasks/domain/research_task_coordinator.dart';
import '../data/evidence_contradiction_repository.dart';
import '../data/research_synthesis_repository.dart';

/// Prioritized, deduplicated research opportunity discovered from local state.
class CuriosityProposal {
  const CuriosityProposal({
    required this.dedupeKey,
    required this.sourceKind,
    required this.title,
    required this.objective,
    required this.rationale,
    required this.expectedValue,
    required this.feasibility,
    required this.novelty,
    required this.resourceCost,
    required this.score,
    required this.taskPriority,
    required this.recommendedMaxSteps,
    this.knowledgeNodeId,
    this.observations = const [],
  });

  final String dedupeKey;
  final String sourceKind;
  final String title;
  final String objective;
  final String rationale;
  final double expectedValue;
  final double feasibility;
  final double novelty;
  final double resourceCost;
  final double score;
  final int taskPriority;
  final int recommendedMaxSteps;
  final String? knowledgeNodeId;
  final List<Map<String, Object?>> observations;
}

/// Bounded context resolved for executing a queued curiosity/research task.
class CuriosityTaskContext {
  const CuriosityTaskContext({
    this.knowledgeNodeId,
    this.observations = const [],
    this.maxSteps = 16,
  });

  final String? knowledgeNodeId;
  final List<Map<String, Object?>> observations;
  final int maxSteps;
}

/// Summary of one bounded Stage 9 curiosity discovery/execution cycle.
class CuriosityCycleReport {
  const CuriosityCycleReport({
    required this.proposals,
    required this.enqueuedTasks,
    required this.executedTasks,
    required this.runtimeReady,
    this.notes = const [],
  });

  final List<CuriosityProposal> proposals;
  final List<ResearchTask> enqueuedTasks;
  final List<ResearchTask> executedTasks;
  final bool runtimeReady;
  final List<String> notes;
}

/// Generates, prioritizes, deduplicates, and feeds bounded research tasks
/// from knowledge gaps, open contradictions, isolated nodes, and self-model
/// limitations/objectives.
///
/// Autonomous cycles never promote knowledge claims directly; conclusions remain
/// candidates until reviewed through [KnowledgeClaimReviewRepository].
class CuriosityOrchestrator {
  CuriosityOrchestrator({
    KnowledgeRepository? knowledgeRepository,
    KnowledgeEdgeRepository? edgeRepository,
    EvidenceContradictionRepository? contradictionRepository,
    SelfModelRepository? selfModelRepository,
    ResearchSynthesisRepository? synthesisRepository,
    ResearchTaskRepository? taskRepository,
    SynapseRuntimeService? runtimeService,
  }) : _knowledgeRepository = knowledgeRepository ?? KnowledgeRepository(),
       _edgeRepository = edgeRepository ?? KnowledgeEdgeRepository(),
       _contradictionRepository =
           contradictionRepository ?? EvidenceContradictionRepository(),
       _selfModelRepository = selfModelRepository ?? SelfModelRepository(),
       _synthesisRepository =
           synthesisRepository ?? ResearchSynthesisRepository(),
       _taskRepository = taskRepository ?? ResearchTaskRepository(),
       _runtimeService = runtimeService ?? SynapseRuntimeService.instance;

  static final RegExp _curiosityTagPattern = RegExp(r'\[curiosity:([^\]]+)\]');
  static final RegExp _nodeTagPattern = RegExp(r'\[node:([^\]]+)\]');

  final KnowledgeRepository _knowledgeRepository;
  final KnowledgeEdgeRepository _edgeRepository;
  final EvidenceContradictionRepository _contradictionRepository;
  final SelfModelRepository _selfModelRepository;
  final ResearchSynthesisRepository _synthesisRepository;
  final ResearchTaskRepository _taskRepository;
  final SynapseRuntimeService _runtimeService;

  Future<List<CuriosityProposal>> discoverProposals({int limit = 10}) async {
    final boundedLimit = limit.clamp(1, 50).toInt();
    final nodes = await _knowledgeRepository.getAll(limit: 150);
    final openContradictions = await _contradictionRepository.getOpen(limit: 100);
    final selfModel = await _selfModelRepository.getAll(limit: 150);
    final syntheses = await _synthesisRepository.getRecent(limit: 100);
    final recentTasks = await _taskRepository.getAll(limit: 200);

    final synthesizedNodes = syntheses
        .map((syn) => syn.knowledgeNodeId)
        .whereType<String>()
        .toSet();
    final activeOrCompletedKeys = <String>{};
    for (final task in recentTasks) {
      if (task.status == ResearchTask.statusQueued ||
          task.status == ResearchTask.statusRunning ||
          task.status == ResearchTask.statusCompleted) {
        final match = _curiosityTagPattern.firstMatch(task.description);
        if (match != null) {
          activeOrCompletedKeys.add(match.group(1)!);
        }
      }
    }

    final nodesById = {for (final node in nodes) node.id: node};
    final proposals = <CuriosityProposal>[];

    for (final conflict in openContradictions) {
      final dedupeKey = 'conflict:${conflict.id}';
      final linkedNode = conflict.knowledgeNodeId == null
          ? null
          : nodesById[conflict.knowledgeNodeId];
      final expectedValue = conflict.status == EvidenceContradiction.contested
          ? 0.95
          : 0.88;
      final feasibility = 0.82;
      final novelty = activeOrCompletedKeys.contains(dedupeKey) ? 0.25 : 0.92;
      final resourceCost = 0.35;
      final score = _combineScore(
        expectedValue: expectedValue,
        feasibility: feasibility,
        novelty: novelty,
        resourceCost: resourceCost,
      );
      proposals.add(
        CuriosityProposal(
          dedupeKey: dedupeKey,
          sourceKind: 'contradiction',
          title: 'Resolve contradiction: ${_shorten(conflict.description, 72)}',
          objective:
              'Investigate conflicting evidence (${conflict.firstEvidenceId} vs '
              '${conflict.secondEvidenceId}): ${conflict.description}',
          rationale:
              'Open or contested contradiction requires discriminating hypotheses '
              'before linked claims can advance.',
          expectedValue: expectedValue,
          feasibility: feasibility,
          novelty: novelty,
          resourceCost: resourceCost,
          score: score,
          taskPriority: _toPriority(score),
          recommendedMaxSteps: 14,
          knowledgeNodeId: linkedNode?.id,
          observations: [
            _observation(
              id: 'conflict_${conflict.id}',
              category: 'contradiction',
              content:
                  'Contradiction (${conflict.status}): ${conflict.description} '
                  '[${conflict.firstEvidenceId} vs ${conflict.secondEvidenceId}]',
              confidence: 0.30,
              verificationStatus: 'needs_review',
            ),
            if (linkedNode != null) _nodeObservation(linkedNode),
          ],
        ),
      );
    }

    for (final node in nodes) {
      if (node.verificationStatus == 'verified') continue;
      final edges = await _edgeRepository.getForNode(node.id, limit: 10);
      final isolated = edges.isEmpty;
      final dedupeKey = 'node:${node.id}';
      final expectedValue = node.verificationStatus == 'contested'
          ? 0.90
          : (isolated ? 0.78 : 0.72);
      final feasibility = 0.85;
      final novelty = synthesizedNodes.contains(node.id)
          ? 0.35
          : (activeOrCompletedKeys.contains(dedupeKey) ? 0.25 : 0.90);
      final resourceCost = 0.30;
      final score = _combineScore(
        expectedValue: expectedValue,
        feasibility: feasibility,
        novelty: novelty,
        resourceCost: resourceCost,
      );
      proposals.add(
        CuriosityProposal(
          dedupeKey: dedupeKey,
          sourceKind: isolated ? 'isolated_node' : 'unverified_claim',
          title: 'Investigate claim: ${_shorten(node.title, 72)}',
          objective:
              'Evaluate evidence and competing hypotheses for ${node.nodeType} '
              '"${node.title}"${node.content.isEmpty ? '' : ': ${node.content}'}',
          rationale: isolated
              ? 'Node has status ${node.verificationStatus} and zero knowledge-graph links.'
              : 'Node has status ${node.verificationStatus} and needs evidence-backed review.',
          expectedValue: expectedValue,
          feasibility: feasibility,
          novelty: novelty,
          resourceCost: resourceCost,
          score: score,
          taskPriority: _toPriority(score),
          recommendedMaxSteps: 14,
          knowledgeNodeId: node.id,
          observations: [_nodeObservation(node)],
        ),
      );
    }

    for (final record in selfModel) {
      final isGap =
          record.category == 'limitation' ||
          record.category == 'objective' ||
          record.verificationStatus == 'unverified' ||
          record.verificationStatus == 'needs_review';
      if (!isGap) continue;
      if (record.source.startsWith('runtime_capability_sync:')) continue;

      final dedupeKey = 'self:${record.id}';
      final expectedValue = record.category == 'objective' ? 0.74 : 0.68;
      final feasibility = 0.75;
      final novelty = activeOrCompletedKeys.contains(dedupeKey) ? 0.25 : 0.80;
      final resourceCost = 0.35;
      final score = _combineScore(
        expectedValue: expectedValue,
        feasibility: feasibility,
        novelty: novelty,
        resourceCost: resourceCost,
      );
      proposals.add(
        CuriosityProposal(
          dedupeKey: dedupeKey,
          sourceKind: record.category == 'limitation'
              ? 'self_limitation'
              : 'self_objective',
          title: 'Investigate ${record.category}: ${_shorten(record.content, 68)}',
          objective: record.content,
          rationale:
              'Self-model ${record.category} (${record.verificationStatus}) '
              'represents an open investigation direction.',
          expectedValue: expectedValue,
          feasibility: feasibility,
          novelty: novelty,
          resourceCost: resourceCost,
          score: score,
          taskPriority: _toPriority(score),
          recommendedMaxSteps: 12,
          observations: [_selfObservation(record)],
        ),
      );
    }

    proposals.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      return a.dedupeKey.compareTo(b.dedupeKey);
    });
    return proposals.take(boundedLimit).toList(growable: false);
  }

  /// Enqueues up to [maxNewTasks] highest-scoring curiosity proposals that do
  /// not duplicate an already `queued` or `running` research task.
  Future<List<ResearchTask>> enqueuePrioritizedTasks({
    int maxNewTasks = 3,
    int scanLimit = 20,
  }) async {
    final limit = maxNewTasks.clamp(1, 20).toInt();
    final proposals = await discoverProposals(limit: scanLimit);
    if (proposals.isEmpty) return const [];

    final queued = await _taskRepository.getAll(
      status: ResearchTask.statusQueued,
      limit: 200,
    );
    final running = await _taskRepository.getAll(
      status: ResearchTask.statusRunning,
      limit: 100,
    );
    final activeKeys = <String>{};
    for (final task in [...queued, ...running]) {
      final match = _curiosityTagPattern.firstMatch(task.description);
      if (match != null) {
        activeKeys.add(match.group(1)!);
      }
    }

    final created = <ResearchTask>[];
    for (final proposal in proposals) {
      if (created.length >= limit) break;
      if (activeKeys.contains(proposal.dedupeKey)) continue;

      final tags = StringBuffer('[curiosity:${proposal.dedupeKey}]');
      if (proposal.knowledgeNodeId != null) {
        tags.write(' [node:${proposal.knowledgeNodeId}]');
      }
      final description =
          '${proposal.objective}\n'
          'Score=${proposal.score.toStringAsFixed(2)} '
          '(value=${proposal.expectedValue.toStringAsFixed(2)}, '
          'feasibility=${proposal.feasibility.toStringAsFixed(2)}, '
          'novelty=${proposal.novelty.toStringAsFixed(2)}, '
          'cost=${proposal.resourceCost.toStringAsFixed(2)})\n'
          '$tags';

      final task = await _taskRepository.create(
        title: proposal.title,
        description: description,
        taskType: 'research_cycle',
        priority: proposal.taskPriority,
      );
      activeKeys.add(proposal.dedupeKey);
      created.add(task);
    }
    return created;
  }

  /// Resolves bounded read-only SQLite observations for a queued [task].
  Future<CuriosityTaskContext> resolveTaskContext(ResearchTask task) async {
    final nodeMatch = _nodeTagPattern.firstMatch(task.description);
    final taggedNodeId = nodeMatch?.group(1);

    String? verifiedNodeId;
    final observations = <Map<String, Object?>>[];
    final seenIds = <String>{};

    void addObservation(Map<String, Object?> item) {
      final id = item['observation_id'] as String;
      if (seenIds.add(id)) {
        observations.add(item);
      }
    }

    if (taggedNodeId != null) {
      final node = await _knowledgeRepository.getById(taggedNodeId);
      if (node != null) {
        verifiedNodeId = node.id;
        addObservation(_nodeObservation(node));
        final conflicts = await _contradictionRepository.getForKnowledgeNode(
          node.id,
          limit: 10,
        );
        for (final conflict in conflicts) {
          addObservation(
            _observation(
              id: 'conflict_${conflict.id}',
              category: 'contradiction',
              content:
                  'Contradiction (${conflict.status}): ${conflict.description} '
                  '[${conflict.firstEvidenceId} vs ${conflict.secondEvidenceId}]',
              confidence: 0.30,
              verificationStatus: 'needs_review',
            ),
          );
        }
      }
    }

    final recentNodes = await _knowledgeRepository.getAll(limit: 12);
    for (final node in recentNodes) {
      if (observations.length >= 16) break;
      if (node.verificationStatus != 'verified') {
        addObservation(_nodeObservation(node));
      }
    }

    final selfRecords = await _selfModelRepository.getAll(limit: 12);
    for (final record in selfRecords) {
      if (observations.length >= 24) break;
      if (record.category == 'limitation' || record.category == 'objective') {
        addObservation(_selfObservation(record));
      }
    }

    return CuriosityTaskContext(
      knowledgeNodeId: verifiedNodeId,
      observations: List.unmodifiable(observations),
      maxSteps: 16,
    );
  }

  /// Discovers, enqueues, and (when Python is ready) executes up to
  /// [maxExecutions] bounded research tasks using [coordinator].
  Future<CuriosityCycleReport> runBoundedCycle({
    required ResearchTaskCoordinator coordinator,
    int maxNewTasks = 3,
    int maxExecutions = 1,
  }) async {
    final proposals = await discoverProposals(limit: 20);
    final enqueued = await enqueuePrioritizedTasks(maxNewTasks: maxNewTasks);
    final executed = <ResearchTask>[];
    final notes = <String>[];

    if (!_runtimeService.isReady) {
      notes.add(
        'Python runtime is unavailable (${_runtimeService.statusMessage}); '
        'tasks remain safely queued in SQLite.',
      );
      return CuriosityCycleReport(
        proposals: proposals,
        enqueuedTasks: enqueued,
        executedTasks: executed,
        runtimeReady: false,
        notes: List.unmodifiable(notes),
      );
    }

    final budget = maxExecutions.clamp(0, 10).toInt();
    for (var i = 0; i < budget; i++) {
      final result = await coordinator.runNext();
      if (result == null) break;
      executed.add(result);
    }
    if (executed.isEmpty) {
      notes.add('No queued research_cycle tasks were available to execute.');
    }

    return CuriosityCycleReport(
      proposals: proposals,
      enqueuedTasks: enqueued,
      executedTasks: executed,
      runtimeReady: true,
      notes: List.unmodifiable(notes),
    );
  }

  double _combineScore({
    required double expectedValue,
    required double feasibility,
    required double novelty,
    required double resourceCost,
  }) {
    final raw =
        (expectedValue * 0.40) +
        (feasibility * 0.25) +
        (novelty * 0.25) +
        ((1.0 - resourceCost) * 0.10);
    return raw.clamp(0.0, 1.0);
  }

  int _toPriority(double score) {
    if (score >= 0.85) return 1;
    if (score >= 0.72) return 2;
    if (score >= 0.58) return 3;
    if (score >= 0.42) return 4;
    return 5;
  }

  Map<String, Object?> _nodeObservation(KnowledgeNode node) {
    final text = node.content.trim().isEmpty
        ? node.title.trim()
        : '${node.title.trim()}: ${node.content.trim()}';
    final status = switch (node.verificationStatus) {
      'verified' => 'verified',
      'supported' => 'needs_review',
      'contested' => 'needs_review',
      _ => 'unverified',
    };
    return _observation(
      id: 'kn_${node.id}',
      category: node.nodeType,
      content: text,
      confidence: node.verificationStatus == 'verified' ? 0.90 : 0.45,
      verificationStatus: status,
    );
  }

  Map<String, Object?> _selfObservation(SelfModelRecord record) {
    return _observation(
      id: 'sm_${record.id}',
      category: record.category,
      content: record.content,
      confidence: record.confidence,
      verificationStatus: record.verificationStatus,
    );
  }

  Map<String, Object?> _observation({
    required String id,
    required String category,
    required String content,
    required double confidence,
    required String verificationStatus,
  }) {
    return {
      'observation_id': id,
      'category': category.trim().isEmpty ? 'general' : category.trim(),
      'content': content.trim().isEmpty ? id : content.trim(),
      'confidence': confidence.clamp(0.0, 1.0),
      'verification_status': verificationStatus.trim().isEmpty
          ? 'unverified'
          : verificationStatus.trim(),
    };
  }

  String _shorten(String text, int maxLength) {
    final clean = text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (clean.length <= maxLength) return clean;
    return '${clean.substring(0, maxLength - 3)}...';
  }
}
