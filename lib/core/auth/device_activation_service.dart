import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:tashil_erp/core/auth/device_activation_payload.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/auth/device_storage.dart';
import 'package:tashil_erp/core/ids/ulid_factory.dart';
import 'package:tashil_erp/core/telemetry/telemetry_service.dart';

/// Authoritative server-side device record read from
/// `companies/{companyId}/devices/{deviceId}` (`core-schema §2.6`).
///
/// Firestore Security Rules allow a device to read its own document even when
/// revoked (`firestore.rules` `match /devices/{deviceId}`).
class RemoteDeviceRecord {
  const new({
    required this.companyId,
    required this.deviceId,
    required this.branchId,
    required this.invoicePrefix,
    required this.label,
    required this.status,
  });

  final String companyId;
  final String deviceId;
  final String branchId;
  final String invoicePrefix;
  final String label;
  final String status;

  bool get isActive => status == 'active';
  bool get isRevoked => status == 'revoked';

  static RemoteDeviceRecord? fromMap(
    Map<String, dynamic> data, {
    required String expectedCompanyId,
    required String expectedDeviceId,
  }) {
    final branchId = data['branchId'];
    final invoicePrefix = data['invoicePrefix'];
    final label = data['label'];
    final status = data['status'];
    if (branchId is! String ||
        !isValidUlid(branchId) ||
        invoicePrefix is! String ||
        !deviceInvoicePrefixRegex.hasMatch(invoicePrefix) ||
        label is! String ||
        label.trim().isEmpty ||
        status is! String ||
        status.trim().isEmpty) {
      return null;
    }
    return RemoteDeviceRecord(
      companyId: expectedCompanyId,
      deviceId: expectedDeviceId,
      branchId: branchId,
      invoicePrefix: invoicePrefix,
      label: label.trim(),
      status: status.trim(),
    );
  }
}

/// Thin Firestore read boundary for fetching the device's own authoritative
/// record (`companies/{cid}/devices/{did}`).
abstract interface class DeviceRecordClient {
  /// Returns the server device record, or `null` if the document does not exist
  /// or is malformed.
  Future<RemoteDeviceRecord?> fetchDeviceRecord({
    required String companyId,
    required String deviceId,
  });
}

/// Production/development Firestore implementation reading
/// `companies/{companyId}/devices/{deviceId}` lazily from [FirebaseFirestore].
class FirestoreDeviceRecordClient implements DeviceRecordClient {
  new({this._firestore});

  final FirebaseFirestore? _firestore;

  FirebaseFirestore get _resolvedFirestore =>
      _firestore ?? FirebaseFirestore.instance;

  @override
  Future<RemoteDeviceRecord?> fetchDeviceRecord({
    required String companyId,
    required String deviceId,
  }) async {
    try {
      final snap = await _resolvedFirestore
          .doc('companies/$companyId/devices/$deviceId')
          .get(const GetOptions(source: Source.server));
      if (!snap.exists) return null;
      final data = snap.data();
      if (data == null) return null;
      return RemoteDeviceRecord.fromMap(
        data,
        expectedCompanyId: companyId,
        expectedDeviceId: deviceId,
      );
    } on FirebaseException catch (error) {
      if (error.code == 'unavailable') {
        throw DeviceActivationException(
          code: DeviceActivationErrorCode.networkUnavailable,
          message:
              'تعذّر التحقق من سجل الجهاز لعدم توفر اتصال بالإنترنت. '
              'يمكنك المتابعة أوفلاين والتفعيل لاحقاً.',
          debugDetail: '${error.code}: ${error.message}',
        );
      }
      throw DeviceActivationException(
        code: DeviceActivationErrorCode.authFailed,
        message: 'تعذّر التحقق من سجل الجهاز على السيرفر. حاول مرة أخرى.',
        debugDetail: '${error.code}: ${error.message}',
      );
    }
  }
}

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
  new({this._auth});

  final FirebaseAuth? _auth;

  FirebaseAuth get _resolvedAuth => _auth ?? FirebaseAuth.instance;

  @override
  String? get currentUid {
    try {
      return _resolvedAuth.currentUser?.uid;
    } on Object catch (_) {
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
          message:
              'لا يوجد اتصال بالإنترنت. يمكنك المتابعة في الوضع الأوفلاين '
              'والتفعيل لاحقاً.',
          debugDetail: '${error.code}: ${error.message}',
        );
      }
      throw DeviceActivationException(
        code: DeviceActivationErrorCode.authFailed,
        message: 'فشل التحقق من رمز التفعيل. اطلب رمزاً جديداً من المدير.',
        debugDetail: '${error.code}: ${error.message}',
      );
    } on Object catch (error) {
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

/// Orchestrates one-time SUNMI POS device activation, server-verified identity
/// persistence, Crashlytics device context wiring, revocation sync, and
/// offline boot.
class DeviceActivationService {
  new({
    required this._storage,
    required this._authClient,
    required this._deviceRecordClient,
    required this._telemetry,
    Future<int> Function()? pendingOutboxCount,
    DateTime Function()? clock,
  }) : _pendingOutboxCount = pendingOutboxCount ?? _zeroPendingOutbox,
       _clock = clock ?? _utcNow;

  final DeviceIdentityStorage _storage;
  final DeviceAuthClient _authClient;
  final DeviceRecordClient _deviceRecordClient;
  final TelemetryService _telemetry;

  /// Returns the count of local `sync_outbox` rows still waiting to upload.
  ///
  // TODO(step-04): Wire to Drift `SyncOutboxDao.countPending()` once the
  /// Step 04 device schema lands so deactivation is strictly blocked whenever
  /// unsynced documents exist on the terminal (`sync-strategy §3.2`).
  final Future<int> Function() _pendingOutboxCount;
  final DateTime Function() _clock;

  static Future<int> _zeroPendingOutbox() async => 0;
  static DateTime _utcNow() => DateTime.now().toUtc();

  /// Loads any previously persisted [DeviceIdentity] without ever throwing so
  /// the POS boots cleanly offline. If present, updates Crashlytics device
  /// context with opaque ULIDs only (no PII).
  Future<DeviceIdentity?> loadStoredIdentity() async {
    DeviceIdentity? identity;
    try {
      identity = await _storage.read();
    } on Object catch (error) {
      debugPrint('DeviceActivationService.loadStoredIdentity failed: $error');
      return null;
    }

    if (identity != null) {
      await _setTelemetryContextSafe(identity);
    }
    return identity;
  }

  /// Parses [rawCode] (`TASHIL1:<base64url>` or JSON), checks for conflicting
  /// existing identity, signs into Firebase Auth with the custom token,
  /// verifies custom claims (`role`, `cid`, `did`, `bid`, and `currentUid`),
  /// fetches the authoritative `companies/{cid}/devices/{did}` record from
  /// Firestore to verify `status == 'active'`, `branchId`, and `invoicePrefix`
  /// (never trusting untrusted QR fields), persists the identity securely, and
  /// wires Crashlytics custom keys.
  Future<DeviceIdentity> activateFromCode(String rawCode) async {
    final payload = DeviceActivationPayload.parse(rawCode);

    // Prevent silent cross-tenant or active-device overwrite before touching
    // Firebase Auth (`sync-strategy §3.2`).
    final existing = await _storage.read();
    if (existing != null) {
      if (existing.companyId != payload.companyId) {
        throw const DeviceActivationException(
          code: DeviceActivationErrorCode.alreadyActivated,
          message:
              'هذا الجهاز مربوط بشركة أخرى بالفعل. يجب فصل الجهاز بصلاحية '
              'المدير بعد رفع كل العمليات المعلّقة أولاً.',
          debugDetail: 'Refused cross-company reactivation',
        );
      }
      if (existing.deviceId != payload.deviceId && !existing.isRevoked) {
        throw const DeviceActivationException(
          code: DeviceActivationErrorCode.alreadyActivated,
          message:
              'هذا الجهاز مفعّل بالفعل بمعرّف آخر. يجب إلغاء تفعيله أو فصله '
              'بصلاحية المدير قبل ربطه من جديد.',
          debugDetail: 'Refused overwriting active device identity',
        );
      }
    }

    final claims = await _authClient.signInWithCustomToken(payload.customToken);

    if (!_claimsMatchPayload(claims, payload)) {
      await _signOutSafe();
      throw const DeviceActivationException(
        code: DeviceActivationErrorCode.claimsMismatch,
        message:
            'بيانات رمز التفعيل لا تطابق صلاحيات الجهاز. اطلب رمزاً جديداً من '
            'المدير.',
        debugDetail: 'ID token claims or UID did not match activation payload',
      );
    }

    // Verify authoritative server record (`companies/{cid}/devices/{did}`) so
    // a tampered QR payload cannot spoof `invoicePrefix`, `branchId`, or
    // activate a revoked device (`core-schema §2.6`).
    final RemoteDeviceRecord? remoteRecord;
    try {
      remoteRecord = await _deviceRecordClient.fetchDeviceRecord(
        companyId: payload.companyId,
        deviceId: payload.deviceId,
      );
    } catch (_) {
      await _signOutSafe();
      rethrow;
    }

    if (remoteRecord == null) {
      await _signOutSafe();
      throw const DeviceActivationException(
        code: DeviceActivationErrorCode.claimsMismatch,
        message:
            'سجل الجهاز غير موجود على السيرفر. اطلب رمزاً جديداً من المدير.',
        debugDetail: 'Authoritative device document missing or malformed',
      );
    }

    if (remoteRecord.isRevoked) {
      await _signOutSafe();
      throw const DeviceActivationException(
        code: DeviceActivationErrorCode.deviceRevoked,
        message:
            'تم إلغاء تفعيل هذا الجهاز على السيرفر. اطلب رمزاً جديداً من '
            'المدير.',
        debugDetail: 'Authoritative device status is revoked',
      );
    }

    if (!remoteRecord.isActive) {
      await _signOutSafe();
      throw DeviceActivationException(
        code: DeviceActivationErrorCode.claimsMismatch,
        message: 'حالة الجهاز على السيرفر غير نشطة. تواصل مع مدير الفرع.',
        debugDetail: 'Authoritative device status=${remoteRecord.status}',
      );
    }

    if (remoteRecord.branchId != payload.branchId ||
        remoteRecord.invoicePrefix != payload.invoicePrefix) {
      await _signOutSafe();
      throw const DeviceActivationException(
        code: DeviceActivationErrorCode.claimsMismatch,
        message:
            'بيانات بادئة الفاتورة أو الفرع في كود التفعيل لا تطابق سجل الجهاز '
            'على السيرفر.',
        debugDetail: 'Payload branchId/invoicePrefix mismatch vs server record',
      );
    }

    // Always copy canonical `branchId`, `invoicePrefix`, and `label` from the
    // authoritative server document rather than trusting the QR JSON.
    final identity = DeviceIdentity(
      companyId: remoteRecord.companyId,
      deviceId: remoteRecord.deviceId,
      branchId: remoteRecord.branchId,
      invoicePrefix: remoteRecord.invoicePrefix,
      label: remoteRecord.label,
      companyName: payload.companyName,
      branchName: payload.branchName,
      activatedAtMs: _clock().toUtc().millisecondsSinceEpoch,
    );

    await _storage.write(identity);
    await _setTelemetryContextSafe(identity);
    return identity;
  }

  /// Checks the server-side device document (`companies/{cid}/devices/{did}`)
  /// and refreshes ID token claims when online.
  ///
  /// If the server marks the device `revoked`, transitions the local identity
  /// via [markRevoked] while keeping local identifiers intact (`sync-strategy
  /// §3.2`). Fails open when offline so the POS keeps working uninterrupted.
  Future<DeviceIdentity?> syncDeviceStatus() async {
    final existing = await _storage.read();
    if (existing == null) return null;

    try {
      await _authClient.refreshIdTokenClaims();
    } on Object catch (error) {
      debugPrint(
        'DeviceActivationService.refreshIdTokenClaims skipped: $error',
      );
    }

    try {
      final remote = await _deviceRecordClient.fetchDeviceRecord(
        companyId: existing.companyId,
        deviceId: existing.deviceId,
      );
      if (remote == null) return existing;
      if (remote.isRevoked && !existing.isRevoked) {
        return await markRevoked();
      }
      if (remote.isActive && remote.label != existing.label) {
        final updated = existing.copyWith(label: remote.label);
        await _storage.write(updated);
        return updated;
      }
      return existing;
    } on Object catch (error) {
      debugPrint(
        'DeviceActivationService.syncDeviceStatus failed open: $error',
      );
      return existing;
    }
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

  /// Clears local device binding **only** when explicitly authorized by a
  /// manager (`managerAuthorized == true`) and no pending outbox operations
  /// remain (`sync-strategy §3.2`).
  ///
  /// Server-side revocation MUST be performed by an owner/manager via the
  /// `revokeDevice` Cloud Function callable; this method is only for authorized
  /// local terminal reset/reprovisioning after sync drain.
  Future<void> deactivate({required bool managerAuthorized}) async {
    if (!managerAuthorized) {
      throw const DeviceActivationException(
        code: DeviceActivationErrorCode.authorizationRequired,
        message: 'فصل الجهاز يتطلب موافقة مدير الفرع.',
        debugDetail: 'deactivate called without manager authorization',
      );
    }

    final pendingCount = await _pendingOutboxCount();
    if (pendingCount > 0) {
      throw DeviceActivationException(
        code: DeviceActivationErrorCode.pendingSyncExists,
        message:
            'لا يمكن فصل الجهاز لوجود $pendingCount عملية في انتظار '
            'المزامنة. يجب رفع العمليات المعلّقة أولاً.',
        debugDetail: 'pendingOutboxCount=$pendingCount',
      );
    }

    await _signOutSafe();
    await _storage.clear();
  }

  bool _claimsMatchPayload(
    Map<String, dynamic> claims,
    DeviceActivationPayload payload,
  ) {
    return _authClient.currentUid == 'device_${payload.deviceId}' &&
        claims['role'] == 'device' &&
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
    } on Object catch (error) {
      debugPrint('Telemetry.setDeviceContext failed open: $error');
    }
  }

  Future<void> _signOutSafe() async {
    try {
      await _authClient.signOut();
    } on Object catch (error) {
      debugPrint('DeviceAuthClient.signOut failed open: $error');
    }
  }
}
