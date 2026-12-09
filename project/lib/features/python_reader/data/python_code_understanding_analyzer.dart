import '../domain/python_code_understanding.dart';
import '../domain/python_project_intelligence.dart';
import '../domain/python_symbol.dart';
import '../domain/python_token.dart';
import 'python_project_indexer.dart';

/// Extracts a conservative, static view of declarations, calls, and writes.
/// This is token-based analysis, not Python execution or full name resolution.
class PythonCodeUnderstandingAnalyzer {
  const PythonCodeUnderstandingAnalyzer();

  static const Set<String> _builtins = {
    'abs', 'all', 'any', 'ascii', 'bin', 'bool', 'breakpoint', 'bytearray',
    'bytes', 'callable', 'chr', 'classmethod', 'compile', 'complex',
    'delattr', 'dict', 'dir', 'divmod', 'enumerate', 'eval', 'exec', 'filter',
    'float', 'format', 'frozenset', 'getattr', 'globals', 'hasattr', 'hash',
    'help', 'hex', 'id', 'input', 'int', 'isinstance', 'issubclass', 'iter',
    'len', 'list', 'locals', 'map', 'max', 'memoryview', 'min', 'next',
    'object', 'oct', 'open', 'ord', 'pow', 'print', 'property', 'range',
    'repr', 'reversed', 'round', 'set', 'setattr', 'slice', 'sorted',
    'staticmethod', 'str', 'sum', 'super', 'tuple', 'type', 'vars', 'zip',
    '__import__',
  };

  static const Set<String> _nonCallKeywords = {
    'if', 'elif', 'while', 'for', 'with', 'except', 'return', 'yield',
    'assert', 'del', 'raise', 'def', 'class', 'async', 'await', 'not',
    'and', 'or', 'in', 'is', 'lambda',
  };

  static const Set<String> _assignmentOperators = {
    '=', '+=', '-=', '*=', '/=', '//=', '%=', '**=', '&=', '|=', '^=',
    '>>=', '<<=', '@=',
  };

  PythonCodeUnderstanding analyze(
    PythonProjectScanResult scan,
    PythonProjectIntelligence intelligence,
  ) {
    final moduleByPath = <String, String>{
      for (final module in intelligence.modules) module.path: module.name,
    };
    final declarations = <PythonCodeDeclaration>[];
    final assignments = <PythonAssignmentReference>[];
    final pendingCalls = <_PendingCall>[];
    final importedBindingsByModule = <String, Set<String>>{};

    for (final file in scan.files) {
      final moduleName = moduleByPath[file.canonicalPath];
      if (moduleName == null) continue;
      final analysis = file.analysis;
      final importedBindings = importedBindingsByModule.putIfAbsent(
        moduleName,
        () => <String>{},
      );

      for (final symbol in analysis.symbols) {
        if (symbol.kind == PythonSymbolKind.importStatement) {
          importedBindings.addAll(_importedBindings(symbol.name));
          continue;
        }
        declarations.add(PythonCodeDeclaration(
          name: symbol.name,
          kind: symbol.kind.name,
          moduleName: moduleName,
          path: file.canonicalPath,
          line: symbol.line,
          parentName: symbol.parentName,
        ));
      }

      final tokens = analysis.tokens
          .where((token) =>
              token.type != PythonTokenType.comment &&
              token.type != PythonTokenType.newline &&
              token.type != PythonTokenType.indent &&
              token.type != PythonTokenType.dedent &&
              token.type != PythonTokenType.endOfFile &&
              token.type != PythonTokenType.error)
          .toList();

      for (var i = 0; i < tokens.length; i++) {
        final token = tokens[i];
        if (token.type != PythonTokenType.identifier || i + 1 >= tokens.length) {
          continue;
        }

        final next = tokens[i + 1];
        if (token.line != next.line) continue;
        if (next.lexeme == '(' && next.type == PythonTokenType.delimiter) {
          final previous = i > 0 ? tokens[i - 1] : null;
          final isAttributeCall = previous?.lexeme == '.';
          final isDeclaration = previous?.lexeme == 'def';
          if (!isDeclaration && !_nonCallKeywords.contains(token.lexeme)) {
            pendingCalls.add(_PendingCall(
              name: token.lexeme,
              moduleName: moduleName,
              path: file.canonicalPath,
              line: token.line,
              column: token.column,
              isAttribute: isAttributeCall,
            ));
          }
        }

        if (_assignmentOperators.contains(next.lexeme)) {
          assignments.add(PythonAssignmentReference(
            name: token.lexeme,
            moduleName: moduleName,
            path: file.canonicalPath,
            line: token.line,
            column: token.column,
            operator: next.lexeme,
          ));
        }
      }
    }

    final declarationsByName = <String, List<PythonCodeDeclaration>>{};
    for (final declaration in declarations) {
      declarationsByName.putIfAbsent(declaration.name, () => []).add(declaration);
    }

    final calls = pendingCalls.map((call) {
      if (call.isAttribute) {
        return PythonCallReference(
          name: call.name,
          moduleName: call.moduleName,
          path: call.path,
          line: call.line,
          column: call.column,
          resolution: PythonCallResolution.attributeOrDynamic,
        );
      }

      final localTarget = (declarationsByName[call.name] ?? const [])
          .where((target) => target.moduleName == call.moduleName)
          .toList();
      if (localTarget.isNotEmpty) {
        final target = localTarget.first;
        return PythonCallReference(
          name: call.name,
          moduleName: call.moduleName,
          path: call.path,
          line: call.line,
          column: call.column,
          resolution: PythonCallResolution.resolvedProject,
          targetModule: target.moduleName,
        );
      }

      final isImported = importedBindingsByModule[call.moduleName]
              ?.contains(call.name) ??
          false;
      final isBuiltin = _builtins.contains(call.name);
      return PythonCallReference(
        name: call.name,
        moduleName: call.moduleName,
        path: call.path,
        line: call.line,
        column: call.column,
        resolution: isImported
            ? PythonCallResolution.importedOrExternal
            : isBuiltin
                ? PythonCallResolution.builtinOrLanguage
                : PythonCallResolution.unresolvedPotential,
      );
    }).toList();

    declarations.sort((a, b) {
      final module = a.moduleName.compareTo(b.moduleName);
      if (module != 0) return module;
      final line = a.line.compareTo(b.line);
      return line != 0 ? line : a.name.compareTo(b.name);
    });
    calls.sort((a, b) {
      final path = a.path.compareTo(b.path);
      if (path != 0) return path;
      return a.line.compareTo(b.line);
    });
    assignments.sort((a, b) {
      final path = a.path.compareTo(b.path);
      if (path != 0) return path;
      return a.line.compareTo(b.line);
    });

    return PythonCodeUnderstanding(
      declarations: List.unmodifiable(declarations),
      calls: List.unmodifiable(calls),
      assignments: List.unmodifiable(assignments),
    );
  }

  Set<String> _importedBindings(String raw) {
    final arrow = raw.indexOf(' -> ');
    final importedPart = arrow >= 0 ? raw.substring(arrow + 4) : raw;
    return importedPart
        .split(',')
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty && item != '*')
        .map((item) {
          final aliasParts = item.split(RegExp(r'\s+as\s+'));
          return aliasParts.length > 1
              ? aliasParts.last.trim()
              : aliasParts.first.trim().split('.').last;
        })
        .where((item) => item.isNotEmpty)
        .toSet();
  }
}

class _PendingCall {
  const _PendingCall({
    required this.name,
    required this.moduleName,
    required this.path,
    required this.line,
    required this.column,
    required this.isAttribute,
  });

  final String name;
  final String moduleName;
  final String path;
  final int line;
  final int column;
  final bool isAttribute;
}
