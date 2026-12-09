import 'python_token.dart';

/// A dependency-free lexical scanner for common Python source constructs.
///
/// This is a source-analysis component, not a Python parser or interpreter.
class PythonLexer {
  PythonLexer(this.source);

  final String source;

  static const Set<String> _keywords = {
    'False', 'None', 'True', 'and', 'as', 'assert', 'async', 'await',
    'break', 'class', 'continue', 'def', 'del', 'elif', 'else', 'except',
    'finally', 'for', 'from', 'global', 'if', 'import', 'in', 'is',
    'lambda', 'nonlocal', 'not', 'or', 'pass', 'raise', 'return', 'try',
    'while', 'with', 'yield',
  };

  static const List<String> _operators = [
    '**=', '//=', '>>=', '<<=', '...', '==', '!=', '<=', '>=', '+=',
    '-=', '*=', '/=', '%=', '&=', '|=', '^=', '>>', '<<', '**', '//',
    '->', ':=', '+', '-', '*', '/', '%', '@', '&', '|', '^', '~', '<',
    '>', '=', 
  ];

  static const String _delimiters = '()[]{}.,:;';

  final List<PythonToken> _tokens = [];
  final List<int> _indentStack = [0];

  int _offset = 0;
  int _line = 1;
  int _column = 1;
  int _bracketDepth = 0;
  bool _lineHasCode = false;

  List<PythonToken> scan() {
    while (!_atEnd) {
      if (_isLineStart && _bracketDepth == 0) {
        _scanIndentation();
        if (_atEnd) break;
      }

      final char = _current;

      if (char == ' ' || char == '\t' || char == '\r') {
        _advance();
        continue;
      }

      if (char == '\n') {
        _scanNewline();
        continue;
      }

      if (char == '#') {
        _scanComment();
        continue;
      }

      if (_isStringStart()) {
        _scanString();
        _lineHasCode = true;
        continue;
      }

      if (_isIdentifierStart(char)) {
        _scanIdentifier();
        _lineHasCode = true;
        continue;
      }

      if (_isDigit(char) ||
          (char == '.' && _peekIsDigit())) {
        _scanNumber();
        _lineHasCode = true;
        continue;
      }

      if (_delimiters.contains(char)) {
        _scanDelimiter();
        _lineHasCode = true;
        continue;
      }

      if (char == '\\' && _peek() == '\n') {
        _advance();
        _advance();
        continue;
      }

      if (_scanOperator()) {
        _lineHasCode = true;
        continue;
      }

      _add(PythonTokenType.error, char);
      _advance();
      _lineHasCode = true;
    }

    if (_lineHasCode) {
      _add(PythonTokenType.newline, '');
    }

    while (_indentStack.length > 1) {
      _indentStack.removeLast();
      _add(PythonTokenType.dedent, '');
    }

    _add(PythonTokenType.endOfFile, '');
    return List.unmodifiable(_tokens);
  }

  bool get _atEnd => _offset >= source.length;

  String get _current => _atEnd ? '' : source[_offset];

  bool get _isLineStart =>
      _column == 1 && !_atEnd;

  String _peek([int distance = 1]) {
    final index = _offset + distance;
    return index >= source.length ? '' : source[index];
  }

  bool _peekIsDigit() => _isDigit(_peek());

  void _advance() {
    if (_atEnd) return;
    final char = source[_offset++];
    if (char == '\n') {
      _line++;
      _column = 1;
    } else {
      _column++;
    }
  }

  void _add(PythonTokenType type, String lexeme,
      {int? line, int? column}) {
    _tokens.add(PythonToken(
      type: type,
      lexeme: lexeme,
      line: line ?? _line,
      column: column ?? _column,
    ));
  }

  void _scanIndentation() {
    final start = _offset;
    final startLine = _line;
    var width = 0;

    while (!_atEnd && (_current == ' ' || _current == '\t')) {
      if (_current == '\t') {
        width = ((width ~/ 8) + 1) * 8;
      } else {
        width++;
      }
      _advance();
    }

    if (_atEnd || _current == '\n' || _current == '#') {
      return;
    }

    final currentIndent = _indentStack.last;
    if (width > currentIndent) {
      _indentStack.add(width);
      _add(PythonTokenType.indent, source.substring(start, _offset),
          line: startLine, column: 1);
    } else if (width < currentIndent) {
      while (_indentStack.length > 1 &&
          width < _indentStack.last) {
        _indentStack.removeLast();
        _add(PythonTokenType.dedent, '', line: startLine, column: 1);
      }
      if (width != _indentStack.last) {
        _add(PythonTokenType.error, 'inconsistent indentation',
            line: startLine, column: 1);
      }
    }
  }

  void _scanNewline() {
    final line = _line;
    final column = _column;
    _advance();
    if (_bracketDepth == 0 && _lineHasCode) {
      _add(PythonTokenType.newline, '\n',
          line: line, column: column);
    }
    _lineHasCode = false;
  }

  void _scanComment() {
    final start = _offset;
    final line = _line;
    final column = _column;
    while (!_atEnd && _current != '\n') {
      _advance();
    }
    _tokens.add(PythonToken(
      type: PythonTokenType.comment,
      lexeme: source.substring(start, _offset),
      line: line,
      column: column,
    ));
  }

  bool _isStringStart() {
    if (_current == "'" || _current == '"') return true;

    var index = _offset;
    while (index < source.length &&
        index - _offset < 3 &&
        'rRuUbBfF'.contains(source[index])) {
      index++;
    }
    if (index == _offset || index >= source.length) return false;
    return source[index] == "'" || source[index] == '"';
  }

  void _scanString() {
    final start = _offset;
    final line = _line;
    final column = _column;

    while (!_atEnd &&
        'rRuUbBfF'.contains(_current) &&
        _current != "'" &&
        _current != '"') {
      _advance();
    }

    final quote = _current;
    _advance();
    final triple = _current == quote && _peek() == quote;
    if (triple) {
      _advance();
      _advance();
    }

    var closed = false;
    while (!_atEnd) {
      if (_current == '\\') {
        _advance();
        if (!_atEnd) _advance();
        continue;
      }

      if (_current == quote) {
        if (!triple) {
          _advance();
          closed = true;
          break;
        }
        if (_peek() == quote &&
            _offset + 2 < source.length &&
            source[_offset + 2] == quote) {
          _advance();
          _advance();
          _advance();
          closed = true;
          break;
        }
      }

      if (_current == '\n' && !triple) break;
      _advance();
    }

    _tokens.add(PythonToken(
      type: closed ? PythonTokenType.string : PythonTokenType.error,
      lexeme: source.substring(start, _offset),
      line: line,
      column: column,
    ));
  }

  void _scanIdentifier() {
    final start = _offset;
    final line = _line;
    final column = _column;
    _advance();
    while (!_atEnd && _isIdentifierPart(_current)) {
      _advance();
    }
    final value = source.substring(start, _offset);
    _tokens.add(PythonToken(
      type: _keywords.contains(value)
          ? PythonTokenType.keyword
          : PythonTokenType.identifier,
      lexeme: value,
      line: line,
      column: column,
    ));
  }

  void _scanNumber() {
    final start = _offset;
    final line = _line;
    final column = _column;
    while (!_atEnd &&
        (_isIdentifierPart(_current) ||
            _isDigit(_current) ||
            _current == '.' ||
            _current == '_')) {
      _advance();
    }
    _tokens.add(PythonToken(
      type: PythonTokenType.number,
      lexeme: source.substring(start, _offset),
      line: line,
      column: column,
    ));
  }

  void _scanDelimiter() {
    final char = _current;
    final line = _line;
    final column = _column;
    _advance();

    if ('([{'.contains(char)) {
      _bracketDepth++;
    } else if (')]}'.contains(char)) {
      if (_bracketDepth > 0) {
        _bracketDepth--;
      } else {
        _tokens.add(PythonToken(
          type: PythonTokenType.error,
          lexeme: 'unmatched $char',
          line: line,
          column: column,
        ));
        return;
      }
    }

    _tokens.add(PythonToken(
      type: PythonTokenType.delimiter,
      lexeme: char,
      line: line,
      column: column,
    ));
  }

  bool _scanOperator() {
    for (final operator in _operators) {
      if (source.startsWith(operator, _offset)) {
        final line = _line;
        final column = _column;
        for (var i = 0; i < operator.length; i++) {
          _advance();
        }
        _tokens.add(PythonToken(
          type: PythonTokenType.operator,
          lexeme: operator,
          line: line,
          column: column,
        ));
        return true;
      }
    }
    return false;
  }

  bool _isIdentifierStart(String char) =>
      char.isNotEmpty &&
      (RegExp(r'[A-Za-z_]').hasMatch(char) || char.codeUnitAt(0) >= 128);

  bool _isIdentifierPart(String char) =>
      _isIdentifierStart(char) || _isDigit(char);

  bool _isDigit(String char) =>
      char.isNotEmpty && RegExp(r'[0-9]').hasMatch(char);
}
