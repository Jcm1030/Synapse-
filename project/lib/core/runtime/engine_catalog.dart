/// Describes SYNAPSE's internal engines independently of their runtime state.
///
/// Source availability does not mean an engine is packaged or executable in
/// the Android application. Runtime readiness must still come from a gateway.
enum EngineIntegrationStage { integrated, sourceAvailable, packagingPending }

class EngineDescriptor {
  const EngineDescriptor({
    required this.id,
    required this.name,
    required this.language,
    required this.purpose,
    required this.stage,
    required this.capabilities,
  });

  final String id;
  final String name;
  final String language;
  final String purpose;
  final EngineIntegrationStage stage;
  final List<String> capabilities;
}

/// Canonical inventory of the engines that belong to the single SYNAPSE app.
class SynapseEngineCatalog {
  SynapseEngineCatalog._();

  static const List<EngineDescriptor> engines = [
    EngineDescriptor(
      id: 'synapse_core',
      name: 'SYNAPSE Core',
      language: 'Dart',
      purpose: 'Application coordination, task routing, and shared contracts.',
      stage: EngineIntegrationStage.integrated,
      capabilities: [
        'runtime_registry',
        'task_coordination',
        'protocol_validation',
        'application_services',
      ],
    ),
    EngineDescriptor(
      id: 'python_research',
      name: 'Python Intelligence Engine',
      language: 'Python',
      purpose: 'Research workflows, evidence evaluation, and analysis.',
      stage: EngineIntegrationStage.sourceAvailable,
      capabilities: [
        'research_sessions',
        'hypothesis_evaluation',
        'evidence_analysis',
        'project_analysis',
      ],
    ),
    EngineDescriptor(
      id: 'cpp_compute',
      name: 'C++ Computational Engine',
      language: 'C++',
      purpose: 'Native numerical computation and performance-sensitive work.',
      stage: EngineIntegrationStage.packagingPending,
      capabilities: [
        'vector_statistics',
        'dot_product',
        'scalar_arithmetic_ffi',
        'native_computation',
      ],
    ),
  ];

  static EngineDescriptor? byId(String id) {
    for (final engine in engines) {
      if (engine.id == id) return engine;
    }
    return null;
  }
}
