enum PythonTokenType {
  identifier,
  keyword,
  number,
  string,
  comment,
  operator,
  delimiter,
  newline,
  indent,
  dedent,
  endOfFile,
  error,
}

class PythonToken {
  const PythonToken({
    required this.type,
    required this.lexeme,
    required this.line,
    required this.column,
  });

  final PythonTokenType type;
  final String lexeme;
  final int line;
  final int column;

  Map<String, Object> toJson() => {
        'type': type.name,
        'lexeme': lexeme,
        'line': line,
        'column': column,
      };

  @override
  String toString() =>
      '${type.name}("$lexeme") at $line:$column';
}
