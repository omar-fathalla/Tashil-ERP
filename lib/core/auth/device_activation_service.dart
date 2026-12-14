import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import '../telemetry/telemetry_service.dart';
import 'device_activation_payload.dart';
import 'device_identity.dart';
import 'device_storage.dart';

/// Thin Firebase Auth boundary for POS device sign-in and custom claims
/// verification so [DeviceActivationService] can be unit tested without native
/// Firebase channels.
abstract interface class DeviceAuthClient {
  /// Signs into Firebase Auth using a custom token minted by `activateDevice`
  /// and returns the verified ID token custom claims map.
  Future<Map<String, dynamic>> signInWithCustomToken(String customToken);

  /// Forces a token refresh and returns the latest custom claims, or `null`
  /// when no user is signed in.
  Future<Map<String, dynamic>?> refreshIdTokenClaims();

  /// Signs out the current Firebase Auth session.
  Future<void> signOut();

  /// Currently signed-in Firebase Auth UID, or `null`.
  String? get currentUid;
}

/// Default production/development Firebase Auth client.
///
/// Resolves [FirebaseAuth.instance] lazily so constructing the client never
/// requires `Firebase.initializeApp()` during tests.
class FirebaseDeviceAuthClient implements DeviceAuthClient {
  FirebaseDeviceAuthClient({this._auth});

  final FirebaseAuth? _auth;

  FirebaseAuth get _resolvedAuth => _auth ?? FirebaseAuth.instance;

  @override
  String? get currentUid {
    try {
      return _resolvedAuth.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<Map<String, dynamic>> signInWithCustomToken(String customToken) async {
    try {
      final credential = await _resolvedAuth.signInWithCustomToken(customToken);
      final user = credential.user;
      if (user == null) {
        throw const DeviceActivationException(
          code: DeviceActivationErrorCode.authFailed,
          message: 'تعذّر إتمام تسجيل دخول الجهاز. حاول مرة أخرى.',
          debugDetail: 'signInWithCustomToken returned null user',
        );
      }
      final tokenResult = await user.getIdTokenResult(true);
      return Map<String, dynamic>.from(
        tokenResult.claims ?? const <String, dynamic>{},
      );
    } on DeviceActivationException {
      rethrow;
    } on FirebaseAuthException catch (error) {
      if (error.code == 'network-request-failed') {
        throw DeviceActivationException(
          code: DeviceActivationErrorCode.networkUnavailable,
          message: 'لا يوجد اتصال بالإنترنت. يمكنك المتابعة في الوضع الأوفلاين والتفعيل لاحقاً.',
          debugDetail: '${error.code}: ${error.message}',
        );
      }
      throw DeviceActivationException(
        code: DeviceActivationErrorCode.authFailed,
        message: 'فشل التحقق من رمز التفعيل. اطلب رمزاً جديداً من المدير.',
        debugDetail: '${error.code}: ${error.message}',
      );
    } catch (error) {
      throw DeviceActivationException(
        code: DeviceActivationErrorCode.authFailed,
        message: 'تعذّر تفعيل الجهاز حالياً. حاول مرة أخرى لاحقاً.',
        debugDetail: error.toString(),
      );
    }
  }

  @override
  Future<Map<String, dynamic>?> refreshIdTokenClaims() async {
    final user = _resolvedAuth.currentUser;
    if (user == null) return null;
    final tokenResult = await user.getIdTokenResult(true);
    return Map<String, dynamic>.from(
      tokenResult.claims ?? const <String, dynamic>{},
    );
  }

  @override
  Future<void> signOut() async {
    await _resolvedAuth.signOut();
  }
}

/// Orchestrates one-time SUNMI POS device activation, secure persistence,
/// Crashlytics device context wiring, revocation marking, and offline boot.
class DeviceActivationService {
  DeviceActivationService({
    required this._storage,
    required this._authClient,
    required this._telemetry,
    DateTime Function()? clock,
  }) : _clock = clock ?? _utcNow;

  final DeviceIdentityStorage _storage;
  final DeviceAuthClient _authClient;
  final TelemetryService _telemetry;
  final DateTime Function() _clock;

  static DateTime _utcNow() => DateTime.now().toUtc();

  /// Loads any previously persisted [DeviceIdentity] without ever throwing so
  /// the POS boots cleanly offline. If present, updates Crashlytics device
  /// context with opaque ULIDs only (no PII).
  Future<DeviceIdentity?> loadStoredIdentity() async {
    DeviceIdentity? identity;
    try {
      identity = await _storage.read();
    } catch (error) {
      debugPrint('DeviceActivationService.loadStoredIdentity failed: $error');
      return null;
    }

    if (identity != null) {
      await _setTelemetryContextSafe(identity);
    }
    return identity;
  }

  /// Parses [rawCode] (`TASHIL1:<base64url>` or JSON), signs into Firebase Auth
  /// with the custom token, verifies that the server-issued custom claims match
  /// the payload's `companyId`, `deviceId`, and `branchId`, persists the
  /// identity securely, and sets Crashlytics custom keys.
  Future<DeviceIdentity> activateFromCode(String rawCode) async {
    final payload = DeviceActivationPayload.parse(rawCode);
    final claims = await _authClient.signInWithCustomToken(payload.customToken);

    if (!_claimsMatchPayload(claims, payload)) {
      await _signOutSafe();
      throw const DeviceActivationException(
        code: DeviceActivationErrorCode.claimsMismatch,
        message: 'بيانات رمز التفعيل لا تطابق صلاحيات الجهاز. اطلب رمزاً جديداً من المدير.',
        debugDetail: 'ID token claims did not match activation payload',
      );
    }

    final identity = DeviceIdentity(
      companyId: payload.companyId,
      deviceId: payload.deviceId,
      branchId: payload.branchId,
      invoicePrefix: payload.invoicePrefix,
      label: payload.label,
      companyName: payload.companyName,
      branchName: payload.branchName,
      activatedAtMs: _clock().toUtc().millisecondsSinceEpoch,
      isRevoked: false,
    );

    await _storage.write(identity);
    await _setTelemetryContextSafe(identity);
    return identity;
  }

  /// Marks the currently stored device identity as revoked without deleting
  /// local identifiers so pending offline outbox items stay attributable while
  /// sync drains (`sync-strategy §3.2`).
  Future<DeviceIdentity?> markRevoked() async {
    final existing = await _storage.read();
    if (existing == null) return null;
    final revoked = existing.copyWith(isRevoked: true);
    await _storage.write(revoked);
    return revoked;
  }

  /// Unlinks this device locally and signs out Firebase Auth (fail-open if
  /// offline so a merchant can always reset a device).
  Future<void> deactivate() async {
    await _signOutSafe();
    await _storage.clear();
  }

  bool _claimsMatchPayload(
    Map<String, dynamic> claims,
    DeviceActivationPayload payload,
  ) {
    return claims['role'] == 'device' &&
        claims['cid'] == payload.companyId &&
        claims['did'] == payload.deviceId &&
        claims['bid'] == payload.branchId;
  }

  Future<void> _setTelemetryContextSafe(DeviceIdentity identity) async {
    try {
      await _telemetry.setDeviceContext(
        deviceId: identity.deviceId,
        companyId: identity.companyId,
        branchId: identity.branchId,
      );
    } catch (error) {
      debugPrint('Telemetry.setDeviceContext failed open: $error');
    }
  }

  Future<void> _signOutSafe() async {
    try {
      await _authClient.signOut();
    } catch (error) {
      debugPrint('DeviceAuthClient.signOut failed open: $error');
    }
  }
}
