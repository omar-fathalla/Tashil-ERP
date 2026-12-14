import 'dart:async' show unawaited;

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_performance/firebase_performance.dart';
import 'package:flutter/foundation.dart'
    show
        FlutterError,
        FlutterErrorDetails,
        PlatformDispatcher,
        debugPrint,
        kDebugMode;
import 'package:package_info_plus/package_info_plus.dart';

import 'package:tashil_erp/core/config/app_flavor.dart';
import 'package:tashil_erp/core/telemetry/telemetry_service.dart';

/// Determines whether Firebase telemetry collection should be enabled at
/// startup.
///
/// - Local Emulator Suite runs (`useEmulator == true`) NEVER collect telemetry.
/// - Non-debug (`profile`/`release`) builds enable collection by default (subject
///   to merchant consent via [TelemetryService.setCollectionEnabled]).
/// - Debug builds disable collection by default unless explicitly opted in via
///   `--dart-define=TELEMETRY=true` (for verifying Crashlytics on
///   `tashil-erp-dev`).
bool shouldEnableTelemetry(
  AppConfig config, {
  bool isDebugMode = kDebugMode,
  bool? forceTelemetry,
}) {
  if (config.useEmulator) return false;
  final forced = forceTelemetry ?? const bool.fromEnvironment('TELEMETRY');
  return !isDebugMode || forced;
}

/// Production/dev [TelemetryService] backed by Firebase Crashlytics, Analytics,
/// and Performance Monitoring.
///
/// Offline behavior: all three Firebase SDKs queue crash reports, analytics
/// events, and performance traces locally on disk and upload them automatically
/// once network connectivity returns. Native auto-collection starts disabled in
/// `AndroidManifest.xml` and is enabled at runtime only when
/// [shouldEnableTelemetry] returns `true`.
class FirebaseTelemetryService implements TelemetryService {
  new({
    required this.config,
    FirebaseCrashlytics? crashlytics,
    FirebaseAnalytics? analytics,
    FirebasePerformance? performance,
    Future<PackageInfo?> Function()? packageInfoLoader,
    this.isDebugMode = kDebugMode,
    this.forceTelemetry,
  }) : _crashlytics = crashlytics ?? FirebaseCrashlytics.instance,
       _analytics = analytics ?? FirebaseAnalytics.instance,
       _performance = performance ?? FirebasePerformance.instance,
       _packageInfoLoader = packageInfoLoader ?? _defaultPackageInfoLoader;

  final AppConfig config;
  final FirebaseCrashlytics _crashlytics;
  final FirebaseAnalytics _analytics;
  final FirebasePerformance _performance;
  final Future<PackageInfo?> Function() _packageInfoLoader;
  final bool isDebugMode;
  final bool? forceTelemetry;

  static Future<PackageInfo?> _defaultPackageInfoLoader() async {
    try {
      return await PackageInfo.fromPlatform();
    } on Object catch (_) {
      return null;
    }
  }

  /// Configures collection flags, attaches app version + device context keys,
  /// and installs chained Flutter / platform uncaught error handlers.
  Future<void> initialize({String deviceId = 'unassigned'}) async {
    final collectionEnabled = shouldEnableTelemetry(
      config,
      isDebugMode: isDebugMode,
      forceTelemetry: forceTelemetry,
    );
    await setCollectionEnabled(collectionEnabled);

    final packageInfo = await _safePackageInfo();
    final appVersion = packageInfo == null
        ? 'unknown'
        : '${packageInfo.version}+${packageInfo.buildNumber}';

    await _runSafe('setCustomKey(flavor)', () async {
      await _crashlytics.setCustomKey('flavor', config.flavor.name);
      await _crashlytics.setCustomKey('app_version', appVersion);
      await _crashlytics.setCustomKey(
        'app_build',
        packageInfo?.buildNumber ?? '0',
      );
      await _crashlytics.setCustomKey('device_id', deviceId);
    });
    await _runSafe(
      'setUserProperty(flavor)',
      () =>
          _analytics.setUserProperty(name: 'flavor', value: config.flavor.name),
    );

    final previousFlutterError = FlutterError.onError;
    FlutterError.onError = (details) {
      if (previousFlutterError != null) {
        previousFlutterError(details);
      } else {
        FlutterError.presentError(details);
      }
      unawaited(recordFlutterError(details));
    };

    final previousPlatformError = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (error, stack) {
      unawaited(recordError(error, stack, fatal: true));
      if (previousPlatformError != null) {
        return previousPlatformError(error, stack);
      }
      return true;
    };
  }

  @override
  Future<void> setCollectionEnabled(bool enabled) async {
    await _runSafe(
      'setCrashlyticsCollectionEnabled',
      () => _crashlytics.setCrashlyticsCollectionEnabled(enabled),
    );
    await _runSafe(
      'setAnalyticsCollectionEnabled',
      () => _analytics.setAnalyticsCollectionEnabled(enabled),
    );
    await _runSafe(
      'setPerformanceCollectionEnabled',
      () => _performance.setPerformanceCollectionEnabled(enabled),
    );
  }

  @override
  void triggerTestCrash() {
    if (config.isProd) {
      throw UnsupportedError('Test crashes are disabled in prod builds.');
    }
    _crashlytics.crash();
  }

  Future<PackageInfo?> _safePackageInfo() async {
    try {
      return await _packageInfoLoader();
    } on Object catch (_) {
      return null;
    }
  }

  Future<void> _runSafe(String label, Future<void> Function() op) async {
    try {
      await op();
    } on Object catch (error) {
      debugPrint('Telemetry ignored failure in $label: $error');
    }
  }

  @override
  Future<void> setDeviceContext({
    required String deviceId,
    String? companyId,
    String? branchId,
  }) => _runSafe('setDeviceContext', () async {
    await _crashlytics.setCustomKey('device_id', deviceId);
    // Opaque device ULID only — never pass staff phone numbers or emails.
    await _crashlytics.setUserIdentifier(deviceId);
    if (companyId != null && companyId.isNotEmpty) {
      await _crashlytics.setCustomKey('company_id', companyId);
    }
    if (branchId != null && branchId.isNotEmpty) {
      await _crashlytics.setCustomKey('branch_id', branchId);
    }
  });

  @override
  Future<void> recordFlutterError(
    FlutterErrorDetails details, {
    bool fatal = false,
  }) => _runSafe('recordFlutterError', () {
    if (fatal) {
      return _crashlytics.recordFlutterFatalError(details);
    }
    return _crashlytics.recordFlutterError(details);
  });

  @override
  Future<void> recordError(
    Object error,
    StackTrace stackTrace, {
    String? reason,
    bool fatal = false,
  }) => _runSafe(
    'recordError',
    () => _crashlytics.recordError(
      error,
      stackTrace,
      reason: reason,
      fatal: fatal,
    ),
  );

  @override
  Future<void> logBreadcrumb(String message) =>
      _runSafe('logBreadcrumb', () => _crashlytics.log(message));

  @override
  Future<void> logShiftOpened({
    required String branchId,
    required int openingFloatPiastres,
  }) => _logEvent(AnalyticsEvents.shiftOpened, <String, Object?>{
    'branch_id': branchId,
    'opening_float_piastres': openingFloatPiastres,
    'flavor': config.flavor.name,
  });

  @override
  Future<void> logInvoiceCreated({
    required String paymentMethod,
    required int lineCount,
    required int totalPiastres,
    required bool isOffline,
  }) => _logEvent(AnalyticsEvents.invoiceCreated, <String, Object?>{
    'payment_method': paymentMethod,
    'line_count': lineCount,
    'total_piastres': totalPiastres,
    'is_offline': isOffline,
    'flavor': config.flavor.name,
  });

  @override
  Future<void> logReceiptPrinted({
    required String documentType,
    required int attemptCount,
    required int durationMs,
  }) => _logEvent(AnalyticsEvents.receiptPrinted, <String, Object?>{
    'document_type': documentType,
    'attempt_count': attemptCount,
    'duration_ms': durationMs,
    'flavor': config.flavor.name,
  });

  @override
  Future<void> logPrintFailed({
    required String documentType,
    required String errorCode,
    required int attemptCount,
  }) => _logEvent(AnalyticsEvents.printFailed, <String, Object?>{
    'document_type': documentType,
    'error_code': errorCode,
    'attempt_count': attemptCount,
    'flavor': config.flavor.name,
  });

  Future<void> _logEvent(String name, Map<String, Object?> rawParams) =>
      _runSafe(
        'logEvent($name)',
        () => _analytics.logEvent(
          name: name,
          parameters: sanitizeAnalyticsParams(name, rawParams),
        ),
      );

  @override
  Future<T> trace<T>(
    String name,
    Future<T> Function() action, {
    Map<String, String> attributes = const {},
    Map<String, int> metrics = const {},
  }) async {
    Trace? perfTrace;
    var started = false;
    try {
      perfTrace = _performance.newTrace(name);
      await perfTrace.start();
      started = true;
      for (final entry in attributes.entries) {
        perfTrace.putAttribute(entry.key, entry.value);
      }
      for (final entry in metrics.entries) {
        perfTrace.setMetric(entry.key, entry.value);
      }
    } on Object catch (error) {
      debugPrint('Telemetry ignored trace start failure ($name): $error');
    }

    try {
      return await action();
    } finally {
      if (perfTrace != null && started) {
        try {
          await perfTrace.stop();
        } on Object catch (error) {
          debugPrint('Telemetry ignored trace stop failure ($name): $error');
        }
      }
    }
  }

  @override
  Future<T> traceInvoiceSave<T>(
    Future<T> Function() action, {
    required int lineCount,
    bool isOffline = true,
  }) => trace(
    PerformanceTraces.invoiceSave,
    action,
    attributes: <String, String>{
      'flavor': config.flavor.name,
      'is_offline': isOffline ? '1' : '0',
    },
    metrics: <String, int>{'line_count': lineCount},
  );

  @override
  Future<void> recordBootstrapInit({
    required int durationMs,
    required String flavor,
  }) => _runSafe('recordBootstrapInit', () async {
    final perfTrace = _performance.newTrace(PerformanceTraces.bootstrapInit);
    await perfTrace.start();
    try {
      perfTrace
        ..putAttribute('flavor', flavor)
        ..setMetric('bootstrap_duration_ms', durationMs);
    } finally {
      await perfTrace.stop();
    }
  });
}
