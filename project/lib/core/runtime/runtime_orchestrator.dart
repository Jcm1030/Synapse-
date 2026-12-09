import 'runtime_message.dart';
import 'runtime_registry.dart';
import 'runtime_status.dart';

/// Routes bounded operations to explicitly configured runtime engines.
class RuntimeOrchestrator {
  RuntimeOrchestrator({
    required this.registry,
    Map<String, String> taskRoutes = const {},
  }) : _taskRoutes = Map.unmodifiable(taskRoutes);

  final RuntimeRegistry registry;
  final Map<String, String> _taskRoutes;

  Map<String, String> get taskRoutes => _taskRoutes;

  RuntimeStatus statusFor(String runtimeId) =>
      registry.get(runtimeId)?.status ?? RuntimeStatus.unavailable;

  bool isReady(String runtimeId) => statusFor(runtimeId) == RuntimeStatus.ready;

  Future<RuntimeResponse> executeOn(
    String runtimeId,
    RuntimeRequest request,
  ) async {
    final gateway = registry.get(runtimeId);
    if (gateway == null) {
      return _failure(
        request.requestId,
        'RUNTIME_UNAVAILABLE',
        'Runtime "$runtimeId" is not registered.',
        details: {'runtime_id': runtimeId},
      );
    }
    return gateway.execute(request);
  }

  Future<RuntimeResponse> executeForTask(
    String taskType,
    RuntimeRequest request,
  ) async {
    final runtimeId = _taskRoutes[taskType];
    if (runtimeId == null || runtimeId.trim().isEmpty) {
      return _failure(
        request.requestId,
        'NO_RUNTIME_ROUTE',
        'No runtime is configured for task type "$taskType".',
        details: {'task_type': taskType},
      );
    }
    return executeOn(runtimeId, request);
  }

  RuntimeResponse _failure(
    String requestId,
    String code,
    String message, {
    Map<String, Object?> details = const {},
  }) {
    return RuntimeResponse(
      requestId: requestId,
      success: false,
      error: RuntimeError(code: code, message: message, details: details),
    );
  }
}
