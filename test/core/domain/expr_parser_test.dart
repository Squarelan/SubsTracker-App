import 'package:flutter_test/flutter_test.dart';
import 'package:substracker_app/core/domain/expr_parser.dart';

void main() {
  group('ExprParser', () {
    test('evaluates basic arithmetic with operator precedence', () {
      expect(ExprParser.evaluate('720*2').value, 1440.0);
      expect(ExprParser.evaluate('10+2*3').value, 16.0);
      expect(ExprParser.evaluate('(15+3)*12/2').value, 108.0);
      expect(ExprParser.evaluate('-5+8').value, 3.0);
      expect(ExprParser.evaluate('10 - (2 + 3)').value, 5.0);
    });

    test('normalizes Chinese full-width operators and spaces', () {
      final res = ExprParser.evaluate('（１５＋３）×１２÷２'.replaceAll('１', '1').replaceAll('５', '5').replaceAll('３', '3').replaceAll('２', '2'));
      expect(res.ok, isTrue);
      expect(res.value, 108.0);

      final res2 = ExprParser.evaluate(' (15 ＋ 3) × 12 ÷ 2 ');
      expect(res2.ok, isTrue);
      expect(res2.formatted, '108.00');

      final res3 = ExprParser.evaluate('19。50 － 4。25');
      expect(res3.ok, isTrue);
      expect(res3.formatted, '15.25');
    });

    test('rounds to 2 decimal places', () {
      final res = ExprParser.evaluate('100/3');
      expect(res.ok, isTrue);
      expect(res.value, 33.33);
      expect(res.formatted, '33.33');
    });

    test('rejects division by zero and malformed syntax', () {
      expect(ExprParser.evaluate('10/0').ok, isFalse);
      expect(ExprParser.evaluate('').ok, isFalse);
      expect(ExprParser.evaluate('(1+2').ok, isFalse);
      expect(ExprParser.evaluate('1+').ok, isFalse);
      expect(ExprParser.evaluate('1+abc').ok, isFalse);
    });
  });
}
