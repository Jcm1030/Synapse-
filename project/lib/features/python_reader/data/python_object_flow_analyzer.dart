import '../domain/python_lexer.dart';
import '../domain/python_object_flow.dart';
import '../domain/python_project_intelligence.dart';
import '../domain/python_symbol.dart';
import '../domain/python_token.dart';
import 'python_file_reader.dart';
import 'python_project_indexer.dart';

/// Performs bounded, heuristic object-flow analysis without executing Python.
class PythonObjectFlowAnalyzer {
  const PythonObjectFlowAnalyzer();

  PythonObjectFlowAnalysis analyze(
    PythonProjectScanResult scan,
    PythonProjectIntelligence intelligence,
  ) {
    final moduleByPath = <String, String>{
      for (final module in intelligence.modules) module.path: module.name,
    };
    final pathByModule = <String, String>{
      for (final module in intelligence.modules) module.name: module.path,
    };
    final classDeclarations = <String>{};
    final methodsByClass = <String, Map<String, String>>{};

    for (final file in scan.files) {
      final module = moduleByPath[file.canonicalPath];
      if (module == null) continue;
      for (final symbol in file.analysis.symbols) {
        if (symbol.kind == PythonSymbolKind.classDefinition) {
          final qualified = '$module.${symbol.name}';
          classDeclarations.add(qualified);
          methodsByClass.putIfAbsent(qualified, () => <String, String>{});
        }
      }
    }

    for (final file in scan.files) {
      final module = moduleByPath[file.canonicalPath];
      if (module == null) continue;
      for (final symbol in file.analysis.symbols) {
        if (symbol.kind == PythonSymbolKind.functionDefinition &&
            symbol.parentName != null) {
          final className = '$module.${symbol.parentName}';
          methodsByClass.putIfAbsent(className, () => <String, String>{})[
              symbol.name] = '$className.${symbol.name}';
        }
      }
    }

    // Infer direct constructor return types for class methods. This enables
    // bounded chains such as self.ship.get_engine().start().
    final methodReturnTypesByClass = <String, Map<String, String>>{};
    final crossFileMethodReturnTypes = <String, String>{};
    for (final file in scan.files) {
      final module = moduleByPath[file.canonicalPath];
      if (module == null) continue;
      final tokens = file.analysis.tokens
          .where((token) =>
              token.type != PythonTokenType.comment &&
              token.type != PythonTokenType.newline &&
              token.type != PythonTokenType.indent &&
              token.type != PythonTokenType.dedent &&
              token.type != PythonTokenType.endOfFile &&
              token.type != PythonTokenType.error)
          .toList();
      final importedClasses = <String, String>{};
      for (final importSymbol in file.analysis.symbols.where(
        (item) => item.kind == PythonSymbolKind.importStatement &&
            item.name.contains(' -> '),
      )) {
        for (final imported in intelligence.imports.where((item) =>
            item.sourcePath == file.canonicalPath &&
            item.rawImport == importSymbol.name &&
            item.resolution == PythonImportResolution.resolvedLocal)) {
          final targetModule = moduleByPath[imported.resolvedPath];
          if (targetModule == null) continue;
          final importedPart = importSymbol.name.substring(
            importSymbol.name.indexOf(' -> ') + 4,
          );
          for (final raw in importedPart.split(',')) {
            final parts = raw.trim().split(RegExp(r'\s+as\s+'));
            final original = parts.first.trim();
            final alias = parts.length > 1 ? parts.last.trim() : original;
            final qualified = '$targetModule.$original';
            if (classDeclarations.contains(qualified)) {
              importedClasses[alias] = qualified;
            }
          }
        }
      }
      final methods = file.analysis.symbols.where((symbol) =>
          symbol.kind == PythonSymbolKind.functionDefinition &&
          symbol.parentName != null).toList();
      final instanceAttributeTypes = <String, String>{};
      for (final initializer in methods.where((item) => item.name == '__init__')) {
        final parameterTypes = _parameterAnnotationTypes(
          tokens,
          initializer,
          module,
          classDeclarations,
          importedClasses,
        );
        var initializerEndLine = 1 << 30;
        for (final candidate in file.analysis.symbols) {
          if ((candidate.kind == PythonSymbolKind.functionDefinition ||
                  candidate.kind == PythonSymbolKind.classDefinition) &&
              candidate.indentation <= initializer.indentation &&
              candidate.line > initializer.line &&
              candidate.line < initializerEndLine) {
            initializerEndLine = candidate.line;
          }
        }
        for (var i = 0; i + 4 < tokens.length; i++) {
          if (tokens[i].line <= initializer.line ||
              tokens[i].line >= initializerEndLine ||
              tokens[i].column - 1 <= initializer.indentation) {
            continue;
          }
          if (tokens[i].lexeme == 'self' &&
              tokens[i + 1].lexeme == '.' &&
              tokens[i + 2].type == PythonTokenType.identifier &&
              tokens[i + 3].lexeme == '=' &&
              tokens[i + 4].type == PythonTokenType.identifier &&
              tokens[i + 2].line == tokens[i + 3].line) {
            final type = parameterTypes[tokens[i + 4].lexeme];
            if (type != null) {
              instanceAttributeTypes[
                '${initializer.parentName}.${tokens[i + 2].lexeme}'
              ] = type;
            }
          }
        }
      }
      for (final method in methods) {
        var endLine = 1 << 30;
        for (final symbol in file.analysis.symbols) {
          if ((symbol.kind == PythonSymbolKind.functionDefinition ||
                  symbol.kind == PythonSymbolKind.classDefinition) &&
              symbol.indentation <= method.indentation &&
              symbol.line > method.line &&
              symbol.line < endLine) {
            endLine = symbol.line;
          }
        }
        final localTypes = <String, String>{};
        final parameterTypes = _parameterAnnotationTypes(
          tokens,
          method,
          module,
          classDeclarations,
          importedClasses,
        );
        String? returnedType;
        for (var i = 0; i + 2 < tokens.length; i++) {
          final token = tokens[i];
          if (token.line <= method.line ||
              token.line >= endLine ||
              token.column - 1 <= method.indentation) {
            continue;
          }
          if (token.lexeme == 'return' &&
              tokens[i + 1].type == PythonTokenType.identifier) {
            final name = tokens[i + 1].lexeme;
            if (tokens[i + 2].lexeme == '(') {
              final qualified = importedClasses[name] ?? '$module.$name';
              if (classDeclarations.contains(qualified)) {
                returnedType = qualified;
              }
            } else if (i + 3 < tokens.length &&
                tokens[i + 2].lexeme == '.' &&
                tokens[i + 3].type == PythonTokenType.identifier &&
                tokens[i + 3].line == token.line &&
                name == 'self') {
              returnedType =
                  instanceAttributeTypes['${method.parentName}.${tokens[i + 3].lexeme}'];
            } else {
              returnedType = localTypes[name] ?? parameterTypes[name];
            }
            if (returnedType != null) break;
          }
          if (token.type == PythonTokenType.identifier &&
              tokens[i + 1].lexeme == '=' &&
              tokens[i + 2].type == PythonTokenType.identifier &&
              (i == 0 || tokens[i - 1].lexeme != '.')) {
            final name = tokens[i + 2].lexeme;
            String? type;
            if (i + 3 < tokens.length && tokens[i + 3].lexeme == '(') {
              final qualified = importedClasses[name] ?? '$module.$name';
              if (classDeclarations.contains(qualified)) type = qualified;
            } else {
              type = localTypes[name];
            }
            localTypes.remove(token.lexeme);
            if (type != null) localTypes[token.lexeme] = type;
          }
        }
        returnedType ??= _returnAnnotationType(
          tokens,
          method,
          module,
          classDeclarations,
          importedClasses,
        );
        if (returnedType != null) {
          final className = '$module.${method.parentName}';
          methodReturnTypesByClass.putIfAbsent(
            className,
            () => <String, String>{},
          )[method.name] = returnedType;
        }
      }
      for (final classEntry in methodReturnTypesByClass.entries) {
        for (final methodEntry in classEntry.value.entries) {
          crossFileMethodReturnTypes[
            '${classEntry.key}::${methodEntry.key}'
          ] = methodEntry.value;
        }
      }
    }

    // Infer simple factory return types from direct constructors or
    // locally constructed variables returned by unambiguous top-level functions.
    // Conditional/control-flow paths and nested functions are intentionally excluded.
    final factoryReturnTypesByPath = <String, Map<String, String>>{};
    for (final file in scan.files) {
      final module = moduleByPath[file.canonicalPath];
      if (module == null) continue;
      final tokens = file.analysis.tokens
          .where((token) =>
              token.type != PythonTokenType.comment &&
              token.type != PythonTokenType.newline &&
              token.type != PythonTokenType.indent &&
              token.type != PythonTokenType.dedent &&
              token.type != PythonTokenType.endOfFile &&
              token.type != PythonTokenType.error)
          .toList();
      final symbols = file.analysis.symbols
          .where((symbol) =>
              symbol.kind == PythonSymbolKind.functionDefinition &&
              symbol.parentName == null &&
              symbol.indentation == 0)
          .toList()
        ..sort((a, b) => a.line.compareTo(b.line));
      final importedClasses = <String, String>{};
      for (final importSymbol in file.analysis.symbols.where(
        (item) => item.kind == PythonSymbolKind.importStatement &&
            item.name.contains(' -> '),
      )) {
        for (final imported in intelligence.imports.where((item) =>
            item.sourcePath == file.canonicalPath &&
            item.rawImport == importSymbol.name &&
            item.resolution == PythonImportResolution.resolvedLocal)) {
          final targetModule = moduleByPath[imported.resolvedPath];
          if (targetModule == null) continue;
          final importedPart = importSymbol.name.substring(
            importSymbol.name.indexOf(' -> ') + 4,
          );
          for (final raw in importedPart.split(',')) {
            final parts = raw.trim().split(RegExp(r'\s+as\s+'));
            final original = parts.first.trim();
            final alias = parts.length > 1 ? parts.last.trim() : original;
            final qualified = '$targetModule.$original';
            if (classDeclarations.contains(qualified)) {
              importedClasses[alias] = qualified;
            }
          }
        }
      }
      final factories = <String, String>{};

      for (var f = 0; f < symbols.length; f++) {
        final function = symbols[f];
        var endLine = 1 << 30;
        for (final candidate in file.analysis.symbols) {
          if ((candidate.kind == PythonSymbolKind.functionDefinition ||
                  candidate.kind == PythonSymbolKind.classDefinition) &&
              candidate.indentation == 0 &&
              candidate.line > function.line &&
              candidate.line < endLine) {
            endLine = candidate.line;
          }
        }

        final localTypes = <String, String>{};
        String? returnedType;
        for (var i = 0; i + 2 < tokens.length; i++) {
          final token = tokens[i];
          if (token.line <= function.line || token.line >= endLine ||
              token.column - 1 <= function.indentation) {
            continue;
          }

          if (token.lexeme == 'return') {
            if (tokens[i + 1].type == PythonTokenType.identifier) {
              final returnedName = tokens[i + 1].lexeme;
              if (i + 2 < tokens.length && tokens[i + 2].lexeme == '(') {
                final qualified =
                    importedClasses[returnedName] ?? '$module.$returnedName';
                if (classDeclarations.contains(qualified)) {
                  returnedType = qualified;
                }
              } else {
                returnedType = localTypes[returnedName];
              }
              if (returnedType != null) break;
            }
          }

          if (token.type == PythonTokenType.identifier &&
              tokens[i + 1].lexeme == '=' &&
              tokens[i + 2].type == PythonTokenType.identifier &&
              (i == 0 || tokens[i - 1].lexeme != '.')) {
            final leftName = token.lexeme;
            final rightName = tokens[i + 2].lexeme;
            String? assignedType;
            if (i + 3 < tokens.length && tokens[i + 3].lexeme == '(') {
              final qualified =
                  importedClasses[rightName] ?? '$module.$rightName';
              if (classDeclarations.contains(qualified)) {
                assignedType = qualified;
              }
            } else {
              assignedType = localTypes[rightName];
            }
            localTypes.remove(leftName);
            if (assignedType != null) localTypes[leftName] = assignedType;
          }
        }

        returnedType ??= _returnAnnotationType(
          tokens,
          function,
          module,
          classDeclarations,
          importedClasses,
        );
        if (returnedType != null) {
          factories[function.name] = returnedType;
        }
      }
      factoryReturnTypesByPath[file.canonicalPath] = factories;
    }

    final factoryReturnTypesByModule = <String, Map<String, String>>{
      for (final entry in factoryReturnTypesByPath.entries)
        if (moduleByPath[entry.key] != null)
          moduleByPath[entry.key]!: entry.value,
    };

    // Propagate known object arguments into functions imported from other
    // project modules. Only direct from-import calls at module scope qualify.
    final crossFileParameterTypes = <String, Map<String, String>>{};
    final ambiguousCrossFileParameters = <String>{};
    final crossFileFunctionReturnTypes = <String, String>{};
    final ambiguousCrossFileReturns = <String>{};

    void recordCrossFileParameters(
      String functionKey,
      Map<String, String> inferred,
    ) {
      final known = crossFileParameterTypes.putIfAbsent(
        functionKey,
        () => <String, String>{},
      );
      for (final entry in inferred.entries) {
        final parameterKey = '$functionKey::${entry.key}';
        if (ambiguousCrossFileParameters.contains(parameterKey)) continue;
        final previous = known[entry.key];
        if (previous == null) {
          known[entry.key] = entry.value;
        } else if (previous != entry.value) {
          known.remove(entry.key);
          ambiguousCrossFileParameters.add(parameterKey);
        }
      }
    }
    // Repeat bounded project passes so a return type learned in one module
    // can inform a caller in another module on a later pass.
    for (var pass = 0; pass < scan.files.length; pass++) {
      for (final callerFile in scan.files) {
        final callerModule = moduleByPath[callerFile.canonicalPath];
      if (callerModule == null) continue;
      final callerTokens = callerFile.analysis.tokens.where((token) =>
          token.type != PythonTokenType.comment &&
          token.type != PythonTokenType.newline &&
          token.type != PythonTokenType.indent &&
          token.type != PythonTokenType.dedent &&
          token.type != PythonTokenType.endOfFile &&
          token.type != PythonTokenType.error).toList();
      final importedFunctions = <String, ({String module, String name})>{};
      final importedObjectTypes = <String, String>{};
      final callerModuleAliases = <String, String>{};
      for (final importSymbol in callerFile.analysis.symbols.where(
        (symbol) => symbol.kind == PythonSymbolKind.importStatement &&
            !symbol.name.contains(' -> '),
      )) {
        final imported = intelligence.imports.where((item) =>
            item.sourcePath == callerFile.canonicalPath &&
            item.rawImport == importSymbol.name &&
            item.resolution == PythonImportResolution.resolvedLocal);
        for (final item in imported) {
          final raw = importSymbol.name.split(',').first.trim();
          final parts = raw.split(RegExp(r'\s+as\s+'));
          final alias = parts.length > 1
              ? parts.last.trim()
              : item.moduleName.split('.').first;
          callerModuleAliases[alias] = item.moduleName;
        }
      }
      for (final importSymbol in callerFile.analysis.symbols.where(
        (symbol) => symbol.kind == PythonSymbolKind.importStatement &&
            symbol.name.contains(' -> '),
      )) {
        final imported = intelligence.imports.where((item) =>
            item.sourcePath == callerFile.canonicalPath &&
            item.rawImport == importSymbol.name &&
            item.resolution == PythonImportResolution.resolvedLocal);
        for (final item in imported) {
          final targetModule = _moduleForImport(
            item.moduleName,
            item.resolvedPath,
            pathByModule,
          );
          if (targetModule == null) continue;
          final importedPart =
              importSymbol.name.substring(importSymbol.name.indexOf(' -> ') + 4);
          for (final raw in importedPart.split(',')) {
            final parts = raw.trim().split(RegExp(r'\s+as\s+'));
            final original = parts.first.trim();
            if (original.isEmpty || original == '*') continue;
            final alias = parts.length > 1 ? parts.last.trim() : original;
            final qualifiedClass = '$targetModule.$original';
            if (classDeclarations.contains(qualifiedClass)) {
              importedObjectTypes[alias] = qualifiedClass;
            }
            final importedFactoryType =
                factoryReturnTypesByModule[targetModule]?[original];
            if (importedFactoryType != null) {
              importedObjectTypes[alias] = importedFactoryType;
            }
            final targetFile = scan.files.where(
              (candidate) => moduleByPath[candidate.canonicalPath] == targetModule,
            );
            if (targetFile.isEmpty) continue;
            final declarations = targetFile.first.analysis.symbols.where(
              (symbol) => symbol.kind == PythonSymbolKind.functionDefinition &&
                  symbol.parentName == null && symbol.indentation == 0 &&
                  symbol.name == original,
            ).toList();
            if (declarations.length == 1) {
              importedFunctions[alias] = (module: targetModule, name: original);
            }
          }
        }
      }

      final moduleTypes = <String, String>{};
      for (var i = 0; i + 3 < callerTokens.length; i++) {
        final token = callerTokens[i];
        if (token.column == 1 &&
            token.type == PythonTokenType.identifier &&
            callerTokens[i + 1].lexeme == '=' &&
            callerTokens[i + 2].type == PythonTokenType.identifier) {
          final name = callerTokens[i + 2].lexeme;
          String? type;
          if (callerTokens[i + 3].lexeme == '(') {
            type = importedObjectTypes[name] ??
                (classDeclarations.contains('$callerModule.$name')
                    ? '$callerModule.$name'
                    : factoryReturnTypesByPath[callerFile.canonicalPath]?[name]);
            final importedTarget = importedFunctions[name];
            if (type == null && importedTarget != null) {
              type = crossFileFunctionReturnTypes[
                  '${importedTarget.module}::${importedTarget.name}'];
            }
          } else if (i + 5 < callerTokens.length &&
              callerTokens[i + 3].lexeme == '.' &&
              callerTokens[i + 4].type == PythonTokenType.identifier &&
              callerTokens[i + 5].lexeme == '(') {
            final memberName = callerTokens[i + 4].lexeme;
            final targetModule = callerModuleAliases[name];
            if (targetModule != null) {
              type = crossFileFunctionReturnTypes[
                  '$targetModule::$memberName'];
              type ??= factoryReturnTypesByModule[targetModule]?[memberName];
            } else {
              final receiverType = moduleTypes[name];
              if (receiverType != null) {
                final methodKey = '$receiverType::$memberName';
                type = crossFileMethodReturnTypes[methodKey];
                type ??= crossFileFunctionReturnTypes[methodKey];
              }
            }
          } else {
            type = moduleTypes[name];
          }
          moduleTypes.remove(token.lexeme);
          if (type != null) moduleTypes[token.lexeme] = type;
        }

        // Propagate arguments into methods on known imported objects.
        // The receiver's class and method declaration must both be unique.
        if (token.column == 1 &&
            token.type == PythonTokenType.identifier &&
            i + 3 < callerTokens.length &&
            callerTokens[i + 1].lexeme == '.' &&
            callerTokens[i + 2].type == PythonTokenType.identifier &&
            callerTokens[i + 3].lexeme == '(') {
          final receiverType = moduleTypes[token.lexeme];
          if (receiverType != null) {
            final methodName = callerTokens[i + 2].lexeme;
            final targetFile = scan.files.where((candidate) =>
                moduleByPath[candidate.canonicalPath] ==
                receiverType.substring(0, receiverType.lastIndexOf('.')));
            final className = receiverType.substring(
              receiverType.lastIndexOf('.') + 1,
            );
            if (targetFile.isNotEmpty) {
              final methods = targetFile.first.analysis.symbols.where(
                (symbol) =>
                    symbol.kind == PythonSymbolKind.functionDefinition &&
                    symbol.parentName == className &&
                    symbol.name == methodName,
              ).toList();
              if (methods.length == 1) {
                final targetMethod = methods.single;
                final methodTokens = targetFile.first.analysis.tokens.where(
                  (item) =>
                      item.type != PythonTokenType.comment &&
                      item.type != PythonTokenType.newline &&
                      item.type != PythonTokenType.indent &&
                      item.type != PythonTokenType.dedent &&
                      item.type != PythonTokenType.endOfFile &&
                      item.type != PythonTokenType.error,
                ).toList();
                final allParameters = _parameterNames(
                  methodTokens,
                  targetMethod,
                );
                final parameterNames = allParameters
                    .where((name) => name != 'self' && name != 'cls')
                    .toList();
                final arguments = _callArguments(callerTokens, i + 3);
                final inferred = <String, String>{};
                var positional = 0;
                for (final argument in arguments) {
                  if (argument.isEmpty) continue;
                  var parameterName = '';
                  var valueTokens = argument;
                  if (argument.length >= 3 &&
                      argument[0].type == PythonTokenType.identifier &&
                      argument[1].lexeme == '=') {
                    parameterName = argument[0].lexeme;
                    valueTokens = argument.sublist(2);
                  } else {
                    if (argument.first.lexeme == '*' ||
                        positional >= parameterNames.length) {
                      continue;
                    }
                    parameterName = parameterNames[positional++];
                  }
                  if (!parameterNames.contains(parameterName) ||
                      valueTokens.length != 1 ||
                      valueTokens.single.type !=
                          PythonTokenType.identifier) {
                    continue;
                  }
                  final argumentType = moduleTypes[valueTokens.single.lexeme];
                  if (argumentType != null) {
                    inferred[parameterName] = argumentType;
                  }
                }
                if (inferred.isNotEmpty) {
                  final functionKey =
                      '${receiverType.substring(0, receiverType.lastIndexOf('.'))}::$className.$methodName';
                  recordCrossFileParameters(functionKey, inferred);
                  final effectiveParameters =
                      crossFileParameterTypes[functionKey] ??
                          const <String, String>{};
                  final returnedParameter = _returnedParameterName(
                    methodTokens,
                    targetMethod,
                    targetFile.first.analysis.symbols,
                    effectiveParameters,
                  );
                  if (returnedParameter != null) {
                    final returnType = effectiveParameters[returnedParameter]!;
                    final previous =
                        crossFileFunctionReturnTypes[functionKey];
                    if (previous == null &&
                        !ambiguousCrossFileReturns.contains(functionKey)) {
                      crossFileFunctionReturnTypes[functionKey] = returnType;
                    } else if (previous != returnType) {
                      crossFileFunctionReturnTypes.remove(functionKey);
                      ambiguousCrossFileReturns.add(functionKey);
                    }
                  }
                }
              }
            }
          }
        }

        final directCall = callerTokens[i + 1].lexeme == '(';
        final qualifiedCall = i + 3 < callerTokens.length &&
            callerTokens[i + 1].lexeme == '.' &&
            callerTokens[i + 2].type == PythonTokenType.identifier &&
            callerTokens[i + 3].lexeme == '(';
        if (token.column != 1 ||
            token.type != PythonTokenType.identifier ||
            (!directCall && !qualifiedCall) ||
            (i > 0 && (callerTokens[i - 1].lexeme == 'def' ||
                callerTokens[i - 1].lexeme == 'async'))) {
          continue;
        }
        var target = importedFunctions[token.lexeme];
        var callOpenIndex = i + 1;
        if (target == null &&
            i + 3 < callerTokens.length &&
            callerTokens[i + 1].lexeme == '.' &&
            callerTokens[i + 2].type == PythonTokenType.identifier &&
            callerTokens[i + 3].lexeme == '(') {
          final targetModule = callerModuleAliases[token.lexeme];
          if (targetModule != null) {
            target = (module: targetModule, name: callerTokens[i + 2].lexeme);
            callOpenIndex = i + 3;
          }
        }
        final resolvedTarget = target;
        if (resolvedTarget == null) continue;
        final targetFile = scan.files.where(
          (candidate) =>
              moduleByPath[candidate.canonicalPath] == resolvedTarget.module,
        );
        if (targetFile.isEmpty) continue;
        final targetFunction = targetFile.first.analysis.symbols.where(
          (symbol) => symbol.kind == PythonSymbolKind.functionDefinition &&
              symbol.parentName == null && symbol.indentation == 0 &&
              symbol.name == resolvedTarget.name,
        ).single;
        final targetTokens = targetFile.first.analysis.tokens.where((item) =>
            item.type != PythonTokenType.comment &&
            item.type != PythonTokenType.newline &&
            item.type != PythonTokenType.indent &&
            item.type != PythonTokenType.dedent &&
            item.type != PythonTokenType.endOfFile &&
            item.type != PythonTokenType.error).toList();
        final parameterNames = _parameterNames(targetTokens, targetFunction);
        final arguments = _callArguments(callerTokens, callOpenIndex);
        final inferred = <String, String>{};
        final assignedParameters = <String>{};
        var nextPositionalIndex = 0;
        for (final argument in arguments) {
          if (argument.isEmpty) continue;
          var parameterName = '';
          List<PythonToken> valueTokens = argument;

          // A keyword argument has the form parameter_name=object_variable.
          // Only a plain identifier value is eligible for type propagation.
          if (argument.length >= 3 &&
              argument[0].type == PythonTokenType.identifier &&
              argument[1].lexeme == '=') {
            parameterName = argument[0].lexeme;
            valueTokens = argument.sublist(2);
          } else {
            // Starred arguments cannot be mapped safely to a fixed parameter.
            if (argument.first.lexeme == '*' ||
                nextPositionalIndex >= parameterNames.length) {
              continue;
            }
            parameterName = parameterNames[nextPositionalIndex];
            nextPositionalIndex++;
          }

          if (!parameterNames.contains(parameterName) ||
              assignedParameters.contains(parameterName) ||
              valueTokens.length != 1 ||
              valueTokens.single.type != PythonTokenType.identifier) {
            continue;
          }
          final argumentType = moduleTypes[valueTokens.single.lexeme];
          if (argumentType != null) {
            inferred[parameterName] = argumentType;
            assignedParameters.add(parameterName);
          }
        }
        if (inferred.isNotEmpty) {
          final functionKey =
              '${resolvedTarget.module}::${resolvedTarget.name}';
          recordCrossFileParameters(functionKey, inferred);
          final effectiveParameters =
              crossFileParameterTypes[functionKey] ??
                  const <String, String>{};

          // A function that returns one of its parameters can transfer the
          // caller's known object type back to the call result. Require every
          // simple return in the target function to identify the same known
          // parameter; ambiguous control-flow is left unresolved.
          final returnedParameter = _returnedParameterName(
            targetTokens,
            targetFunction,
            targetFile.first.analysis.symbols,
            effectiveParameters,
          );
          String? returnType;
          if (returnedParameter != null) {
            returnType = inferred[returnedParameter];
          } else {
            // Resolve a narrow wrapper pattern: return imported_helper(parameter).
            final returnedCall = _returnedCall(
              targetTokens,
              targetFunction,
              targetFile.first.analysis.symbols,
            );
            if (returnedCall != null) {
              final argumentType = effectiveParameters[returnedCall.argumentName];
              if (argumentType != null) {
                final helperTarget = _resolveImportedFunction(
                  targetFile.first,
                  intelligence,
                  pathByModule,
                  returnedCall.functionName,
                );
                if (helperTarget != null) {
                  final helperFile = scan.files.where((candidate) =>
                      moduleByPath[candidate.canonicalPath] ==
                      helperTarget.module);
                  if (helperFile.isNotEmpty) {
                    final helperFunctions = helperFile.first.analysis.symbols
                        .where((symbol) =>
                            symbol.kind == PythonSymbolKind.functionDefinition &&
                            symbol.parentName == null &&
                            symbol.indentation == 0 &&
                            symbol.name == helperTarget.name)
                        .toList();
                    if (helperFunctions.length == 1) {
                      final helperTokens = helperFile.first.analysis.tokens
                          .where((item) =>
                              item.type != PythonTokenType.comment &&
                              item.type != PythonTokenType.newline &&
                              item.type != PythonTokenType.indent &&
                              item.type != PythonTokenType.dedent &&
                              item.type != PythonTokenType.endOfFile &&
                              item.type != PythonTokenType.error)
                          .toList();
                      final helperParameters =
                          _parameterNames(helperTokens, helperFunctions.single);
                      if (helperParameters.length == 1) {
                        final helperReturnParameter = _returnedParameterName(
                          helperTokens,
                          helperFunctions.single,
                          helperFile.first.analysis.symbols,
                          {helperParameters.first: argumentType},
                        );
                        if (helperReturnParameter != null) {
                          returnType = argumentType;
                        }
                      }
                    }
                  }
                }
              }
            }
          }
          if (returnType != null) {
            final previous = crossFileFunctionReturnTypes[functionKey];
            if (previous == null &&
                !ambiguousCrossFileReturns.contains(functionKey)) {
              crossFileFunctionReturnTypes[functionKey] = returnType;
            } else if (previous != returnType) {
              crossFileFunctionReturnTypes.remove(functionKey);
              ambiguousCrossFileReturns.add(functionKey);
            }
          }
        }
      }
      }
    }

    final bindings = <PythonObjectBinding>[];
    final methodCalls = <PythonObjectMethodCall>[];

    for (final file in scan.files) {
      final module = moduleByPath[file.canonicalPath];
      if (module == null) continue;

      final importedClasses = <String, String>{};
      final importedFactories = <String, String>{};
      final importedFunctionReturnTypes = <String, String>{};
      final moduleAliases = <String, String>{};
      final importSymbols = file.analysis.symbols.where(
        (symbol) => symbol.kind == PythonSymbolKind.importStatement,
      );

      for (final symbol in importSymbols) {
        final matches = intelligence.imports.where((item) =>
            item.sourcePath == file.canonicalPath &&
            item.rawImport == symbol.name &&
            item.resolution == PythonImportResolution.resolvedLocal);
        for (final item in matches) {
          if (symbol.name.contains(' -> ')) {
            final importedPart =
                symbol.name.substring(symbol.name.indexOf(' -> ') + 4);
            for (final raw in importedPart.split(',')) {
              final parts = raw.trim().split(RegExp(r'\s+as\s+'));
              final original = parts.first.trim();
              if (original.isEmpty || original == '*') continue;
              final alias = parts.length > 1 ? parts.last.trim() : original;
              final targetModule = _moduleForImport(
                item.moduleName,
                item.resolvedPath,
                pathByModule,
              );
              if (targetModule != null) {
                final qualified = '$targetModule.$original';
                if (classDeclarations.contains(qualified)) {
                  importedClasses[alias] = qualified;
                }
                final factoryType =
                    factoryReturnTypesByModule[targetModule]?[original];
                if (factoryType != null) {
                  importedFactories[alias] = factoryType;
                }
                final functionReturnType = crossFileFunctionReturnTypes[
                    '$targetModule::$original'];
                if (functionReturnType != null) {
                  importedFunctionReturnTypes[alias] = functionReturnType;
                }
              }
            }
          } else {
            final raw = symbol.name.split(',').first.trim();
            final parts = raw.split(RegExp(r'\s+as\s+'));
            final alias = parts.length > 1
                ? parts.last.trim()
                : item.moduleName.split('.').first;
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

      final functionSymbols = file.analysis.symbols
          .where((symbol) =>
              symbol.kind == PythonSymbolKind.functionDefinition)
          .toList()
        ..sort((a, b) => a.line.compareTo(b.line));

      // Infer parameter types only from unambiguous top-level functions
      // called with a previously inferred module-level object variable.
      final topLevelFunctions = functionSymbols
          .where((symbol) => symbol.parentName == null)
          .toList();
      final functionEndLines = <String, int>{};
      for (final function in functionSymbols) {
        var endLine = 1 << 30;
        for (final boundary in file.analysis.symbols) {
          if ((boundary.kind == PythonSymbolKind.classDefinition ||
                  boundary.kind == PythonSymbolKind.functionDefinition) &&
              boundary.line > function.line &&
              boundary.indentation <= function.indentation &&
              boundary.line < endLine) {
            endLine = boundary.line;
          }
        }
        functionEndLines[_functionScopeKey(function)] = endLine;
      }
      final functionsByName = <String, List<PythonSymbol>>{};
      for (final function in topLevelFunctions) {
        functionsByName.putIfAbsent(function.name, () => []).add(function);
      }
      final parameterTypes = <String, Map<String, String>>{};
      // Explicit class annotations are strong evidence for parameter object types.
      // Include methods, but keep their parameter scopes separate from top-level
      // functions with the same name.
      for (final function in functionSymbols) {
        final annotated = _parameterAnnotationTypes(
          tokens,
          function,
          module,
          classDeclarations,
          importedClasses,
        );
        if (annotated.isNotEmpty) {
          parameterTypes[_functionScopeKey(function)] = annotated;
        }
      }
      final prepassTypes = <String, String>{};
      for (var i = 0; i + 3 < tokens.length; i++) {
        final token = tokens[i];
        if (token.column == 1 &&
            token.type == PythonTokenType.identifier &&
            tokens[i + 1].lexeme == '=' &&
            tokens[i + 2].type == PythonTokenType.identifier) {
          final rightName = tokens[i + 2].lexeme;
          String? type;
          if (tokens[i + 3].lexeme == '(') {
            type = importedClasses[rightName] ??
                factoryReturnTypesByPath[file.canonicalPath]?[rightName];
            type ??= classDeclarations.contains('$module.$rightName')
                ? '$module.$rightName'
                : null;
          } else {
            type = prepassTypes[rightName];
          }
          prepassTypes.remove(token.lexeme);
          if (type != null) prepassTypes[token.lexeme] = type;
        }

        final candidates = functionsByName[token.lexeme];
        if (token.column != 1 ||
            token.type != PythonTokenType.identifier ||
            candidates == null ||
            candidates.length != 1 ||
            tokens[i + 1].lexeme != '(' ||
            (i > 0 && (tokens[i - 1].lexeme == 'def' ||
                tokens[i - 1].lexeme == 'async'))) {
          continue;
        }

        final function = candidates.single;
        final parameterNames = _parameterNames(tokens, function);
        if (parameterNames.isEmpty) continue;
        final arguments = _callArguments(tokens, i + 1);
        final inferred = <String, String>{};
        final count = arguments.length < parameterNames.length
            ? arguments.length
            : parameterNames.length;
        for (var argumentIndex = 0;
            argumentIndex < count;
            argumentIndex++) {
          final argument = arguments[argumentIndex];
          if (argument.length == 1 &&
              argument.single.type == PythonTokenType.identifier) {
            final argumentType = prepassTypes[argument.single.lexeme];
            if (argumentType != null) {
              inferred[parameterNames[argumentIndex]] = argumentType;
            }
          }
        }
        if (inferred.isNotEmpty) {
          final known = parameterTypes.putIfAbsent(
            function.name,
            () => <String, String>{},
          );
          for (final entry in inferred.entries) {
            known.putIfAbsent(entry.key, () => entry.value);
          }
        }
      }

      final inferredTypes = <String, String>{};
      final instanceAttributeTypesByClass = <String, Map<String, String>>{};
      String? activeFunctionName;
      // Process tokens in source order so reassignment changes later call
      // resolution instead of allowing a future assignment to affect earlier calls.
      for (var i = 0; i + 3 < tokens.length; i++) {
        final token = tokens[i];
        PythonSymbol? activeFunction;
        for (final function in functionSymbols) {
          if (function.line < token.line &&
              token.line <
                  (functionEndLines[_functionScopeKey(function)] ?? 1 << 30) &&
              token.column - 1 > function.indentation &&
              (activeFunction == null ||
                  function.indentation > activeFunction.indentation ||
                  (function.indentation == activeFunction.indentation &&
                      function.line > activeFunction.line))) {
            activeFunction = function;
          }
        }
        final nextFunctionName = activeFunction == null
            ? null
            : _functionScopeKey(activeFunction);
        if (nextFunctionName != activeFunctionName) {
          inferredTypes.clear();
          activeFunctionName = nextFunctionName;
          if (nextFunctionName != null) {
            inferredTypes.addAll(
              crossFileParameterTypes['$module::${nextFunctionName}'] ??
                  const <String, String>{},
            );
            inferredTypes.addAll(parameterTypes[nextFunctionName] ??
                const <String, String>{});
            final ownerClass = activeFunction?.parentName;
            if (ownerClass != null) {
              final instanceTypes =
                  instanceAttributeTypesByClass['$module.$ownerClass'];
              if (instanceTypes != null) {
                for (final entry in instanceTypes.entries) {
                  inferredTypes['self.${entry.key}'] = entry.value;
                }
              }
            }
            for (final entry in inferredTypes.entries) {
              bindings.add(PythonObjectBinding(
                variableName: entry.key,
                classQualifiedName: entry.value,
                moduleName: module,
                path: file.canonicalPath,
                line: activeFunction!.line,
                confidence: 0.65,
              ));
            }
          }
        }

        // Track nested instance attributes, such as self.ship.engine = engine.
        if (token.lexeme == 'self' && i + 4 < tokens.length) {
          var assignmentCursor = i + 1;
          var attributePath = 'self';
          var attributeCount = 0;
          while (assignmentCursor + 1 < tokens.length &&
              tokens[assignmentCursor].lexeme == '.' &&
              tokens[assignmentCursor + 1].type ==
                  PythonTokenType.identifier) {
            attributePath =
                '$attributePath.${tokens[assignmentCursor + 1].lexeme}';
            assignmentCursor += 2;
            attributeCount++;
          }

          if (attributeCount > 0 &&
              assignmentCursor + 1 < tokens.length &&
              tokens[assignmentCursor].lexeme == '=' &&
              tokens[assignmentCursor + 1].type ==
                  PythonTokenType.identifier &&
              tokens[assignmentCursor - 1].line ==
                  tokens[assignmentCursor].line) {
            final attributeName = attributePath.substring(5);
            final rightName = tokens[assignmentCursor + 1].lexeme;
            final expressionEnd = assignmentCursor + 2;
            String? valueType;

            if (expressionEnd < tokens.length &&
                tokens[expressionEnd].lexeme == '(' &&
                tokens[assignmentCursor + 1].line ==
                    tokens[expressionEnd].line) {
              valueType = importedClasses[rightName] ??
                  importedFactories[rightName] ??
                  importedFunctionReturnTypes[rightName] ??
                  factoryReturnTypesByPath[file.canonicalPath]?[rightName];
              valueType ??= classDeclarations.contains('$module.$rightName')
                  ? '$module.$rightName'
                  : null;
            } else if (expressionEnd + 2 < tokens.length &&
                tokens[expressionEnd].lexeme == '.' &&
                tokens[expressionEnd + 1].type ==
                    PythonTokenType.identifier &&
                tokens[expressionEnd + 2].lexeme == '(') {
              final targetModule = moduleAliases[rightName];
              if (targetModule != null) {
                final memberName = tokens[expressionEnd + 1].lexeme;
                final qualified = '$targetModule.$memberName';
                valueType = classDeclarations.contains(qualified)
                    ? qualified
                    : factoryReturnTypesByModule[targetModule]?[memberName];
                valueType ??=
                    crossFileFunctionReturnTypes['$targetModule::$memberName'];
              }
            } else {
              valueType = inferredTypes[rightName];
            }

            inferredTypes.remove(attributePath);
            final ownerClass = activeFunction?.parentName;
            if (ownerClass != null) {
              final instanceTypes = instanceAttributeTypesByClass.putIfAbsent(
                '$module.$ownerClass',
                () => <String, String>{},
              );
              instanceTypes.remove(attributeName);
              if (valueType != null) {
                instanceTypes[attributeName] = valueType;
              }
            }
            if (valueType != null) {
              inferredTypes[attributePath] = valueType;
              bindings.add(PythonObjectBinding(
                variableName: attributePath,
                classQualifiedName: valueType,
                moduleName: module,
                path: file.canonicalPath,
                line: token.line,
                confidence: 0.8,
              ));
            }
          }
        }

        if (token.type == PythonTokenType.identifier &&
            tokens[i + 1].lexeme == '=' &&
            (i == 0 || tokens[i - 1].lexeme != '.') &&
            tokens[i + 2].type == PythonTokenType.identifier) {
          final variableName = token.lexeme;
          inferredTypes.remove(variableName);

          final rightName = tokens[i + 2].lexeme;
          String? classQualifiedName;

          if (tokens[i + 3].lexeme == '(' &&
              tokens[i + 2].line == tokens[i + 3].line) {
            classQualifiedName = importedClasses[rightName];
            classQualifiedName ??= importedFactories[rightName];
            classQualifiedName ??= importedFunctionReturnTypes[rightName];
            classQualifiedName ??=
                factoryReturnTypesByPath[file.canonicalPath]?[rightName];
            classQualifiedName ??=
                classDeclarations.contains('$module.$rightName')
                    ? '$module.$rightName'
                    : null;
          } else if (i + 5 < tokens.length &&
              tokens[i + 3].lexeme == '.' &&
              tokens[i + 4].type == PythonTokenType.identifier &&
              tokens[i + 5].lexeme == '(') {
            final targetModule = moduleAliases[rightName];
            if (targetModule != null) {
              final memberName = tokens[i + 4].lexeme;
              final qualified = '$targetModule.$memberName';
              classQualifiedName = classDeclarations.contains(qualified)
                  ? qualified
                  : factoryReturnTypesByModule[targetModule]?[memberName];
              classQualifiedName ??= crossFileFunctionReturnTypes[
                  '$targetModule::$memberName'];
            }
          } else {
            // A simple alias assignment preserves a previously inferred type.
            classQualifiedName = inferredTypes[rightName];
          }

          if (classQualifiedName != null) {
            inferredTypes[variableName] = classQualifiedName;
            bindings.add(PythonObjectBinding(
              variableName: variableName,
              classQualifiedName: classQualifiedName,
              moduleName: module,
              path: file.canonicalPath,
              line: token.line,
              confidence: 0.85,
            ));
          }
        }

        if (token.type != PythonTokenType.identifier ||
            i + 3 >= tokens.length ||
            tokens[i + 1].lexeme != '.') {
          continue;
        }

        final receiver = token.lexeme;
        String methodName;
        String? classQualifiedName;
        var confidence = 0.0;
        var methodTokenIndex = i + 2;

        // Resolve arbitrary-depth instance chains, for example
        // self.engine.start() and self.ship.engine.start().
        if (receiver == 'self') {
          var cursor = i + 1;
          var attributePath = 'self';
          String? finalMember;
          while (cursor + 1 < tokens.length &&
              tokens[cursor].lexeme == '.' &&
              tokens[cursor + 1].type == PythonTokenType.identifier) {
            finalMember = tokens[cursor + 1].lexeme;
            attributePath = '$attributePath.$finalMember';
            cursor += 2;
          }

          if (finalMember != null &&
              cursor - i > 3 &&
              cursor < tokens.length &&
              tokens[cursor].lexeme == '(' &&
              tokens[cursor - 1].line == tokens[cursor].line) {
            final receiverPath = attributePath.substring(
              0,
              attributePath.length - finalMember.length - 1,
            );
            final receiverType = inferredTypes[receiverPath];
            var closeCursor = cursor;
            var depth = 0;
            while (closeCursor < tokens.length) {
              if (tokens[closeCursor].lexeme == '(') depth++;
              if (tokens[closeCursor].lexeme == ')') {
                depth--;
                if (depth == 0) break;
              }
              closeCursor++;
            }

            if (receiverType != null &&
                closeCursor + 3 < tokens.length &&
                tokens[closeCursor + 1].lexeme == '.' &&
                tokens[closeCursor + 2].type ==
                    PythonTokenType.identifier &&
                tokens[closeCursor + 3].lexeme == '(' &&
                tokens[closeCursor + 2].line ==
                    tokens[closeCursor + 3].line) {
              methodName = tokens[closeCursor + 2].lexeme;
              methodTokenIndex = closeCursor + 2;
              final methodReturnKey =
                  '${receiverType}::$finalMember';
              classQualifiedName =
                  methodReturnTypesByClass[receiverType]?[finalMember] ??
                  crossFileMethodReturnTypes[methodReturnKey] ??
                  crossFileFunctionReturnTypes[methodReturnKey];
              if (classQualifiedName != null) confidence = 0.75;
            } else {
              methodName = finalMember;
              methodTokenIndex = cursor - 1;
              classQualifiedName = receiverType;
              if (classQualifiedName != null) confidence = 0.8;
            }
          } else if (tokens[i + 2].type == PythonTokenType.identifier &&
              tokens[i + 3].lexeme == '(' &&
              tokens[i + 2].line == tokens[i + 3].line) {
            methodName = tokens[i + 2].lexeme;
            PythonSymbol? enclosing;
            for (final symbol in functionSymbols) {
              if (symbol.line <= token.line &&
                  token.line <
                      (functionEndLines[_functionScopeKey(symbol)] ??
                          1 << 30) &&
                  (enclosing == null || symbol.line > enclosing.line)) {
                enclosing = symbol;
              }
            }
            if (enclosing?.parentName != null) {
              classQualifiedName = '$module.${enclosing!.parentName}';
              confidence = 0.9;
            }
          } else {
            continue;
          }
        } else {
          if (tokens[i + 2].type != PythonTokenType.identifier ||
              tokens[i + 3].lexeme != '(' ||
              tokens[i + 2].line != tokens[i + 3].line) {
            continue;
          }
          final innerMethodName = tokens[i + 2].lexeme;
          final receiverType = inferredTypes[receiver];
          var closeCursor = i + 3;
          var depth = 0;
          while (closeCursor < tokens.length) {
            if (tokens[closeCursor].lexeme == '(') depth++;
            if (tokens[closeCursor].lexeme == ')') {
              depth--;
              if (depth == 0) break;
            }
            closeCursor++;
          }
          if (receiverType != null &&
              closeCursor + 3 < tokens.length &&
              tokens[closeCursor + 1].lexeme == '.' &&
              tokens[closeCursor + 2].type == PythonTokenType.identifier &&
              tokens[closeCursor + 3].lexeme == '(' &&
              tokens[closeCursor + 2].line == tokens[closeCursor + 3].line) {
            methodName = tokens[closeCursor + 2].lexeme;
            methodTokenIndex = closeCursor + 2;
            final methodReturnKey =
                '${receiverType}::$innerMethodName';
            classQualifiedName =
                methodReturnTypesByClass[receiverType]?[innerMethodName] ??
                crossFileMethodReturnTypes[methodReturnKey] ??
                crossFileFunctionReturnTypes[methodReturnKey];
            if (classQualifiedName != null) confidence = 0.75;
          } else {
            methodName = innerMethodName;
            classQualifiedName = receiverType;
            if (classQualifiedName != null) confidence = 0.85;
          }
        }
        if (methodTokenIndex >= tokens.length ||
            tokens[methodTokenIndex + 1].lexeme != '(') {
          continue;
        }

        if (classQualifiedName == null) {
          methodCalls.add(PythonObjectMethodCall(
            receiver: receiver,
            methodName: methodName,
            moduleName: module,
            path: file.canonicalPath,
            line: tokens[methodTokenIndex].line,
            column: tokens[methodTokenIndex].column,
            resolution: PythonObjectMethodResolution.unknownReceiver,
          ));
          continue;
        }

        final target = methodsByClass[classQualifiedName]?[methodName];
        methodCalls.add(PythonObjectMethodCall(
          receiver: receiver,
          methodName: methodName,
          moduleName: module,
          path: file.canonicalPath,
          line: tokens[methodTokenIndex].line,
          column: tokens[methodTokenIndex].column,
          resolution: target == null
              ? PythonObjectMethodResolution.unresolvedMethod
              : PythonObjectMethodResolution.resolvedMethod,
          classQualifiedName: classQualifiedName,
          targetQualifiedName: target,
          confidence: confidence,
        ));
      }
    }

    bindings.sort((a, b) {
      final path = a.path.compareTo(b.path);
      if (path != 0) return path;
      return a.line.compareTo(b.line);
    });
    methodCalls.sort((a, b) {
      final path = a.path.compareTo(b.path);
      if (path != 0) return path;
      final line = a.line.compareTo(b.line);
      return line != 0 ? line : a.column.compareTo(b.column);
    });

    return PythonObjectFlowAnalysis(
      bindings: List.unmodifiable(bindings),
      methodCalls: List.unmodifiable(methodCalls),
    );
  }

  ({String functionName, String argumentName})? _returnedCall(
    List<PythonToken> tokens,
    PythonSymbol function,
    List<PythonSymbol> symbols,
  ) {
    var endLine = 1 << 30;
    for (final symbol in symbols) {
      if ((symbol.kind == PythonSymbolKind.functionDefinition ||
              symbol.kind == PythonSymbolKind.classDefinition) &&
          symbol.indentation == 0 &&
          symbol.line > function.line &&
          symbol.line < endLine) {
        endLine = symbol.line;
      }
    }
    // A flat scan cannot safely attribute returns inside nested functions.
    if (symbols.any((symbol) =>
        symbol.kind == PythonSymbolKind.functionDefinition &&
        symbol.parentName == null &&
        symbol.indentation > function.indentation &&
        symbol.line > function.line &&
        symbol.line < endLine)) {
      return null;
    }

    ({String functionName, String argumentName})? resolvedCall;
    var foundReturn = false;
    for (var i = 0; i < tokens.length; i++) {
      final token = tokens[i];
      if (token.lexeme != 'return' ||
          token.line <= function.line ||
          token.line >= endLine ||
          token.column - 1 <= function.indentation) {
        continue;
      }

      foundReturn = true;
      // Every return must have the same narrow call shape. A bare return,
      // another expression, or a different call makes the result ambiguous.
      if (i + 4 >= tokens.length ||
          tokens[i + 1].type != PythonTokenType.identifier ||
          tokens[i + 2].lexeme != '(' ||
          tokens[i + 3].type != PythonTokenType.identifier ||
          tokens[i + 4].lexeme != ')' ||
          tokens[i + 1].line != token.line ||
          tokens[i + 2].line != token.line ||
          tokens[i + 3].line != token.line ||
          tokens[i + 4].line != token.line ||
          (i + 5 < tokens.length && tokens[i + 5].line == token.line)) {
        return null;
      }

      final candidate = (
        functionName: tokens[i + 1].lexeme,
        argumentName: tokens[i + 3].lexeme,
      );
      if (resolvedCall != null &&
          (resolvedCall.functionName != candidate.functionName ||
              resolvedCall.argumentName != candidate.argumentName)) {
        return null;
      }
      resolvedCall = candidate;
    }
    return foundReturn ? resolvedCall : null;
  }

  ({String module, String name})? _resolveImportedFunction(
    PythonFileAnalysis file,
    PythonProjectIntelligence intelligence,
    Map<String, String> pathByModule,
    String functionName,
  ) {
    for (final symbol in file.analysis.symbols.where(
      (item) => item.kind == PythonSymbolKind.importStatement &&
          item.name.contains(' -> '),
    )) {
      final matches = intelligence.imports.where((item) =>
          item.sourcePath == file.canonicalPath &&
          item.rawImport == symbol.name &&
          item.resolution == PythonImportResolution.resolvedLocal);
      for (final item in matches) {
        final targetModule = _moduleForImport(
          item.moduleName,
          item.resolvedPath,
          pathByModule,
        );
        if (targetModule == null) continue;
        final importedPart =
            symbol.name.substring(symbol.name.indexOf(' -> ') + 4);
        for (final raw in importedPart.split(',')) {
          final parts = raw.trim().split(RegExp(r'\s+as\s+'));
          final original = parts.first.trim();
          final alias = parts.length > 1 ? parts.last.trim() : original;
          if (alias == functionName) {
            return (module: targetModule, name: original);
          }
        }
      }
    }
    return null;
  }

  String? _returnedParameterName(
    List<PythonToken> tokens,
    PythonSymbol function,
    List<PythonSymbol> symbols,
    Map<String, String> inferredParameterTypes,
  ) {
    var endLine = 1 << 30;
    for (final symbol in symbols) {
      if ((symbol.kind == PythonSymbolKind.functionDefinition ||
              symbol.kind == PythonSymbolKind.classDefinition) &&
          symbol.indentation == 0 &&
          symbol.line > function.line &&
          symbol.line < endLine) {
        endLine = symbol.line;
      }
    }

    // Nested functions make a flat token-range scan ambiguous.
    if (symbols.any((symbol) =>
        symbol.kind == PythonSymbolKind.functionDefinition &&
        symbol.parentName == null &&
        symbol.indentation > function.indentation &&
        symbol.line > function.line &&
        symbol.line < endLine)) {
      return null;
    }

    String? resolvedType;
    var foundReturn = false;
    for (var i = 0; i < tokens.length; i++) {
      final token = tokens[i];
      if (token.lexeme != 'return' ||
          token.line <= function.line ||
          token.line >= endLine ||
          token.column - 1 <= function.indentation) {
        continue;
      }

      foundReturn = true;
      if (i + 1 >= tokens.length ||
          tokens[i + 1].line != token.line ||
          tokens[i + 1].type != PythonTokenType.identifier ||
          !inferredParameterTypes.containsKey(tokens[i + 1].lexeme) ||
          (i + 2 < tokens.length && tokens[i + 2].line == token.line)) {
        return null;
      }

      final candidateType =
          inferredParameterTypes[tokens[i + 1].lexeme]!;
      if (resolvedType != null && resolvedType != candidateType) {
        return null;
      }
      resolvedType = candidateType;
    }

    return foundReturn ? resolvedType : null;
  }

  List<PythonToken> _forwardAnnotationTokens(PythonToken token) {
    final literal = token.lexeme;
    if (literal.length < 2) return const <PythonToken>[];
    final quote = literal[0];
    if ((quote != "'" && quote != '"') ||
        literal[literal.length - 1] != quote) {
      return const <PythonToken>[];
    }
    final source = literal.substring(1, literal.length - 1);
    return PythonLexer(source).scan().where((item) =>
        item.type != PythonTokenType.comment &&
        item.type != PythonTokenType.newline &&
        item.type != PythonTokenType.indent &&
        item.type != PythonTokenType.dedent &&
        item.type != PythonTokenType.endOfFile &&
        item.type != PythonTokenType.error).toList();
  }

  String? _returnAnnotationType(
    List<PythonToken> tokens,
    PythonSymbol function,
    String module,
    Set<String> classDeclarations,
    Map<String, String> importedClasses,
  ) {
    for (var i = 0; i + 2 < tokens.length; i++) {
      if (tokens[i].lexeme != 'def' ||
          tokens[i + 1].lexeme != function.name ||
          tokens[i].line != function.line) {
        continue;
      }
      var cursor = i + 2;
      if (tokens[cursor].lexeme != '(') return null;
      var depth = 0;
      while (cursor < tokens.length) {
        if (tokens[cursor].lexeme == '(') depth++;
        if (tokens[cursor].lexeme == ')') {
          depth--;
          if (depth == 0) break;
        }
        cursor++;
      }
      if (cursor + 3 >= tokens.length ||
          tokens[cursor + 1].lexeme != '->') {
        return null;
      }
      var annotationEnd = cursor + 2;
      while (annotationEnd < tokens.length &&
          tokens[annotationEnd].lexeme != ':') {
        annotationEnd++;
      }
      if (annotationEnd >= tokens.length) return null;

      String? resolveClass(String name) {
        final qualified = importedClasses[name] ?? '$module.$name';
        return classDeclarations.contains(qualified) ? qualified : null;
      }

      // Only inspect supported class and union forms. Treating arbitrary
      // generics such as list[Engine] as Engine would be a false inference.
      final rawAnnotationTokens =
          tokens.sublist(cursor + 2, annotationEnd);
      final annotationTokens =
          rawAnnotationTokens.length == 1 &&
                  rawAnnotationTokens.single.type == PythonTokenType.string
              ? _forwardAnnotationTokens(rawAnnotationTokens.single)
              : rawAnnotationTokens;
      final hasUnionWrapper = annotationTokens.any((token) =>
          token.lexeme == 'Optional' || token.lexeme == 'Union');
      final hasPep604Union =
          annotationTokens.any((token) => token.lexeme == '|');
      final hasGenericBracket =
          annotationTokens.any((token) => token.lexeme == '[');
      if (hasGenericBracket && !hasUnionWrapper) return null;
      if (!hasUnionWrapper &&
          !hasPep604Union &&
          annotationTokens.length != 1) {
        return null;
      }

      final candidateTypes = <String>{};
      var bracketDepth = 0;
      for (final token in annotationTokens) {
        if (token.lexeme == '[') {
          bracketDepth++;
          // Nested generic types are outside this analyzer's supported
          // annotation grammar; do not infer through their inner arguments.
          if (bracketDepth > 1) return null;
          continue;
        }
        if (token.lexeme == ']') {
          bracketDepth--;
          if (bracketDepth < 0) return null;
          continue;
        }

        // For Optional/Union, inspect only direct members of the outer
        // wrapper. Nested containers such as Optional[list[Engine]] are
        // not individual Engine return values.
        final isDirectMember =
            hasUnionWrapper ? bracketDepth == 1 : bracketDepth == 0;
        if (!isDirectMember ||
            token.type != PythonTokenType.identifier ||
            token.lexeme == 'None' ||
            token.lexeme == 'Optional' ||
            token.lexeme == 'Union') {
          continue;
        }
        final qualified = resolveClass(token.lexeme);
        if (qualified == null) return null;
        candidateTypes.add(qualified);
      }
      if (bracketDepth != 0) return null;

      // Unknown union members are ambiguous too; never discard them and
      // incorrectly treat the one recognized class as the only possibility.
      return candidateTypes.length == 1 ? candidateTypes.single : null;
    }
    return null;
  }

  String _functionScopeKey(PythonSymbol function) =>
      function.parentName == null
          ? function.name
          : '${function.parentName}.${function.name}';

  Map<String, String> _parameterAnnotationTypes(
    List<PythonToken> tokens,
    PythonSymbol function,
    String module,
    Set<String> classDeclarations,
    Map<String, String> importedClasses,
  ) {
    var open = -1;
    for (var i = 0; i + 2 < tokens.length; i++) {
      if (tokens[i].line == function.line &&
          tokens[i].lexeme == 'def' &&
          tokens[i + 1].lexeme == function.name &&
          tokens[i + 2].lexeme == '(') {
        open = i + 2;
        break;
      }
    }
    if (open < 0) return const {};

    final result = <String, String>{};
    var segment = <PythonToken>[];
    var depth = 0;
    for (var i = open + 1; i < tokens.length; i++) {
      final token = tokens[i];
      if (token.lexeme == '(' || token.lexeme == '[' ||
          token.lexeme == '{') {
        depth++;
      } else if (token.lexeme == ')' || token.lexeme == ']' ||
          token.lexeme == '}') {
        if (token.lexeme == ')' && depth == 0) {
          _addSimpleAnnotatedParameter(
            segment, module, classDeclarations, importedClasses, result);
          break;
        }
        if (depth > 0) depth--;
      }
      if (token.lexeme == ',' && depth == 0) {
        _addSimpleAnnotatedParameter(
          segment, module, classDeclarations, importedClasses, result);
        segment = <PythonToken>[];
      } else {
        segment.add(token);
      }
    }
    return result;
  }

  void _addSimpleAnnotatedParameter(
    List<PythonToken> segment,
    String module,
    Set<String> classDeclarations,
    Map<String, String> importedClasses,
    Map<String, String> result,
  ) {
    if (segment.length < 3 ||
        segment[0].type != PythonTokenType.identifier) {
      return;
    }
    final colon = segment.indexWhere((token) => token.lexeme == ':');
    if (colon < 1 || colon + 1 >= segment.length) return;

    final parameterName = segment[0].lexeme;
    final rawAnnotationTokens = segment.sublist(colon + 1);
    final annotationTokens =
        rawAnnotationTokens.length == 1 &&
                rawAnnotationTokens.single.type == PythonTokenType.string
            ? _forwardAnnotationTokens(rawAnnotationTokens.single)
            : rawAnnotationTokens;
    final hasUnionWrapper = annotationTokens.any((token) =>
        token.lexeme == 'Optional' || token.lexeme == 'Union');
    final hasPep604Union =
        annotationTokens.any((token) => token.lexeme == '|');
    final hasGenericBracket =
        annotationTokens.any((token) => token.lexeme == '[');
    if (hasGenericBracket && !hasUnionWrapper) return;
    if (!hasUnionWrapper &&
        !hasPep604Union &&
        annotationTokens.length != 1) {
      return;
    }

    var bracketDepth = 0;
    final candidateTypes = <String>{};
    for (final token in annotationTokens) {
      if (token.lexeme == '[') {
        bracketDepth++;
        // Nested generic types are intentionally left unresolved.
        if (bracketDepth > 1) return;
        continue;
      }
      if (token.lexeme == ']') {
        bracketDepth--;
        if (bracketDepth < 0) return;
        continue;
      }
      final isDirectMember =
          hasUnionWrapper ? bracketDepth == 1 : bracketDepth == 0;
      if (!isDirectMember ||
          token.type != PythonTokenType.identifier ||
          token.lexeme == 'None' ||
          token.lexeme == 'Optional' ||
          token.lexeme == 'Union') {
        continue;
      }
      final qualified = importedClasses[token.lexeme] ??
          (classDeclarations.contains('$module.${token.lexeme}')
              ? '$module.${token.lexeme}'
              : null);
      if (qualified == null) return;
      candidateTypes.add(qualified);
    }
    if (bracketDepth != 0) return;

    // Unknown union members are ambiguous too; propagate only one
    // fully resolved class type to call sites.
    if (candidateTypes.length == 1) {
      result[parameterName] = candidateTypes.single;
    }
  }

  List<String> _parameterNames(
    List<PythonToken> tokens,
    PythonSymbol function,
  ) {
    var start = -1;
    for (var i = 0; i + 2 < tokens.length; i++) {
      if (tokens[i].line == function.line &&
          tokens[i].lexeme == 'def' &&
          tokens[i + 1].lexeme == function.name &&
          tokens[i + 2].lexeme == '(') {
        start = i + 3;
        break;
      }
    }
    if (start < 0) return const [];
    final names = <String>[];
    var depth = 1;
    var expectName = true;
    for (var i = start; i < tokens.length && depth > 0; i++) {
      final token = tokens[i];
      if (token.lexeme == '(') {
        depth++;
      } else if (token.lexeme == ')') {
        depth--;
        if (depth == 0) break;
      } else if (depth == 1 && token.lexeme == ',') {
        expectName = true;
      } else if (depth == 1 && expectName &&
          token.type == PythonTokenType.identifier) {
        names.add(token.lexeme);
        expectName = false;
      } else if (depth == 1 && token.lexeme == '*') {
        expectName = true;
      }
    }
    return names;
  }

  List<List<PythonToken>> _callArguments(
    List<PythonToken> tokens,
    int openIndex,
  ) {
    final arguments = <List<PythonToken>>[];
    var current = <PythonToken>[];
    var depth = 0;
    for (var i = openIndex + 1; i < tokens.length; i++) {
      final token = tokens[i];
      if (token.lexeme == '(' || token.lexeme == '[' ||
          token.lexeme == '{') {
        depth++;
      } else if (token.lexeme == ')' || token.lexeme == ']' ||
          token.lexeme == '}') {
        if (depth == 0) {
          if (current.isNotEmpty) arguments.add(current);
          break;
        }
        depth--;
      }
      if (token.lexeme == ',' && depth == 0) {
        arguments.add(current);
        current = <PythonToken>[];
      } else {
        current.add(token);
      }
    }
    return arguments;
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