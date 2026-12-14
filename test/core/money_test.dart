import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/money/money_math.dart';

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

    test('computeInvoice matches all vectors', () {
      final cases = vectors['computeInvoice']! as List<Object?>;
      for (final item in cases) {
        final tc = item! as Map<String, Object?>;
        final expected = tc['expected']! as Map<String, Object?>;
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

        expect(
          result.allocatedInvoiceDiscounts,
          expected['allocatedInvoiceDiscounts'],
          reason: '${tc['name']}',
        );
        expect(result.subTotal, expected['subTotal'], reason: '${tc['name']}');
        expect(result.discount, expected['discount'], reason: '${tc['name']}');
        expect(result.tax, expected['tax'], reason: '${tc['name']}');
        expect(result.total, expected['total'], reason: '${tc['name']}');
      }
    });
  });
}
