import 'python_lexer.dart';
import 'python_token.dart';

class PythonSourceDocument {
  const PythonSourceDocument({
    required this.source,
    this.sourceName = '<memory>',
  });

  final String source;
  final String sourceName;

  int get lineCount => source.isEmpty ? 0 : '\n'.allMatches(source).length + 1;

  int get characterCount => source.length;

  List<PythonToken> tokenize() {
    return PythonLexer(source).scan();
  }
}
