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
  final List<(String name, Map<String, Object> params)> recordedEvents = [];
  final List<Map<String, Object>> invoiceEvents = [];
  final Map<String, Object> crashlyticsKeys = {};
  final List<(int lineCount, bool isOffline, bool succeeded)> invoiceTraces =
      [];

  @override
  Future<void> setDeviceContext({
    required String deviceId,
    String? companyId,
    String? branchId,
  }) async {
    crashlyticsKeys['device_id'] = deviceId;
    if (companyId != null && companyId.isNotEmpty) {
      crashlyticsKeys['company_id'] = companyId;
    }
    if (branchId != null && branchId.isNotEmpty) {
      crashlyticsKeys['branch_id'] = branchId;
    }
  }

  @override
  Future<void> logShiftOpened({
    required String branchId,
    required int openingFloatPiastres,
  }) async {
    final params = sanitizeAnalyticsParams(
      AnalyticsEvents.shiftOpened,
      <String, Object?>{
        'branch_id': branchId,
        'opening_float_piastres': openingFloatPiastres,
        'flavor': 'dev',
      },
    );
    recordedEvents.add((AnalyticsEvents.shiftOpened, params));
  }

  @override
  Future<void> logInvoiceCreated({
    required String paymentMethod,
    required int lineCount,
    required int totalPiastres,
    required bool isOffline,
  }) async {
    final params = sanitizeAnalyticsParams(
      AnalyticsEvents.invoiceCreated,
      <String, Object?>{
        'payment_method': paymentMethod,
        'line_count': lineCount,
        'total_piastres': totalPiastres,
        'is_offline': isOffline,
      },
    );
    invoiceEvents.add(params);
    recordedEvents.add((AnalyticsEvents.invoiceCreated, params));
  }

  @override
  Future<void> logReceiptPrinted({
    required String documentType,
    required int attemptCount,
    required int durationMs,
  }) async {
    final params = sanitizeAnalyticsParams(
      AnalyticsEvents.receiptPrinted,
      <String, Object?>{
        'document_type': documentType,
        'attempt_count': attemptCount,
        'duration_ms': durationMs,
        'flavor': 'dev',
      },
    );
    recordedEvents.add((AnalyticsEvents.receiptPrinted, params));
  }

  @override
  Future<void> logPrintFailed({
    required String documentType,
    required String errorCode,
    required int attemptCount,
  }) async {
    final params = sanitizeAnalyticsParams(
      AnalyticsEvents.printFailed,
      <String, Object?>{
        'document_type': documentType,
        'error_code': errorCode,
        'attempt_count': attemptCount,
        'flavor': 'dev',
      },
    );
    recordedEvents.add((AnalyticsEvents.printFailed, params));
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

final RegExp _emailPattern = RegExp(
  r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}',
);
final RegExp _phonePattern = RegExp(
  r'(?:\+?20|0020|0)?1[0125][0-9]{8}|(?:\+|00)\d{8,15}|\b\d{3}[-.\s]\d{3}[-.\s]\d{4}\b',
);

/// Only opaque tokens (ULIDs, snake_case enum labels, uppercase error codes,
/// semver+build strings) are allowed in telemetry string values — never free-text
/// names or sentences containing whitespace or Arabic prose.
final RegExp _safeOpaqueTokenPattern = RegExp(r'^[A-Za-z0-9_.+-]+$');

void _assertPiiFreeValue(String label, Object value) {
  if (value is num) return;
  final text = value.toString();
  expect(
    _emailPattern.hasMatch(text),
    isFalse,
    reason: 'Telemetry "$label" contains an email pattern: "$text"',
  );
  expect(
    _phonePattern.hasMatch(text),
    isFalse,
    reason: 'Telemetry "$label" contains a phone-number pattern: "$text"',
  );
  expect(
    _safeOpaqueTokenPattern.hasMatch(text),
    isTrue,
    reason:
        'Telemetry "$label" contains free-text / potential customer name: "$text"',
  );
}

/// Asserts that [eventName] and every key/value in [params] strictly comply
/// with [allowedAnalyticsParamsByEvent] and contain zero PII patterns.
void assertTelemetryEventPiiFree(String eventName, Map<String, Object> params) {
  final allowedKeys = allowedAnalyticsParamsByEvent[eventName];
  expect(
    allowedKeys,
    isNotNull,
    reason: 'Event "$eventName" is not in allowedAnalyticsParamsByEvent',
  );
  for (final entry in params.entries) {
    expect(
      allowedKeys,
      contains(entry.key),
      reason: 'Param "${entry.key}" is not allowlisted for event "$eventName"',
    );
    _assertPiiFreeValue('$eventName.${entry.key}', entry.value);
  }
}

/// Asserts that every Crashlytics custom key is in [allowedCrashlyticsCustomKeys]
/// and carries no PII patterns.
void assertCrashlyticsKeysPiiFree(Map<String, Object> keys) {
  for (final entry in keys.entries) {
    expect(
      allowedCrashlyticsCustomKeys,
      contains(entry.key),
      reason:
          'Crashlytics key "${entry.key}" is not in allowedCrashlyticsCustomKeys',
    );
    _assertPiiFreeValue('crashlytics.${entry.key}', entry.value);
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
        for (final (eventName, params) in spy.recordedEvents) {
          assertTelemetryEventPiiFree(eventName, params);
        }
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

  group('Telemetry PII allowlist guard (TAS2-86)', () {
    test('FakeTelemetry passes allowlist and PII value checks across all events and setDeviceContext', () async {
      final fake = _SpyTelemetryService();

      await fake.setDeviceContext(
        deviceId: '01J0000000DEV1CE0000000001',
        companyId: '01J0000000C0MPANYA00000001',
        branchId: '01J0000000BRANCH0000000001',
      );
      await fake.logShiftOpened(
        branchId: '01J0000000BRANCH0000000001',
        openingFloatPiastres: 50000,
      );
      await fake.logInvoiceCreated(
        paymentMethod: 'cash',
        lineCount: 2,
        totalPiastres: 4500,
        isOffline: true,
      );
      await fake.logReceiptPrinted(
        documentType: 'sale',
        attemptCount: 1,
        durationMs: 320,
      );
      await fake.logPrintFailed(
        documentType: 'sale',
        errorCode: 'PAPER_OUT',
        attemptCount: 2,
      );

      expect(fake.recordedEvents, hasLength(4));
      for (final (name, params) in fake.recordedEvents) {
        assertTelemetryEventPiiFree(name, params);
      }
      assertCrashlyticsKeysPiiFree(fake.crashlyticsKeys);
    });

    test('guard fails on unallowlisted events, unallowlisted params, and PII values', () {
      // 1. Unknown event outside allowlist
      expect(
        () => assertTelemetryEventPiiFree(
          'customer_created',
          const <String, Object>{'flavor': 'dev'},
        ),
        throwsA(isA<TestFailure>()),
      );

      // 2. Unallowlisted param name on a known event
      expect(
        () => assertTelemetryEventPiiFree(
          AnalyticsEvents.invoiceCreated,
          const <String, Object>{
            'payment_method': 'cash',
            'customer_phone': '01001234567',
          },
        ),
        throwsA(isA<TestFailure>()),
      );

      // 3. Email value smuggled into an allowlisted string param
      expect(
        () => assertTelemetryEventPiiFree(
          AnalyticsEvents.printFailed,
          const <String, Object>{'error_code': 'ahmed@example.com'},
        ),
        throwsA(isA<TestFailure>()),
      );

      // 4. Egyptian mobile phone number smuggled into an allowlisted param
      expect(
        () => assertTelemetryEventPiiFree(
          AnalyticsEvents.shiftOpened,
          const <String, Object>{'branch_id': '01001234567'},
        ),
        throwsA(isA<TestFailure>()),
      );

      // 5. Free-text customer name smuggled into an allowlisted param
      expect(
        () => assertTelemetryEventPiiFree(
          AnalyticsEvents.invoiceCreated,
          const <String, Object>{'payment_method': 'أحمد محمود'},
        ),
        throwsA(isA<TestFailure>()),
      );

      // 6. Unallowlisted Crashlytics key or PII value
      expect(
        () => assertCrashlyticsKeysPiiFree(const <String, Object>{
          'customer_email': 'a@b.com',
        }),
        throwsA(isA<TestFailure>()),
      );
      expect(
        () => assertCrashlyticsKeysPiiFree(const <String, Object>{
          'device_id': 'Ahmed Ali',
        }),
        throwsA(isA<TestFailure>()),
      );
    });
  });
}
