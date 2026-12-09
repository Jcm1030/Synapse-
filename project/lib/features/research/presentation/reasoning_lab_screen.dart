import 'package:flutter/material.dart';

import '../../../core/health/self_healing_service.dart';
import '../../../core/runtime/synapse_runtime_service.dart';
import '../../../shared/models/research_task.dart';
import '../../../shared/models/self_model_snapshot.dart';
import '../../self_model/domain/self_model_service.dart';
import '../../tasks/data/research_task_repository.dart';
import '../../tasks/domain/research_task_coordinator.dart';
import '../data/research_checkpoint_repository.dart';
import '../domain/curiosity_orchestrator.dart';
import '../domain/research_cycle_execution_bridge.dart';
import 'runtime_connection_screen.dart';

/// Orchestration, task-execution, self-model, and health-inspection screen.
class ReasoningLabScreen extends StatefulWidget {
  const ReasoningLabScreen({super.key});

  @override
  State<ReasoningLabScreen> createState() => _ReasoningLabScreenState();
}

class _ReasoningLabScreenState extends State<ReasoningLabScreen> {
  final ResearchTaskRepository _taskRepo = ResearchTaskRepository();
  final ResearchCheckpointRepository _checkpointRepo =
      ResearchCheckpointRepository();
  final SelfModelService _selfModelService = SelfModelService();
  final SynapseRuntimeService _runtimeService = SynapseRuntimeService.instance;
  final CuriosityOrchestrator _curiosity = CuriosityOrchestrator();
  late final ResearchTaskCoordinator _coordinator;

  List<ResearchTask> _tasks = const [];
  List<CuriosityProposal> _proposals = const [];
  SelfModelSnapshot? _selfModel;
  List<Map<String, Object?>> _incidents = const [];
  bool _loading = true;
  bool _runningTask = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _coordinator = ResearchTaskCoordinator(repository: _taskRepo)
      ..registerResearchCycleHandler(
        ResearchCycleExecutionBridge(),
        curiosity: _curiosity,
      );
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final tasks = await _taskRepo.getAll(limit: 100);
      final proposals = await _curiosity.discoverProposals(limit: 8);
      final snapshot = await _selfModelService.inspect();
      final incidents = await SelfHealingService.instance.recentIncidents(
        limit: 50,
      );
      if (!mounted) return;
      setState(() {
        _tasks = tasks;
        _proposals = proposals;
        _selfModel = snapshot;
        _incidents = incidents;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _enqueueTaskDialog() async {
    final titleController = TextEditingController();
    final descriptionController = TextEditingController();
    var priority = 3;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Queue Research Cycle Task'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(
                    labelText: 'Task title',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: descriptionController,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Research objective',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<int>(
                  value: priority,
                  decoration: const InputDecoration(
                    labelText: 'Priority (1 = highest)',
                    border: OutlineInputBorder(),
                  ),
                  items: [1, 2, 3, 4, 5]
                      .map(
                        (value) => DropdownMenuItem(
                          value: value,
                          child: Text('Priority $value'),
                        ),
                      )
                      .toList(growable: false),
                  onChanged: (value) {
                    if (value != null) setDialogState(() => priority = value);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Enqueue'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true) {
      try {
        await _coordinator.enqueue(
          title: titleController.text,
          description: descriptionController.text,
          taskType: 'research_cycle',
          priority: priority,
        );
        await _load();
      } catch (error) {
        _showMessage('Failed to enqueue task: $error');
      }
    }
    titleController.dispose();
    descriptionController.dispose();
  }

  Future<void> _runNextTask() async {
    if (_runningTask) return;
    setState(() => _runningTask = true);
    try {
      final result = await _coordinator.runNext();
      if (!mounted) return;
      if (result == null) {
        _showMessage('No queued research_cycle task is ready.');
      } else {
        _showMessage(
          'Task "${result.title}" finished with status: ${result.status}',
        );
      }
      await _load();
    } catch (error) {
      _showMessage('Task execution error: $error');
    } finally {
      if (mounted) setState(() => _runningTask = false);
    }
  }

  Future<void> _runHealthInspection() async {
    try {
      final results = await SelfHealingService.instance.inspectAll();
      await _selfModelService.syncRuntimeCapabilities(
        runtimeService: _runtimeService,
      );
      if (!mounted) return;
      final unhealthy = results.where((item) => !item.healthy).length;
      _showMessage(
        'Inspected ${results.length} component(s); $unhealthy unhealthy.',
      );
      await _load();
    } catch (error) {
      _showMessage('Health inspection failed: $error');
    }
  }

  Future<void> _runCuriosityDiscovery() async {
    if (_runningTask) return;
    setState(() => _runningTask = true);
    try {
      final report = await _curiosity.runBoundedCycle(
        coordinator: _coordinator,
        maxNewTasks: 3,
        maxExecutions: 1,
      );
      if (!mounted) return;
      _showMessage(
        'Curiosity: ${report.proposals.length} gap(s), '
        '${report.enqueuedTasks.length} queued, '
        '${report.executedTasks.length} executed.',
      );
      await _load();
    } catch (error) {
      _showMessage('Curiosity cycle error: $error');
    } finally {
      if (mounted) setState(() => _runningTask = false);
    }
  }

  Future<void> _showTaskDetails(ResearchTask task) async {
    final checkpoints = await _checkpointRepo.getByRequestId(task.id);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(task.title),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Status: ${task.status} (attempts: ${task.attemptCount}/${task.maxAttempts})'),
              if (task.description.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('Objective: ${task.description}'),
              ],
              if (task.failureReason != null) ...[
                const SizedBox(height: 8),
                Text(
                  'Failure: ${task.failureReason}',
                  style: const TextStyle(color: Color(0xFFFFB8A8)),
                ),
              ],
              if (task.resultJson != null) ...[
                const SizedBox(height: 8),
                Text('Result: ${task.resultJson}'),
              ],
              const SizedBox(height: 10),
              Text('Saved Checkpoints: ${checkpoints.length}'),
              for (final cp in checkpoints)
                Text(
                  '• ${cp.checkpointId} (${cp.phase})',
                  style: const TextStyle(fontSize: 11),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _selfModel;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Reasoning Laboratory'),
        actions: [
          IconButton(
            tooltip: 'Runtime connection',
            onPressed: () => Navigator.of(context)
                .push(
                  MaterialPageRoute<void>(
                    builder: (_) => const RuntimeConnectionScreen(),
                  ),
                )
                .then((_) => _load()),
            icon: const Icon(Icons.settings_ethernet),
          ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text('Error: $_error'))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF141E1B),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFF263630)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Python Runtime: ${_runtimeService.pythonStatus.name.toUpperCase()}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _runtimeService.statusMessage,
                        style: const TextStyle(
                          color: Color(0xFF87988F),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: _enqueueTaskDialog,
                      icon: const Icon(Icons.add_task),
                      label: const Text('Queue Research Cycle'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _runningTask ? null : _runNextTask,
                      icon: const Icon(Icons.play_arrow),
                      label: Text(_runningTask ? 'Running…' : 'Run Next Task'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _runningTask ? null : _runCuriosityDiscovery,
                      icon: const Icon(Icons.auto_awesome_outlined),
                      label: const Text('Curiosity Cycle'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _runHealthInspection,
                      icon: const Icon(Icons.health_and_safety_outlined),
                      label: const Text('Inspect Health'),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Text(
                  'Curiosity Opportunities (${_proposals.length})',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                if (_proposals.isEmpty)
                  const Text(
                    'No prioritized knowledge gaps or contradictions discovered.',
                    style: TextStyle(color: Color(0xFF87988F)),
                  ),
                for (final proposal in _proposals)
                  Card(
                    color: const Color(0xFF141E1B),
                    child: ListTile(
                      title: Text(proposal.title),
                      subtitle: Text(
                        '${proposal.sourceKind} • P${proposal.taskPriority} • '
                        'score=${proposal.score.toStringAsFixed(2)} '
                        '(V=${proposal.expectedValue.toStringAsFixed(2)}, '
                        'F=${proposal.feasibility.toStringAsFixed(2)}, '
                        'N=${proposal.novelty.toStringAsFixed(2)})',
                      ),
                    ),
                  ),
                const SizedBox(height: 18),
                Text(
                  'Research Tasks (${_tasks.length})',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                if (_tasks.isEmpty)
                  const Text(
                    'No research tasks queued.',
                    style: TextStyle(color: Color(0xFF87988F)),
                  ),
                for (final task in _tasks)
                  Card(
                    color: const Color(0xFF141E1B),
                    child: ListTile(
                      onTap: () => _showTaskDetails(task),
                      title: Text(task.title),
                      subtitle: Text(
                        '${task.status} • P${task.priority} • attempts ${task.attemptCount}/${task.maxAttempts}',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                    ),
                  ),
                const SizedBox(height: 18),
                Text(
                  'Self-Model Snapshot (${snapshot?.totalRecords ?? 0} records)',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                for (final record in snapshot?.records ?? const [])
                  Card(
                    color: const Color(0xFF141E1B),
                    child: ListTile(
                      title: Text('[${record.category}] ${record.verificationStatus}'),
                      subtitle: Text(record.content),
                    ),
                  ),
                const SizedBox(height: 18),
                Text(
                  'System Incidents (${_incidents.length})',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                if (_incidents.isEmpty)
                  const Text(
                    'No incidents recorded.',
                    style: TextStyle(color: Color(0xFF87988F)),
                  ),
                for (final incident in _incidents)
                  Card(
                    color: const Color(0xFF141E1B),
                    child: ListTile(
                      title: Text(
                        '${incident['component_id']} • ${incident['recovery_status']}',
                      ),
                      subtitle: Text(
                        '${incident['message']}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
