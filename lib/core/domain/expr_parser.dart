/// 安全的四则运算表达式解析器（递归下降，零 eval）。
///
/// 支持：`+ - * / ()`、一元正负号、中文全角符号归一化、空格忽略、
/// 除零拒绝、非有限数拒绝、以及四舍五入保留两位小数。
class ExprResult {
  const ExprResult._({
    required this.ok,
    this.value,
    this.formatted,
    this.error,
  });

  const ExprResult.success(double value, String formatted)
      : this._(ok: true, value: value, formatted: formatted);

  const ExprResult.failure(String error) : this._(ok: false, error: error);

  final bool ok;
  final double? value;
  final String? formatted;
  final String? error;
}

class ExprParser {
  const ExprParser._();

  /// 将中文/全角运算符号归一化为标准 ASCII。
  static String normalize(String input) {
    return input
        .replaceAll('＋', '+')
        .replaceAll('－', '-')
        .replaceAll('—', '-')
        .replaceAll('–', '-')
        .replaceAll('×', '*')
        .replaceAll('＊', '*')
        .replaceAll('÷', '/')
        .replaceAll('／', '/')
        .replaceAll('（', '(')
        .replaceAll('）', ')')
        .replaceAll('。', '.')
        .replaceAll('，', ',')
        .replaceAll(',', '')
        .replaceAll(RegExp(r'\s+'), '');
  }

  /// 四舍五入保留两位小数。
  static double roundTo2(double value) {
    return (value * 100).roundToDouble() / 100;
  }

  /// 安全求值并返回 [ExprResult]。
  static ExprResult evaluate(String rawInput) {
    final normalized = normalize(rawInput);
    if (normalized.isEmpty) {
      return const ExprResult.failure('请输入金额或算式');
    }
    try {
      final parser = _RecursiveDescentParser(normalized);
      final raw = parser.parseExpression();
      if (!parser.isAtEnd) {
        return ExprResult.failure('无法解析的字符: ${parser.peek()}');
      }
      if (!raw.isFinite) {
        return const ExprResult.failure('计算结果超出有效范围');
      }
      final rounded = roundTo2(raw);
      return ExprResult.success(rounded, rounded.toStringAsFixed(2));
    } on FormatException catch (e) {
      return ExprResult.failure(e.message);
    }
  }
}

class _RecursiveDescentParser {
  _RecursiveDescentParser(this._input);

  final String _input;
  int _pos = 0;

  bool get isAtEnd => _pos >= _input.length;

  String peek() => isAtEnd ? '' : _input[_pos];

  String consume() => _input[_pos++];

  // expression := term (('+' | '-') term)*
  double parseExpression() {
    var left = parseTerm();
    while (!isAtEnd && (peek() == '+' || peek() == '-')) {
      final op = consume();
      final right = parseTerm();
      left = op == '+' ? left + right : left - right;
    }
    return left;
  }

  // term := unary (('*' | '/') unary)*
  double parseTerm() {
    var left = parseUnary();
    while (!isAtEnd && (peek() == '*' || peek() == '/')) {
      final op = consume();
      final right = parseUnary();
      if (op == '*') {
        left *= right;
      } else {
        if (right == 0) {
          throw const FormatException('除数不能为 0');
        }
        left /= right;
      }
    }
    return left;
  }

  // unary := ('+' | '-') unary | primary
  double parseUnary() {
    if (!isAtEnd && (peek() == '+' || peek() == '-')) {
      final op = consume();
      final val = parseUnary();
      return op == '-' ? -val : val;
    }
    return parsePrimary();
  }

  // primary := NUMBER | '(' expression ')'
  double parsePrimary() {
    if (isAtEnd) {
      throw const FormatException('算式不完整');
    }
    if (peek() == '(') {
      consume();
      final value = parseExpression();
      if (isAtEnd || peek() != ')') {
        throw const FormatException('括号未闭合');
      }
      consume();
      return value;
    }
    return parseNumber();
  }

  double parseNumber() {
    final start = _pos;
    var hasDot = false;
    while (!isAtEnd) {
      final ch = peek();
      final code = ch.codeUnitAt(0);
      final isDigit = code >= 48 && code <= 57;
      if (isDigit) {
        consume();
      } else if (ch == '.' && !hasDot) {
        hasDot = true;
        consume();
      } else {
        break;
      }
    }
    if (_pos == start || (hasDot && _pos == start + 1)) {
      throw FormatException(
        isAtEnd ? '算式不完整' : '非法字符: ${peek()}',
      );
    }
    final text = _input.substring(start, _pos);
    final value = double.tryParse(text);
    if (value == null || !value.isFinite) {
      throw FormatException('无效数字: $text');
    }
    return value;
  }
}
