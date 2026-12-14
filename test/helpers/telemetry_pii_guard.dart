import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/telemetry/telemetry_service.dart';

final RegExp _emailPattern = RegExp(
  r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}',
);

/// Anchored whole-token phone patterns so opaque ULIDs containing `00` runs
/// (e.g. `01J0000000BRANCH0000000001`) are never misclassified as phone
/// numbers.
final RegExp _phonePattern = RegExp(
  r'(?<![A-Za-z0-9])(?:\+|00)?(?:20)?0?1[0125]\d{8}(?![A-Za-z0-9])'
  r'|(?<![A-Za-z0-9])(?:\+|00)\d{8,15}(?![A-Za-z0-9])'
  r'|(?<![A-Za-z0-9])\d{3}[-.\s]\d{3}[-.\s]\d{4}(?![A-Za-z0-9])',
);

/// Strict Crockford Base32 ULID pattern (26 chars, excludes I, L, O, U).
final RegExp _ulidPattern = RegExp(r'^[0-9A-HJKMNP-TV-Z]{26}$');

/// Only opaque tokens (ULIDs, snake_case enum labels, uppercase error codes,
/// semver+build strings) are allowed in telemetry string values — never
/// free-text
/// names or sentences containing whitespace or Arabic prose.
final RegExp _safeOpaqueTokenPattern = RegExp(r'^[A-Za-z0-9_.+-]+$');

void _assertPiiFreeValue(String key, String label, Object value) {
  if (value is num) return;
  final text = value.toString();
  expect(
    _emailPattern.hasMatch(text),
    isFalse,
    reason: 'Telemetry "$label" contains an email pattern: "$text"',
  );
  expect(
    _safeOpaqueTokenPattern.hasMatch(text),
    isTrue,
    reason:
        'Telemetry "$label" contains free-text / potential customer name: "$text"',
  );
  if (key.endsWith('_id') && _ulidPattern.hasMatch(text)) {
    return;
  }
  expect(
    _phonePattern.hasMatch(text),
    isFalse,
    reason: 'Telemetry "$label" contains a phone-number pattern: "$text"',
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
    _assertPiiFreeValue(entry.key, '$eventName.${entry.key}', entry.value);
  }
}

/// Asserts that every Crashlytics custom key is in
/// [allowedCrashlyticsCustomKeys]
/// and carries no PII patterns.
void assertCrashlyticsKeysPiiFree(Map<String, Object> keys) {
  for (final entry in keys.entries) {
    expect(
      allowedCrashlyticsCustomKeys,
      contains(entry.key),
      reason:
          'Crashlytics key "${entry.key}" is not in '
          'allowedCrashlyticsCustomKeys',
    );
    _assertPiiFreeValue(entry.key, 'crashlytics.${entry.key}', entry.value);
  }
}
