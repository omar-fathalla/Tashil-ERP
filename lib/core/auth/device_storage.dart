import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'device_identity.dart';

/// Persistence contract for the activated [DeviceIdentity].
///
/// Kept behind an interface so Step 04 can mirror device identity into Drift's
/// `sync_state` table without changing callers, and tests can run without
/// platform channels.
abstract interface class DeviceIdentityStorage {
  Future<DeviceIdentity?> read();

  Future<void> write(DeviceIdentity identity);

  Future<void> clear();
}

/// Hardware-backed secure storage implementation using `flutter_secure_storage`
/// (v11 uses RSA OAEP + AES-GCM ciphers on Android by default).
///
/// Reads fail open to `null` if the platform channel is unavailable or stored
/// data is corrupt so an offline POS never crashes at startup.
class SecureDeviceIdentityStorage implements DeviceIdentityStorage {
  SecureDeviceIdentityStorage({
    FlutterSecureStorage? storage,
    this.readTimeout = const Duration(seconds: 2),
  }) : _storage = storage ?? const FlutterSecureStorage();

  static const String storageKey = 'tashil.device_identity.v1';

  final FlutterSecureStorage _storage;
  final Duration readTimeout;

  @override
  Future<DeviceIdentity?> read() async {
    try {
      final raw = await _storage.read(key: storageKey).timeout(readTimeout);
      if (raw == null || raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      return DeviceIdentity.fromJson(decoded);
    } catch (error) {
      debugPrint('SecureDeviceIdentityStorage.read failed open: $error');
      return null;
    }
  }

  @override
  Future<void> write(DeviceIdentity identity) async {
    final encoded = jsonEncode(identity.toJson());
    await _storage.write(key: storageKey, value: encoded);
  }

  @override
  Future<void> clear() async {
    await _storage.delete(key: storageKey);
  }
}

/// Pure in-memory storage used in unit/widget tests and fallback paths.
class InMemoryDeviceIdentityStorage implements DeviceIdentityStorage {
  InMemoryDeviceIdentityStorage({DeviceIdentity? initial})
    : _identity = initial;

  DeviceIdentity? _identity;

  @override
  Future<DeviceIdentity?> read() async => _identity;

  @override
  Future<void> write(DeviceIdentity identity) async {
    _identity = identity;
  }

  @override
  Future<void> clear() async {
    _identity = null;
  }
}
