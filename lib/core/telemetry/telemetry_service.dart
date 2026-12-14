import 'package:flutter/foundation.dart' show FlutterErrorDetails;

/// Canonical GA4 / Firebase Analytics event names for core POS workflows.
///
/// None of these events may include customer PII (names, phones, emails,
/// addresses, tax IDs, or free-form notes).
abstract final class AnalyticsEvents {
  static const String shiftOpened = 'shift_opened';
  static const String invoiceCreated = 'invoice_created';
  static const String receiptPrinted = 'receipt_printed';
  static const String printFailed = 'print_failed';
}

/// Canonical Firebase Performance Monitoring trace names.
///
/// Cold-start latency is captured automatically by Firebase Performance's
/// native `_app_start` trace; [bootstrapInit] measures Dart/Firebase bootstrap.
abstract final class PerformanceTraces {
  static const String bootstrapInit = 'bootstrap_init';
  static const String invoiceSave = 'invoice_save';
}

/// Strict per-event parameter allowlist.
///
/// Any key not explicitly listed for an event is dropped before leaving the
/// device, structurally preventing customer or staff PII leakage regardless of
/// key casing or naming variations.
const Map<String, Set<String>> allowedAnalyticsParamsByEvent =
    <String, Set<String>>{
      AnalyticsEvents.shiftOpened: <String>{
        'branch_id',
        'opening_float_piastres',
        'flavor',
      },
      AnalyticsEvents.invoiceCreated: <String>{
        'payment_method',
        'line_count',
        'total_piastres',
        'is_offline',
        'flavor',
      },
      AnalyticsEvents.receiptPrinted: <String>{
        'document_type',
        'attempt_count',
        'duration_ms',
        'flavor',
      },
      AnalyticsEvents.printFailed: <String>{
        'document_type',
        'error_code',
        'attempt_count',
        'flavor',
      },
    };

/// Explicit allowlist of Crashlytics custom keys permitted on the device.
///
/// Only build metadata and opaque tenant/device ULIDs are allowed — never
/// customer or staff names, emails, phones, addresses, or tax IDs.
const Set<String> allowedCrashlyticsCustomKeys = <String>{
  'flavor',
  'app_version',
  'app_build',
  'device_id',
  'company_id',
  'branch_id',
};

/// Maximum length for GA4 string parameter values.
const int _maxAnalyticsStringLength = 100;

/// Sanitizes [raw] parameters for [eventName] before sending to Firebase
/// Analytics:
/// - Keeps ONLY keys in [allowedAnalyticsParamsByEvent] for [eventName].
/// - Converts `bool` to `1` / `0` (GA4 Dart API accepts only `String` or `num`).
/// - Truncates strings to 100 characters and drops unsupported/null/empty values.
Map<String, Object> sanitizeAnalyticsParams(
  String eventName,
  Map<String, Object?> raw,
) {
  final allowedKeys = allowedAnalyticsParamsByEvent[eventName];
  if (allowedKeys == null || allowedKeys.isEmpty) {
    return const <String, Object>{};
  }

  final clean = <String, Object>{};
  for (final entry in raw.entries) {
    final key = entry.key.trim().toLowerCase();
    if (!allowedKeys.contains(key)) {
      continue;
    }
    final value = entry.value;
    if (value == null) continue;
    if (value is num) {
      clean[key] = value;
    } else if (value is bool) {
      clean[key] = value ? 1 : 0;
    } else if (value is String) {
      final trimmed = value.trim();
      if (trimmed.isEmpty) continue;
      clean[key] = trimmed.length > _maxAnalyticsStringLength
          ? trimmed.substring(0, _maxAnalyticsStringLength)
          : trimmed;
    }
  }
  return clean;
}

/// Unified observability contract covering Crashlytics, Analytics, and
/// Performance Monitoring so domain services and tests never depend directly on
/// Firebase SDK singletons.
abstract interface class TelemetryService {
  /// Toggles Crashlytics, Analytics, and Performance collection at runtime
  /// (supports merchant consent / Settings toggle).
  Future<void> setCollectionEnabled(bool enabled);

  /// Updates Crashlytics custom keys with opaque device/tenant ULIDs once
  /// activated. Never pass customer or staff PII (phone/email/name).
  Future<void> setDeviceContext({
    required String deviceId,
    String? companyId,
    String? branchId,
  });

  /// Records a Flutter framework error (non-fatal by default so widget/layout
  /// errors do not distort crash-free session rates).
  Future<void> recordFlutterError(
    FlutterErrorDetails details, {
    bool fatal = false,
  });

  /// Records an asynchronous / platform error.
  Future<void> recordError(
    Object error,
    StackTrace stackTrace, {
    String? reason,
    bool fatal = false,
  });

  /// Logs a breadcrumb message attached to subsequent Crashlytics reports.
  Future<void> logBreadcrumb(String message);

  /// Deliberately crashes the process in `dev` builds to verify Crashlytics
  /// end-to-end delivery. Must throw [UnsupportedError] in `prod` builds.
  void triggerTestCrash();

  /// Logs a shift-open business event (no PII).
  Future<void> logShiftOpened({
    required String branchId,
    required int openingFloatPiastres,
  });

  /// Logs a committed invoice event (no customer PII).
  Future<void> logInvoiceCreated({
    required String paymentMethod,
    required int lineCount,
    required int totalPiastres,
    required bool isOffline,
  });

  /// Logs a successful 58mm thermal receipt print.
  Future<void> logReceiptPrinted({
    required String documentType,
    required int attemptCount,
    required int durationMs,
  });

  /// Logs a receipt print failure with a non-PII machine error code.
  Future<void> logPrintFailed({
    required String documentType,
    required String errorCode,
    required int attemptCount,
  });

  /// Traces an arbitrary named operation with optional attributes and metrics.
  ///
  /// Telemetry errors during trace setup/teardown must never fail [action].
  Future<T> trace<T>(
    String name,
    Future<T> Function() action, {
    Map<String, String> attributes = const {},
    Map<String, int> metrics = const {},
  });

  /// Traces saving an invoice in local SQLite (`invoice_save`).
  Future<T> traceInvoiceSave<T>(
    Future<T> Function() action, {
    required int lineCount,
    bool isOffline = true,
  });

  /// Records Flutter/Firebase bootstrap initialization duration (`bootstrap_init`).
  Future<void> recordBootstrapInit({
    required int durationMs,
    required String flavor,
  });
}

/// Safe no-op implementation used in unit tests and as a fallback if telemetry
/// initialization fails at boot.
class NoopTelemetryService implements TelemetryService {
  const NoopTelemetryService();

  @override
  Future<void> setCollectionEnabled(bool enabled) async {}

  @override
  Future<void> setDeviceContext({
    required String deviceId,
    String? companyId,
    String? branchId,
  }) async {}

  @override
  Future<void> recordFlutterError(
    FlutterErrorDetails details, {
    bool fatal = false,
  }) async {}

  @override
  Future<void> recordError(
    Object error,
    StackTrace stackTrace, {
    String? reason,
    bool fatal = false,
  }) async {}

  @override
  Future<void> logBreadcrumb(String message) async {}

  @override
  void triggerTestCrash() {}

  @override
  Future<void> logShiftOpened({
    required String branchId,
    required int openingFloatPiastres,
  }) async {}

  @override
  Future<void> logInvoiceCreated({
    required String paymentMethod,
    required int lineCount,
    required int totalPiastres,
    required bool isOffline,
  }) async {}

  @override
  Future<void> logReceiptPrinted({
    required String documentType,
    required int attemptCount,
    required int durationMs,
  }) async {}

  @override
  Future<void> logPrintFailed({
    required String documentType,
    required String errorCode,
    required int attemptCount,
  }) async {}

  @override
  Future<T> trace<T>(
    String name,
    Future<T> Function() action, {
    Map<String, String> attributes = const {},
    Map<String, int> metrics = const {},
  }) => action();

  @override
  Future<T> traceInvoiceSave<T>(
    Future<T> Function() action, {
    required int lineCount,
    bool isOffline = true,
  }) => action();

  @override
  Future<void> recordBootstrapInit({
    required int durationMs,
    required String flavor,
  }) async {}
}
