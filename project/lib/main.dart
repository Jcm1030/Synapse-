import 'package:flutter/material.dart';

import 'core/database/synapse_database.dart';
import 'core/health/self_healing_service.dart';
import 'core/health/synapse_health_probes.dart';
import 'core/health/system_health_repository.dart';
import 'core/runtime/runtime_status.dart';
import 'core/runtime/synapse_runtime_service.dart';
import 'features/knowledge/data/knowledge_repository.dart';
import 'features/knowledge/presentation/knowledge_network_screen.dart';
import 'features/research/data/experiment_repository.dart';
import 'features/research/presentation/discovery_workspace_screen.dart';
import 'features/research/presentation/reasoning_lab_screen.dart';
import 'features/research/presentation/research_assistant_screen.dart';
import 'features/research/presentation/runtime_connection_screen.dart';
import 'features/self_model/data/memory_repository.dart';
import 'features/self_model/data/self_model_repository.dart';
import 'features/self_model/domain/self_model_service.dart';
import 'features/tasks/data/research_task_repository.dart';
import 'shared/models/research_task.dart';

String? _startupDatabaseError;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final selfHealing = SelfHealingService.instance;
  final runtimeService = SynapseRuntimeService.instance;
  SynapseHealthProbes.registerDefaults(
    selfHealing: selfHealing,
    runtimeService: runtimeService,
  );

  try {
    final tables = await SynapseDatabase.instance.getUserTableNames();
    debugPrint('SYNAPSE database ready. Tables: ${tables.join(', ')}');

    final seeded = await SelfModelService().initializeBaseline();
    debugPrint('SYNAPSE self-model ready. Baseline records added: $seeded');
    await selfHealing.inspectAll();
  } catch (error, stackTrace) {
    _startupDatabaseError = error.toString();
    debugPrint('SYNAPSE database initialization failed: $error');
    debugPrintStack(stackTrace: stackTrace);
  }

  try {
    await runtimeService.initializeCppCompute();
    debugPrint('SYNAPSE C++ engine status: ${runtimeService.cppStatus.name}');
  } catch (error) {
    debugPrint('SYNAPSE C++ engine initialization failed: $error');
  }

  try {
    await runtimeService.initializeEmbeddedPython();
    debugPrint(
      'SYNAPSE Python engine status: ${runtimeService.pythonStatus.name} '
      '(${runtimeService.activePythonTransportKind})',
    );
  } catch (error) {
    debugPrint('SYNAPSE Python engine probe failed: $error');
  }

  if (_startupDatabaseError == null) {
    try {
      await SelfModelService().syncRuntimeCapabilities(
        runtimeService: runtimeService,
      );
    } catch (error) {
      debugPrint('SYNAPSE self-model capability sync failed: $error');
    }
  }

  selfHealing.startMonitoring();
  runApp(const SynapseApp());
}

class SynapseApp extends StatelessWidget {
  const SynapseApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF72E0C1);

    return MaterialApp(
      title: 'SYNAPSE',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: seed,
          brightness: Brightness.dark,
          surface: const Color(0xFF101816),
        ),
        scaffoldBackgroundColor: const Color(0xFF0A100F),
        cardColor: const Color(0xFF141E1B),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF0A100F),
          foregroundColor: Colors.white,
          elevation: 0,
        ),
      ),
      home: const SynapseDashboard(),
    );
  }
}

class SynapseDashboard extends StatefulWidget {
  const SynapseDashboard({super.key});

  @override
  State<SynapseDashboard> createState() => _SynapseDashboardState();
}

class _SynapseDashboardState extends State<SynapseDashboard> {
  final SynapseRuntimeService _runtimeService = SynapseRuntimeService.instance;
  final KnowledgeRepository _knowledgeRepo = KnowledgeRepository();
  final ExperimentRepository _experimentRepo = ExperimentRepository();
  final ResearchTaskRepository _taskRepo = ResearchTaskRepository();
  final MemoryRepository _memoryRepo = MemoryRepository();
  final SelfModelRepository _selfModelRepo = SelfModelRepository();
  final SystemHealthRepository _healthRepo = SystemHealthRepository();

  bool _databaseConnected = false;
  int _knowledgeCount = 0;
  int _experimentCount = 0;
  int _queuedTaskCount = 0;
  int _memoryCount = 0;
  int _selfModelCount = 0;
  int _unresolvedIncidents = 0;

  @override
  void initState() {
    super.initState();
    _runtimeService.addListener(_onRuntimeChanged);
    _loadDashboardMetrics();
  }

  @override
  void dispose() {
    _runtimeService.removeListener(_onRuntimeChanged);
    super.dispose();
  }

  void _onRuntimeChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadDashboardMetrics() async {
    try {
      final knowledgeCount = await _knowledgeRepo.count();
      final experimentCount = await _experimentRepo.count();
      final queuedTaskCount = await _taskRepo.count(
        status: ResearchTask.statusQueued,
      );
      final memoryCount = await _memoryRepo.count();
      final selfModelCount = await _selfModelRepo.count();
      final incidents = await _healthRepo.recentIncidents(limit: 50);
      final unresolved =
          incidents.where((row) => row['resolved_at'] == null).length;

      if (!mounted) return;
      setState(() {
        _databaseConnected = true;
        _knowledgeCount = knowledgeCount;
        _experimentCount = experimentCount;
        _queuedTaskCount = queuedTaskCount;
        _memoryCount = memoryCount;
        _selfModelCount = selfModelCount;
        _unresolvedIncidents = unresolved;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _databaseConnected = false;
      });
    }
  }

  Future<void> _openScreen(Widget screen) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => screen),
    );
    await _loadDashboardMetrics();
  }

  @override
  Widget build(BuildContext context) {
    final pythonReady = _runtimeService.pythonStatus == RuntimeStatus.ready;
    final cppReady = _runtimeService.cppStatus == RuntimeStatus.ready;
    final totalMemory = _memoryCount + _selfModelCount;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'SYNAPSE',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                letterSpacing: 2.4,
              ),
            ),
            Text(
              'RESEARCH SYSTEM',
              style: TextStyle(
                fontSize: 9,
                color: Color(0xFF8FA69D),
                letterSpacing: 1.8,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh dashboard',
            onPressed: _loadDashboardMetrics,
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'Runtime connection',
            onPressed: () => _openScreen(const RuntimeConnectionScreen()),
            icon: const Icon(Icons.settings_outlined),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          children: [
            _SystemBanner(
              databaseError: _startupDatabaseError,
              databaseConnected: _databaseConnected,
              unresolvedIncidents: _unresolvedIncidents,
            ),
            const SizedBox(height: 24),
            const _SectionHeading(
              title: 'INTELLIGENCE CORE',
              subtitle: 'Your research systems at a glance',
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _MetricCard(
                    icon: Icons.psychology_outlined,
                    label: 'REASONING',
                    value: pythonReady ? 'Ready' : 'Standby',
                    detail: pythonReady
                        ? '$_queuedTaskCount queued (${_runtimeService.activePythonTransportKind})'
                        : '$_queuedTaskCount queued • Engine offline',
                    accent: const Color(0xFF72E0C1),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _MetricCard(
                    icon: Icons.hub_outlined,
                    label: 'KNOWLEDGE',
                    value: '$_knowledgeCount nodes',
                    detail: _knowledgeCount == 0
                        ? 'Network is empty'
                        : 'SQLite graph active',
                    accent: const Color(0xFF8DBBFF),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _MetricCard(
                    icon: Icons.science_outlined,
                    label: 'EXPERIMENTS',
                    value: '$_experimentCount active',
                    detail: _experimentCount == 0
                        ? 'No experiments yet'
                        : 'Tracked in workspace',
                    accent: const Color(0xFFE5B879),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _MetricCard(
                    icon: Icons.memory_outlined,
                    label: 'MEMORY',
                    value: _databaseConnected ? '$totalMemory records' : 'Local',
                    detail: _databaseConnected
                        ? '$_selfModelCount self-model • $_memoryCount episodic'
                        : 'Storage not connected',
                    accent: const Color(0xFFC5A2FF),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 26),
            const _SectionHeading(
              title: 'RESEARCH MODULES',
              subtitle: 'Choose a system to explore',
            ),
            const SizedBox(height: 12),
            _ModuleTile(
              icon: Icons.account_tree_outlined,
              title: 'Knowledge Network',
              description: 'Explore concepts, facts, and relationships.',
              tag: 'FOUNDATION',
              onTap: () => _openScreen(const KnowledgeNetworkScreen()),
            ),
            _ModuleTile(
              icon: Icons.schema_outlined,
              title: 'Reasoning Laboratory',
              description: 'Break problems down and evaluate solutions.',
              tag: 'ENGINE',
              onTap: () => _openScreen(const ReasoningLabScreen()),
            ),
            _ModuleTile(
              icon: Icons.biotech_outlined,
              title: 'Discovery Workspace',
              description: 'Create hypotheses and record evidence.',
              tag: 'RESEARCH',
              onTap: () => _openScreen(const DiscoveryWorkspaceScreen()),
            ),
            _ModuleTile(
              icon: Icons.chat_bubble_outline,
              title: 'Research Assistant',
              description: 'Work with local tools and cloud AI providers.',
              tag: 'INTERFACE',
              onTap: () => _openScreen(const ResearchAssistantScreen()),
            ),
            const SizedBox(height: 22),
            _ConnectionPanel(
              pythonReady: pythonReady,
              cppReady: cppReady,
              pythonTransport: _runtimeService.activePythonTransportKind,
            ),
            const SizedBox(height: 24),
            const Center(
              child: Text(
                'SYNAPSE  •  EXPERIMENTAL BUILD 0.2.0',
                style: TextStyle(
                  color: Color(0xFF60736B),
                  fontSize: 9,
                  letterSpacing: 1.4,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SystemBanner extends StatelessWidget {
  const _SystemBanner({
    this.databaseError,
    this.databaseConnected = false,
    this.unresolvedIncidents = 0,
  });

  final String? databaseError;
  final bool databaseConnected;
  final int unresolvedIncidents;

  @override
  Widget build(BuildContext context) {
    final hasError = databaseError != null;
    final headline = hasError
        ? 'STORAGE ATTENTION REQUIRED'
        : unresolvedIncidents > 0
        ? '$unresolvedIncidents OPEN HEALTH INCIDENT(S)'
        : 'SYSTEM INITIALIZED';
    final subtext = hasError
        ? databaseError!
        : databaseConnected
        ? 'Local SQLite memory and health monitoring are active.'
        : 'Core research modules are ready.';

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          colors: [Color(0xFF17372F), Color(0xFF10201C)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(
          color: hasError ? const Color(0xFF8C4A4A) : const Color(0xFF31594B),
        ),
      ),
      child: Row(
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: hasError
                  ? const Color(0xFF4D2424)
                  : const Color(0xFF244D40),
              shape: BoxShape.circle,
            ),
            child: SizedBox(
              width: 52,
              height: 52,
              child: Icon(
                hasError ? Icons.warning_amber_rounded : Icons.hub_rounded,
                color: hasError
                    ? const Color(0xFFFFB8A8)
                    : const Color(0xFF83E8C8),
                size: 28,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  headline,
                  style: TextStyle(
                    color: hasError
                        ? const Color(0xFFFFB8A8)
                        : const Color(0xFF8CE5C8),
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.5,
                  ),
                ),
                const SizedBox(height: 5),
                const Text(
                  'A new space for discovery.',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtext,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xFFB0C8BD), fontSize: 11),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: Color(0xFFB8D0C5),
            fontSize: 11,
            fontWeight: FontWeight.bold,
            letterSpacing: 1.7,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: const TextStyle(color: Color(0xFF71847B), fontSize: 11),
        ),
      ],
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.detail,
    required this.accent,
  });

  final IconData icon;
  final String label;
  final String value;
  final String detail;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 132),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF141E1B),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF263630)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: accent, size: 21),
          const SizedBox(height: 12),
          Text(
            label,
            style: const TextStyle(
              color: Color(0xFF84988E),
              fontSize: 9,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.1,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            detail,
            style: const TextStyle(color: Color(0xFF71847B), fontSize: 9),
          ),
        ],
      ),
    );
  }
}

class _ModuleTile extends StatelessWidget {
  const _ModuleTile({
    required this.icon,
    required this.title,
    required this.description,
    required this.tag,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String description;
  final String tag;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 9),
      color: const Color(0xFF141E1B),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(15),
        side: const BorderSide(color: Color(0xFF263630)),
      ),
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        leading: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: const Color(0xFF20352E),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: const Color(0xFF83DCC0), size: 22),
        ),
        title: Text(
          title,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            description,
            style: const TextStyle(color: Color(0xFF87988F), fontSize: 10),
          ),
        ),
        trailing: const Icon(
          Icons.arrow_forward_ios_rounded,
          color: Color(0xFF71847B),
          size: 14,
        ),
      ),
    );
  }
}

class _ConnectionPanel extends StatelessWidget {
  const _ConnectionPanel({
    required this.pythonReady,
    required this.cppReady,
    required this.pythonTransport,
  });

  final bool pythonReady;
  final bool cppReady;
  final String pythonTransport;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF111916),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF263630)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'COMPUTE ENVIRONMENT',
            style: TextStyle(
              color: Color(0xFFB8D0C5),
              fontSize: 10,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          const _EnvironmentRow(
            icon: Icons.phone_android,
            label: 'Local device',
            status: 'AVAILABLE',
            accent: Color(0xFF83DCC0),
          ),
          const SizedBox(height: 12),
          _EnvironmentRow(
            icon: Icons.psychology_outlined,
            label: pythonReady
                ? 'Python engine ($pythonTransport)'
                : 'Python engine',
            status: pythonReady ? 'READY' : 'UNAVAILABLE',
            accent: pythonReady
                ? const Color(0xFF83DCC0)
                : const Color(0xFFE5B879),
          ),
          const SizedBox(height: 12),
          _EnvironmentRow(
            icon: Icons.memory_outlined,
            label: 'C++ compute (FFI)',
            status: cppReady ? 'READY' : 'UNAVAILABLE',
            accent: cppReady
                ? const Color(0xFF83DCC0)
                : const Color(0xFFE5B879),
          ),
          const SizedBox(height: 12),
          const _EnvironmentRow(
            icon: Icons.cloud_outlined,
            label: 'Cloud services',
            status: 'NOT CONFIGURED',
            accent: Color(0xFFE5B879),
          ),
        ],
      ),
    );
  }
}

class _EnvironmentRow extends StatelessWidget {
  const _EnvironmentRow({
    required this.icon,
    required this.label,
    required this.status,
    required this.accent,
  });

  final IconData icon;
  final String label;
  final String status;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, color: accent, size: 18),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            label,
            style: const TextStyle(color: Colors.white, fontSize: 12),
          ),
        ),
        Text(
          status,
          style: TextStyle(
            color: accent,
            fontSize: 9,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.8,
          ),
        ),
      ],
    );
  }
}
