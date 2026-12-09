import 'python_symbol.dart';
import 'python_token.dart';

/// Extracts declarations and imports from logical Python statements.
///
/// This is a lightweight structural analyzer, not a complete Python AST.
class PythonStructureAnalyzer {
  const PythonStructureAnalyzer();

  List<PythonSymbol> analyze(List<PythonToken> tokens) {
    final statements = <List<PythonToken>>[];
    var current = <PythonToken>[];

    for (final token in tokens) {
      if (token.type == PythonTokenType.endOfFile) break;
      if (token.type == PythonTokenType.comment ||
          token.type == PythonTokenType.indent ||
          token.type == PythonTokenType.dedent) {
        continue;
      }
      if (token.type == PythonTokenType.newline) {
        if (current.isNotEmpty) {
          statements.add(current);
          current = <PythonToken>[];
        }
        continue;
      }
      current.add(token);
    }
    if (current.isNotEmpty) statements.add(current);

    final symbols = <PythonSymbol>[];
    final scopeStack = <({String name, int indentation, bool isClass})>[];
    var pendingDecorators = <String>[];

    for (final statement in statements) {
      if (statement.isEmpty) continue;
      final first = statement.first;
      final indentation = first.column - 1;
      while (scopeStack.isNotEmpty &&
          indentation <= scopeStack.last.indentation) {
        scopeStack.removeLast();
      }

      final values = statement.map((token) => token.lexeme).toList();
      final line = first.line;

      if (values.first == '@') {
        pendingDecorators.add(values.join());
        continue;
      }

      final declarationIndex = _declarationIndex(values);
      if (declarationIndex >= 0 &&
          declarationIndex + 1 < values.length &&
          _isName(values[declarationIndex + 1])) {
        final isClass = values[declarationIndex] == 'class';
        final name = values[declarationIndex + 1];
        String? parentClass;
        for (final scope in scopeStack.reversed) {
          if (scope.isClass) {
            parentClass = scope.name;
            break;
          }
        }

        symbols.add(PythonSymbol(
          kind: isClass
              ? PythonSymbolKind.classDefinition
              : PythonSymbolKind.functionDefinition,
          name: name,
          line: line,
          indentation: indentation,
          parentName: parentClass,
          decorators: List.unmodifiable(pendingDecorators),
          signature: values.sublist(declarationIndex).join(),
        ));
        pendingDecorators = [];
        scopeStack.add((
          name: name,
          indentation: indentation,
          isClass: isClass,
        ));
        continue;
      }

      if (_isImport(values)) {
        symbols.add(PythonSymbol(
          kind: PythonSymbolKind.importStatement,
          name: _importName(values),
          line: line,
          indentation: indentation,
          parentName: _nearestClassName(scopeStack),
        ));
      }

      pendingDecorators = [];
    }

    return List.unmodifiable(symbols);
  }

  String? _nearestClassName(
    List<({String name, int indentation, bool isClass})> scopes,
  ) {
    for (final scope in scopes.reversed) {
      if (scope.isClass) return scope.name;
    }
    return null;
  }

  int _declarationIndex(List<String> values) {
    if (values.length >= 3 && values[0] == 'async' && values[1] == 'def') {
      return 1;
    }
    if (values.length >= 2 &&
        (values[0] == 'def' || values[0] == 'class')) {
      return 0;
    }
    return -1;
  }

  bool _isName(String value) =>
      RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$').hasMatch(value);

  bool _isImport(List<String> values) =>
      values.isNotEmpty &&
      (values.first == 'import' || values.first == 'from');

  String _importName(List<String> values) {
    if (values.first == 'from') {
      final importIndex = values.indexOf('import');
      final module = importIndex > 1
          ? values.sublist(1, importIndex).join()
          : '<unknown>';
      final imported = importIndex >= 0 && importIndex + 1 < values.length
          ? values
              .sublist(importIndex + 1)
              .where((value) => value != '(' && value != ')')
              .join()
          : '';
      return '$module -> $imported';
    }

    return values.length > 1
        ? values.sublist(1).where((value) => value != '(' && value != ')').join()
        : '<unknown>';
  }
}
