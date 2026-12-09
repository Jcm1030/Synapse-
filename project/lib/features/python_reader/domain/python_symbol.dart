enum PythonSymbolKind { classDefinition, functionDefinition, importStatement }

class PythonSymbol {
  const PythonSymbol({
    required this.kind,
    required this.name,
    required this.line,
    required this.indentation,
    this.parentName,
    this.decorators = const [],
    this.signature,
  });

  final PythonSymbolKind kind;
  final String name;
  final int line;
  final int indentation;
  final String? parentName;
  final List<String> decorators;
  final String? signature;

  Map<String, Object?> toJson() => {
        'kind': kind.name,
        'name': name,
        'line': line,
        'indentation': indentation,
        'parentName': parentName,
        'decorators': decorators,
        'signature': signature,
      };
}
