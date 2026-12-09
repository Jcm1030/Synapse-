import 'python_code_understanding.dart';
import 'python_cross_file_index.dart';
import 'python_dependency_graph.dart';
import 'python_object_flow.dart';
import 'python_project_intelligence.dart';
import 'python_semantic_analysis.dart';

class PythonSourceIssue {
  const PythonSourceIssue({required this.path, required this.message});

  final String path;
  final String message;
}

/// One immutable result bundle for downstream SYNAPSE research components.
class PythonIntelligenceReport {
  const PythonIntelligenceReport({
    required this.project,
    required this.dependencies,
    required this.codeUnderstanding,
    required this.semantics,
    required this.crossFileIndex,
    required this.objectFlow,
    required this.sourceIssues,
    required this.scannedFileCount,
    required this.scannedByteCount,
    required this.visitedDirectoryCount,
    required this.skippedEntryCount,
    required this.scanLimitReached,
  });

  final PythonProjectIntelligence project;
  final PythonDependencyGraph dependencies;
  final PythonCodeUnderstanding codeUnderstanding;
  final PythonSemanticAnalysis semantics;
  final PythonCrossFileIndex crossFileIndex;
  final PythonObjectFlowAnalysis objectFlow;
  final List<PythonSourceIssue> sourceIssues;
  final int scannedFileCount;
  final int scannedByteCount;
  final int visitedDirectoryCount;
  final int skippedEntryCount;
  final bool scanLimitReached;

  bool get isPartial => scanLimitReached || sourceIssues.isNotEmpty;

  int get resolvedImportCount => project.resolvedLocalImportCount;

  int get unresolvedImportCount => project.unresolvedLocalImports.length;

  int get resolvedMethodCallCount => objectFlow.resolvedMethodCallCount;

  /// Compact, source-free summary suitable for research-engine handoff.
  Map<String, Object?> toSummaryJson() => {
    'rootPath': project.rootPath,
    'partial': isPartial,
    'scan': {
      'files': scannedFileCount,
      'bytes': scannedByteCount,
      'visitedDirectories': visitedDirectoryCount,
      'skippedEntries': skippedEntryCount,
      'limitReached': scanLimitReached,
      'issues': sourceIssues
          .map((issue) => {'path': issue.path, 'message': issue.message})
          .toList(growable: false),
    },
    'project': {
      'modules': project.modules.length,
      'classes': project.classCount,
      'functions': project.functionCount,
      'resolvedImports': resolvedImportCount,
      'unresolvedLocalImports': unresolvedImportCount,
      'externalOrUnknownImports': project.externalOrUnknownImportCount,
    },
    'dependencies': {
      'nodes': dependencies.moduleCount,
      'edges': dependencies.edgeCount,
      'circularGroups': dependencies.circularGroupCount,
      'isolatedModules': dependencies.isolatedModuleCount,
    },
    'codeUnderstanding': {
      'declarations': codeUnderstanding.declarations.length,
      'calls': codeUnderstanding.calls.length,
      'resolvedCalls': codeUnderstanding.resolvedCallCount,
      'unresolvedPotentialCalls':
          codeUnderstanding.unresolvedPotentialCallCount,
      'assignments': codeUnderstanding.assignments.length,
    },
    'semantics': {
      'parameters': semantics.parameters.length,
      'returns': semantics.returns.length,
      'definitions': semantics.definitionCount,
      'references': semantics.referenceCount,
      'potentialIssues': semantics.potentialIssueCount,
    },
    'crossFile': {
      'declarations': crossFileIndex.declarations.length,
      'calls': crossFileIndex.calls.length,
      'resolvedCalls': crossFileIndex.resolvedCallCount,
      'unresolvedProjectTargets': crossFileIndex.unresolvedProjectTargetCount,
    },
    'objectFlow': {
      'bindings': objectFlow.bindings.length,
      'methodCalls': objectFlow.methodCalls.length,
      'resolvedMethodCalls': objectFlow.resolvedMethodCallCount,
      'unresolvedMethodCalls': objectFlow.unresolvedMethodCallCount,
      'unknownReceiverCalls': objectFlow.unknownReceiverCallCount,
    },
  };
}
