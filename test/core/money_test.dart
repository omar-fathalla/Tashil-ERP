import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/money/money_math.dart';

String _toArabicIndic(String input) {
  const digits = <String>['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];
  final buffer = StringBuffer();
  for (final codeUnit in input.codeUnits) {
    if (codeUnit >= 0x30 && codeUnit <= 0x39) {
      buffer.write(digits[codeUnit - 0x30]);
    } else if (codeUnit == 0x2E) {
      buffer.write('٫');
    } else if (codeUnit == 0x2C) {
      buffer.write('٬');
    } else {
      buffer.writeCharCode(codeUnit);
    }
  }
  return buffer.toString();
}

String _stripComments(String source) {
  final out = StringBuffer();
  for (final line in source.split('\n')) {
    final trimmed = line.trimLeft();
    if (trimmed.startsWith('//')) continue;
    final inlineComment = line.indexOf('//');
    out.writeln(inlineComment >= 0 ? line.substring(0, inlineComment) : line);
  }
  return out.toString();
}

void main() {
  final raw = File('shared/test-vectors/money.json').readAsStringSync();
  final vectors = jsonDecode(raw) as Map<String, Object?>;

  group('shared/test-vectors/money.json', () {
    test('roundDiv matches all vectors (half away from zero)', () {
      final cases = vectors['roundDiv']! as List<Object?>;
      for (final item in cases) {
        final tc = item! as Map<String, Object?>;
        expect(
          roundDiv(tc['numerator']! as int, tc['denominator']! as int),
          tc['expected']! as int,
        );
      }
    });

    test('roundMulDiv matches all overflow-safe BigInt tie vectors', () {
      final cases = vectors['roundMulDiv']! as List<Object?>;
      for (final item in cases) {
        final tc = item! as Map<String, Object?>;
        expect(
          roundMulDiv(
            tc['a']! as int,
            tc['b']! as int,
            tc['denominator']! as int,
          ),
          tc['expected']! as int,
          reason: '$tc',
        );
      }
    });

    test('computeLine matches all vectors', () {
      final cases = vectors['computeLine']! as List<Object?>;
      for (final item in cases) {
        final tc = item! as Map<String, Object?>;
        final expected = tc['expected']! as Map<String, Object?>;
        final result = computeLine(
          LinePriceInput(
            unitPrice: tc['unitPrice']! as int,
            quantityMilli: tc['quantityMilli']! as int,
            lineDiscount: tc['lineDiscount']! as int,
            vatRateBp: tc['vatRateBp']! as int,
          ),
          pricesIncludeVat: tc['pricesIncludeVat']! as bool,
        );

        expect(
          result.lineGross,
          expected['lineGross'],
          reason: '${tc['name']}',
        );
        expect(result.lineNet, expected['lineNet'], reason: '${tc['name']}');
        expect(result.lineTax, expected['lineTax'], reason: '${tc['name']}');
        expect(
          result.lineTotal,
          expected['lineTotal'],
          reason: '${tc['name']}',
        );
      }
    });

    test('computeInvoice matches vectors and total = sum of lines', () {
      final cases = vectors['computeInvoice']! as List<Object?>;
      for (final item in cases) {
        final tc = item! as Map<String, Object?>;
        final expected = tc['expected']! as Map<String, Object?>;
        final expectedLines = expected['lines']! as List<Object?>;
        final lines = (tc['lines']! as List<Object?>).map((rawLine) {
          final l = rawLine! as Map<String, Object?>;
          return LinePriceInput(
            unitPrice: l['unitPrice']! as int,
            quantityMilli: l['quantityMilli']! as int,
            lineDiscount: l['lineDiscount']! as int,
            vatRateBp: l['vatRateBp']! as int,
          );
        }).toList();

        final result = computeInvoice(
          lines: lines,
          invoiceDiscount: tc['invoiceDiscount']! as int,
          pricesIncludeVat: tc['pricesIncludeVat']! as bool,
        );

        expect(result.lines.length, expectedLines.length);
        for (var i = 0; i < expectedLines.length; i++) {
          final expLine = expectedLines[i]! as Map<String, Object?>;
          final gotLine = result.lines[i];
          expect(gotLine.lineGross, expLine['lineGross'], reason: '$i');
          expect(gotLine.lineNet, expLine['lineNet'], reason: '$i');
          expect(gotLine.lineTax, expLine['lineTax'], reason: '$i');
          expect(gotLine.lineTotal, expLine['lineTotal'], reason: '$i');
        }

        expect(
          result.allocatedInvoiceDiscounts,
          expected['allocatedInvoiceDiscounts'],
          reason: '${tc['name']}',
        );
        expect(result.subTotal, expected['subTotal'], reason: '${tc['name']}');
        expect(result.discount, expected['discount'], reason: '${tc['name']}');
        expect(result.tax, expected['tax'], reason: '${tc['name']}');
        expect(result.total, expected['total'], reason: '${tc['name']}');

        final sumGross = result.lines.fold<int>(0, (a, l) => a + l.lineGross);
        final sumTax = result.lines.fold<int>(0, (a, l) => a + l.lineTax);
        final sumTotal = result.lines.fold<int>(0, (a, l) => a + l.lineTotal);
        expect(result.subTotal, sumGross, reason: '${tc['name']}');
        expect(result.tax, sumTax, reason: '${tc['name']}');
        expect(result.total, sumTotal, reason: '${tc['name']}');
      }
    });
  });

  group('money property & integer-only guards (TAS2-95)', () {
    test('round-trips parsePiastres(amount/format) over 10k seeded values', () {
      final rng = Random(95001);
      for (var i = 0; i < 10000; i++) {
        final int value;
        if (i == 0) {
          value = 0;
        } else if (i == 1) {
          value = 99999999999999;
        } else if (i % 3 == 0) {
          value = rng.nextInt(100000);
        } else if (i % 3 == 1) {
          value = rng.nextInt(100000000);
        } else {
          final high = rng.nextInt(999999);
          final low = rng.nextInt(100000000);
          value = high * 100000000 + low;
        }

        final western = Money.amount(value);
        expect(Money.parsePiastres(western), value, reason: 'w=$western');

        final arabic = _toArabicIndic(western);
        expect(Money.parsePiastres(arabic), value, reason: 'ar=$arabic');

        final formatted = Money.format(value);
        expect(formatted, '$western ${Money.currency}');
        final withoutCurrency = formatted
            .replaceFirst(' ${Money.currency}', '')
            .trim();
        expect(Money.parsePiastres(withoutCurrency), value);
      }
    });

    test('computeInvoice preserves sum-of-lines & negation over 1k runs', () {
      final rng = Random(95002);
      for (var i = 0; i < 1000; i++) {
        final count = 1 + rng.nextInt(5);
        final saleLines = <LinePriceInput>[];
        final returnLines = <LinePriceInput>[];
        var preNetTotal = 0;

        for (var j = 0; j < count; j++) {
          final unitPrice = 50 + rng.nextInt(50000);
          final qtyMilli = j == 0 ? 5 : (1 + rng.nextInt(5000));
          final gross = roundMulDiv(unitPrice, qtyMilli, 1000);
          final lineDiscount = gross > 20 ? rng.nextInt(gross ~/ 2) : 0;
          const vatRateBp = 1400;
          saleLines.add(
            LinePriceInput(
              unitPrice: unitPrice,
              quantityMilli: qtyMilli,
              lineDiscount: lineDiscount,
              vatRateBp: vatRateBp,
            ),
          );
          returnLines.add(
            LinePriceInput(
              unitPrice: unitPrice,
              quantityMilli: -qtyMilli,
              lineDiscount: -lineDiscount,
              vatRateBp: vatRateBp,
            ),
          );
          preNetTotal += gross - lineDiscount;
        }

        final invoiceDiscount = preNetTotal > 20
            ? rng.nextInt(preNetTotal ~/ 4)
            : 0;
        final pricesIncludeVat = i.isEven;

        final sale = computeInvoice(
          lines: saleLines,
          invoiceDiscount: invoiceDiscount,
          pricesIncludeVat: pricesIncludeVat,
        );
        final ret = computeInvoice(
          lines: returnLines,
          invoiceDiscount: -invoiceDiscount,
          pricesIncludeVat: pricesIncludeVat,
        );

        expect(
          sale.subTotal,
          sale.lines.fold<int>(0, (s, l) => s + l.lineGross),
        );
        expect(sale.tax, sale.lines.fold<int>(0, (s, l) => s + l.lineTax));
        expect(sale.total, sale.lines.fold<int>(0, (s, l) => s + l.lineTotal));

        expect(ret.subTotal, -sale.subTotal);
        expect(ret.discount, -sale.discount);
        expect(ret.tax, -sale.tax);
        expect(ret.total, -sale.total);
      }
    });

    test('contains zero double or floating-point math in money paths', () {
      const files = <String>[
        'lib/core/money/money_math.dart',
        'lib/core/design/money.dart',
      ];
      final forbidden = RegExp(
        r'\bdouble\b|toDouble|parseDouble|truncateToDouble|roundToDouble'
        r'|ceilToDouble|floorToDouble|\bnum\b',
      );
      final floatDiv = RegExp(r'(?<![~/\\])\s/\s');

      for (final path in files) {
        final code = _stripComments(File(path).readAsStringSync());
        expect(forbidden.hasMatch(code), isFalse, reason: path);
        expect(floatDiv.hasMatch(code), isFalse, reason: path);
      }
    });
  });
}
