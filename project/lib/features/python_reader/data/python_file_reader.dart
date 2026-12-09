import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../domain/python_source_reader.dart';

class PythonFileAnalysis {
  const PythonFileAnalysis({
    required this.canonicalPath,
    required this.byteCount,
    required this.analysis,
  });

  final String canonicalPath;
  final int byteCount;
  final PythonSourceAnalysis analysis;
}

class PythonFileReaderException implements Exception {
  const PythonFileReaderException(this.message);

  final String message;

  @override
  String toString() => 'PythonFileReaderException: $message';
}

/// Reads and analyzes Python files beneath one explicitly approved directory.
///
/// This service never executes, creates, or modifies source files.
class PythonFileReader {
  PythonFileReader({
    required Directory approvedRoot,
    PythonSourceReader? sourceReader,
    this.maximumFileBytes = 1024 * 1024,
  })  : _approvedRoot = approvedRoot,
        _sourceReader = sourceReader ?? PythonSourceReader() {
    if (maximumFileBytes <= 0) {
      throw ArgumentError.value(
        maximumFileBytes,
        'maximumFileBytes',
        'Must be greater than zero.',
      );
    }
  }

  final Directory _approvedRoot;
  final PythonSourceReader _sourceReader;
  final int maximumFileBytes;

  Future<PythonFileAnalysis> analyzeFile(File file) async {
    final rootPath = await _approvedRoot.resolveSymbolicLinks();
    final candidatePath = p.normalize(file.absolute.path);

    final entityType = await FileSystemEntity.type(
      candidatePath,
      followLinks: false,
    );
    if (entityType == FileSystemEntityType.link) {
      throw const PythonFileReaderException(
        'Symbolic links are not accepted as Python source files.',
      );
    }
    if (entityType != FileSystemEntityType.file) {
      throw const PythonFileReaderException(
        'The selected path is not a regular file.',
      );
    }

    final canonicalPath = await File(candidatePath).resolveSymbolicLinks();
    if (!_isWithinRoot(rootPath, canonicalPath)) {
      throw const PythonFileReaderException(
        'The selected file is outside the approved project directory.',
      );
    }

    if (p.extension(canonicalPath).toLowerCase() != '.py') {
      throw const PythonFileReaderException(
        'Only files with the .py extension can be analyzed.',
      );
    }

    final canonicalFile = File(canonicalPath);
    final initialLength = await canonicalFile.length();
    if (initialLength > maximumFileBytes) {
      throw PythonFileReaderException(
        'Python file exceeds the $maximumFileBytes byte limit.',
      );
    }

    final bytes = BytesBuilder(copy: false);
    var byteCount = 0;
    try {
      await for (final chunk in canonicalFile.openRead()) {
        byteCount += chunk.length;
        if (byteCount > maximumFileBytes) {
          throw PythonFileReaderException(
            'Python file exceeded the $maximumFileBytes byte limit while reading.',
          );
        }
        bytes.add(chunk);
      }
    } on PythonFileReaderException {
      rethrow;
    } on FileSystemException catch (error) {
      throw PythonFileReaderException(
        'Unable to read the selected Python file: ${error.message}',
      );
    }

    final sourceBytes = bytes.takeBytes();
    late final String source;
    try {
      source = utf8.decode(sourceBytes, allowMalformed: false);
    } on FormatException {
      throw const PythonFileReaderException(
        'The Python file is not valid UTF-8 text.',
      );
    }

    final analysis = _sourceReader.analyzeSource(
      source,
      sourceName: canonicalPath,
    );

    return PythonFileAnalysis(
      canonicalPath: canonicalPath,
      byteCount: sourceBytes.length,
      analysis: analysis,
    );
  }

  bool _isWithinRoot(String rootPath, String filePath) {
    final normalizedRoot = p.normalize(rootPath);
    final normalizedFile = p.normalize(filePath);
    final relative = p.relative(normalizedFile, from: normalizedRoot);

    return relative != '..' &&
        !p.isAbsolute(relative) &&
        !relative.startsWith('..' + p.separator);
  }
}
