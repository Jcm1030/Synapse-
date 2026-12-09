import 'dart:io';

import 'package:path/path.dart' as p;

import 'python_file_reader.dart';

class PythonProjectScanError {
  const PythonProjectScanError({
    required this.path,
    required this.message,
  });

  final String path;
  final String message;
}

class PythonProjectScanResult {
  const PythonProjectScanResult({
    required this.rootPath,
    required this.files,
    required this.errors,
    required this.visitedDirectories,
    required this.skippedEntries,
    required this.limitReached,
  });

  final String rootPath;
  final List<PythonFileAnalysis> files;
  final List<PythonProjectScanError> errors;
  final int visitedDirectories;
  final int skippedEntries;
  final bool limitReached;

  int get totalClasses =>
      files.fold(0, (total, file) => total + file.analysis.classCount);

  int get totalFunctions =>
      files.fold(0, (total, file) => total + file.analysis.functionCount);

  int get totalImports =>
      files.fold(0, (total, file) => total + file.analysis.importCount);

  int get totalBytes =>
      files.fold(0, (total, file) => total + file.byteCount);
}

/// Discovers and analyzes Python files without executing or changing them.
class PythonProjectIndexer {
  PythonProjectIndexer({
    required this.approvedRoot,
    PythonFileReader? fileReader,
    this.maximumFiles = 200,
    this.maximumDepth = 12,
    this.maximumDirectories = 500,
  }) : _fileReader = fileReader ?? PythonFileReader(
          approvedRoot: approvedRoot,
        ) {
    if (maximumFiles <= 0 || maximumDepth < 0 || maximumDirectories <= 0) {
      throw ArgumentError('Project scan limits must be positive; depth may be zero.');
    }
  }

  final Directory approvedRoot;
  final PythonFileReader _fileReader;
  final int maximumFiles;
  final int maximumDepth;
  final int maximumDirectories;

  static const Set<String> _ignoredDirectoryNames = {
    '.git',
    '.dart_tool',
    '.idea',
    '.pytest_cache',
    '.mypy_cache',
    '.tox',
    '.venv',
    'venv',
    '__pycache__',
    'node_modules',
    'build',
    'dist',
  };

  Future<PythonProjectScanResult> scan() async {
    final rootPath = await approvedRoot.resolveSymbolicLinks();
    final rootType = await FileSystemEntity.type(
      rootPath,
      followLinks: false,
    );
    if (rootType != FileSystemEntityType.directory) {
      throw const FileSystemException(
        'The approved Python project root is not a directory.',
      );
    }

    final files = <PythonFileAnalysis>[];
    final errors = <PythonProjectScanError>[];
    var visitedDirectories = 0;
    var skippedEntries = 0;
    var limitReached = false;

    Future<void> visit(Directory directory, int depth) async {
      if (limitReached) return;
      if (depth > maximumDepth) {
        skippedEntries++;
        return;
      }
      if (visitedDirectories >= maximumDirectories) {
        limitReached = true;
        return;
      }

      final directoryPath = await directory.resolveSymbolicLinks();
      if (!_isWithinRoot(rootPath, directoryPath)) {
        skippedEntries++;
        return;
      }

      visitedDirectories++;
      late final List<FileSystemEntity> entries;
      try {
        entries = await directory.list(followLinks: false).toList();
      } on FileSystemException catch (error) {
        errors.add(PythonProjectScanError(
          path: directory.path,
          message: error.message,
        ));
        return;
      }

      entries.sort((a, b) => a.path.compareTo(b.path));
      for (final entry in entries) {
        if (limitReached) break;

        final name = p.basename(entry.path);
        final type = await FileSystemEntity.type(
          entry.path,
          followLinks: false,
        );

        if (type == FileSystemEntityType.link) {
          skippedEntries++;
          continue;
        }

        if (type == FileSystemEntityType.directory) {
          if (name.startsWith('.') ||
              _ignoredDirectoryNames.contains(name.toLowerCase())) {
            skippedEntries++;
            continue;
          }
          if (depth >= maximumDepth) {
            skippedEntries++;
            continue;
          }
          await visit(Directory(entry.path), depth + 1);
          continue;
        }

        if (type != FileSystemEntityType.file ||
            p.extension(name).toLowerCase() != '.py') {
          skippedEntries++;
          continue;
        }

        try {
          final analysis = await _fileReader.analyzeFile(File(entry.path));
          files.add(analysis);
        } on FileSystemException catch (error) {
          errors.add(PythonProjectScanError(
            path: entry.path,
            message: error.message,
          ));
        } on PythonFileReaderException catch (error) {
          errors.add(PythonProjectScanError(
            path: entry.path,
            message: error.message,
          ));
        } on FormatException catch (error) {
          errors.add(PythonProjectScanError(
            path: entry.path,
            message: error.message,
          ));
        }

        if (files.length >= maximumFiles) {
          limitReached = true;
        }
      }
    }

    await visit(Directory(rootPath), 0);

    return PythonProjectScanResult(
      rootPath: rootPath,
      files: List.unmodifiable(files),
      errors: List.unmodifiable(errors),
      visitedDirectories: visitedDirectories,
      skippedEntries: skippedEntries,
      limitReached: limitReached,
    );
  }

  bool _isWithinRoot(String rootPath, String candidatePath) {
    final relative = p.relative(
      p.normalize(candidatePath),
      from: p.normalize(rootPath),
    );
    return relative != '..' &&
        !p.isAbsolute(relative) &&
        !relative.startsWith('..' + p.separator);
  }
}
