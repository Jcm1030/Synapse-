/// A module in the statically inferred Python project dependency graph.
class PythonDependencyNode {
  const PythonDependencyNode({
    required this.moduleName,
    required this.path,
    required this.dependencyCount,
    required this.dependentCount,
  });

  final String moduleName;
  final String path;

  /// Number of distinct local modules this module imports.
  final int dependencyCount;

  /// Number of distinct local modules that import this module.
  final int dependentCount;

  bool get isIsolated => dependencyCount == 0 && dependentCount == 0;
  bool get hasNoDependencies => dependencyCount == 0;
  bool get hasNoDependents => dependentCount == 0;
}

/// One resolved local import edge: importer -> imported module.
class PythonDependencyEdge {
  const PythonDependencyEdge({
    required this.fromModule,
    required this.toModule,
    required this.sourcePath,
    required this.line,
    required this.rawImport,
  });

  final String fromModule;
  final String toModule;
  final String sourcePath;
  final int line;
  final String rawImport;
}

/// A strongly connected component containing a cycle.
class PythonDependencyCycle {
  PythonDependencyCycle(List<String> modules)
      : modules = List.unmodifiable(modules);

  final List<String> modules;

  bool get isSelfCycle => modules.length == 1;
}

/// Immutable graph and its derived diagnostics.
class PythonDependencyGraph {
  PythonDependencyGraph({
    required this.nodes,
    required this.edges,
    required this.cycles,
    required this.unresolvedImports,
  });

  final List<PythonDependencyNode> nodes;
  final List<PythonDependencyEdge> edges;
  final List<PythonDependencyCycle> cycles;
  final int unresolvedImports;

  int get moduleCount => nodes.length;
  int get edgeCount => edges.length;
  int get isolatedModuleCount => nodes.where((node) => node.isIsolated).length;
  int get circularGroupCount => cycles.length;

  PythonDependencyNode? nodeFor(String moduleName) {
    for (final node in nodes) {
      if (node.moduleName == moduleName) return node;
    }
    return null;
  }

  List<String> dependenciesOf(String moduleName) {
    final result = edges
        .where((edge) => edge.fromModule == moduleName)
        .map((edge) => edge.toModule)
        .toSet()
        .toList()
      ..sort();
    return List.unmodifiable(result);
  }

  List<String> dependentsOf(String moduleName) {
    final result = edges
        .where((edge) => edge.toModule == moduleName)
        .map((edge) => edge.fromModule)
        .toSet()
        .toList()
      ..sort();
    return List.unmodifiable(result);
  }

  /// Returns a bounded breadth-first dependency chain, excluding the start.
  List<String> dependencyChain(
    String moduleName, {
    int maxDepth = 8,
  }) {
    if (maxDepth < 1 || nodeFor(moduleName) == null) return const [];

    final visited = <String>{moduleName};
    final queue = <({String name, int depth})>[];
    final result = <String>[];

    for (final dependency in dependenciesOf(moduleName)) {
      queue.add((name: dependency, depth: 1));
    }

    var cursor = 0;
    while (cursor < queue.length) {
      final current = queue[cursor++];
      if (!visited.add(current.name)) continue;
      result.add(current.name);
      if (current.depth >= maxDepth) continue;
      for (final dependency in dependenciesOf(current.name)) {
        if (!visited.contains(dependency)) {
          queue.add((name: dependency, depth: current.depth + 1));
        }
      }
    }

    return List.unmodifiable(result);
  }
}
