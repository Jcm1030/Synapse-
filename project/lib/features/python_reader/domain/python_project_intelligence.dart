enum PythonImportResolution {
  resolvedLocal,
  unresolvedLocal,
  externalOrUnknown,
}

class PythonProjectModule {
  const PythonProjectModule({
    required this.name,
    required this.path,
    required this.isPackage,
  });

  final String name;
  final String path;
  final bool isPackage;
}

class PythonProjectImport {
  const PythonProjectImport({
    required this.sourcePath,
    required this.line,
    required this.rawImport,
    required this.moduleName,
    required this.resolution,
    this.resolvedPath,
  });

  final String sourcePath;
  final int line;
  final String rawImport;
  final String moduleName;
  final PythonImportResolution resolution;
  final String? resolvedPath;
}

class PythonProjectIntelligence {
  const PythonProjectIntelligence({
    required this.rootPath,
    required this.modules,
    required this.imports,
    required this.unresolvedLocalImports,
    required this.fileCount,
    required this.classCount,
    required this.functionCount,
  });

  final String rootPath;
  final List<PythonProjectModule> modules;
  final List<PythonProjectImport> imports;
  final List<PythonProjectImport> unresolvedLocalImports;
  final int fileCount;
  final int classCount;
  final int functionCount;

  int get resolvedLocalImportCount => imports
      .where((item) => item.resolution == PythonImportResolution.resolvedLocal)
      .length;

  int get externalOrUnknownImportCount => imports
      .where((item) =>
          item.resolution == PythonImportResolution.externalOrUnknown)
      .length;
}
