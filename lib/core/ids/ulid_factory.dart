import 'dart:math';

/// Crockford Base32 alphabet (excludes I, L, O, U).
const String crockfordAlphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

/// Canonical ULID validation regex (core-schema §1.1, sync-strategy §10.3).
final RegExp ulidRegex = RegExp(r'^[0-9A-HJKMNP-TV-Z]{26}$');

const int _maxTimestampMs = 0xFFFFFFFFFFFF; // 2^48 - 1 (281474976710655)

final Map<String, int> _decodeMap = Map<String, int>.unmodifiable({
  for (var i = 0; i < crockfordAlphabet.length; i++) crockfordAlphabet[i]: i,
});

/// Returns `true` when [value] is a valid 26-char Crockford Base32 ULID whose
/// 48-bit timestamp prefix does not overflow (`firstChar <= '7'`).
bool isValidUlid(String value) {
  if (!ulidRegex.hasMatch(value)) return false;
  final first = _decodeMap[value[0]];
  return first != null && first <= 7;
}

/// Extracts the UTC epoch milliseconds encoded in the first 10 chars of [ulid].
int extractUlidTimestampMs(String ulid) {
  if (!isValidUlid(ulid)) {
    throw ArgumentError.value(ulid, 'ulid', 'Invalid ULID');
  }
  var ms = 0;
  for (var i = 0; i < 10; i++) {
    ms = ms * 32 + _decodeMap[ulid[i]]!;
  }
  return ms;
}

/// Encodes [timestampMs] (0..2^48-1) into its 10-char Crockford Base32 prefix.
String encodeUlidTimestamp(int timestampMs) {
  if (timestampMs < 0 || timestampMs > _maxTimestampMs) {
    throw RangeError.range(timestampMs, 0, _maxTimestampMs, 'timestampMs');
  }
  final chars = List<String>.filled(10, '0');
  var value = timestampMs;
  for (var i = 9; i >= 0; i--) {
    chars[i] = crockfordAlphabet[value % 32];
    value ~/= 32;
  }
  return chars.join();
}

/// Monotonic ULID generator (core-schema §1.1, sync-strategy §10.6).
///
/// Supports persisting [lastTimestampMs] via [initialLastMs] and
/// [onTimestampAdvanced] so ULIDs stay monotonic across restarts even if the
/// device wall clock moves backwards.
class UlidFactory {
  UlidFactory({
    int initialLastMs = -1,
    int Function()? nowMs,
    Random? random,
    this.onTimestampAdvanced,
  }) : _lastMs = initialLastMs,
       _nowMs = nowMs ?? _defaultNowMs,
       _random = random ?? Random.secure();

  int _lastMs;
  List<int>? _lastRandomDigits;
  final int Function() _nowMs;
  final Random _random;
  final void Function(int lastMs)? onTimestampAdvanced;

  static int _defaultNowMs() => DateTime.now().toUtc().millisecondsSinceEpoch;

  int get lastTimestampMs => _lastMs;

  /// Mints the next monotonic 26-character ULID.
  String next([int? explicitMs]) {
    final currentMs = explicitMs ?? _nowMs();
    if (currentMs > _lastMs) {
      _lastMs = currentMs;
      _lastRandomDigits = _generateRandom16Digits();
      onTimestampAdvanced?.call(_lastMs);
    } else if (_lastRandomDigits == null) {
      if (_lastMs < 0) {
        _lastMs = currentMs;
        onTimestampAdvanced?.call(_lastMs);
      }
      _lastRandomDigits = _generateRandom16Digits();
    } else {
      _incrementDigits(_lastRandomDigits!);
    }

    final randomPart = _lastRandomDigits!
        .map((d) => crockfordAlphabet[d])
        .join();
    return '${encodeUlidTimestamp(_lastMs)}$randomPart';
  }

  List<int> _generateRandom16Digits() =>
      List<int>.generate(16, (_) => _random.nextInt(32));

  static void _incrementDigits(List<int> digits) {
    for (var i = digits.length - 1; i >= 0; i--) {
      if (digits[i] < 31) {
        digits[i] = digits[i] + 1;
        return;
      }
      digits[i] = 0;
    }
    throw StateError('ULID random component overflow within same millisecond');
  }
}
