import 'dart:convert';

import '../../../core/runtime/runtime_message.dart';
import '../../../core/runtime/runtime_orchestrator.dart';
import '../../../shared/models/research_task.dart';
import '../../research/domain/curiosity_orchestrator.dart';
import '../../research/domain/research_cycle_execution_bridge.dart';
import '../data/research_task_repository.dart';

/// Executes registered task types through one local worker.
typedef ResearchTaskHandler = Future<void> Function(ResearchTask task);

class ResearchTaskCoordinator {
  ResearchTaskCoordinator({ResearchTaskRepository? repository})
      : _repository = repository ?? ResearchTaskRepository();

  final ResearchTaskRepository _repository;
  final Map<String, ResearchTaskHandler> _handlers = {};
  bool _paused = false;
  bool _processing = false;

  static int _activeProcessingCount = 0;

  /// True while any coordinator instance in this isolate is executing a task.
  static bool get anyProcessing => _activeProcessingCount > 0;

  bool get isPaused => _paused;
  bool get isProcessing => _processing;
  List<String> get registeredTaskTypes =>
      List.unmodifiable(_handlers.keys.toList());

  /// Registers one executor for a task type. Duplicate registrations are rejected.
  void registerHandler(String taskType, ResearchTaskHandler handler) {
    final key = taskType.trim();
    if (key.isEmpty) {
      throw ArgumentError.value(taskType, 'taskType', 'Task type is required.');
    }
    if (_handlers.containsKey(key)) {
      throw StateError('A handler is already registered for task type: $key');
    }
    _handlers[key] = handler;
  }

  /// Connects a task type to its explicitly configured runtime route.
  /// Successful runtime output is persisted on the task before completion.
  void registerRuntimeHandler(
    String taskType,
    RuntimeOrchestrator orchestrator,
  ) {
    registerHandler(taskType, (task) async {
      final response = await orchestrator.executeForTask(
        task.taskType,
        RuntimeRequest(
          requestId: '${task.id}:${task.attemptCount}',
          operation: 'research.execute',
          payload: {
            'task_id': task.id,
            'title': task.title,
            'description': task.description,
            'task_type': task.taskType,
            'attempt': task.attemptCount,
          },
        ),
      );

      if (!response.success) {
        final error = response.error;
        throw StateError(
          '${error?.code ?? 'RUNTIME_FAILED'}: '
          '${error?.message ?? 'Runtime returned an unsuccessful response.'}',
        );
      }

      await _repository.storeResult(
        task.id,
        jsonEncode(response.result),
      );
    });
  }

  /// Connects a task type to [ResearchCycleExecutionBridge] so queued tasks
  /// execute bounded `research.session.*` cycles with checkpoint recovery and
  /// Stage 8 synthesis persistence. When [curiosity] is provided, task context
  /// and SQLite observations are resolved dynamically before execution.
  void registerResearchCycleHandler(
    ResearchCycleExecutionBridge bridge, {
    String taskType = 'research_cycle',
    CuriosityOrchestrator? curiosity,
  }) {
    registerHandler(taskType, (task) async {
      final context = curiosity == null
          ? null
          : await curiosity.resolveTaskContext(task);
      final result = await bridge.executeTask(
        task,
        knowledgeNodeId: context?.knowledgeNodeId,
        observations: context?.observations ?? const [],
        maxSteps: context?.maxSteps ?? 20,
      );
      await _repository.storeResult(
        task.id,
        jsonEncode(result.toSummaryJson()),
      );
    });
  }

  bool unregisterHandler(String taskType) =>
      _handlers.remove(taskType.trim()) != null;

  void pause() => _paused = true;

  void resume() => _paused = false;

  Future<ResearchTask> enqueue({
    required String title,
    String description = '',
    String taskType = 'research',
    int priority = 3,
    String? parentTaskId,
    DateTime? scheduledAt,
    int maxAttempts = 3,
  }) {
    return _repository.create(
      title: title,
      description: description,
      taskType: taskType,
      priority: priority,
      parentTaskId: parentTaskId,
      scheduledAt: scheduledAt,
      maxAttempts: maxAttempts,
    );
  }

  /// Runs at most one task. Returns null when paused, busy, or no supported
  /// task is currently ready. The caller controls when this worker is invoked.
  Future<ResearchTask?> runNext() async {
    if (_paused || _processing || _handlers.isEmpty) return null;

    _processing = true;
    _activeProcessingCount++;
    try {
      final task = await _repository.claimNext(
        taskTypes: _handlers.keys.toList(),
      );
      if (task == null) return null;

      try {
        await _handlers[task.taskType]!(task);
        await _repository.complete(task.id);
      } catch (error) {
        await _repository.recordFailure(task.id, error.toString());
      }
      return await _repository.getById(task.id);
    } finally {
      _activeProcessingCount--;
      _processing = false;
    }
  }
}
