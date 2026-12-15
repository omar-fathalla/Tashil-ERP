import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/pricing/price_resolver.dart';

void main() {
  group('shared/test-vectors/pricing.json (core-schema §3.6)', () {
    final raw = File('shared/test-vectors/pricing.json').readAsStringSync();
    final jsonMap = jsonDecode(raw) as Map<String, Object?>;
    final vectors = (jsonMap['vectors']! as List<Object?>)
        .cast<Map<String, Object?>>();

    test('contains all pricing resolution vectors', () {
      expect(vectors.length, greaterThanOrEqualTo(12));
    });

    for (final vector in vectors) {
      final name = vector['name']! as String;
      final input = vector['input']! as Map<String, Object?>;
      final expected = vector['expected']! as Map<String, Object?>;

      test('vector: $name', () {
        final actual = resolveProductPrice(
          companyBasePrice: input['companyBasePrice']! as int,
          branchBasePrice: input['branchBasePrice'] as int?,
          isPackagingUnit: input['isPackagingUnit']! as bool,
          factorMilli: input['factorMilli']! as int,
          productUnitPrice: input['productUnitPrice'] as int?,
          branchUnitPrice: input['branchUnitPrice'] as int?,
        );

        expect(actual.pricePiastres, expected['pricePiastres']! as int);
        expect(actual.source.name, expected['source']! as String);
      });
    }
  });

  group('resolveProductPrice validation and value equality', () {
    test('rejects negative prices and non-positive factorMilli', () {
      expect(
        () => resolveProductPrice(companyBasePrice: -1),
        throwsA(isA<RangeError>()),
      );
      expect(
        () => resolveProductPrice(companyBasePrice: 100, branchBasePrice: -5),
        throwsA(isA<RangeError>()),
      );
      expect(
        () => resolveProductPrice(
          companyBasePrice: 100,
          isPackagingUnit: true,
          productUnitPrice: -10,
        ),
        throwsA(isA<RangeError>()),
      );
      expect(
        () => resolveProductPrice(
          companyBasePrice: 100,
          isPackagingUnit: true,
          branchUnitPrice: -10,
        ),
        throwsA(isA<RangeError>()),
      );
      expect(
        () => resolveProductPrice(
          companyBasePrice: 100,
          isPackagingUnit: true,
          factorMilli: 0,
        ),
        throwsA(isA<RangeError>()),
      );
      expect(
        () => resolveProductPrice(
          companyBasePrice: 100,
          isPackagingUnit: true,
          factorMilli: -1000,
        ),
        throwsA(isA<RangeError>()),
      );
    });

    test('ResolvedProductPrice supports value equality and hashCode', () {
      const a = ResolvedProductPrice(
        pricePiastres: 1500,
        source: PriceResolutionSource.branchUnit,
      );
      const b = ResolvedProductPrice(
        pricePiastres: 1500,
        source: PriceResolutionSource.branchUnit,
      );
      const c = ResolvedProductPrice(
        pricePiastres: 1500,
        source: PriceResolutionSource.productUnit,
      );

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
    });
  });
}
