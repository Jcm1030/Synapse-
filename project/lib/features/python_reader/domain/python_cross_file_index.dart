enum PythonCrossFileResolution {
  resolvedDeclaration,
  unresolvedProjectTarget,
  importedExternalOrUnknown,
  dynamicAttribute,
}

class PythonCrossFileDeclaration {
  const PythonCrossFileDeclaration({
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

  String get qualifiedName =>
      parentName == null ? '$moduleName.$name' : '$moduleName.$parentName.$name';
}

class PythonCrossFileCall {
  const PythonCrossFileCall({
    required this.name,
    required this.moduleName,
    required this.path,
    required this.line,
    required this.column,
    required this.resolution,
    this.targetQualifiedName,
    this.importedAs,
  });

  final String name;
  final String moduleName;
  final String path;
  final int line;
  final int column;
  final PythonCrossFileResolution resolution;
  final String? targetQualifiedName;
  final String? importedAs;
}

class PythonCrossFileIndex {
  PythonCrossFileIndex({
    required this.declarations,
    required this.calls,
  });

  final List<PythonCrossFileDeclaration> declarations;
  final List<PythonCrossFileCall> calls;

  int get resolvedCallCount => calls
      .where((call) =>
          call.resolution == PythonCrossFileResolution.resolvedDeclaration)
      .length;

  int get unresolvedProjectTargetCount => calls
      .where((call) =>
          call.resolution == PythonCrossFileResolution.unresolvedProjectTarget)
      .length;

  int get externalOrUnknownCallCount => calls
      .where((call) =>
          call.resolution ==
          PythonCrossFileResolution.importedExternalOrUnknown)
      .length;
}
