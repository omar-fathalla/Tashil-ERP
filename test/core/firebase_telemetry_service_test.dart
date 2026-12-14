import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_performance/firebase_performance.dart';
import 'package:flutter/foundation.dart'
    show FlutterError, FlutterErrorDetails, PlatformDispatcher;
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:tashil_erp/core/config/app_flavor.dart';
import 'package:tashil_erp/core/telemetry/firebase_telemetry_service.dart';
import 'package:tashil_erp/core/telemetry/telemetry_service.dart';

import '../helpers/telemetry_pii_guard.dart';

class _FakeCrashlytics extends Fake implements FirebaseCrashlytics {
  final List<bool> collectionEnabledCalls = [];
  final Map<String, Object> customKeys = {};
  final List<String> userIds = [];
  final List<String> logs = [];
  final List<(FlutterErrorDetails details, bool fatal)> flutterErrors = [];
  final List<(Object error, StackTrace? stack, bool fatal)> recordedErrors = [];
  int crashCount = 0;

  @override
  Future<void> setCrashlyticsCollectionEnabled(bool enabled) async {
    collectionEnabledCalls.add(enabled);
  }

  @override
  Future<void> setCustomKey(String key, Object value) async {
    customKeys[key] = value;
  }

  @override
  Future<void> setUserIdentifier(String identifier) async {
    userIds.add(identifier);
  }

  @override
  Future<void> log(String message) async {
    logs.add(message);
  }

  @override
  Future<void> recordFlutterError(
    FlutterErrorDetails flutterErrorDetails, {
    bool fatal = false,
  }) async {
    flutterErrors.add((flutterErrorDetails, fatal));
  }

  @override
  Future<void> recordFlutterFatalError(
    FlutterErrorDetails flutterErrorDetails,
  ) async {
    flutterErrors.add((flutterErrorDetails, true));
  }

  @override
  Future<void> recordError(
    dynamic exception,
    StackTrace? stack, {
    dynamic reason,
    Iterable<Object> information = const [],
    bool? printDetails,
    bool fatal = false,
  }) async {
    recordedErrors.add((exception as Object, stack, fatal));
  }

  @override
  void crash() {
    crashCount++;
  }
}

class _FakeAnalytics extends Fake implements FirebaseAnalytics {
  final List<bool> collectionEnabledCalls = [];
  final Map<String, String?> userProperties = {};
  final List<(String name, Map<String, Object>? params)> events = [];

  @override
  Future<void> setAnalyticsCollectionEnabled(bool enabled) async {
    collectionEnabledCalls.add(enabled);
  }

  @override
  Future<void> setUserProperty({
    required String name,
    required String? value,
    AnalyticsCallOptions? callOptions,
  }) async {
    userProperties[name] = value;
  }

  @override
  Future<void> logEvent({
    required String name,
    Map<String, Object>? parameters,
    List<AnalyticsEventItem>? items,
    AnalyticsCallOptions? callOptions,
  }) async {
    events.add((name, parameters));
  }
}

class _FakeTrace extends Fake implements Trace {
  new(this.name, {this.throwOnStart = false, this.throwOnStop = false});

  final String name;
  final bool throwOnStart;
  final bool throwOnStop;
  final List<String> lifecycle = [];
  final Map<String, String> attributes = {};
  final Map<String, int> metrics = {};

  @override
  Future<void> start() async {
    lifecycle.add('start');
    if (throwOnStart) {
      throw StateError('perf start platform channel error');
    }
  }

  @override
  void putAttribute(String name, String value) {
    attributes[name] = value;
  }

  @override
  void setMetric(String name, int value) {
    metrics[name] = value;
  }

  @override
  Future<void> stop() async {
    lifecycle.add('stop');
    if (throwOnStop) {
      throw StateError('perf stop platform channel error');
    }
  }
}

class _FakePerformance extends Fake implements FirebasePerformance {
  new({this.throwOnStart = false, this.throwOnStop = false});

  final bool throwOnStart;
  final bool throwOnStop;
  final List<bool> collectionEnabledCalls = [];
  final List<_FakeTrace> traces = [];

  @override
  Future<void> setPerformanceCollectionEnabled(bool enabled) async {
    collectionEnabledCalls.add(enabled);
  }

  @override
  Trace newTrace(String name) {
    final trace = _FakeTrace(
      name,
      throwOnStart: throwOnStart,
      throwOnStop: throwOnStop,
    );
    traces.add(trace);
    return trace;
  }
}

PackageInfo _fakePackageInfo() => PackageInfo(
  appName: 'Tashil ERP',
  packageName: 'com.tashil.erp.dev',
  version: '1.2.3',
  buildNumber: '45',
);

void main() {
  late void Function(FlutterErrorDetails)? originalFlutterError;
  late bool Function(Object, StackTrace)? originalPlatformError;

  setUp(() {
    originalFlutterError = FlutterError.onError;
    originalPlatformError = PlatformDispatcher.instance.onError;
  });

  tearDown(() {
    FlutterError.onError = originalFlutterError;
    PlatformDispatcher.instance.onError = originalPlatformError;
  });

  group('shouldEnableTelemetry', () {
    test('always disables collection under local emulator', () {
      final emuConfig = AppConfig.fromEnvironment(
        AppFlavor.dev,
        useEmulator: true,
      );
      expect(
        shouldEnableTelemetry(
          emuConfig,
          isDebugMode: false,
          forceTelemetry: true,
        ),
        isFalse,
      );
    });

    test('disables in debug by default and enables with TELEMETRY=true', () {
      final devConfig = AppConfig.fromEnvironment(AppFlavor.dev);
      // Pin debug mode explicitly instead of relying on test-runner kDebugMode.
      final explicitDebugMode = bool.parse('true');
      expect(
        shouldEnableTelemetry(
          devConfig,
          isDebugMode: explicitDebugMode,
          forceTelemetry: false,
        ),
        isFalse,
      );
      expect(
        shouldEnableTelemetry(
          devConfig,
          isDebugMode: explicitDebugMode,
          forceTelemetry: true,
        ),
        isTrue,
      );
      expect(
        shouldEnableTelemetry(
          devConfig,
          isDebugMode: false,
          forceTelemetry: false,
        ),
        isTrue,
      );
    });
  });

  group('FirebaseTelemetryService', () {
    test('initialize sets collection flags, custom keys, '
        'and chains error handlers', () async {
      final crashlytics = _FakeCrashlytics();
      final analytics = _FakeAnalytics();
      final performance = _FakePerformance();

      var previousFlutterCalled = false;
      var previousPlatformCalled = false;
      FlutterError.onError = (_) => previousFlutterCalled = true;
      PlatformDispatcher.instance.onError = (_, _) {
        previousPlatformCalled = true;
        return true;
      };

      final service = FirebaseTelemetryService(
        config: AppConfig.fromEnvironment(AppFlavor.dev, useEmulator: false),
        crashlytics: crashlytics,
        analytics: analytics,
        performance: performance,
        packageInfoLoader: () async => _fakePackageInfo(),
        isDebugMode: false,
      );

      await service.initialize(deviceId: '01JDEVICETEST0000000000001');

      expect(crashlytics.collectionEnabledCalls, [true]);
      expect(analytics.collectionEnabledCalls, [true]);
      expect(performance.collectionEnabledCalls, [true]);
      expect(crashlytics.customKeys['flavor'], 'dev');
      expect(crashlytics.customKeys['app_version'], '1.2.3+45');
      expect(crashlytics.customKeys['app_build'], '45');
      expect(crashlytics.customKeys['device_id'], '01JDEVICETEST0000000000001');
      expect(analytics.userProperties['flavor'], 'dev');

      final details = FlutterErrorDetails(exception: StateError('layout'));
      FlutterError.onError!(details);
      await Future<void>.delayed(Duration.zero);
      expect(previousFlutterCalled, isTrue);
      expect(crashlytics.flutterErrors, hasLength(1));
      expect(crashlytics.flutterErrors.single.$2, isFalse);

      final handled = PlatformDispatcher.instance.onError!(
        StateError('uncaught async'),
        StackTrace.current,
      );
      await Future<void>.delayed(Duration.zero);
      expect(handled, isTrue);
      expect(previousPlatformCalled, isTrue);
      expect(crashlytics.recordedErrors, hasLength(1));
      expect(crashlytics.recordedErrors.single.$3, isTrue);
    });

    test(
      'initialize disables collection for emulator builds and supports toggle',
      () async {
        final crashlytics = _FakeCrashlytics();
        final analytics = _FakeAnalytics();
        final performance = _FakePerformance();

        final service = FirebaseTelemetryService(
          config: AppConfig.fromEnvironment(AppFlavor.dev, useEmulator: true),
          crashlytics: crashlytics,
          analytics: analytics,
          performance: performance,
          packageInfoLoader: () async => _fakePackageInfo(),
          isDebugMode: false,
        );

        await service.initialize();
        expect(crashlytics.collectionEnabledCalls, [false]);
        expect(analytics.collectionEnabledCalls, [false]);
        expect(performance.collectionEnabledCalls, [false]);

        await service.setCollectionEnabled(true);
        expect(crashlytics.collectionEnabledCalls, [false, true]);
        expect(analytics.collectionEnabledCalls, [false, true]);
        expect(performance.collectionEnabledCalls, [false, true]);
      },
    );

    test(
      'triggerTestCrash throws UnsupportedError on prod and crashes on dev',
      () {
        final prodCrashlytics = _FakeCrashlytics();
        final prodService = FirebaseTelemetryService(
          config: AppConfig.fromEnvironment(AppFlavor.prod),
          crashlytics: prodCrashlytics,
          analytics: _FakeAnalytics(),
          performance: _FakePerformance(),
        );
        expect(prodService.triggerTestCrash, throwsUnsupportedError);
        expect(prodCrashlytics.crashCount, 0);

        final devCrashlytics = _FakeCrashlytics();
        FirebaseTelemetryService(
          config: AppConfig.fromEnvironment(AppFlavor.dev),
          crashlytics: devCrashlytics,
          analytics: _FakeAnalytics(),
          performance: _FakePerformance(),
        ).triggerTestCrash();
        expect(devCrashlytics.crashCount, 1);
      },
    );

    test(
      'logs sanitized allowlisted parameters for all four core events',
      () async {
        final analytics = _FakeAnalytics();
        final service = FirebaseTelemetryService(
          config: AppConfig.fromEnvironment(AppFlavor.dev),
          crashlytics: _FakeCrashlytics(),
          analytics: analytics,
          performance: _FakePerformance(),
        );

        await service.logShiftOpened(
          branchId: '01JBRANCH01',
          openingFloatPiastres: 50000,
        );
        await service.logInvoiceCreated(
          paymentMethod: 'cash',
          lineCount: 2,
          totalPiastres: 3500,
          isOffline: true,
        );
        await service.logReceiptPrinted(
          documentType: 'sale',
          attemptCount: 1,
          durationMs: 420,
        );
        await service.logPrintFailed(
          documentType: 'sale',
          errorCode: 'PAPER_OUT',
          attemptCount: 2,
        );

        expect(analytics.events, hasLength(4));
        expect(analytics.events[0].$1, AnalyticsEvents.shiftOpened);
        expect(analytics.events[0].$2, <String, Object>{
          'branch_id': '01JBRANCH01',
          'opening_float_piastres': 50000,
          'flavor': 'dev',
        });
        expect(analytics.events[1].$1, AnalyticsEvents.invoiceCreated);
        expect(analytics.events[1].$2, <String, Object>{
          'payment_method': 'cash',
          'line_count': 2,
          'total_piastres': 3500,
          'is_offline': 1,
          'flavor': 'dev',
        });
        expect(analytics.events[2].$1, AnalyticsEvents.receiptPrinted);
        expect(analytics.events[2].$2, <String, Object>{
          'document_type': 'sale',
          'attempt_count': 1,
          'duration_ms': 420,
          'flavor': 'dev',
        });
        expect(analytics.events[3].$1, AnalyticsEvents.printFailed);
        expect(analytics.events[3].$2, <String, Object>{
          'document_type': 'sale',
          'error_code': 'PAPER_OUT',
          'attempt_count': 2,
          'flavor': 'dev',
        });
      },
    );

    test('trace starts and stops cleanly even when action throws', () async {
      final performance = _FakePerformance();
      final service = FirebaseTelemetryService(
        config: AppConfig.fromEnvironment(AppFlavor.dev),
        crashlytics: _FakeCrashlytics(),
        analytics: _FakeAnalytics(),
        performance: performance,
      );

      await expectLater(
        () => service.traceInvoiceSave<void>(
          () async => throw StateError('db rollback'),
          lineCount: 4,
        ),
        throwsStateError,
      );

      expect(performance.traces, hasLength(1));
      final trace = performance.traces.single;
      expect(trace.name, PerformanceTraces.invoiceSave);
      expect(trace.lifecycle, ['start', 'stop']);
      expect(trace.metrics['line_count'], 4);
      expect(trace.attributes['flavor'], 'dev');
    });

    test(
      'trace SDK failures in start() or stop() never fail the action',
      () async {
        final perfFailStop = _FakePerformance(throwOnStop: true);
        final serviceFailStop = FirebaseTelemetryService(
          config: AppConfig.fromEnvironment(AppFlavor.dev),
          crashlytics: _FakeCrashlytics(),
          analytics: _FakeAnalytics(),
          performance: perfFailStop,
        );

        final result1 = await serviceFailStop.traceInvoiceSave(
          () async => 'committed-sale-1',
          lineCount: 2,
        );
        expect(result1, 'committed-sale-1');
        expect(perfFailStop.traces.single.lifecycle, ['start', 'stop']);

        final perfFailStart = _FakePerformance(throwOnStart: true);
        final serviceFailStart = FirebaseTelemetryService(
          config: AppConfig.fromEnvironment(AppFlavor.dev),
          crashlytics: _FakeCrashlytics(),
          analytics: _FakeAnalytics(),
          performance: perfFailStart,
        );

        final result2 = await serviceFailStart.traceInvoiceSave(
          () async => 'committed-sale-2',
          lineCount: 1,
        );
        expect(result2, 'committed-sale-2');
        expect(perfFailStart.traces.single.lifecycle, ['start']);
      },
    );

    test('Crashlytics collection is off by default in debug/tests and enabled in release per flavor', () async {
      for (final flavor in AppFlavor.values) {
        // Debug build (default in local runs & tests): collection OFF.
        final debugCrashlytics = _FakeCrashlytics();
        final debugAnalytics = _FakeAnalytics();
        final debugPerf = _FakePerformance();
        // Pin debug mode explicitly instead of relying on test-runner mode.
        final explicitDebugMode = bool.parse('true');
        final debugService = FirebaseTelemetryService(
          config: AppConfig.fromEnvironment(flavor, useEmulator: false),
          crashlytics: debugCrashlytics,
          analytics: debugAnalytics,
          performance: debugPerf,
          packageInfoLoader: () async => _fakePackageInfo(),
          isDebugMode: explicitDebugMode,
          forceTelemetry: false,
        );
        await debugService.initialize();
        expect(debugCrashlytics.collectionEnabledCalls, [false]);
        expect(debugAnalytics.collectionEnabledCalls, [false]);
        expect(debugPerf.collectionEnabledCalls, [false]);

        // Release build (non-emulator): collection ON for both dev and prod.
        final releaseCrashlytics = _FakeCrashlytics();
        final releaseAnalytics = _FakeAnalytics();
        final releasePerf = _FakePerformance();
        final releaseService = FirebaseTelemetryService(
          config: AppConfig.fromEnvironment(flavor, useEmulator: false),
          crashlytics: releaseCrashlytics,
          analytics: releaseAnalytics,
          performance: releasePerf,
          packageInfoLoader: () async => _fakePackageInfo(),
          isDebugMode: false,
        );
        await releaseService.initialize();
        expect(releaseCrashlytics.collectionEnabledCalls, [true]);
        expect(releaseAnalytics.collectionEnabledCalls, [true]);
        expect(releasePerf.collectionEnabledCalls, [true]);

        // Every custom key emitted at init is strictly allowlisted & PII-free.
        assertCrashlyticsKeysPiiFree(releaseCrashlytics.customKeys);
      }
    });

    test('production FirebaseTelemetryService emits only allowlisted PII-free '
        'events and Crashlytics keys', () async {
      final crashlytics = _FakeCrashlytics();
      final analytics = _FakeAnalytics();
      final performance = _FakePerformance();
      final service = FirebaseTelemetryService(
        config: AppConfig.fromEnvironment(AppFlavor.prod, useEmulator: false),
        crashlytics: crashlytics,
        analytics: analytics,
        performance: performance,
        packageInfoLoader: () async => _fakePackageInfo(),
        isDebugMode: false,
      );

      await service.initialize(deviceId: '01J0000000DEV1CE0000000001');
      await service.setDeviceContext(
        deviceId: '01J0000000DEV1CE0000000001',
        companyId: '01J0000000C0MPANYA00000001',
        branchId: '01J0000000BRANCH0000000001',
      );
      await service.logShiftOpened(
        branchId: '01J0000000BRANCH0000000001',
        openingFloatPiastres: 50000,
      );
      await service.logInvoiceCreated(
        paymentMethod: 'cash',
        lineCount: 2,
        totalPiastres: 4500,
        isOffline: true,
      );
      await service.logReceiptPrinted(
        documentType: 'sale',
        attemptCount: 1,
        durationMs: 320,
      );
      await service.logPrintFailed(
        documentType: 'sale',
        errorCode: 'PAPER_OUT',
        attemptCount: 2,
      );

      expect(
        crashlytics.customKeys.keys,
        containsAll(<String>[
          'flavor',
          'app_version',
          'app_build',
          'device_id',
          'company_id',
          'branch_id',
        ]),
      );
      assertCrashlyticsKeysPiiFree(crashlytics.customKeys);

      expect(analytics.events, hasLength(4));
      for (final (eventName, params) in analytics.events) {
        assertTelemetryEventPiiFree(
          eventName,
          params ?? const <String, Object>{},
        );
      }
    });

    test('setDeviceContext writes only allowlisted Crashlytics keys and '
        'opaque deviceId user identifier', () async {
      final crashlytics = _FakeCrashlytics();
      final analytics = _FakeAnalytics();
      final service = FirebaseTelemetryService(
        config: AppConfig.fromEnvironment(AppFlavor.prod),
        crashlytics: crashlytics,
        analytics: analytics,
        performance: _FakePerformance(),
      );

      await service.setDeviceContext(
        deviceId: '01J0000000DEV1CE0000000001',
        companyId: '01J0000000C0MPANYA00000001',
        branchId: '01J0000000BRANCH0000000001',
      );

      expect(crashlytics.userIds, ['01J0000000DEV1CE0000000001']);
      expect(crashlytics.customKeys, <String, Object>{
        'device_id': '01J0000000DEV1CE0000000001',
        'company_id': '01J0000000C0MPANYA00000001',
        'branch_id': '01J0000000BRANCH0000000001',
      });
      assertCrashlyticsKeysPiiFree(crashlytics.customKeys);
      // Analytics events stay strictly allowlisted and PII-free.
      await service.logInvoiceCreated(
        paymentMethod: 'card',
        lineCount: 1,
        totalPiastres: 1000,
        isOffline: false,
      );
      final (eventName, params) = analytics.events.single;
      assertTelemetryEventPiiFree(
        eventName,
        params ?? const <String, Object>{},
      );
    });
  });
}
