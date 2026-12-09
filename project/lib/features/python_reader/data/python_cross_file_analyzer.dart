import '../domain/python_cross_file_index.dart';
import '../domain/python_project_intelligence.dart';
import '../domain/python_symbol.dart';
import '../domain/python_token.dart';
import 'python_project_indexer.dart';

/// Resolves statically recognizable calls through explicit project imports.
/// Dynamic Python dispatch remains unresolved by design.
class PythonCrossFileAnalyzer {
  const PythonCrossFileAnalyzer();

  PythonCrossFileIndex analyze(
    PythonProjectScanResult scan,
    PythonProjectIntelligence intelligence,
  ) {
    final moduleByPath = <String, String>{
      for (final module in intelligence.modules) module.path: module.name,
    };
    final pathByModule = <String, String>{
      for (final module in intelligence.modules) module.name: module.path,
    };
    final declarations = <PythonCrossFileDeclaration>[];

    for (final file in scan.files) {
      final module = moduleByPath[file.canonicalPath];
      if (module == null) continue;
      for (final symbol in file.analysis.symbols) {
        if (symbol.kind == PythonSymbolKind.importStatement) continue;
        declarations.add(PythonCrossFileDeclaration(
          name: symbol.name,
          kind: symbol.kind.name,
          moduleName: module,
          path: file.canonicalPath,
          line: symbol.line,
          parentName: symbol.parentName,
        ));
      }
    }

    final declarationsByModuleAndName =
        <String, List<PythonCrossFileDeclaration>>{};
    for (final declaration in declarations) {
      final key = '${declaration.moduleName}::${declaration.name}';
      declarationsByModuleAndName.putIfAbsent(key, () => []).add(declaration);
    }

    final calls = <PythonCrossFileCall>[];
    for (final file in scan.files) {
      final module = moduleByPath[file.canonicalPath];
      if (module == null) continue;

      final importedNames = <String, String>{};
      final moduleAliases = <String, String>{};
      for (final symbol in file.analysis.symbols.where(
        (item) => item.kind == PythonSymbolKind.importStatement,
      )) {
        final resolved = intelligence.imports.where((item) =>
            item.sourcePath == file.canonicalPath &&
            item.rawImport == symbol.name &&
            item.resolution == PythonImportResolution.resolvedLocal);
        if (symbol.name.contains(' -> ')) {
          for (final item in resolved) {
            final importedPart =
                symbol.name.substring(symbol.name.indexOf(' -> ') + 4);
            for (final rawName in importedPart.split(',')) {
              final pieces = rawName.trim().split(RegExp(r'\s+as\s+'));
              final original = pieces.first.trim();
              if (original.isEmpty || original == '*') continue;
              final alias = pieces.length > 1
                  ? pieces.last.trim()
                  : original;
              final targetModule = _moduleForImport(
                item.moduleName,
                item.resolvedPath,
                pathByModule,
              );
              if (targetModule != null) {
                importedNames[alias] = '$targetModule.$original';
              }
            }
          }
        } else {
          for (final item in resolved) {
            final pieces = item.moduleName.split('.');
            final rawItem = symbol.name.split(',').first.trim();
            final aliasParts = rawItem.split(RegExp(r'\s+as\s+'));
            final alias = aliasParts.length > 1
                ? aliasParts.last.trim()
                : pieces.first;
            moduleAliases[alias] = item.moduleName;
          }
        }
      }

      final tokens = file.analysis.tokens.where((token) =>
          token.type != PythonTokenType.comment &&
          token.type != PythonTokenType.newline &&
          token.type != PythonTokenType.indent &&
          token.type != PythonTokenType.dedent &&
          token.type != PythonTokenType.endOfFile &&
          token.type != PythonTokenType.error).toList();

      for (var i = 0; i + 1 < tokens.length; i++) {
        final token = tokens[i];
        if (token.type != PythonTokenType.identifier ||
            tokens[i + 1].lexeme != '(' ||
            token.line != tokens[i + 1].line) {
          continue;
        }
        if (i > 0 && tokens[i - 1].lexeme == 'def') continue;

        final isAttribute = i >= 2 && tokens[i - 1].lexeme == '.';
        String? targetModule;
        String targetName = token.lexeme;
        String? importedAs;
        var resolution = PythonCrossFileResolution.importedExternalOrUnknown;

        if (isAttribute && i >= 2) {
          final aliasToken = tokens[i - 2];
          targetModule = moduleAliases[aliasToken.lexeme];
          if (targetModule != null) {
            resolution = PythonCrossFileResolution.resolvedDeclaration;
          } else {
            resolution = PythonCrossFileResolution.dynamicAttribute;
          }
        } else if (importedNames.containsKey(token.lexeme)) {
          final target = importedNames[token.lexeme]!;
          final split = target.lastIndexOf('.');
          targetModule = split < 0 ? null : target.substring(0, split);
          targetName = split < 0 ? target : target.substring(split + 1);
          importedAs = token.lexeme;
          resolution = PythonCrossFileResolution.resolvedDeclaration;
        } else {
          final local = declarationsByModuleAndName['$module::${token.lexeme}'];
          if (local != null && local.isNotEmpty) {
            calls.add(PythonCrossFileCall(
              name: token.lexeme,
              moduleName: module,
              path: file.canonicalPath,
              line: token.line,
              column: token.column,
              resolution: PythonCrossFileResolution.resolvedDeclaration,
              targetQualifiedName: local.first.qualifiedName,
            ));
            continue;
          }
          resolution = PythonCrossFileResolution.importedExternalOrUnknown;
        }

        PythonCrossFileDeclaration? target;
        if (targetModule != null) {
          final candidates =
              declarationsByModuleAndName['$targetModule::$targetName'] ??
                  const <PythonCrossFileDeclaration>[];
          if (candidates.isNotEmpty) target = candidates.first;
        }

        if (resolution == PythonCrossFileResolution.resolvedDeclaration &&
            target == null) {
          resolution = PythonCrossFileResolution.unresolvedProjectTarget;
        }

        calls.add(PythonCrossFileCall(
          name: token.lexeme,
          moduleName: module,
          path: file.canonicalPath,
          line: token.line,
          column: token.column,
          resolution: resolution,
          targetQualifiedName: target?.qualifiedName,
          importedAs: importedAs,
        ));
      }
    }

    declarations.sort((a, b) {
      final module = a.moduleName.compareTo(b.moduleName);
      if (module != 0) return module;
      final line = a.line.compareTo(b.line);
      return line != 0 ? line : a.name.compareTo(b.name);
    });
    calls.sort((a, b) {
      final path = a.path.compareTo(b.path);
      if (path != 0) return path;
      final line = a.line.compareTo(b.line);
      return line != 0 ? line : a.column.compareTo(b.column);
    });

    return PythonCrossFileIndex(
      declarations: List.unmodifiable(declarations),
      calls: List.unmodifiable(calls),
    );
  }

  String? _moduleForImport(
    String moduleName,
    String? resolvedPath,
    Map<String, String> pathByModule,
  ) {
    if (pathByModule.containsKey(moduleName)) return moduleName;
    if (resolvedPath == null) return null;
    for (final entry in pathByModule.entries) {
      if (entry.value == resolvedPath) return entry.key;
    }
    return null;
  }
}
