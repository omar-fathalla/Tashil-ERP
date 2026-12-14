import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Canonical JSON & SHA-256 hashing (`hash_v1`, sync-strategy §2.3 & §10.6).
///
/// Mirrors `functions/src/core/canonicalJson.ts` and `hash.ts` byte-for-byte
/// and is verified against `shared/test-vectors/canonical-json.json`.
const String hashVersion = 'hash_v1';

const Set<String> serverOnlyFields = <String>{'serverReceivedAt', 'flags'};

/// Serializes [value] into canonical JSON (`hash_v1`):
/// - Object keys sorted lexicographically by UTF-16 code unit
///   (`String.compareTo`).
/// - Top-level server-added fields (`serverReceivedAt`, `flags`) omitted.
/// - Integers only (non-integer `double` values rejected).
/// - [DateTime] values formatted as ISO-8601 UTC with milliseconds (`...Z`).
/// - Compact JSON with zero insignificant whitespace.
String canonicalJson(Object? value) => _serialize(value, isTopLevel: true);

String _serialize(Object? value, {required bool isTopLevel}) {
  if (value == null) return 'null';
  if (value is bool) return value ? 'true' : 'false';
  if (value is int) return value.toString();
  if (value is double) {
    if (!value.isFinite || value != value.truncateToDouble()) {
      throw ArgumentError.value(
        value,
        'value',
        'canonicalJson allows integers only',
      );
    }
    return value == 0 ? '0' : value.toInt().toString();
  }
  if (value is String) return jsonEncode(value);
  if (value is DateTime) {
    final utc = value.toUtc();
    final y = utc.year.toString().padLeft(4, '0');
    final m = utc.month.toString().padLeft(2, '0');
    final d = utc.day.toString().padLeft(2, '0');
    final hh = utc.hour.toString().padLeft(2, '0');
    final mm = utc.minute.toString().padLeft(2, '0');
    final ss = utc.second.toString().padLeft(2, '0');
    final ms = utc.millisecond.toString().padLeft(3, '0');
    return jsonEncode('$y-$m-${d}T$hh:$mm:$ss.${ms}Z');
  }
  if (value is List<Object?>) {
    final items = value.map((e) => _serialize(e, isTopLevel: false)).join(',');
    return '[$items]';
  }
  if (value is Map<Object?, Object?>) {
    final keys = <String>[];
    for (final k in value.keys) {
      if (k is! String) {
        throw ArgumentError('canonicalJson map keys must be strings, got $k');
      }
      if (isTopLevel && serverOnlyFields.contains(k)) continue;
      keys.add(k);
    }
    keys.sort();
    final pairs = keys
        .map(
          (k) => '${jsonEncode(k)}:${_serialize(value[k], isTopLevel: false)}',
        )
        .join(',');
    return '{$pairs}';
  }

  throw ArgumentError(
    'Unsupported type in canonicalJson: ${value.runtimeType}',
  );
}

/// Computes lowercase hex SHA-256 of UTF-8 [text].
String sha256Hex(String text) => sha256.convert(utf8.encode(text)).toString();

/// Computes the `hash_v1` payload hash for an immutable sync document.
String computePayloadHash(Object? payload) => sha256Hex(canonicalJson(payload));
