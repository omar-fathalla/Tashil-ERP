import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/errors.dart';
import 'package:tashil_erp/core/telemetry/telemetry_service.dart';
import 'package:tashil_erp/features/sales/data/sales_service.dart';

import '../helpers/test_env.dart';

class _SpyTelemetryService extends NoopTelemetryService {
  final List<Map<String, Object>> invoiceEvents = [];
  final List<(int lineCount, bool isOffline, bool succeeded)> invoiceTraces =
      [];

  @override
  Future<void> logInvoiceCreated({
    required String paymentMethod,
    required int lineCount,
    required int totalPiastres,
    required bool isOffline,
  }) async {
    invoiceEvents.add(
      sanitizeAnalyticsParams(<String, Object?>{
        'payment_method': paymentMethod,
        'line_count': lineCount,
        'total_piastres': totalPiastres,
        'is_offline': isOffline,
      }),
    );
  }

  @override
  Future<T> traceInvoiceSave<T>(
    Future<T> Function() action, {
    required int lineCount,
    bool isOffline = true,
  }) async {
    var succeeded = false;
    try {
      final result = await action();
      succeeded = true;
      return result;
    } finally {
      invoiceTraces.add((lineCount, isOffline, succeeded));
    }
  }
}

void main() {
  group('sanitizeAnalyticsParams', () {
    test('strips customer and staff PII keys case-insensitively', () {
      final clean = sanitizeAnalyticsParams(<String, Object?>{
        'payment_method': 'cash',
        'line_count': 3,
        'total_piastres': 4500,
        'is_offline': true,
        'customer_name': 'Ahmed Ali',
        'Customer_Phone': '01001234567',
        'EMAIL': 'ahmed@example.com',
        'address': 'Nasr City, Cairo',
        'tax_id': '123-456-789',
        'national_id': '29901011234567',
        'pin': '1234',
        'notes': 'Deliver after 5pm',
      });

      expect(clean, <String, Object>{
        'payment_method': 'cash',
        'line_count': 3,
        'total_piastres': 4500,
        'is_offline': 1,
      });
    });

    test('truncates long strings and drops empty or null values', () {
      final longCode = 'E' * 150;
      final clean = sanitizeAnalyticsParams(<String, Object?>{
        'error_code': longCode,
        'empty': '   ',
        'missing': null,
        'is_offline': false,
      });

      expect(clean['error_code'], 'E' * 100);
      expect(clean.containsKey('empty'), isFalse);
      expect(clean.containsKey('missing'), isFalse);
      expect(clean['is_offline'], 0);
    });
  });

  group('SalesService telemetry instrumentation', () {
    test(
      'traces invoice_save and logs PII-free invoice_created on commit',
      () async {
        final env = TestEnv();
        addTearDown(env.dispose);
        final spy = _SpyTelemetryService();
        final sales = SalesService(env.db, env.clock, telemetry: spy);

        final product = await env.productWithStock(price: 1500, stock: 10);
        await sales.createSale(
          SaleDraft(
            lines: [SaleLine(productId: product.id, quantity: 2)],
            paymentMethod: PaymentMethod.cash,
            customerName: 'Sensitive Customer Name',
            notes: 'Sensitive phone 01000000000',
          ),
        );
        await Future<void>.delayed(Duration.zero);

        expect(spy.invoiceTraces, hasLength(1));
        expect(spy.invoiceTraces.single, (1, true, true));

        expect(spy.invoiceEvents, hasLength(1));
        expect(spy.invoiceEvents.single, <String, Object>{
          'payment_method': 'cash',
          'line_count': 1,
          'total_piastres': 3000,
          'is_offline': 1,
        });
      },
    );

    test(
      'stops trace and skips analytics event when sale rolls back',
      () async {
        final env = TestEnv();
        addTearDown(env.dispose);
        final spy = _SpyTelemetryService();
        final sales = SalesService(env.db, env.clock, telemetry: spy);

        final product = await env.productWithStock(price: 1500, stock: 1);
        await expectLater(
          () => sales.createSale(
            SaleDraft(lines: [SaleLine(productId: product.id, quantity: 5)]),
          ),
          throwsA(isA<InsufficientStockException>()),
        );
        await Future<void>.delayed(Duration.zero);

        expect(spy.invoiceTraces, hasLength(1));
        expect(spy.invoiceTraces.single, (1, true, false));
        expect(spy.invoiceEvents, isEmpty);
      },
    );
  });
}
