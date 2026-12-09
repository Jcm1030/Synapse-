enum PythonVariableOccurrenceKind { definition, reference }

enum PythonSemanticConfidence { heuristic, moderate }

class PythonFunctionParameter {
  const PythonFunctionParameter({
    required this.name,
    required this.functionName,
    required this.moduleName,
    required this.path,
    required this.line,
    required this.kind,
    this.className,
    this.hasDefault = false,
  });

  final String name;
  final String functionName;
  final String moduleName;
  final String path;
  final int line;
  final String kind;
  final String? className;
  final bool hasDefault;

  String get qualifiedFunctionName =>
      className == null ? functionName : '$className.$functionName';
}

class PythonReturnReference {
  const PythonReturnReference({
    required this.functionName,
    required this.moduleName,
    required this.path,
    required this.line,
    required this.valuePresent,
    this.className,
  });

  final String functionName;
  final String moduleName;
  final String path;
  final int line;
  final bool valuePresent;
  final String? className;

  String get qualifiedFunctionName =>
      className == null ? functionName : '$className.$functionName';
}

class PythonVariableOccurrence {
  const PythonVariableOccurrence({
    required this.name,
    required this.moduleName,
    required this.path,
    required this.line,
    required this.column,
    required this.scopeName,
    required this.kind,
    required this.confidence,
  });

  final String name;
  final String moduleName;
  final String path;
  final int line;
  final int column;
  final String scopeName;
  final PythonVariableOccurrenceKind kind;
  final PythonSemanticConfidence confidence;
}

class PythonPotentialIssue {
  const PythonPotentialIssue({
    required this.code,
    required this.message,
    required this.name,
    required this.moduleName,
    required this.path,
    required this.line,
    required this.confidence,
  });

  final String code;
  final String message;
  final String name;
  final String moduleName;
  final String path;
  final int line;
  final PythonSemanticConfidence confidence;
}

class PythonSemanticAnalysis {
  PythonSemanticAnalysis({
    required this.parameters,
    required this.returns,
    required this.variables,
    required this.potentialIssues,
  });

  final List<PythonFunctionParameter> parameters;
  final List<PythonReturnReference> returns;
  final List<PythonVariableOccurrence> variables;
  final List<PythonPotentialIssue> potentialIssues;

  int get definitionCount => variables
      .where((item) => item.kind == PythonVariableOccurrenceKind.definition)
      .length;
  int get referenceCount => variables
      .where((item) => item.kind == PythonVariableOccurrenceKind.reference)
      .length;
  int get potentialIssueCount => potentialIssues.length;
  int get potentialUnusedCount =>
      potentialIssues.where((item) => item.code == 'possible_unused_variable').length;
  int get potentialUnresolvedCount =>
      potentialIssues.where((item) => item.code == 'possible_unresolved_name').length;
}
