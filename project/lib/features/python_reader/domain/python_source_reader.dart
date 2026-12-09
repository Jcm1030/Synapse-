import 'python_source_document.dart';
import 'python_structure_analyzer.dart';
import 'python_symbol.dart';
import 'python_token.dart';

class PythonSourceAnalysis {
  const PythonSourceAnalysis({
    required this.sourceName,
    required this.lineCount,
    required this.characterCount,
    required this.tokens,
    required this.symbols,
  });

  final String sourceName;
  final int lineCount;
  final int characterCount;
  final List<PythonToken> tokens;
  final List<PythonSymbol> symbols;

  int get classCount => symbols
      .where((symbol) => symbol.kind == PythonSymbolKind.classDefinition)
      .length;

  int get functionCount => symbols
      .where((symbol) => symbol.kind == PythonSymbolKind.functionDefinition)
      .length;

  int get importCount => symbols
      .where((symbol) => symbol.kind == PythonSymbolKind.importStatement)
      .length;

  int get tokenCount => tokens.length;

  int get errorCount =>
      tokens.where((token) => token.type == PythonTokenType.error).length;

  Map<PythonTokenType, int> get tokenCounts {
    final counts = <PythonTokenType, int>{};
    for (final token in tokens) {
      counts[token.type] = (counts[token.type] ?? 0) + 1;
    }
    return Map.unmodifiable(counts);
  }
}

/// Entry point for analyzing Python source without executing it.
class PythonSourceReader {
  PythonSourceReader({this.maximumSourceCharacters = 1024 * 1024})
      : assert(maximumSourceCharacters > 0);

  final int maximumSourceCharacters;

  PythonSourceAnalysis analyzeSource(
    String source, {
    String sourceName = '<memory>',
  }) {
    if (source.length > maximumSourceCharacters) {
      throw ArgumentError.value(
        source.length,
        'source.length',
        'Python source exceeds the configured character limit '
            'of $maximumSourceCharacters.',
      );
    }

    final document = PythonSourceDocument(
      source: source,
      sourceName: sourceName,
    );

    final tokens = document.tokenize();
    final symbols = const PythonStructureAnalyzer().analyze(tokens);

    return PythonSourceAnalysis(
      sourceName: document.sourceName,
      lineCount: document.lineCount,
      characterCount: document.characterCount,
      tokens: tokens,
      symbols: symbols,
    );
  }
}
