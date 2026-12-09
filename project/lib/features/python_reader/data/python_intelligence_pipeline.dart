import 'dart:io';

import '../domain/python_intelligence_report.dart';
import 'python_code_understanding_analyzer.dart';
import 'python_cross_file_analyzer.dart';
import 'python_dependency_graph_builder.dart';
import 'python_file_reader.dart';
import 'python_object_flow_analyzer.dart';
import 'python_project_analyzer.dart';
import 'python_project_indexer.dart';
import 'python_semantic_analyzer.dart';

/// Runs the complete bounded, non-executing Python intelligence pipeline.
class PythonIntelligencePipeline {
  const PythonIntelligencePipeline({
    this.maximumFiles = 200,
    this.maximumDepth = 12,
    this.maximumDirectories = 500,
    this.maximumFileBytes = 1024 * 1024,
  });

  final int maximumFiles;
  final int maximumDepth;
  final int maximumDirectories;
  final int maximumFileBytes;

  Future<PythonIntelligenceReport> analyzeProject({
    required Directory approvedRoot,
  }) async {
    final scan = await PythonProjectIndexer(
      approvedRoot: approvedRoot,
      fileReader: PythonFileReader(
        approvedRoot: approvedRoot,
        maximumFileBytes: maximumFileBytes,
      ),
      maximumFiles: maximumFiles,
      maximumDepth: maximumDepth,
      maximumDirectories: maximumDirectories,
    ).scan();

    final project = const PythonProjectAnalyzer().analyze(scan);
    final dependencies = const PythonDependencyGraphBuilder().build(project);
    final codeUnderstanding = const PythonCodeUnderstandingAnalyzer().analyze(
      scan,
      project,
    );
    final semantics = const PythonSemanticAnalyzer().analyze(scan, project);
    final crossFileIndex = const PythonCrossFileAnalyzer().analyze(
      scan,
      project,
    );
    final objectFlow = const PythonObjectFlowAnalyzer().analyze(scan, project);

    return PythonIntelligenceReport(
      project: project,
      dependencies: dependencies,
      codeUnderstanding: codeUnderstanding,
      semantics: semantics,
      crossFileIndex: crossFileIndex,
      objectFlow: objectFlow,
      sourceIssues: List.unmodifiable(
        scan.errors.map(
          (error) =>
              PythonSourceIssue(path: error.path, message: error.message),
        ),
      ),
      scannedFileCount: scan.files.length,
      scannedByteCount: scan.totalBytes,
      visitedDirectoryCount: scan.visitedDirectories,
      skippedEntryCount: scan.skippedEntries,
      scanLimitReached: scan.limitReached,
    );
  }
}
