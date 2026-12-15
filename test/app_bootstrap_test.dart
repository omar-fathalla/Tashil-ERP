import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_storage.dart';
import 'package:tashil_erp/core/config/app_flavor.dart';
import 'package:tashil_erp/core/config/remote_config_service.dart';
import 'package:tashil_erp/core/firebase/app_check_service.dart';
import 'package:tashil_erp/core/firebase/firebase_bootstrap.dart';
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/core/telemetry/telemetry_service.dart';
import 'package:tashil_erp/features/home/home_screen.dart';
import 'package:tashil_erp/firebase_options_dev.dart';
import 'package:tashil_erp/firebase_options_prod.dart';
import 'package:tashil_erp/main.dart';

class _RecordingTelemetry extends NoopTelemetryService {
  new({this.throwOnBootstrapInit = false});

  final bool throwOnBootstrapInit;
  final List<(int durationMs, String flavor)> bootstraps = [];
  final List<(Object error, String? reason, bool fatal)> recordedErrors = [];

  @override
  Future<void> recordBootstrapInit({
    required int durationMs,
    required String flavor,
  }) async {
    if (throwOnBootstrapInit) {
      throw StateError('bootstrap trace failed');
    }
    bootstraps.add((durationMs, flavor));
  }

  @override
  Future<void> recordError(
    Object error,
    StackTrace stackTrace, {
    String? reason,
    bool fatal = false,
  }) async {
    recordedErrors.add((error, reason, fatal));
  }
}

class _ThrowingAppCheck implements AppCheckService {
  @override
  AppCheckMode get mode => AppCheckMode.playIntegrity;

  @override
  bool get isActivated => false;

  @override
  Future<void> activate() async {
    throw StateError('Google Play services unavailable');
  }
}

class _ThrowingRemoteConfig extends InMemoryRemoteConfigService {
  @override
  Future<void> initialize() async {
    throw StateError('Remote Config init failed');
  }
}

class _FakeFirebaseBootstrapper implements FirebaseBootstrapper {
  new({
    _RecordingTelemetry? telemetry,
    AppCheckService? appCheck,
    InMemoryRemoteConfigService? remoteConfig,
  }) : telemetry = telemetry ?? _RecordingTelemetry(),
       appCheck = appCheck ?? const NoopAppCheckService(),
       remoteConfig = remoteConfig ?? InMemoryRemoteConfigService();

  final _RecordingTelemetry telemetry;
  final AppCheckService appCheck;
  final InMemoryRemoteConfigService remoteConfig;
  final List<AppConfig> initializedConfigs = [];

  @override
  Future<FirebaseBootstrapResult> initialize(AppConfig config) async {
    initializedConfigs.add(config);
    await appCheck.activate();
    await remoteConfig.initialize();
    return FirebaseBootstrapResult(
      telemetry: telemetry,
      appCheck: appCheck,
      remoteConfig: remoteConfig,
    );
  }
}

void main() {
  group('AppConfig', () {
    test('dev flavor uses tashil-erp-dev and honors emulator flags', () {
      final config = AppConfig.fromEnvironment(
        AppFlavor.dev,
        useEmulator: true,
        emulatorHost: '127.0.0.1',
      );

      expect(config.isDev, isTrue);
      expect(config.isProd, isFalse);
      expect(config.projectId, 'tashil-erp-dev');
      expect(config.firebaseOptions, DefaultFirebaseOptionsDev.android);
      expect(config.functionsRegion, 'europe-west1');
      expect(config.useEmulator, isTrue);
      expect(config.emulatorHost, '127.0.0.1');
    });

    test('prod flavor uses tashil-erp-prod and never enables emulators', () {
      final config = AppConfig.fromEnvironment(
        AppFlavor.prod,
        useEmulator: true,
        emulatorHost: '127.0.0.1',
      );

      expect(config.isProd, isTrue);
      expect(config.isDev, isFalse);
      expect(config.projectId, 'tashil-erp-prod');
      expect(config.firebaseOptions, DefaultFirebaseOptionsProd.android);
      expect(config.functionsRegion, 'europe-west1');
      expect(config.useEmulator, isFalse);
    });

    test('empty emulatorHost falls back to Android loopback 10.0.2.2', () {
      final config = AppConfig.fromEnvironment(
        AppFlavor.dev,
        useEmulator: true,
        emulatorHost: '   ',
      );

      expect(config.emulatorHost, '10.0.2.2');
    });

    test('appConfigProvider throws when read without bootstrap override', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(() => container.read(appConfigProvider), throwsA(isA<Object>()));
    });
  });

  group('Firebase bootstrap', () {
    testWidgets(
      'boots TashilApp cleanly with fake Firebase, telemetry, App Check, '
      'and Remote Config',
      (tester) async {
        final telemetry = _RecordingTelemetry();
        final remoteConfig = InMemoryRemoteConfigService();
        addTearDown(remoteConfig.dispose);
        final fakeFirebase = _FakeFirebaseBootstrapper(
          telemetry: telemetry,
          remoteConfig: remoteConfig,
        );
        final config = AppConfig.fromEnvironment(
          AppFlavor.dev,
          useEmulator: true,
        );

        final app = await buildBootstrappedApp(
          config: config,
          bootstrapper: fakeFirebase,
          overrides: [
            lowStockProvider.overrideWith(
              (ref) => Stream.value(const <LowStockItem>[]),
            ),
            pendingSyncCountProvider.overrideWith((ref) => Stream.value(0)),
            syncStatusSnapshotProvider.overrideWith(
              (ref) => Stream.value(const SyncStatusSnapshot(pendingCount: 0)),
            ),
          ],
        );

        await tester.pumpWidget(app);
        await tester.pump();
        await tester.pump();

        expect(fakeFirebase.initializedConfigs, hasLength(1));
        expect(
          fakeFirebase.initializedConfigs.single.projectId,
          'tashil-erp-dev',
        );
        expect(fakeFirebase.initializedConfigs.single.useEmulator, isTrue);
        expect(telemetry.bootstraps, hasLength(1));
        expect(telemetry.bootstraps.single.$1, greaterThanOrEqualTo(0));
        expect(telemetry.bootstraps.single.$2, 'dev');
        expect(remoteConfig.initialized, isTrue);
        expect(find.byType(TashilApp), findsOneWidget);
        expect(find.byType(HomeScreen), findsOneWidget);
        expect(find.text('تسهيل ERP'), findsOneWidget);
        expect(find.text('عمليات في انتظار المزامنة'), findsOneWidget);
        expect(find.text('0'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('لا يوجد'),
          120,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('لا يوجد'), findsOneWidget);
      },
    );

    testWidgets('boots TashilApp even if bootstrap_init telemetry throws', (
      tester,
    ) async {
      final telemetry = _RecordingTelemetry(throwOnBootstrapInit: true);
      final remoteConfig = InMemoryRemoteConfigService();
      addTearDown(remoteConfig.dispose);
      final fakeFirebase = _FakeFirebaseBootstrapper(
        telemetry: telemetry,
        remoteConfig: remoteConfig,
      );
      final config = AppConfig.fromEnvironment(AppFlavor.dev);

      final app = await buildBootstrappedApp(
        config: config,
        bootstrapper: fakeFirebase,
        overrides: [
          lowStockProvider.overrideWith(
            (ref) => Stream.value(const <LowStockItem>[]),
          ),
          pendingSyncCountProvider.overrideWith((ref) => Stream.value(0)),
          syncStatusSnapshotProvider.overrideWith(
            (ref) => Stream.value(const SyncStatusSnapshot(pendingCount: 0)),
          ),
        ],
      );

      await tester.pumpWidget(app);
      await tester.pump();

      expect(find.byType(HomeScreen), findsOneWidget);
    });

    testWidgets('boots TashilApp and records non-fatal errors when App Check '
        'and Remote Config fail', (tester) async {
      final telemetry = _RecordingTelemetry();
      final config = AppConfig.fromEnvironment(AppFlavor.prod);
      final bootstrapper = DefaultFirebaseBootstrapper(
        skipFirebaseCoreInit: true,
        telemetryFactory: (_) async => telemetry,
        appCheckFactory: (_) => _ThrowingAppCheck(),
        remoteConfigFactory: (_) => _ThrowingRemoteConfig(),
      );

      final app = await buildBootstrappedApp(
        config: config,
        bootstrapper: bootstrapper,
        overrides: [
          lowStockProvider.overrideWith(
            (ref) => Stream.value(const <LowStockItem>[]),
          ),
          pendingSyncCountProvider.overrideWith((ref) => Stream.value(0)),
          syncStatusSnapshotProvider.overrideWith(
            (ref) => Stream.value(const SyncStatusSnapshot(pendingCount: 0)),
          ),
        ],
      );

      await tester.pumpWidget(app);
      await tester.pump();
      await tester.pump();

      expect(telemetry.recordedErrors, hasLength(2));
      expect(telemetry.recordedErrors[0].$3, isFalse);
      expect(telemetry.recordedErrors[1].$3, isFalse);
      expect(find.byType(TashilApp), findsOneWidget);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.text('تسهيل ERP'), findsOneWidget);
    });

    test(
      'reuses existing default Firebase app without calling initializeApp',
      () async {
        var reuseCount = 0;
        var initCount = 0;
        final telemetry = _RecordingTelemetry();
        final remoteConfig = InMemoryRemoteConfigService();
        addTearDown(remoteConfig.dispose);
        final bootstrapper = DefaultFirebaseBootstrapper(
          hasFirebaseApps: () => true,
          reuseDefaultFirebaseApp: () => reuseCount++,
          initializeFirebaseApp: (_) async => initCount++,
          telemetryFactory: (_) async => telemetry,
          appCheckFactory: (_) => const NoopAppCheckService(),
          remoteConfigFactory: (_) => remoteConfig,
          deviceStorageFactory: (_) => InMemoryDeviceIdentityStorage(),
        );

        await bootstrapper.initialize(AppConfig.fromEnvironment(AppFlavor.dev));

        expect(reuseCount, 1);
        expect(initCount, 0);
        expect(telemetry.bootstraps, isEmpty);
      },
    );

    test('initializes Firebase app when Firebase.apps is empty', () async {
      var reuseCount = 0;
      final initializedOptions = <FirebaseOptions>[];
      final telemetry = _RecordingTelemetry();
      final remoteConfig = InMemoryRemoteConfigService();
      addTearDown(remoteConfig.dispose);
      final bootstrapper = DefaultFirebaseBootstrapper(
        hasFirebaseApps: () => false,
        reuseDefaultFirebaseApp: () => reuseCount++,
        initializeFirebaseApp: (options) async {
          initializedOptions.add(options);
        },
        telemetryFactory: (_) async => telemetry,
        appCheckFactory: (_) => const NoopAppCheckService(),
        remoteConfigFactory: (_) => remoteConfig,
        deviceStorageFactory: (_) => InMemoryDeviceIdentityStorage(),
      );

      await bootstrapper.initialize(AppConfig.fromEnvironment(AppFlavor.dev));

      expect(reuseCount, 0);
      expect(initializedOptions, [DefaultFirebaseOptionsDev.android]);
    });

    test('reuses default app on duplicate-app race and rethrows other Firebase '
        'errors', () async {
      var reuseCount = 0;
      final remoteConfig = InMemoryRemoteConfigService();
      addTearDown(remoteConfig.dispose);

      final duplicateBootstrapper = DefaultFirebaseBootstrapper(
        hasFirebaseApps: () => false,
        reuseDefaultFirebaseApp: () => reuseCount++,
        initializeFirebaseApp: (_) async =>
            throw FirebaseException(plugin: 'core', code: 'duplicate-app'),
        telemetryFactory: (_) async => _RecordingTelemetry(),
        appCheckFactory: (_) => const NoopAppCheckService(),
        remoteConfigFactory: (_) => remoteConfig,
        deviceStorageFactory: (_) => InMemoryDeviceIdentityStorage(),
      );

      await duplicateBootstrapper.initialize(
        AppConfig.fromEnvironment(AppFlavor.dev),
      );
      expect(reuseCount, 1);

      final fatalBootstrapper = DefaultFirebaseBootstrapper(
        hasFirebaseApps: () => false,
        reuseDefaultFirebaseApp: () => reuseCount++,
        initializeFirebaseApp: (_) async =>
            throw FirebaseException(plugin: 'core', code: 'invalid-api-key'),
        telemetryFactory: (_) async => _RecordingTelemetry(),
        appCheckFactory: (_) => const NoopAppCheckService(),
        remoteConfigFactory: (_) => remoteConfig,
        deviceStorageFactory: (_) => InMemoryDeviceIdentityStorage(),
      );

      await expectLater(
        fatalBootstrapper.initialize(AppConfig.fromEnvironment(AppFlavor.dev)),
        throwsA(
          isA<FirebaseException>().having(
            (error) => error.code,
            'code',
            'invalid-api-key',
          ),
        ),
      );
    });
  });
}
