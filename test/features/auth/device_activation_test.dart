import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_payload.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_activation_service.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/auth/device_storage.dart';
import 'package:tashil_erp/core/config/app_flavor.dart';
import 'package:tashil_erp/core/config/remote_config_service.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/firebase/app_check_service.dart';
import 'package:tashil_erp/core/firebase/firebase_bootstrap.dart';
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/core/telemetry/telemetry_service.dart';
import 'package:tashil_erp/features/auth/presentation/device_activation_screen.dart';
import 'package:tashil_erp/features/home/home_screen.dart';

const _companyId = '01J0000000C0MPANYA00000001';
const _otherCompanyId = '01J0000000C0MPANYB00000002';
const _deviceId = '01J0000000DEV1CE0000000001';
const _otherDeviceId = '01J0000000DEV1CE0000000002';
const _branchId = '01J0000000BRANCH0000000001';
const _otherBranchId = '01J0000000BRANCH0000000002';
const _customToken = 'eyJhbGciOiJSUzI1NiIsInR5cCI6IkpXVCJ9.fake.device.token';

DeviceActivationPayload _samplePayload({
  String companyId = _companyId,
  String deviceId = _deviceId,
  String branchId = _branchId,
  String invoicePrefix = 'D1',
  String label = 'كاشير 1',
}) => DeviceActivationPayload(
  companyId: companyId,
  deviceId: deviceId,
  branchId: branchId,
  invoicePrefix: invoicePrefix,
  customToken: _customToken,
  label: label,
  companyName: 'سوبر ماركت تسهيل',
  branchName: 'فرع المعادي',
);

RemoteDeviceRecord _sampleRemoteRecord({
  String companyId = _companyId,
  String deviceId = _deviceId,
  String branchId = _branchId,
  String invoicePrefix = 'D1',
  String label = 'كاشير 1',
  String status = 'active',
}) => RemoteDeviceRecord(
  companyId: companyId,
  deviceId: deviceId,
  branchId: branchId,
  invoicePrefix: invoicePrefix,
  label: label,
  status: status,
);

class _FakeDeviceAuthClient implements DeviceAuthClient {
  new({
    Map<String, dynamic>? claimsToReturn,
    this.uidOverride,
    this.signInError,
    this.throwOnSignOut = false,
  }) : _claimsToReturn =
           claimsToReturn ??
           <String, dynamic>{
             'cid': _companyId,
             'role': 'device',
             'did': _deviceId,
             'bid': _branchId,
             'mods': ['core', 'sync_admin', 'products', 'inventory', 'pos'],
             'pv': 1,
           };

  final Map<String, dynamic> _claimsToReturn;
  final String? uidOverride;
  final Object? signInError;
  final bool throwOnSignOut;

  final List<String> signedInTokens = [];
  int signOutCalls = 0;
  int refreshCalls = 0;
  String? _uid;

  @override
  String? get currentUid => _uid;

  @override
  Future<Map<String, dynamic>> signInWithCustomToken(String customToken) async {
    signedInTokens.add(customToken);
    if (signInError != null) {
      Error.throwWithStackTrace(signInError!, StackTrace.current);
    }
    _uid = uidOverride ?? 'device_${_claimsToReturn['did'] ?? 'unknown'}';
    return _claimsToReturn;
  }

  @override
  Future<Map<String, dynamic>?> refreshIdTokenClaims() async {
    refreshCalls += 1;
    return _uid == null ? null : _claimsToReturn;
  }

  @override
  Future<void> signOut() async {
    signOutCalls += 1;
    if (throwOnSignOut) {
      throw StateError('offline signOut failure');
    }
    _uid = null;
  }
}

class _FakeDeviceRecordClient implements DeviceRecordClient {
  new({RemoteDeviceRecord? record, this.fetchError})
    : record = record ?? _sampleRemoteRecord();

  RemoteDeviceRecord? record;
  final Object? fetchError;
  int fetchCalls = 0;

  @override
  Future<RemoteDeviceRecord?> fetchDeviceRecord({
    required String companyId,
    required String deviceId,
  }) async {
    fetchCalls += 1;
    if (fetchError != null) {
      Error.throwWithStackTrace(fetchError!, StackTrace.current);
    }
    return record;
  }
}

class _ThrowingDeviceStorage implements DeviceIdentityStorage {
  @override
  Future<void> clear() async => throw StateError('storage unavailable');

  @override
  Future<DeviceIdentity?> read() async =>
      throw StateError('storage unavailable');

  @override
  Future<void> write(DeviceIdentity identity) async =>
      throw StateError('storage unavailable');
}

class _RecordingTelemetry extends NoopTelemetryService {
  new({this.throwOnSetContext = false});

  final bool throwOnSetContext;
  final List<({String deviceId, String? companyId, String? branchId})>
  deviceContexts = [];

  @override
  Future<void> setDeviceContext({
    required String deviceId,
    String? companyId,
    String? branchId,
  }) async {
    if (throwOnSetContext) {
      throw StateError('Crashlytics channel unavailable');
    }
    deviceContexts.add((
      deviceId: deviceId,
      companyId: companyId,
      branchId: branchId,
    ));
  }
}

Widget _wrapScreen({
  required Widget child,
  required DeviceIdentityStorage storage,
  required DeviceAuthClient authClient,
  DeviceRecordClient? recordClient,
  Future<int> Function()? pendingOutboxCount,
  TelemetryService? telemetry,
  DeviceIdentity? initialIdentity,
}) {
  return ProviderScope(
    overrides: [
      deviceIdentityStorageProvider.overrideWithValue(storage),
      deviceAuthClientProvider.overrideWithValue(authClient),
      deviceRecordClientProvider.overrideWithValue(
        recordClient ?? _FakeDeviceRecordClient(),
      ),
      if (pendingOutboxCount != null)
        pendingOutboxCountProvider.overrideWithValue(pendingOutboxCount),
      telemetryServiceProvider.overrideWithValue(
        telemetry ?? const NoopTelemetryService(),
      ),
      initialDeviceIdentityProvider.overrideWithValue(initialIdentity),
    ],
    child: MaterialApp(
      theme: TashilTheme.light(),
      locale: TashilLocale.arabic,
      supportedLocales: TashilLocale.supported,
      localizationsDelegates: TashilLocale.delegates,
      home: child,
    ),
  );
}

void main() {
  group('DeviceIdentity', () {
    test('round-trips JSON cleanly and derives deviceUid', () {
      final identity = DeviceIdentity(
        companyId: _companyId,
        deviceId: _deviceId,
        branchId: _branchId,
        invoicePrefix: 'D4',
        label: 'كاشير 4',
        companyName: 'تسهيل',
        branchName: 'المعادي',
        activatedAtMs: 1732722368491,
      );

      final parsed = DeviceIdentity.fromJson(
        jsonDecode(jsonEncode(identity.toJson())) as Map<String, dynamic>,
      );

      expect(parsed, equals(identity));
      expect(parsed.deviceUid, 'device_$_deviceId');
      expect(parsed.isRevoked, isFalse);
    });

    test('rejects invalid ULIDs and malformed invoicePrefix', () {
      expect(
        () => DeviceIdentity(
          companyId: 'not-a-ulid',
          deviceId: _deviceId,
          branchId: _branchId,
          invoicePrefix: 'D1',
          label: 'POS',
          activatedAtMs: 1000,
        ),
        throwsArgumentError,
      );
      expect(
        () => DeviceIdentity(
          companyId: _companyId,
          deviceId: _deviceId,
          branchId: _branchId,
          invoicePrefix: 'D0',
          label: 'POS',
          activatedAtMs: 1000,
        ),
        throwsArgumentError,
      );
    });
  });

  group('DeviceActivationPayload.parse', () {
    test('parses canonical TASHIL1:<base64url> code with whitespace', () {
      final code = _samplePayload().toActivationCode();
      final parsed = DeviceActivationPayload.parse('  $code\n');

      expect(parsed.companyId, _companyId);
      expect(parsed.deviceId, _deviceId);
      expect(parsed.branchId, _branchId);
      expect(parsed.invoicePrefix, 'D1');
      expect(parsed.customToken, _customToken);
      expect(parsed.label, 'كاشير 1');
      expect(parsed.companyName, 'سوبر ماركت تسهيل');
      expect(parsed.branchName, 'فرع المعادي');
    });

    test('parses raw JSON payload and defaults label to invoicePrefix', () {
      final rawJson = jsonEncode({
        'v': 1,
        'companyId': _companyId,
        'deviceId': _deviceId,
        'branchId': _branchId,
        'invoicePrefix': 'D7',
        'customToken': _customToken,
      });

      final parsed = DeviceActivationPayload.parse(rawJson);

      expect(parsed.invoicePrefix, 'D7');
      expect(parsed.label, 'جهاز D7');
    });

    test(
      'rejects empty, invalid prefix, bad ULID, and unsupported version',
      () {
        expect(
          () => DeviceActivationPayload.parse('   '),
          throwsA(
            isA<DeviceActivationException>().having(
              (e) => e.code,
              'code',
              DeviceActivationErrorCode.invalidFormat,
            ),
          ),
        );
        expect(
          () => DeviceActivationPayload.parse('UNKNOWN:abc'),
          throwsA(
            isA<DeviceActivationException>().having(
              (e) => e.code,
              'code',
              DeviceActivationErrorCode.invalidFormat,
            ),
          ),
        );
        expect(
          () => DeviceActivationPayload.parse(
            jsonEncode({
              'v': 2,
              'companyId': _companyId,
              'deviceId': _deviceId,
              'branchId': _branchId,
              'invoicePrefix': 'D1',
              'customToken': _customToken,
            }),
          ),
          throwsA(
            isA<DeviceActivationException>().having(
              (e) => e.code,
              'code',
              DeviceActivationErrorCode.invalidPayload,
            ),
          ),
        );
        expect(
          () => DeviceActivationPayload.parse(
            jsonEncode({
              'v': 1,
              'companyId': _companyId,
              'deviceId': 'bad-ulid',
              'branchId': _branchId,
              'invoicePrefix': 'D1',
              'customToken': _customToken,
            }),
          ),
          throwsA(
            isA<DeviceActivationException>().having(
              (e) => e.code,
              'code',
              DeviceActivationErrorCode.invalidPayload,
            ),
          ),
        );
      },
    );
  });

  group('DeviceActivationService', () {
    test('authenticates via custom token, verifies claims & server device doc, persists authoritative label/prefix, and wires Telemetry', () async {
      final storage = InMemoryDeviceIdentityStorage();
      final auth = _FakeDeviceAuthClient();
      final records = _FakeDeviceRecordClient(
        record: _sampleRemoteRecord(label: 'كاشير السيرفر 1'),
      );
      final telemetry = _RecordingTelemetry();
      final service = DeviceActivationService(
        storage: storage,
        authClient: auth,
        deviceRecordClient: records,
        telemetry: telemetry,
        clock: () =>
            DateTime.fromMillisecondsSinceEpoch(1732722368491, isUtc: true),
      );

      final identity = await service.activateFromCode(
        _samplePayload(label: 'اسم معدل في الكود').toActivationCode(),
      );

      expect(auth.signedInTokens, [_customToken]);
      expect(records.fetchCalls, 1);
      expect(identity.companyId, _companyId);
      expect(identity.deviceId, _deviceId);
      expect(identity.branchId, _branchId);
      expect(identity.invoicePrefix, 'D1');
      // Authoritative server label wins over untrusted QR JSON label.
      expect(identity.label, 'كاشير السيرفر 1');
      expect(identity.activatedAtMs, 1732722368491);
      expect(await storage.read(), equals(identity));
      expect(telemetry.deviceContexts, hasLength(1));
      expect(telemetry.deviceContexts.single.deviceId, _deviceId);
      expect(telemetry.deviceContexts.single.companyId, _companyId);
      expect(telemetry.deviceContexts.single.branchId, _branchId);
    });

    test(
      'rejects tampered invoicePrefix even when Auth claims match cid/did/bid',
      () async {
        final storage = InMemoryDeviceIdentityStorage();
        final auth = _FakeDeviceAuthClient();
        // Server assigned D2 to this device, but attacker edited QR JSON to D1!
        final records = _FakeDeviceRecordClient(
          record: _sampleRemoteRecord(invoicePrefix: 'D2'),
        );
        final telemetry = _RecordingTelemetry();
        final service = DeviceActivationService(
          storage: storage,
          authClient: auth,
          deviceRecordClient: records,
          telemetry: telemetry,
        );

        await expectLater(
          service.activateFromCode(_samplePayload().toActivationCode()),
          throwsA(
            isA<DeviceActivationException>().having(
              (e) => e.code,
              'code',
              DeviceActivationErrorCode.claimsMismatch,
            ),
          ),
        );

        expect(auth.signOutCalls, 1);
        expect(await storage.read(), isNull);
        expect(telemetry.deviceContexts, isEmpty);
      },
    );

    test('rejects activation when server device doc is revoked, missing, '
        'or UID mismatches', () async {
      // 1. Revoked on server
      final storage1 = InMemoryDeviceIdentityStorage();
      final auth1 = _FakeDeviceAuthClient();
      final service1 = DeviceActivationService(
        storage: storage1,
        authClient: auth1,
        deviceRecordClient: _FakeDeviceRecordClient(
          record: _sampleRemoteRecord(status: 'revoked'),
        ),
        telemetry: const NoopTelemetryService(),
      );
      await expectLater(
        service1.activateFromCode(_samplePayload().toActivationCode()),
        throwsA(
          isA<DeviceActivationException>().having(
            (e) => e.code,
            'code',
            DeviceActivationErrorCode.deviceRevoked,
          ),
        ),
      );
      expect(auth1.signOutCalls, 1);
      expect(await storage1.read(), isNull);

      // 2. Auth UID does not match `device_<did>`
      final auth2 = _FakeDeviceAuthClient(uidOverride: 'wrong_uid');
      final service2 = DeviceActivationService(
        storage: InMemoryDeviceIdentityStorage(),
        authClient: auth2,
        deviceRecordClient: _FakeDeviceRecordClient(),
        telemetry: const NoopTelemetryService(),
      );
      await expectLater(
        service2.activateFromCode(_samplePayload().toActivationCode()),
        throwsA(
          isA<DeviceActivationException>().having(
            (e) => e.code,
            'code',
            DeviceActivationErrorCode.claimsMismatch,
          ),
        ),
      );
      expect(auth2.signOutCalls, 1);

      // 3. Claims branch mismatch
      final auth3 = _FakeDeviceAuthClient(
        claimsToReturn: {
          'cid': _companyId,
          'role': 'device',
          'did': _deviceId,
          'bid': _otherBranchId,
        },
      );
      final service3 = DeviceActivationService(
        storage: InMemoryDeviceIdentityStorage(),
        authClient: auth3,
        deviceRecordClient: _FakeDeviceRecordClient(),
        telemetry: const NoopTelemetryService(),
      );
      await expectLater(
        service3.activateFromCode(_samplePayload().toActivationCode()),
        throwsA(
          isA<DeviceActivationException>().having(
            (e) => e.code,
            'code',
            DeviceActivationErrorCode.claimsMismatch,
          ),
        ),
      );
      expect(auth3.signOutCalls, 1);
    });

    test(
      'refuses silent overwrite of existing company or active device identity',
      () async {
        final existingActive = DeviceIdentity(
          companyId: _companyId,
          deviceId: _deviceId,
          branchId: _branchId,
          invoicePrefix: 'D1',
          label: 'كاشير 1',
          activatedAtMs: 1732722368491,
        );
        final storage = InMemoryDeviceIdentityStorage(initial: existingActive);
        final auth = _FakeDeviceAuthClient();
        final service = DeviceActivationService(
          storage: storage,
          authClient: auth,
          deviceRecordClient: _FakeDeviceRecordClient(),
          telemetry: const NoopTelemetryService(),
        );

        // Cross-company reactivation is refused without touching Auth.
        await expectLater(
          service.activateFromCode(
            _samplePayload(companyId: _otherCompanyId).toActivationCode(),
          ),
          throwsA(
            isA<DeviceActivationException>().having(
              (e) => e.code,
              'code',
              DeviceActivationErrorCode.alreadyActivated,
            ),
          ),
        );
        expect(auth.signedInTokens, isEmpty);
        expect(await storage.read(), equals(existingActive));

        // Different deviceId while active is refused.
        await expectLater(
          service.activateFromCode(
            _samplePayload(deviceId: _otherDeviceId).toActivationCode(),
          ),
          throwsA(
            isA<DeviceActivationException>().having(
              (e) => e.code,
              'code',
              DeviceActivationErrorCode.alreadyActivated,
            ),
          ),
        );
        expect(auth.signedInTokens, isEmpty);

        // Even when revoked, cross-company reactivation is still refused.
        await service.markRevoked();
        await expectLater(
          service.activateFromCode(
            _samplePayload(companyId: _otherCompanyId).toActivationCode(),
          ),
          throwsA(
            isA<DeviceActivationException>().having(
              (e) => e.code,
              'code',
              DeviceActivationErrorCode.alreadyActivated,
            ),
          ),
        );

        // When revoked, same-company reactivation with a new deviceId succeeds.
        final authNewDev = _FakeDeviceAuthClient(
          claimsToReturn: {
            'cid': _companyId,
            'role': 'device',
            'did': _otherDeviceId,
            'bid': _branchId,
          },
        );
        final serviceSameCo = DeviceActivationService(
          storage: storage,
          authClient: authNewDev,
          deviceRecordClient: _FakeDeviceRecordClient(
            record: _sampleRemoteRecord(
              deviceId: _otherDeviceId,
              invoicePrefix: 'D2',
              label: 'كاشير جديد 2',
            ),
          ),
          telemetry: const NoopTelemetryService(),
        );
        final reactivated = await serviceSameCo.activateFromCode(
          _samplePayload(
            deviceId: _otherDeviceId,
            invoicePrefix: 'D2',
          ).toActivationCode(),
        );
        expect(reactivated.deviceId, _otherDeviceId);
        expect(reactivated.invoicePrefix, 'D2');
        expect(reactivated.isRevoked, isFalse);
      },
    );

    test('activation succeeds fail-open even if telemetry throws', () async {
      final storage = InMemoryDeviceIdentityStorage();
      final auth = _FakeDeviceAuthClient();
      final telemetry = _RecordingTelemetry(throwOnSetContext: true);
      final service = DeviceActivationService(
        storage: storage,
        authClient: auth,
        deviceRecordClient: _FakeDeviceRecordClient(),
        telemetry: telemetry,
      );

      final identity = await service.activateFromCode(
        _samplePayload().toActivationCode(),
      );

      expect(identity.deviceId, _deviceId);
      expect(await storage.read(), equals(identity));
    });

    test(
      'loadStoredIdentity restores device context fail-open on cold start',
      () async {
        final stored = DeviceIdentity(
          companyId: _companyId,
          deviceId: _deviceId,
          branchId: _branchId,
          invoicePrefix: 'D2',
          label: 'كاشير 2',
          activatedAtMs: 1732722368491,
        );
        final storage = InMemoryDeviceIdentityStorage(initial: stored);
        final telemetry = _RecordingTelemetry();
        final service = DeviceActivationService(
          storage: storage,
          authClient: _FakeDeviceAuthClient(),
          deviceRecordClient: _FakeDeviceRecordClient(),
          telemetry: telemetry,
        );

        final loaded = await service.loadStoredIdentity();
        expect(loaded, equals(stored));
        expect(telemetry.deviceContexts, hasLength(1));
        expect(telemetry.deviceContexts.single.deviceId, _deviceId);

        // Failing storage fails open to null so offline POS never crashes.
        final brokenService = DeviceActivationService(
          storage: _ThrowingDeviceStorage(),
          authClient: _FakeDeviceAuthClient(),
          deviceRecordClient: _FakeDeviceRecordClient(),
          telemetry: telemetry,
        );
        expect(await brokenService.loadStoredIdentity(), isNull);
      },
    );

    test('syncDeviceStatus observes server revocation while preserving '
        'local identity', () async {
      final stored = DeviceIdentity(
        companyId: _companyId,
        deviceId: _deviceId,
        branchId: _branchId,
        invoicePrefix: 'D1',
        label: 'كاشير 1',
        activatedAtMs: 1732722368491,
      );
      final storage = InMemoryDeviceIdentityStorage(initial: stored);
      final auth = _FakeDeviceAuthClient();
      final records = _FakeDeviceRecordClient(
        record: _sampleRemoteRecord(status: 'revoked'),
      );
      final service = DeviceActivationService(
        storage: storage,
        authClient: auth,
        deviceRecordClient: records,
        telemetry: const NoopTelemetryService(),
      );

      final synced = await service.syncDeviceStatus();
      expect(auth.refreshCalls, 1);
      expect(synced?.isRevoked, isTrue);
      expect(synced?.invoicePrefix, 'D1');
      expect((await storage.read())?.isRevoked, isTrue);

      // Offline fetch error fails open and preserves stored identity.
      final offlineService = DeviceActivationService(
        storage: storage,
        authClient: auth,
        deviceRecordClient: _FakeDeviceRecordClient(
          fetchError: StateError('offline'),
        ),
        telemetry: const NoopTelemetryService(),
      );
      expect((await offlineService.syncDeviceStatus())?.deviceId, _deviceId);
    });

    test('deactivate requires manager authorization and blocks when pending '
        'outbox rows exist', () async {
      final stored = DeviceIdentity(
        companyId: _companyId,
        deviceId: _deviceId,
        branchId: _branchId,
        invoicePrefix: 'D1',
        label: 'كاشير 1',
        activatedAtMs: 1732722368491,
      );
      final storage = InMemoryDeviceIdentityStorage(initial: stored);
      final auth = _FakeDeviceAuthClient(throwOnSignOut: true);
      var pendingCount = 3;
      final service = DeviceActivationService(
        storage: storage,
        authClient: auth,
        deviceRecordClient: _FakeDeviceRecordClient(),
        telemetry: const NoopTelemetryService(),
        pendingOutboxCount: () async => pendingCount,
      );

      // Unauthorized call is rejected.
      await expectLater(
        service.deactivate(managerAuthorized: false),
        throwsA(
          isA<DeviceActivationException>().having(
            (e) => e.code,
            'code',
            DeviceActivationErrorCode.authorizationRequired,
          ),
        ),
      );
      expect(await storage.read(), equals(stored));

      // Authorized call with pending outbox fails (`sync-strategy §3.2`).
      await expectLater(
        service.deactivate(managerAuthorized: true),
        throwsA(
          isA<DeviceActivationException>().having(
            (e) => e.code,
            'code',
            DeviceActivationErrorCode.pendingSyncExists,
          ),
        ),
      );
      expect(await storage.read(), equals(stored));

      // Once outbox is drained, authorized deactivate clears local storage
      // cleanly even if signOut fails offline.
      pendingCount = 0;
      await service.deactivate(managerAuthorized: true);
      expect(auth.signOutCalls, 1);
      expect(await storage.read(), isNull);
    });
  });

  group('DeviceActivationScreen & offline bootstrap', () {
    testWidgets('activates device from entered code, shows activated details, '
        'and hides unlink from cashiers by default', (tester) async {
      final storage = InMemoryDeviceIdentityStorage();
      final auth = _FakeDeviceAuthClient();
      final telemetry = _RecordingTelemetry();
      DeviceIdentity? callbackIdentity;

      await tester.pumpWidget(
        _wrapScreen(
          storage: storage,
          authClient: auth,
          telemetry: telemetry,
          child: DeviceActivationScreen(
            onActivated: (identity) => callbackIdentity = identity,
          ),
        ),
      );
      await tester.pump();

      expect(find.text('الجهاز غير مفعّل بعد'), findsOneWidget);

      await tester.enterText(
        find.byType(TextField),
        _samplePayload().toActivationCode(),
      );
      final activateBtn = find.widgetWithText(FilledButton, 'تفعيل الجهاز');
      await tester.ensureVisible(activateBtn);
      await tester.tap(activateBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('الجهاز مفعّل ومتصل بالفرع'), findsOneWidget);
      expect(find.text('كاشير 1'), findsOneWidget);
      expect(find.text('فرع المعادي'), findsOneWidget);
      // Hide unlink button when onAuthorizeDeactivate is null (cashiers).
      expect(find.text('فصل الجهاز (بصلاحية المدير)'), findsNothing);
      expect(callbackIdentity?.deviceId, _deviceId);
      expect(telemetry.deviceContexts, hasLength(1));
    });

    testWidgets('shows inline Arabic error on invalid code and allows '
        'offline continuation', (tester) async {
      final storage = InMemoryDeviceIdentityStorage();
      final auth = _FakeDeviceAuthClient(
        signInError: const DeviceActivationException(
          code: DeviceActivationErrorCode.networkUnavailable,
          message:
              'لا يوجد اتصال بالإنترنت. '
              'يمكنك المتابعة في الوضع الأوفلاين والتفعيل لاحقاً.',
        ),
      );
      var continuedOffline = false;

      await tester.pumpWidget(
        _wrapScreen(
          storage: storage,
          authClient: auth,
          child: DeviceActivationScreen(
            onContinueOffline: () => continuedOffline = true,
          ),
        ),
      );
      await tester.pump();

      final activateBtn = find.widgetWithText(FilledButton, 'تفعيل الجهاز');
      await tester.enterText(find.byType(TextField), 'BAD-CODE');
      await tester.ensureVisible(activateBtn);
      await tester.tap(activateBtn);
      await tester.pump();

      expect(
        find.text('صيغة كود التفعيل غير معروفة. تأكد من نسخ الكود بالكامل.'),
        findsOneWidget,
      );

      // Even when network is unavailable, operator can continue offline.
      await tester.enterText(
        find.byType(TextField),
        _samplePayload().toActivationCode(),
      );
      await tester.ensureVisible(activateBtn);
      await tester.tap(activateBtn);
      await tester.pump();

      expect(
        find.text(
          'لا يوجد اتصال بالإنترنت. '
          'يمكنك المتابعة في الوضع الأوفلاين والتفعيل لاحقاً.',
        ),
        findsOneWidget,
      );

      final offlineBtn = find.text('متابعة في الوضع الأوفلاين');
      await tester.ensureVisible(offlineBtn);
      await tester.tap(offlineBtn);
      await tester.pump();
      expect(continuedOffline, isTrue);
    });

    testWidgets('supports QR scan hook and manager-authorized unlink flow '
        'with pending outbox guard', (tester) async {
      final storage = InMemoryDeviceIdentityStorage();
      final auth = _FakeDeviceAuthClient();
      var managerApproved = false;
      var pendingCount = 2;

      await tester.pumpWidget(
        _wrapScreen(
          storage: storage,
          authClient: auth,
          pendingOutboxCount: () async => pendingCount,
          child: DeviceActivationScreen(
            onScanQr: () async => _samplePayload().toActivationCode(),
            onAuthorizeDeactivate: () async => managerApproved,
          ),
        ),
      );
      await tester.pump();

      final scanBtn = find.text('مسح رمز QR');
      await tester.ensureVisible(scanBtn);
      await tester.tap(scanBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('الجهاز مفعّل ومتصل بالفرع'), findsOneWidget);

      // Clear the activation success SnackBar before tapping the bottom
      // action button.
      ScaffoldMessenger.of(tester.element(find.byType(DeviceActivationScreen)))
          .clearSnackBars();
      await tester.pumpAndSettle();

      // 1. Manager rejects authorization -> stays activated.
      final unlinkBtn = find.text('فصل الجهاز (بصلاحية المدير)');
      await tester.scrollUntilVisible(
        unlinkBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(unlinkBtn);
      await tester.pumpAndSettle();

      expect(find.text('فصل الجهاز بصلاحية المدير؟'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'فصل الجهاز'));
      await tester.pumpAndSettle();
      expect(find.text('الجهاز مفعّل ومتصل بالفرع'), findsOneWidget);

      // 2. Manager approves, but pending outbox rows > 0 -> blocked!
      managerApproved = true;
      await tester.tap(unlinkBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'فصل الجهاز'));
      await tester.pumpAndSettle();
      expect(find.text('الجهاز مفعّل ومتصل بالفرع'), findsOneWidget);
      expect(await storage.read(), isNotNull);

      // Clear the pending-outbox SnackBar before the next tap.
      ScaffoldMessenger.of(tester.element(find.byType(DeviceActivationScreen)))
          .clearSnackBars();
      await tester.pumpAndSettle();

      // 3. Outbox drained -> manager-authorized unlink clears identity.
      pendingCount = 0;
      await tester.tap(unlinkBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'فصل الجهاز'));
      await tester.pumpAndSettle();

      expect(find.text('الجهاز غير مفعّل بعد'), findsOneWidget);
      expect(await storage.read(), isNull);
    });

    testWidgets('buildBootstrappedApp restores persisted device identity '
        'and shows prefix on HomeScreen', (tester) async {
      final stored = DeviceIdentity(
        companyId: _companyId,
        deviceId: _deviceId,
        branchId: _branchId,
        invoicePrefix: 'D3',
        label: 'كاشير 3',
        branchName: 'فرع مدينة نصر',
        activatedAtMs: 1732722368491,
      );
      final storage = InMemoryDeviceIdentityStorage(initial: stored);
      final telemetry = _RecordingTelemetry();
      final remoteConfig = InMemoryRemoteConfigService();
      addTearDown(remoteConfig.dispose);

      final bootstrapper = DefaultFirebaseBootstrapper(
        skipFirebaseCoreInit: true,
        telemetryFactory: (_) async => telemetry,
        appCheckFactory: (_) => const NoopAppCheckService(),
        remoteConfigFactory: (_) => remoteConfig,
        deviceStorageFactory: (_) => storage,
      );

      final app = await buildBootstrappedApp(
        config: AppConfig.fromEnvironment(AppFlavor.dev),
        bootstrapper: bootstrapper,
        overrides: [
          lowStockProvider.overrideWith(
            (ref) => Stream.value(const <LowStockItem>[]),
          ),
          pendingSyncCountProvider.overrideWith((ref) => Stream.value(0)),
          syncStatusSnapshotProvider.overrideWith(
            (ref) => Stream.value(const SyncStatusSnapshot(pendingCount: 0)),
          ),
          syncLifecycleProvider.overrideWithValue(
            SyncLifecycleController(isActive: false),
          ),
        ],
      );

      await tester.pumpWidget(app);
      await tester.pump();
      await tester.pump();

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.textContaining('D3'), findsOneWidget);
      expect(find.text('فرع مدينة نصر'), findsOneWidget);
      expect(telemetry.deviceContexts, hasLength(1));
      expect(telemetry.deviceContexts.single.deviceId, _deviceId);
      expect(telemetry.deviceContexts.single.companyId, _companyId);
      expect(telemetry.deviceContexts.single.branchId, _branchId);
    });

    test(
      'DeviceIdentity validates fields, equality, hashCode, and toString',
      () {
        expect(
          () => DeviceIdentity(
            companyId: _companyId,
            deviceId: 'bad-id',
            branchId: _branchId,
            invoicePrefix: 'D1',
            label: 'POS',
            activatedAtMs: 1000,
          ),
          throwsArgumentError,
        );
        expect(
          () => DeviceIdentity(
            companyId: _companyId,
            deviceId: _deviceId,
            branchId: 'bad-branch',
            invoicePrefix: 'D1',
            label: 'POS',
            activatedAtMs: 1000,
          ),
          throwsArgumentError,
        );
        expect(
          () => DeviceIdentity(
            companyId: _companyId,
            deviceId: _deviceId,
            branchId: _branchId,
            invoicePrefix: 'D1',
            label: '   ',
            activatedAtMs: 1000,
          ),
          throwsArgumentError,
        );
        expect(
          () => DeviceIdentity(
            companyId: _companyId,
            deviceId: _deviceId,
            branchId: _branchId,
            invoicePrefix: 'D1',
            label: 'POS',
            activatedAtMs: -1,
          ),
          throwsArgumentError,
        );
        expect(
          () => DeviceIdentity.fromJson(const <String, dynamic>{'v': 2}),
          throwsFormatException,
        );

        final a = DeviceIdentity(
          companyId: _companyId,
          deviceId: _deviceId,
          branchId: _branchId,
          invoicePrefix: 'D1',
          label: 'كاشير 1',
          activatedAtMs: 1000,
        );
        final b = a.copyWith();
        expect(a, equals(b));
        expect(a.hashCode, equals(b.hashCode));
        expect(a.toString(), contains(_deviceId));
      },
    );

    test('DeviceActivationNotifier supports reload, syncStatus, and '
        'markRevoked', () async {
      final storage = InMemoryDeviceIdentityStorage();
      final identity = DeviceIdentity(
        companyId: _companyId,
        deviceId: _deviceId,
        branchId: _branchId,
        invoicePrefix: 'D1',
        label: 'كاشير 1',
        activatedAtMs: 1700000000000,
      );
      await storage.write(identity);

      final records = _FakeDeviceRecordClient(
        record: _sampleRemoteRecord(status: 'revoked'),
      );

      final container = ProviderContainer(
        overrides: [
          deviceIdentityStorageProvider.overrideWithValue(storage),
          deviceAuthClientProvider.overrideWithValue(_FakeDeviceAuthClient()),
          deviceRecordClientProvider.overrideWithValue(records),
          telemetryServiceProvider.overrideWithValue(
            const NoopTelemetryService(),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container.read(deviceActivationProvider.notifier).reload();
      expect(container.read(deviceActivationProvider).isActivated, isTrue);

      await container.read(deviceActivationProvider.notifier).syncStatus();
      expect(container.read(deviceActivationProvider).isRevoked, isTrue);

      // Re-write active identity and markRevoked explicitly.
      await storage.write(identity);
      await container.read(deviceActivationProvider.notifier).reload();
      await container.read(deviceActivationProvider.notifier).markRevoked();
      expect(container.read(deviceActivationProvider).isRevoked, isTrue);
    });
  });
}
