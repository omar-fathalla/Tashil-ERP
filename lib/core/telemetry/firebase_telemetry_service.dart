import 'dart:async' show unawaited;

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_performance/firebase_performance.dart';
import 'package:flutter/foundation.dart'
    show FlutterError, FlutterErrorDetails, PlatformDispatcher;
import 'package:package_info_plus/package_info_plus.dart';

import '../config/app_flavor.dart';
import 'telemetry_service.dart';

/// Production/dev [TelemetryService] backed by Firebase Crashlytics, Analytics,
/// and Performance Monitoring.
///
/// Offline behavior: all three Firebase SDKs queue crash reports, analytics
/// events, and performance traces locally on disk and upload them automatically
/// once network connectivity returns.
class FirebaseTelemetryService implements TelemetryService {
  FirebaseTelemetryService({
    required this.config,
    FirebaseCrashlytics? crashlytics,
    FirebaseAnalytics? analytics,
    FirebasePerformance? performance,
  }) : _crashlytics = crashlytics ?? FirebaseCrashlytics.instance,
       _analytics = analytics ?? FirebaseAnalytics.instance,
       _performance = performance ?? FirebasePerformance.instance;

  final AppConfig config;
  final FirebaseCrashlytics _crashlytics;
  final FirebaseAnalytics _analytics;
  final FirebasePerformance _performance;

  /// Configures collection flags, attaches app version + device context keys,
  /// and binds global Flutter / platform uncaught error handlers.
  Future<void> initialize({String deviceId = 'unassigned'}) async {
    // Keep external telemetry off during local Emulator Suite runs so dev tests
    // do not pollute Firebase Console dashboards; enabled for real dev/prod builds.
    final collectionEnabled = !config.useEmulator;
    await _crashlytics.setCrashlyticsCollectionEnabled(collectionEnabled);
    await _analytics.setAnalyticsCollectionEnabled(collectionEnabled);
    await _performance.setPerformanceCollectionEnabled(collectionEnabled);

    final packageInfo = await _safePackageInfo();
    final appVersion = packageInfo == null
        ? 'unknown'
        : '${packageInfo.version}+${packageInfo.buildNumber}';

    await _crashlytics.setCustomKey('flavor', config.flavor.name);
    await _crashlytics.setCustomKey('app_version', appVersion);
    await _crashlytics.setCustomKey(
      'app_build',
      packageInfo?.buildNumber ?? '0',
    );
    await _crashlytics.setCustomKey('device_id', deviceId);
    await _analytics.setUserProperty(name: 'flavor', value: config.flavor.name);

    FlutterError.onError = (FlutterErrorDetails details) {
      FlutterError.presentError(details);
      unawaited(recordFlutterError(details, fatal: true));
    };

    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      unawaited(recordError(error, stack, fatal: true));
      return true;
    };
  }

  /// Deliberately crashes the process in `dev` builds so the owner can verify
  /// end-to-end Crashlytics delivery in `tashil-erp-dev`.
  ///
  /// Throws [UnsupportedError] in `prod` builds as a safety guardrail.
  void triggerTestCrash() {
    if (config.isProd) {
      throw UnsupportedError('Test crashes are disabled in prod builds.');
    }
    _crashlytics.crash();
  }

  Future<PackageInfo?> _safePackageInfo() async {
    try {
      return await PackageInfo.fromPlatform();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> setDeviceContext({
    required String deviceId,
    String? companyId,
    String? branchId,
  }) async {
    await _crashlytics.setCustomKey('device_id', deviceId);
    await _crashlytics.setUserIdentifier(deviceId);
    if (companyId != null && companyId.isNotEmpty) {
      await _crashlytics.setCustomKey('company_id', companyId);
    }
    if (branchId != null && branchId.isNotEmpty) {
      await _crashlytics.setCustomKey('branch_id', branchId);
    }
  }

  @override
  Future<void> recordFlutterError(
    FlutterErrorDetails details, {
    bool fatal = true,
  }) {
    if (fatal) {
      return _crashlytics.recordFlutterFatalError(details);
    }
    return _crashlytics.recordFlutterError(details);
  }

  @override
  Future<void> recordError(
    Object error,
    StackTrace stackTrace, {
    String? reason,
    bool fatal = false,
  }) =>
      _crashlytics.recordError(error, stackTrace, reason: reason, fatal: fatal);

  @override
  Future<void> logBreadcrumb(String message) => _crashlytics.log(message);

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
      _analytics.logEvent(
        name: name,
        parameters: sanitizeAnalyticsParams(rawParams),
      );

  @override
  Future<T> trace<T>(
    String name,
    Future<T> Function() action, {
    Map<String, String> attributes = const {},
    Map<String, int> metrics = const {},
  }) async {
    final perfTrace = _performance.newTrace(name);
    await perfTrace.start();
    try {
      for (final entry in attributes.entries) {
        perfTrace.putAttribute(entry.key, entry.value);
      }
      for (final entry in metrics.entries) {
        perfTrace.setMetric(entry.key, entry.value);
      }
      return await action();
    } finally {
      await perfTrace.stop();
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
  Future<void> recordAppStartup({
    required int durationMs,
    required String flavor,
  }) async {
    final perfTrace = _performance.newTrace(PerformanceTraces.appStartup);
    await perfTrace.start();
    try {
      perfTrace.putAttribute('flavor', flavor);
      perfTrace.setMetric('startup_duration_ms', durationMs);
    } finally {
      await perfTrace.stop();
    }
  }
}
