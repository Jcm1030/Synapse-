enum PythonCallResolution {
  resolvedProject,
  unresolvedPotential,
  builtinOrLanguage,
  importedOrExternal,
  attributeOrDynamic,
}

class PythonCodeDeclaration {
  const PythonCodeDeclaration({
    required this.name,
    required this.kind,
    required this.moduleName,
    required this.path,
    required this.line,
    this.parentName,
  });

  final String name;
  final String kind;
  final String moduleName;
  final String path;
  final int line;
  final String? parentName;
}

class PythonCallReference {
  const PythonCallReference({
    required this.name,
    required this.moduleName,
    required this.path,
    required this.line,
    required this.column,
    required this.resolution,
    this.targetModule,
  });

  final String name;
  final String moduleName;
  final String path;
  final int line;
  final int column;
  final PythonCallResolution resolution;
  final String? targetModule;
}

class PythonAssignmentReference {
  const PythonAssignmentReference({
    required this.name,
    required this.moduleName,
    required this.path,
    required this.line,
    required this.column,
    required this.operator,
  });

  final String name;
  final String moduleName;
  final String path;
  final int line;
  final int column;
  final String operator;
}

class PythonCodeUnderstanding {
  PythonCodeUnderstanding({
    required this.declarations,
    required this.calls,
    required this.assignments,
  });

  final List<PythonCodeDeclaration> declarations;
  final List<PythonCallReference> calls;
  final List<PythonAssignmentReference> assignments;

  int get resolvedCallCount =>
      calls.where((item) => item.resolution == PythonCallResolution.resolvedProject).length;
  int get unresolvedPotentialCallCount =>
      calls.where((item) => item.resolution == PythonCallResolution.unresolvedPotential).length;
  int get builtinCallCount =>
      calls.where((item) => item.resolution == PythonCallResolution.builtinOrLanguage).length;
  int get dynamicCallCount =>
      calls.where((item) => item.resolution == PythonCallResolution.attributeOrDynamic).length;
}