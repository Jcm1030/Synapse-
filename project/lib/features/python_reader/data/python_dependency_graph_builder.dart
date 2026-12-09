import '../domain/python_dependency_graph.dart';
import '../domain/python_project_intelligence.dart';

/// Converts best-effort import intelligence into a directed dependency graph.
///
/// Edges point from the importing module to the imported local module. This
/// builder never imports or executes Python source.
class PythonDependencyGraphBuilder {
  const PythonDependencyGraphBuilder();

  PythonDependencyGraph build(PythonProjectIntelligence intelligence) {
    final modulesByPath = <String, PythonProjectModule>{
      for (final module in intelligence.modules) module.path: module,
    };
    final moduleNames = intelligence.modules.map((item) => item.name).toSet();
    final edgeKeys = <String>{};
    final edges = <PythonDependencyEdge>[];

    for (final item in intelligence.imports) {
      if (item.resolution != PythonImportResolution.resolvedLocal) continue;
      final source = modulesByPath[item.sourcePath];
      final target = item.resolvedPath;
      if (source == null || target == null || !moduleNames.contains(target)) {
        continue;
      }

      final key = '${source.name}\u0000$target\u0000${item.sourcePath}\u0000${item.line}\u0000${item.rawImport}';
      if (!edgeKeys.add(key)) continue;
      edges.add(PythonDependencyEdge(
        fromModule: source.name,
        toModule: target,
        sourcePath: item.sourcePath,
        line: item.line,
        rawImport: item.rawImport,
      ));
    }

    edges.sort((a, b) {
      final from = a.fromModule.compareTo(b.fromModule);
      if (from != 0) return from;
      final to = a.toModule.compareTo(b.toModule);
      if (to != 0) return to;
      final path = a.sourcePath.compareTo(b.sourcePath);
      if (path != 0) return path;
      return a.line.compareTo(b.line);
    });

    final adjacency = <String, Set<String>>{
      for (final name in moduleNames) name: <String>{},
    };
    final dependents = <String, Set<String>>{
      for (final name in moduleNames) name: <String>{},
    };
    for (final edge in edges) {
      adjacency[edge.fromModule]!.add(edge.toModule);
      dependents[edge.toModule]!.add(edge.fromModule);
    }

    final nodes = intelligence.modules.map((module) {
      return PythonDependencyNode(
        moduleName: module.name,
        path: module.path,
        dependencyCount: adjacency[module.name]!.length,
        dependentCount: dependents[module.name]!.length,
      );
    }).toList()
      ..sort((a, b) => a.moduleName.compareTo(b.moduleName));

    return PythonDependencyGraph(
      nodes: List.unmodifiable(nodes),
      edges: List.unmodifiable(edges),
      cycles: List.unmodifiable(_findCycles(adjacency)),
      unresolvedImports: intelligence.unresolvedLocalImports.length,
    );
  }

  /// Tarjan's strongly-connected-components algorithm. Components are
  /// reported rather than enumerating every simple cycle, which can explode
  /// combinatorially for dense graphs.
  List<PythonDependencyCycle> _findCycles(
    Map<String, Set<String>> adjacency,
  ) {
    var nextIndex = 0;
    final indices = <String, int>{};
    final lowLinks = <String, int>{};
    final stack = <String>[];
    final onStack = <String>{};
    final cycles = <PythonDependencyCycle>[];

    void connect(String vertex) {
      indices[vertex] = nextIndex;
      lowLinks[vertex] = nextIndex;
      nextIndex++;
      stack.add(vertex);
      onStack.add(vertex);

      final neighbors = adjacency[vertex]!.toList()..sort();
      for (final neighbor in neighbors) {
        if (!indices.containsKey(neighbor)) {
          connect(neighbor);
          final currentLowLink = lowLinks[vertex]!;
          final neighborLowLink = lowLinks[neighbor]!;
          lowLinks[vertex] = currentLowLink < neighborLowLink
              ? currentLowLink
              : neighborLowLink;
        } else if (onStack.contains(neighbor)) {
          final currentLowLink = lowLinks[vertex]!;
          final neighborIndex = indices[neighbor]!;
          lowLinks[vertex] = currentLowLink < neighborIndex
              ? currentLowLink
              : neighborIndex;
        }
      }

      if (lowLinks[vertex] != indices[vertex]) return;
      final component = <String>[];
      while (stack.isNotEmpty) {
        final member = stack.removeLast();
        onStack.remove(member);
        component.add(member);
        if (member == vertex) break;
      }
      component.sort();

      final hasSelfEdge = component.length == 1 &&
          adjacency[component.first]!.contains(component.first);
      if (component.length > 1 || hasSelfEdge) {
        cycles.add(PythonDependencyCycle(component));
      }
    }

    final vertices = adjacency.keys.toList()..sort();
    for (final vertex in vertices) {
      if (!indices.containsKey(vertex)) connect(vertex);
    }

    cycles.sort((a, b) => a.modules.first.compareTo(b.modules.first));
    return cycles;
  }
}
