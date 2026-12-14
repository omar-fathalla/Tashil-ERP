import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/design/money.dart';

void main() {
  test('formats piastres with grouping and two decimals', () {
    expect(Money.amount(0), '0.00');
    expect(Money.amount(5), '0.05');
    expect(Money.amount(125050), '1,250.50');
    expect(Money.amount(-100000000), '-1,000,000.00');
    expect(Money.format(4550), '45.50 ج.م');
  });

  test('formats integer quantityMilli without trailing zeros', () {
    expect(Money.qty(0), '0');
    expect(Money.qty(2000), '2');
    expect(Money.qty(1500), '1.5');
    expect(Money.qty(1250), '1.25');
    expect(Money.qty(500), '0.5');
    expect(Money.qty(5), '0.005');
    expect(Money.qty(-1500), '-1.5');
  });

  test('parses decimal EGP strings into integer piastres without double', () {
    expect(Money.parsePiastres(''), 0);
    expect(Money.parsePiastres('0'), 0);
    expect(Money.parsePiastres('12'), 1200);
    expect(Money.parsePiastres('12.'), 1200);
    expect(Money.parsePiastres('12.5'), 1250);
    expect(Money.parsePiastres('12.05'), 1205);
    expect(Money.parsePiastres('12.55'), 1255);
    expect(Money.parsePiastres('1,250.50'), 125050);
    expect(Money.parsePiastres('.5'), 50);
    expect(Money.parsePiastres('12.559'), isNull);
    expect(Money.parsePiastres('.'), isNull);
    expect(Money.parsePiastres('-5'), isNull);
    expect(Money.parsePiastres('abc'), isNull);
  });
}
