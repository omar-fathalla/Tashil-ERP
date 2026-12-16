import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Server-compatible PIN hashing & verification (`core-schema §2.5`).
///
/// Format: `pbkdf2-sha256$<iterations>$<salt b64>$<hash b64>`
/// Mirrors `functions/src/core/pin.ts` byte-for-byte so PIN hashes minted by
/// Cloud Functions (`upsertMember`) verify offline on the SUNMI V3 device.
final RegExp pinRegex = RegExp(r'^[0-9]{4,6}$');
const int kMinPinLength = 4;
const int kMaxPinLength = 6;
const String kPinHashScheme = 'pbkdf2-sha256';
const int kDefaultPinIterations = 100000;
const int kMinPinIterations = 10000;

/// Upper bound on PBKDF2 iterations so a malformed synced hash cannot stall
/// a low-end SUNMI V3 CPU.
const int kMaxPinIterations = 500000;
const int _kSaltBytes = 16;
const int _kKeyLength = 32;

/// Returns `true` when [pin] consists of 4 to 6 Western ASCII digits (`0-9`).
bool isValidPin(String pin) => pinRegex.hasMatch(pin);

/// Hashes [pin] using PBKDF2-HMAC-SHA256 in the canonical format shared with
/// Cloud Functions (`functions/src/core/pin.ts`).
String hashPin(
  String pin, {
  Uint8List? salt,
  int iterations = kDefaultPinIterations,
  Random? random,
}) {
  if (!isValidPin(pin)) {
    throw ArgumentError.value(pin, 'pin', 'PIN must be 4 to 6 ASCII digits.');
  }
  if (iterations < kMinPinIterations || iterations > kMaxPinIterations) {
    throw ArgumentError.value(
      iterations,
      'iterations',
      'Iterations must be between $kMinPinIterations and $kMaxPinIterations.',
    );
  }

  final actualSalt = salt ?? _randomBytes(_kSaltBytes, random);
  if (actualSalt.isEmpty) {
    throw ArgumentError.value(salt, 'salt', 'Salt must not be empty.');
  }

  final derived = _pbkdf2HmacSha256(
    password: utf8.encode(pin),
    salt: actualSalt,
    iterations: iterations,
    keyLength: _kKeyLength,
  );

  return '$kPinHashScheme\$$iterations\$'
      '${base64Encode(actualSalt)}\$${base64Encode(derived)}';
}

/// Verifies [pin] against [encodedHash] using constant-time byte comparison.
bool verifyPin(String pin, String encodedHash) {
  if (!isValidPin(pin)) return false;

  final parts = encodedHash.split(r'$');
  if (parts.length != 4) return false;

  final scheme = parts[0];
  final iterStr = parts[1];
  final saltB64 = parts[2];
  final hashB64 = parts[3];

  if (scheme != kPinHashScheme) return false;

  final iterations = int.tryParse(iterStr);
  if (iterations == null ||
      iterations < kMinPinIterations ||
      iterations > kMaxPinIterations) {
    return false;
  }

  final Uint8List salt;
  final Uint8List expected;
  try {
    salt = base64Decode(saltB64);
    expected = base64Decode(hashB64);
  } on FormatException {
    return false;
  }

  if (salt.isEmpty || expected.isEmpty) return false;

  final derived = _pbkdf2HmacSha256(
    password: utf8.encode(pin),
    salt: salt,
    iterations: iterations,
    keyLength: expected.length,
  );
  return _constantTimeEquals(derived, expected);
}

/// Runs [hashPin] on a background worker isolate so 100k PBKDF2 iterations
/// never block the Flutter UI isolate on SUNMI V3 hardware.
Future<String> hashPinAsync(
  String pin, {
  Uint8List? salt,
  int iterations = kDefaultPinIterations,
}) {
  // Generate cryptographically secure random salt before crossing isolate
  // boundary (deterministic & avoids passing non-sendable Random instances).
  final actualSalt = salt ?? _randomBytes(_kSaltBytes, null);
  return Isolate.run(
    () => hashPin(pin, salt: actualSalt, iterations: iterations),
  );
}

/// Runs [verifyPin] on a background worker isolate so 100k PBKDF2 iterations
/// never freeze the keypad or frame pipeline on SUNMI V3 hardware.
Future<bool> verifyPinAsync(String pin, String encodedHash) =>
    Isolate.run(() => verifyPin(pin, encodedHash));

/// Generates public PBKDF2 derivation parameters
/// (`pbkdf2-sha256$<iter>$<salt>`) for an independent Manager PIN Override
/// approval key (`TAS2-44`).
///
/// Contains NO secret — only the salt and iteration count.
String generatePinApprovalParams({
  Uint8List? salt,
  int iterations = kDefaultPinIterations,
  Random? random,
}) {
  if (iterations < kMinPinIterations || iterations > kMaxPinIterations) {
    throw ArgumentError.value(
      iterations,
      'iterations',
      'Iterations must be between $kMinPinIterations and $kMaxPinIterations.',
    );
  }
  final actualSalt = salt ?? _randomBytes(_kSaltBytes, random);
  if (actualSalt.isEmpty) {
    throw ArgumentError.value(salt, 'salt', 'Salt must not be empty.');
  }
  return '$kPinHashScheme\$$iterations\$${base64Encode(actualSalt)}';
}

/// Derives the ephemeral base64 32-byte Manager PIN Override approval key from
/// a manager's just-typed plaintext [pin] and the public [pinApprovalParams]
/// (`pbkdf2-sha256$<iterations>$<approvalSaltB64>`).
///
/// Mirrors `derivePinApprovalKeyFromParams` in `functions/src/core/pin.ts`
/// byte-for-byte. The returned key MUST remain ephemeral in memory and MUST
/// NEVER be persisted to SQLite or disk (`TAS2-44`).
String? derivePinApprovalKey(String pin, String pinApprovalParams) {
  if (!isValidPin(pin)) return null;
  final parts = pinApprovalParams.split(r'$');
  if (parts.length != 3) return null;
  final scheme = parts[0];
  final iterStr = parts[1];
  final saltB64 = parts[2];
  if (scheme != kPinHashScheme) return null;

  final iterations = int.tryParse(iterStr);
  if (iterations == null ||
      iterations < kMinPinIterations ||
      iterations > kMaxPinIterations) {
    return null;
  }

  final Uint8List salt;
  try {
    salt = base64Decode(saltB64);
  } on FormatException {
    return null;
  }
  if (salt.isEmpty) return null;

  final derived = _pbkdf2HmacSha256(
    password: utf8.encode(pin),
    salt: salt,
    iterations: iterations,
    keyLength: _kKeyLength,
  );
  return base64Encode(derived);
}

/// Runs [derivePinApprovalKey] on a background worker isolate so 100k PBKDF2
/// iterations never freeze the UI on SUNMI V3 hardware.
Future<String?> derivePinApprovalKeyAsync(
  String pin,
  String pinApprovalParams,
) => Isolate.run(() => derivePinApprovalKey(pin, pinApprovalParams));

Uint8List _randomBytes(int length, Random? random) {
  final rng = random ?? Random.secure();
  final bytes = Uint8List(length);
  for (var i = 0; i < length; i++) {
    bytes[i] = rng.nextInt(256);
  }
  return bytes;
}

/// RFC 2898 PBKDF2 with HMAC-SHA256.
Uint8List _pbkdf2HmacSha256({
  required List<int> password,
  required Uint8List salt,
  required int iterations,
  required int keyLength,
}) {
  const hashLen = 32; // SHA-256 digest size in bytes.
  final blockCount = (keyLength + hashLen - 1) ~/ hashLen;
  final output = Uint8List(blockCount * hashLen);
  final hmac = Hmac(sha256, password);

  final blockInput = Uint8List(salt.length + 4)..setRange(0, salt.length, salt);

  for (var blockIndex = 1; blockIndex <= blockCount; blockIndex++) {
    blockInput[salt.length] = (blockIndex >> 24) & 0xff;
    blockInput[salt.length + 1] = (blockIndex >> 16) & 0xff;
    blockInput[salt.length + 2] = (blockIndex >> 8) & 0xff;
    blockInput[salt.length + 3] = blockIndex & 0xff;

    var u = hmac.convert(blockInput).bytes;
    final t = Uint8List.fromList(u);

    for (var iter = 1; iter < iterations; iter++) {
      u = hmac.convert(u).bytes;
      for (var j = 0; j < hashLen; j++) {
        t[j] ^= u[j];
      }
    }

    output.setRange((blockIndex - 1) * hashLen, blockIndex * hashLen, t);
  }

  return Uint8List.sublistView(output, 0, keyLength);
}

bool _constantTimeEquals(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}
