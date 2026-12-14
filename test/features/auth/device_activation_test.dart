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
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/firebase/app_check_service.dart';
import 'package:tashil_erp/core/firebase/firebase_bootstrap.dart';
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/core/telemetry/telemetry_service.dart';
import 'package:tashil_erp/features/auth/presentation/device_activation_screen.dart';
import 'package:tashil_erp/features/home/home_screen.dart';

const _companyId = '01JCOMPANYA000000000000001';
const _deviceId = '01JDEVICE00000000000000001';
const _branchId = '01JBRANCH00000000000000001';
const _otherBranchId = '01JBRANCH00000000000000002';
const _customToken = 'eyJhbGciOiJSUzI1NiIsInR5cCI6IkpXVCJ9.fake.device.token';

DeviceActivationPayload _samplePayload() => DeviceActivationPayload(
  companyId: _companyId,
  deviceId: _deviceId,
  branchId: _branchId,
  invoicePrefix: 'D1',
  customToken: _customToken,
  label: 'كاشير 1',
  companyName: 'سوبر ماركت تسهيل',
  branchName: 'فرع المعادي',
);

class _FakeDeviceAuthClient implements DeviceAuthClient {
  _FakeDeviceAuthClient({
    Map<String, dynamic>? claimsToReturn,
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
  final Object? signInError;
  final bool throwOnSignOut;

  final List<String> signedInTokens = [];
  int signOutCalls = 0;
  String? _uid;

  @override
  String? get currentUid => _uid;

  @override
  Future<Map<String, dynamic>> signInWithCustomToken(String customToken) async {
    signedInTokens.add(customToken);
    if (signInError != null) {
      throw signInError!;
    }
    _uid = 'device_${_claimsToReturn['did'] ?? 'unknown'}';
    return _claimsToReturn;
  }

  @override
  Future<Map<String, dynamic>?> refreshIdTokenClaims() async =>
      _uid == null ? null : _claimsToReturn;

  @override
  Future<void> signOut() async {
    signOutCalls += 1;
    if (throwOnSignOut) {
      throw StateError('offline signOut failure');
    }
    _uid = null;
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
  _RecordingTelemetry({this.throwOnSetContext = false});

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
  TelemetryService? telemetry,
  DeviceIdentity? initialIdentity,
}) {
  return ProviderScope(
    overrides: [
      deviceIdentityStorageProvider.overrideWithValue(storage),
      deviceAuthClientProvider.overrideWithValue(authClient),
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
    test('authenticates via custom token, verifies claims, persists identity, and wires Telemetry', () async {
      final storage = InMemoryDeviceIdentityStorage();
      final auth = _FakeDeviceAuthClient();
      final telemetry = _RecordingTelemetry();
      final service = DeviceActivationService(
        storage: storage,
        authClient: auth,
        telemetry: telemetry,
        clock: () =>
            DateTime.fromMillisecondsSinceEpoch(1732722368491, isUtc: true),
      );

      final identity = await service.activateFromCode(
        _samplePayload().toActivationCode(),
      );

      expect(auth.signedInTokens, [_customToken]);
      expect(identity.companyId, _companyId);
      expect(identity.deviceId, _deviceId);
      expect(identity.branchId, _branchId);
      expect(identity.invoicePrefix, 'D1');
      expect(identity.activatedAtMs, 1732722368491);
      expect(await storage.read(), equals(identity));
      expect(telemetry.deviceContexts, hasLength(1));
      expect(telemetry.deviceContexts.single.deviceId, _deviceId);
      expect(telemetry.deviceContexts.single.companyId, _companyId);
      expect(telemetry.deviceContexts.single.branchId, _branchId);
    });

    test('rejects activation and signs out when server custom claims do not match payload', () async {
      final storage = InMemoryDeviceIdentityStorage();
      final auth = _FakeDeviceAuthClient(
        claimsToReturn: {
          'cid': _companyId,
          'role': 'device',
          'did': _deviceId,
          'bid': _otherBranchId, // mismatch!
        },
      );
      final telemetry = _RecordingTelemetry();
      final service = DeviceActivationService(
        storage: storage,
        authClient: auth,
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
    });

    test('activation succeeds fail-open even if telemetry throws', () async {
      final storage = InMemoryDeviceIdentityStorage();
      final auth = _FakeDeviceAuthClient();
      final telemetry = _RecordingTelemetry(throwOnSetContext: true);
      final service = DeviceActivationService(
        storage: storage,
        authClient: auth,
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
          telemetry: telemetry,
        );
        expect(await brokenService.loadStoredIdentity(), isNull);
      },
    );

    test(
      'markRevoked preserves identity metadata and deactivate clears offline',
      () async {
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
        final service = DeviceActivationService(
          storage: storage,
          authClient: auth,
          telemetry: const NoopTelemetryService(),
        );

        final revoked = await service.markRevoked();
        expect(revoked?.isRevoked, isTrue);
        expect(revoked?.invoicePrefix, 'D1');
        expect((await storage.read())?.isRevoked, isTrue);

        // Even when signOut throws offline, local storage is cleared cleanly.
        await service.deactivate();
        expect(auth.signOutCalls, 1);
        expect(await storage.read(), isNull);
      },
    );
  });

  group('DeviceActivationScreen & offline bootstrap', () {
    testWidgets(
      'activates device from entered code and shows activated details',
      (tester) async {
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
        expect(callbackIdentity?.deviceId, _deviceId);
        expect(telemetry.deviceContexts, hasLength(1));
      },
    );

    testWidgets(
      'shows inline Arabic error on invalid code and allows offline continuation',
      (tester) async {
        final storage = InMemoryDeviceIdentityStorage();
        final auth = _FakeDeviceAuthClient(
          signInError: const DeviceActivationException(
            code: DeviceActivationErrorCode.networkUnavailable,
            message: 'لا يوجد اتصال بالإنترنت. يمكنك المتابعة في الوضع الأوفلاين والتفعيل لاحقاً.',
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
            'لا يوجد اتصال بالإنترنت. يمكنك المتابعة في الوضع الأوفلاين والتفعيل لاحقاً.',
          ),
          findsOneWidget,
        );

        final offlineBtn = find.text('متابعة في الوضع الأوفلاين');
        await tester.ensureVisible(offlineBtn);
        await tester.tap(offlineBtn);
        await tester.pump();
        expect(continuedOffline, isTrue);
      },
    );

    testWidgets(
      'supports QR scan hook and confirmation dialog before unlinking device',
      (tester) async {
        final storage = InMemoryDeviceIdentityStorage();
        final auth = _FakeDeviceAuthClient();

        await tester.pumpWidget(
          _wrapScreen(
            storage: storage,
            authClient: auth,
            child: DeviceActivationScreen(
              onScanQr: () async => _samplePayload().toActivationCode(),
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

        // Tap unlink -> cancel keeps device activated.
        await tester.scrollUntilVisible(
          find.text('فصل الجهاز'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('فصل الجهاز'));
        await tester.pumpAndSettle();

        expect(find.text('فصل الجهاز عن المحل؟'), findsOneWidget);
        await tester.tap(find.text('إلغاء'));
        await tester.pumpAndSettle();
        expect(find.text('الجهاز مفعّل ومتصل بالفرع'), findsOneWidget);

        // Tap unlink -> confirm clears identity.
        await tester.tap(find.text('فصل الجهاز'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(TextButton, 'فصل الجهاز'));
        await tester.pumpAndSettle();

        expect(find.text('الجهاز غير مفعّل بعد'), findsOneWidget);
        expect(await storage.read(), isNull);
      },
    );

    testWidgets(
      'buildBootstrappedApp restores persisted device identity and shows prefix on HomeScreen',
      (tester) async {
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
              (ref) => Stream.value(const <Product>[]),
            ),
            pendingSyncCountProvider.overrideWith((ref) => Stream.value(0)),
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
      },
    );
  });
}
