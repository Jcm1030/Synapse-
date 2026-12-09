import 'package:path/path.dart' as p;

import '../domain/python_project_intelligence.dart';
import '../domain/python_symbol.dart';
import 'python_project_indexer.dart';

/// Builds a cross-file module and import index from a bounded project scan.
///
/// Import classification is conservative: only imports that can be tied to
/// project modules are classified as local; other absolute imports remain
/// external-or-unknown rather than being incorrectly reported as missing.
class PythonProjectAnalyzer {
  const PythonProjectAnalyzer();

  PythonProjectIntelligence analyze(PythonProjectScanResult scan) {
    final modulesByName = <String, PythonProjectModule>{};

    for (final file in scan.files) {
      final relativePath = p.relative(file.canonicalPath, from: scan.rootPath);
      final withoutExtension = p.withoutExtension(relativePath);
      final segments = p
          .split(withoutExtension)
          .where((segment) => segment.isNotEmpty && segment != '.')
          .toList();
      if (segments.isEmpty) continue;

      final isPackage = segments.last == '__init__';
      if (isPackage) segments.removeLast();
      if (segments.isEmpty) continue;

      final moduleName = segments.join('.');
      modulesByName[moduleName] = PythonProjectModule(
        name: moduleName,
        path: file.canonicalPath,
        isPackage: isPackage,
      );
    }

    final moduleNames = modulesByName.keys.toSet();
    final topLevelNames = moduleNames
        .map((name) => name.split('.').first)
        .toSet();

    final imports = <PythonProjectImport>[];
    for (final file in scan.files) {
      final sourceRelative = p.relative(
        file.canonicalPath,
        from: scan.rootPath,
      );

      for (final symbol in file.analysis.symbols) {
        if (symbol.kind != PythonSymbolKind.importStatement) continue;

        final raw = symbol.name;
        final parsed = _parseImport(raw);
        for (final importedModule in parsed) {
          final resolution = _resolveImport(
            importedModule,
            sourceRelative,
            moduleNames,
            topLevelNames,
          );

          imports.add(
            PythonProjectImport(
              sourcePath: file.canonicalPath,
              line: symbol.line,
              rawImport: raw,
              moduleName: importedModule.moduleName,
              resolution: resolution.resolution,
              resolvedPath: resolution.path,
            ),
          );
        }
      }
    }

    final unresolved = imports
        .where(
          (item) => item.resolution == PythonImportResolution.unresolvedLocal,
        )
        .toList();

    return PythonProjectIntelligence(
      rootPath: scan.rootPath,
      modules: List.unmodifiable(
        modulesByName.values.toList()..sort((a, b) => a.name.compareTo(b.name)),
      ),
      imports: List.unmodifiable(imports),
      unresolvedLocalImports: List.unmodifiable(unresolved),
      fileCount: scan.files.length,
      classCount: scan.totalClasses,
      functionCount: scan.totalFunctions,
    );
  }

  List<_ParsedImport> _parseImport(String raw) {
    final arrowIndex = raw.indexOf(' -> ');
    if (arrowIndex >= 0) {
      final modulePart = raw.substring(0, arrowIndex).trim();
      final importedPart = raw.substring(arrowIndex + 4).trim();
      return [
        _ParsedImport(
          moduleName: modulePart,
          importedNames: importedPart
              .split(',')
              .map((value) => value.trim())
              .map((value) => value.split(RegExp(r'\s+as\s+')).first.trim())
              .where((value) => value.isNotEmpty && value != '*')
              .toList(),
          isFromImport: true,
        ),
      ];
    }

    return raw
        .split(',')
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .map((value) {
          final withoutAlias = value.split(RegExp(r'\s+as\s+')).first.trim();
          return _ParsedImport(
            moduleName: withoutAlias,
            importedNames: const [],
            isFromImport: false,
          );
        })
        .toList();
  }

  ({PythonImportResolution resolution, String? path}) _resolveImport(
    _ParsedImport imported,
    String sourceRelative,
    Set<String> moduleNames,
    Set<String> topLevelNames,
  ) {
    final module = imported.moduleName;
    final dotCount =
        module.length - module.replaceFirst(RegExp(r'^\.+'), '').length;
    final isRelative = dotCount > 0;

    if (isRelative) {
      final sourceParts = p.split(p.withoutExtension(sourceRelative));
      final isInit = sourceParts.isNotEmpty && sourceParts.last == '__init__';
      if (isInit) {
        sourceParts.removeLast();
      } else if (sourceParts.isNotEmpty) {
        sourceParts.removeLast();
      }

      final keepCount = sourceParts.length - (dotCount - 1);
      if (keepCount < 0) {
        return (resolution: PythonImportResolution.unresolvedLocal, path: null);
      }

      final baseParts = sourceParts.take(keepCount).toList();
      final remainder = module.substring(dotCount).trim();
      final moduleParts = remainder.isEmpty
          ? <String>[]
          : remainder.split('.').where((part) => part.isNotEmpty).toList();
      final candidateParts = [...baseParts, ...moduleParts];
      var candidate = candidateParts.join('.');

      if (candidate.isEmpty && imported.importedNames.isNotEmpty) {
        candidate = imported.importedNames.first;
      }

      final exact = _findModule(candidate, moduleNames);
      if (exact != null) {
        return (resolution: PythonImportResolution.resolvedLocal, path: exact);
      }

      for (final importedName in imported.importedNames) {
        final child = candidate.isEmpty
            ? importedName
            : '$candidate.$importedName';
        final childMatch = _findModule(child, moduleNames);
        if (childMatch != null) {
          return (
            resolution: PythonImportResolution.resolvedLocal,
            path: childMatch,
          );
        }
      }

      return (resolution: PythonImportResolution.unresolvedLocal, path: null);
    }

    final exact = _findModule(module, moduleNames);
    if (exact != null) {
      return (resolution: PythonImportResolution.resolvedLocal, path: exact);
    }

    if (imported.isFromImport && module.isNotEmpty) {
      for (final importedName in imported.importedNames) {
        final child = '$module.$importedName';
        final childMatch = _findModule(child, moduleNames);
        if (childMatch != null) {
          return (
            resolution: PythonImportResolution.resolvedLocal,
            path: childMatch,
          );
        }
      }
    }

    final topLevel = module.split('.').first;
    if (topLevelNames.contains(topLevel)) {
      return (resolution: PythonImportResolution.unresolvedLocal, path: null);
    }

    return (resolution: PythonImportResolution.externalOrUnknown, path: null);
  }

  String? _findModule(String name, Set<String> moduleNames) {
    if (name.isEmpty) return null;
    return moduleNames.contains(name) ? name : null;
  }
}

class _ParsedImport {
  const _ParsedImport({
    required this.moduleName,
    required this.importedNames,
    required this.isFromImport,
  });

  final String moduleName;
  final List<String> importedNames;
  final bool isFromImport;
}
