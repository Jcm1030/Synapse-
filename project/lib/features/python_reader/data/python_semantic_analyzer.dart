import '../domain/python_semantic_analysis.dart';
import '../domain/python_project_intelligence.dart';
import '../domain/python_symbol.dart';
import '../domain/python_token.dart';
import 'python_project_indexer.dart';

/// Builds a bounded, heuristic semantic view. It never executes Python.
class PythonSemanticAnalyzer {
  const PythonSemanticAnalyzer();

  static const Set<String> _keywords = {
    'False', 'None', 'True', 'and', 'as', 'assert', 'async', 'await',
    'break', 'class', 'continue', 'def', 'del', 'elif', 'else', 'except',
    'finally', 'for', 'from', 'global', 'if', 'import', 'in', 'is',
    'lambda', 'nonlocal', 'not', 'or', 'pass', 'raise', 'return', 'try',
    'while', 'with', 'yield',
  };

  static const Set<String> _builtins = {
    'abs', 'all', 'any', 'bool', 'bytes', 'callable', 'dict', 'enumerate',
    'filter', 'float', 'int', 'isinstance', 'len', 'list', 'map', 'max',
    'min', 'object', 'print', 'range', 'set', 'str', 'sum', 'tuple', 'type',
    'zip', 'open', 'super', 'property', 'staticmethod', 'classmethod',
  };

  static const Set<String> _assignmentOperators = {
    '=', '+=', '-=', '*=', '/=', '//=', '%=', '**=', '&=', '|=', '^=',
    '>>=', '<<=', '@=',
  };

  PythonSemanticAnalysis analyze(
    PythonProjectScanResult scan,
    PythonProjectIntelligence intelligence,
  ) {
    final moduleByPath = {
      for (final module in intelligence.modules) module.path: module.name,
    };
    final parameters = <PythonFunctionParameter>[];
    final returns = <PythonReturnReference>[];
    final variables = <PythonVariableOccurrence>[];
    final issues = <PythonPotentialIssue>[];

    for (final file in scan.files) {
      final module = moduleByPath[file.canonicalPath];
      if (module == null) continue;
      final tokens = file.analysis.tokens;
      final statements = _statements(tokens);
      final functions = file.analysis.symbols
          .where((s) => s.kind == PythonSymbolKind.functionDefinition)
          .toList();

      final imported = <String>{};
      for (final symbol in file.analysis.symbols.where(
        (s) => s.kind == PythonSymbolKind.importStatement,
      )) {
        imported.addAll(_importNames(symbol.name));
      }
      final moduleDeclarations = file.analysis.symbols
          .where((s) => s.indentation == 0)
          .map((s) => s.name)
          .toSet();

      final definitionsByScope = <String, Set<String>>{};
      final referencesByScope = <String, List<PythonToken>>{};
      final parameterNamesByScope = <String, Set<String>>{};
      final definitionTokensByScope = <String, List<PythonToken>>{};

      for (final statement in statements) {
        if (statement.isEmpty) continue;
        final first = statement.first;
        final indentation = first.column - 1;
        final function = _activeFunction(functions, first.line, indentation);
        final scope = function == null
            ? '<module>'
            : _qualifiedFunctionName(function);
        final values = statement.map((t) => t.lexeme).toList();

        if (_isFunctionHeader(values)) {
          final functionName = values[1] == 'def' ? values[2] : values[1];
          final headerSymbol = functions.firstWhere(
            (item) => item.line == first.line && item.name == functionName,
            orElse: () => functions.first,
          );
          final functionScope = headerSymbol.parentName == null
              ? functionName
              : '${headerSymbol.parentName}.$functionName';
          final parsed = _parameters(
            statement,
            functionName,
            module,
            file.canonicalPath,
            first.line,
            headerSymbol.parentName,
          );
          parameters.addAll(parsed);
          parameterNamesByScope.putIfAbsent(
            functionScope, () => <String>{},
          ).addAll(parsed.map((p) => p.name));
          definitionsByScope.putIfAbsent(
            functionScope, () => <String>{},
          ).addAll(parsed.map((p) => p.name));
          continue;
        }

        final returnIndex = values.indexOf('return');
        if (returnIndex >= 0 && function != null) {
          returns.add(PythonReturnReference(
            functionName: function.name,
            moduleName: module,
            path: file.canonicalPath,
            line: first.line,
            valuePresent: returnIndex + 1 < values.length,
            className: function.parentName,
          ));
        }

        final localDefinitions = definitionsByScope.putIfAbsent(
          scope, () => <String>{},
        );
        for (var i = 0; i + 1 < statement.length; i++) {
          final current = statement[i];
          final next = statement[i + 1];
          if (current.type == PythonTokenType.identifier &&
              _assignmentOperators.contains(next.lexeme) &&
              (i == 0 || statement[i - 1].lexeme != '.')) {
            localDefinitions.add(current.lexeme);
            definitionTokensByScope.putIfAbsent(
              scope, () => <PythonToken>[],
            ).add(current);
            variables.add(PythonVariableOccurrence(
              name: current.lexeme,
              moduleName: module,
              path: file.canonicalPath,
              line: current.line,
              column: current.column,
              scopeName: scope,
              kind: PythonVariableOccurrenceKind.definition,
              confidence: PythonSemanticConfidence.moderate,
            ));
          }
        }

        final scopeReferences = referencesByScope.putIfAbsent(
          scope, () => <PythonToken>[],
        );
        for (var i = 0; i < statement.length; i++) {
          final token = statement[i];
          if (token.type != PythonTokenType.identifier ||
              _keywords.contains(token.lexeme)) {
            continue;
          }
          if (i > 0 && statement[i - 1].lexeme == '.') continue;
          if (i + 1 < statement.length &&
              _assignmentOperators.contains(statement[i + 1].lexeme)) {
            continue;
          }
          if (i > 0 &&
              (statement[i - 1].lexeme == 'def' ||
                  statement[i - 1].lexeme == 'class')) {
            continue;
          }
          scopeReferences.add(token);
          variables.add(PythonVariableOccurrence(
            name: token.lexeme,
            moduleName: module,
            path: file.canonicalPath,
            line: token.line,
            column: token.column,
            scopeName: scope,
            kind: PythonVariableOccurrenceKind.reference,
            confidence: PythonSemanticConfidence.heuristic,
          ));
        }
      }

      for (final entry in referencesByScope.entries) {
        final scope = entry.key;
        if (scope == '<module>') continue;
        final defined = definitionsByScope[scope] ?? const <String>{};
        final params = parameterNamesByScope[scope] ?? const <String>{};
        final referenced = entry.value.map((token) => token.lexeme).toSet();
        final reported = <String>{};
        for (final token in entry.value) {
          final name = token.lexeme;
          if (defined.contains(name) ||
              params.contains(name) ||
              imported.contains(name) ||
              moduleDeclarations.contains(name) ||
              _builtins.contains(name) ||
              !reported.add(name)) {
            continue;
          }
          issues.add(PythonPotentialIssue(
            code: 'possible_unresolved_name',
            message: 'Name is read in a function but no simple local definition or known module binding was found.',
            name: name,
            moduleName: module,
            path: file.canonicalPath,
            line: token.line,
            confidence: PythonSemanticConfidence.heuristic,
          ));
        }

        final unusedReported = <String>{};
        for (final definition in definitionTokensByScope[scope] ?? const []) {
          final name = definition.lexeme;
          if (name == '_' ||
              name.startsWith('_') ||
              referenced.contains(name) ||
              !unusedReported.add(name)) {
            continue;
          }
          issues.add(PythonPotentialIssue(
            code: 'possible_unused_variable',
            message: 'Local variable is assigned but no simple read was found in the same function scope.',
            name: name,
            moduleName: module,
            path: file.canonicalPath,
            line: definition.line,
            confidence: PythonSemanticConfidence.heuristic,
          ));
        }
      }
    }

    parameters.sort(_compareLocation);
    returns.sort((a, b) => a.path.compareTo(b.path) != 0
        ? a.path.compareTo(b.path)
        : a.line.compareTo(b.line));
    variables.sort(_compareLocation);
    issues.sort(_compareLocation);

    return PythonSemanticAnalysis(
      parameters: List.unmodifiable(parameters),
      returns: List.unmodifiable(returns),
      variables: List.unmodifiable(variables),
      potentialIssues: List.unmodifiable(issues),
    );
  }

  List<List<PythonToken>> _statements(List<PythonToken> tokens) {
    final result = <List<PythonToken>>[];
    var current = <PythonToken>[];
    for (final token in tokens) {
      if (token.type == PythonTokenType.endOfFile) break;
      if (token.type == PythonTokenType.comment ||
          token.type == PythonTokenType.indent ||
          token.type == PythonTokenType.dedent) continue;
      if (token.type == PythonTokenType.newline) {
        if (current.isNotEmpty) result.add(current);
        current = <PythonToken>[];
      } else if (token.type != PythonTokenType.error) {
        current.add(token);
      }
    }
    if (current.isNotEmpty) result.add(current);
    return result;
  }

  List<PythonFunctionParameter> _parameters(
    List<PythonToken> statement,
    String functionName,
    String module,
    String path,
    int line,
    String? className,
  ) {
    final open = statement.indexWhere((t) => t.lexeme == '(');
    if (open < 0) return const [];
    var depth = 0;
    final segments = <List<PythonToken>>[];
    var current = <PythonToken>[];
    for (var i = open; i < statement.length; i++) {
      final token = statement[i];
      if (token.lexeme == '(') {
        depth++;
        if (depth == 1) continue;
      } else if (token.lexeme == ')') {
        depth--;
        if (depth == 0) {
          if (current.isNotEmpty) segments.add(current);
          break;
        }
      }
      if (depth == 1 && token.lexeme == ',') {
        if (current.isNotEmpty) segments.add(current);
        current = <PythonToken>[];
      } else if (depth >= 1) {
        current.add(token);
      }
    }

    final result = <PythonFunctionParameter>[];
    for (final segment in segments) {
      final nameToken = segment.firstWhere(
        (t) => t.type == PythonTokenType.identifier ||
            t.lexeme == '*' || t.lexeme == '**',
        orElse: () => const PythonToken(
          type: PythonTokenType.error, lexeme: '', line: 0, column: 0,
        ),
      );
      if (nameToken.type != PythonTokenType.identifier) continue;
      final kind = segment.first.lexeme == '**'
          ? 'keywordVariadic'
          : segment.first.lexeme == '*'
              ? 'variadic'
              : 'positionalOrKeyword';
      result.add(PythonFunctionParameter(
        name: nameToken.lexeme,
        functionName: functionName,
        moduleName: module,
        path: path,
        line: nameToken.line == 0 ? line : nameToken.line,
        kind: kind,
        className: className,
        hasDefault: segment.any((t) => t.lexeme == '='),
      ));
    }
    return result;
  }

  PythonSymbol? _activeFunction(
    List<PythonSymbol> functions,
    int line,
    int indentation,
  ) {
    PythonSymbol? active;
    for (final function in functions) {
      if (function.line > line) break;
      if (indentation > function.indentation) active = function;
    }
    return active;
  }

  String _qualifiedFunctionName(PythonSymbol function) =>
      function.parentName == null
          ? function.name
          : '${function.parentName}.${function.name}';

  bool _isFunctionHeader(List<String> values) =>
      values.length > 2 &&
      ((values[0] == 'def') || (values[0] == 'async' && values[1] == 'def'));

  Set<String> _importNames(String raw) {
    final arrow = raw.indexOf(' -> ');
    final part = arrow >= 0 ? raw.substring(arrow + 4) : raw;
    return part.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty)
        .map((s) => s.split(RegExp(r'\s+as\s+')).last.trim())
        .map((s) => s.split('.').last).toSet();
  }

  int _compareLocation(dynamic a, dynamic b) {
    final path = a.path.compareTo(b.path);
    if (path != 0) return path;
    return a.line.compareTo(b.line);
  }
}
