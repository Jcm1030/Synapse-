import '../../features/research/data/research_checkpoint_repository.dart';
import '../../features/tasks/data/research_task_repository.dart';
import '../../features/tasks/domain/research_task_coordinator.dart';
import '../../shared/models/research_task.dart';
import '../database/synapse_database.dart';
import '../runtime/runtime_message.dart';
import '../runtime/runtime_status.dart';
import '../runtime/synapse_runtime_service.dart';
import 'self_healing_service.dart';

/// Registers SYNAPSE's core health probes and bounded safe-recovery handlers.
class SynapseHealthProbes {
  SynapseHealthProbes._();

  static void registerDefaults({
    SelfHealingService? selfHealing,
    SynapseDatabase? database,
    ResearchTaskRepository? taskRepository,
    ResearchCheckpointRepository? checkpointRepository,
    SynapseRuntimeService? runtimeService,
    bool Function()? isTaskProcessing,
  }) {
    final service = selfHealing ?? SelfHealingService.instance;
    final db = database ?? SynapseDatabase.instance;
    final tasks = taskRepository ?? ResearchTaskRepository(database: db);
    final checkpoints =
        checkpointRepository ?? ResearchCheckpointRepository(database: db);
    final runtimes = runtimeService ?? SynapseRuntimeService.instance;

    service.registerComponent(
      componentId: 'local_database',
      probe: () async {
        await db.verifyIntegrity();
      },
      safeRecovery: () async {
        await db.close();
        await db.database;
      },
    );

    service.registerComponent(
      componentId: 'interrupted_tasks',
      probe: () async {
        final active = isTaskProcessing != null
            ? isTaskProcessing()
            : ResearchTaskCoordinator.anyProcessing;
        if (active) return;
        final stuckCount = await tasks.count(status: ResearchTask.statusRunning);
        if (stuckCount > 0) {
          throw StateError(
            '$stuckCount research task(s) left in running state without an active worker.',
          );
        }
      },
      safeRecovery: () async {
        final active = isTaskProcessing != null
            ? isTaskProcessing()
            : ResearchTaskCoordinator.anyProcessing;
        if (active) return;
        await tasks.recoverInterruptedTasks();
      },
    );

    service.registerComponent(
      componentId: 'checkpoint_store',
      probe: () async {
        final databaseHandle = await db.database;
        final rows = await databaseHandle.query(
          'research_checkpoints',
          columns: ['checkpoint_id'],
          orderBy: 'updated_at DESC',
          limit: 25,
        );
        for (final row in rows) {
          final id = row['checkpoint_id'] as String;
          await checkpoints.getById(id);
        }
      },
    );

    service.registerComponent(
      componentId: 'python_runtime',
      probe: () async {
        final gateway = runtimes.pythonGateway;
        if (gateway == null) return;
        final status = gateway.status;
        if (status == RuntimeStatus.failed || status == RuntimeStatus.degraded) {
          throw StateError('Python runtime is in ${status.name} state.');
        }
        if (status == RuntimeStatus.ready) {
          final response = await gateway.execute(
            RuntimeRequest(
              requestId:
                  'health_py_${DateTime.now().toUtc().microsecondsSinceEpoch}',
              operation: 'research.session.pause',
              payload: const {'session_id': '__nonexistent_probe__'},
            ),
          );
          // An adapter-level INVALID_ARGUMENT proves the JSON-lines bridge is
          // alive; transport/timeout failures throw or report retryable errors.
          final code = response.error?.code;
          if (!response.success &&
              code != 'INVALID_ARGUMENT' &&
              code != 'UNKNOWN_OPERATION') {
            throw StateError(
              'Python runtime health probe failed (${code ?? 'UNKNOWN'}): '
              '${response.error?.message ?? 'no details'}',
            );
          }
        }
      },
    );

    service.registerComponent(
      componentId: 'cpp_compute',
      probe: () async {
        final gateway = runtimes.cppGateway;
        if (gateway == null) return;
        final status = gateway.status;
        if (status == RuntimeStatus.failed || status == RuntimeStatus.degraded) {
          throw StateError('C++ compute runtime is in ${status.name} state.');
        }
        if (status == RuntimeStatus.ready) {
          final response = await gateway.execute(
            RuntimeRequest(
              requestId:
                  'health_cpp_${DateTime.now().toUtc().microsecondsSinceEpoch}',
              operation: 'health.check',
              payload: const {},
            ),
          );
          if (!response.success) {
            throw StateError(
              'C++ health probe failed: ${response.error?.message ?? 'unknown error'}',
            );
          }
        }
      },
      safeRecovery: () async {
        await runtimes.initializeCppCompute();
      },
    );
  }
}
