import 'package:flutter/material.dart';

import '../../../core/runtime/engine_catalog.dart';
import '../../../core/runtime/runtime_status.dart';
import '../../../core/runtime/synapse_runtime_service.dart';
import '../../../shared/models/memory_record.dart';
import '../../self_model/data/memory_repository.dart';
import '../../self_model/domain/self_model_service.dart';
import 'runtime_connection_screen.dart';

/// Runtime environment inspector, engine probe controls, and memory log.
class ResearchAssistantScreen extends StatefulWidget {
  const ResearchAssistantScreen({super.key});

  @override
  State<ResearchAssistantScreen> createState() =>
      _ResearchAssistantScreenState();
}

class _ResearchAssistantScreenState extends State<ResearchAssistantScreen> {
  final SynapseRuntimeService _runtimeService = SynapseRuntimeService.instance;
  final MemoryRepository _memoryRepo = MemoryRepository();
  final SelfModelService _selfModelService = SelfModelService();

  List<MemoryRecord> _memories = const [];
  bool _loading = true;
  String? _probeOutput;

  @override
  void initState() {
    super.initState();
    _runtimeService.addListener(_onRuntimeChanged);
    _loadMemories();
  }

  @override
  void dispose() {
    _runtimeService.removeListener(_onRuntimeChanged);
    super.dispose();
  }

  void _onRuntimeChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadMemories() async {
    setState(() => _loading = true);
    try {
      final records = await _memoryRepo.getAll(limit: 50);
      if (!mounted) return;
      setState(() {
        _memories = records;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _probeEmbeddedPython() async {
    final ready = await _runtimeService.initializeEmbeddedPython();
    await _selfModelService.syncRuntimeCapabilities(
      runtimeService: _runtimeService,
    );
    if (!mounted) return;
    setState(() {
      _probeOutput = ready
          ? 'Embedded Python runtime initialized.'
          : 'Embedded Python unavailable: ${_runtimeService.connectionError ?? _runtimeService.statusMessage}';
    });
  }

  Future<void> _probeCppCompute() async {
    await _runtimeService.initializeCppCompute();
    await _selfModelService.syncRuntimeCapabilities(
      runtimeService: _runtimeService,
    );
    if (!mounted) return;
    if (_runtimeService.cppStatus == RuntimeStatus.ready) {
      final stats = _runtimeService.cppCompute.vectorStatistics([1, 2, 3, 4]);
      setState(() {
        _probeOutput =
            'C++ ABI v${_runtimeService.cppCompute.abiVersion} ready. '
            'Sample vector mean=${stats.mean}, variance=${stats.populationVariance}.';
      });
    } else {
      setState(() {
        _probeOutput =
            'C++ compute unavailable: ${_runtimeService.cppCompute.unavailableReason}';
      });
    }
  }

  Future<void> _addMemoryDialog() async {
    final controller = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Record Local Memory Note'),
        content: TextField(
          controller: controller,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Memory content',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved == true && controller.text.trim().isNotEmpty) {
      await _memoryRepo.create(
        category: 'user_note',
        content: controller.text,
        source: 'research_assistant_ui',
      );
      await _loadMemories();
    }
    controller.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Research Assistant & Runtimes'),
        actions: [
          IconButton(
            tooltip: 'Add memory note',
            onPressed: _addMemoryDialog,
            icon: const Icon(Icons.note_add_outlined),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'ENGINE CATALOG & LIVE STATUS',
            style: TextStyle(
              color: Color(0xFFB8D0C5),
              fontSize: 11,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.4,
            ),
          ),
          const SizedBox(height: 10),
          for (final engine in SynapseEngineCatalog.engines)
            Card(
              color: const Color(0xFF141E1B),
              child: ListTile(
                title: Text('${engine.name} (${engine.language})'),
                subtitle: Text(
                  '${engine.purpose}\n'
                  'Catalog stage: ${engine.stage.name} • Live: ${_liveStatusFor(engine.id)}',
                ),
                isThreeLine: true,
              ),
            ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: _probeEmbeddedPython,
                icon: const Icon(Icons.memory),
                label: const Text('Probe Embedded Python'),
              ),
              OutlinedButton.icon(
                onPressed: _probeCppCompute,
                icon: const Icon(Icons.speed),
                label: const Text('Probe C++ FFI'),
              ),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const RuntimeConnectionScreen(),
                  ),
                ),
                icon: const Icon(Icons.link),
                label: const Text('Termux TCP Bridge'),
              ),
            ],
          ),
          if (_probeOutput != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF141E1B),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF263630)),
              ),
              child: Text(_probeOutput!, style: const TextStyle(fontSize: 12)),
            ),
          ],
          const SizedBox(height: 20),
          Text(
            'Episodic Memory Records (${_memories.length})',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          if (_loading)
            const Center(child: CircularProgressIndicator())
          else if (_memories.isEmpty)
            const Text(
              'No memory records saved yet.',
              style: TextStyle(color: Color(0xFF87988F)),
            )
          else
            for (final memory in _memories)
              Card(
                color: const Color(0xFF141E1B),
                child: ListTile(
                  title: Text('[${memory.category}] ${memory.source}'),
                  subtitle: Text(memory.content),
                ),
              ),
        ],
      ),
    );
  }

  String _liveStatusFor(String engineId) {
    return switch (engineId) {
      'synapse_core' => 'ready',
      'python_research' =>
        '${_runtimeService.pythonStatus.name} (${_runtimeService.activePythonTransportKind})',
      'cpp_compute' => _runtimeService.cppStatus.name,
      _ => 'unknown',
    };
  }
}
