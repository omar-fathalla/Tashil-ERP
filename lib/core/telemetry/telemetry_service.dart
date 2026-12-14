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
abstract final class PerformanceTraces {
  static const String appStartup = 'app_startup';
  static const String invoiceSave = 'invoice_save';
}

/// Disallowed parameter keys that could carry customer or staff PII.
const Set<String> _piiBlockedKeys = <String>{
  'name',
  'customer_name',
  'customer_phone',
  'phone',
  'mobile',
  'email',
  'address',
  'tax_id',
  'national_id',
  'pin',
  'password',
  'notes',
  'note',
};

/// Maximum length for GA4 string parameter values.
const int _maxAnalyticsStringLength = 100;

/// Sanitizes [raw] parameters before sending them to Firebase Analytics:
/// - Strips any key matching the PII denylist (case-insensitive).
/// - Converts `bool` to `1` / `0` (GA4 Dart API accepts only `String` or `num`).
/// - Truncates strings to 100 characters and drops unsupported/null values.
Map<String, Object> sanitizeAnalyticsParams(Map<String, Object?> raw) {
  final clean = <String, Object>{};
  for (final entry in raw.entries) {
    final key = entry.key.trim().toLowerCase();
    if (key.isEmpty || _piiBlockedKeys.contains(key)) {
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
  /// Updates Crashlytics custom keys with device identity once activated.
  Future<void> setDeviceContext({
    required String deviceId,
    String? companyId,
    String? branchId,
  });

  /// Records a Flutter framework error (fatal by default for uncaught UI errors).
  Future<void> recordFlutterError(
    FlutterErrorDetails details, {
    bool fatal = true,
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

  /// Records app startup duration once bootstrap completes (`app_startup`).
  Future<void> recordAppStartup({
    required int durationMs,
    required String flavor,
  });
}

/// Safe no-op implementation used in unit tests and before bootstrap.
class NoopTelemetryService implements TelemetryService {
  const NoopTelemetryService();

  @override
  Future<void> setDeviceContext({
    required String deviceId,
    String? companyId,
    String? branchId,
  }) async {}

  @override
  Future<void> recordFlutterError(
    FlutterErrorDetails details, {
    bool fatal = true,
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
  Future<void> recordAppStartup({
    required int durationMs,
    required String flavor,
  }) async {}
}
