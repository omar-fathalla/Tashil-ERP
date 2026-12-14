import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_performance/firebase_performance.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/config/app_flavor.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/errors.dart';
import 'package:tashil_erp/core/telemetry/firebase_telemetry_service.dart';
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
      sanitizeAnalyticsParams(AnalyticsEvents.invoiceCreated, <String, Object?>{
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

class _ThrowingTrace extends Fake implements Trace {
  @override
  Future<void> start() async {}

  @override
  void putAttribute(String name, String value) {}

  @override
  void setMetric(String name, int value) {}

  @override
  Future<void> stop() async => throw StateError('native perf stop failed');
}

class _ThrowingPerf extends Fake implements FirebasePerformance {
  @override
  Trace newTrace(String name) => _ThrowingTrace();
}

class _SilentCrashlytics extends Fake implements FirebaseCrashlytics {}

class _ThrowingAnalytics extends Fake implements FirebaseAnalytics {
  @override
  Future<void> logEvent({
    required String name,
    Map<String, Object>? parameters,
    List<AnalyticsEventItem>? items,
    AnalyticsCallOptions? callOptions,
  }) async {
    throw StateError('analytics unavailable');
  }
}

void main() {
  group('sanitizeAnalyticsParams (per-event allowlist)', () {
    test('keeps only allowlisted keys and strips any PII variations', () {
      final clean = sanitizeAnalyticsParams(
        AnalyticsEvents.invoiceCreated,
        <String, Object?>{
          'payment_method': 'cash',
          'line_count': 3,
          'total_piastres': 4500,
          'is_offline': true,
          'customer_name': 'Ahmed Ali',
          'customerPhone': '01001234567',
          'phone_number': '01001234567',
          'whatsapp': '+201001234567',
          'customer_id': '01JCUSTOMER',
          'tax_number': '123-456-789',
          'EMAIL': 'ahmed@example.com',
          'address': 'Nasr City, Cairo',
          'notes': 'Deliver after 5pm',
        },
      );

      expect(clean, <String, Object>{
        'payment_method': 'cash',
        'line_count': 3,
        'total_piastres': 4500,
        'is_offline': 1,
      });
    });

    test(
      'truncates long strings, drops empty/null values, rejects unknown events',
      () {
        final longCode = 'E' * 150;
        final clean = sanitizeAnalyticsParams(
          AnalyticsEvents.printFailed,
          <String, Object?>{
            'document_type': '   ',
            'error_code': longCode,
            'attempt_count': null,
            'flavor': 'dev',
          },
        );

        expect(clean, <String, Object>{
          'error_code': 'E' * 100,
          'flavor': 'dev',
        });
        expect(
          sanitizeAnalyticsParams('unknown_event', <String, Object?>{'foo': 1}),
          isEmpty,
        );
      },
    );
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

    test('createSale still returns SaleResult when trace.stop() and analytics throw', () async {
      final env = TestEnv();
      addTearDown(env.dispose);
      final failingTelemetry = FirebaseTelemetryService(
        config: AppConfig.fromEnvironment(AppFlavor.dev),
        crashlytics: _SilentCrashlytics(),
        analytics: _ThrowingAnalytics(),
        performance: _ThrowingPerf(),
      );
      final sales = SalesService(
        env.db,
        env.clock,
        telemetry: failingTelemetry,
      );

      final product = await env.productWithStock(price: 2000, stock: 5);
      final result = await sales.createSale(
        SaleDraft(lines: [SaleLine(productId: product.id, quantity: 2)]),
      );
      await Future<void>.delayed(Duration.zero);

      expect(result.sale.total, 4000);
      expect(result.items, hasLength(1));
    });
  });
}
