import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/config/app_flavor.dart';
import 'package:tashil_erp/core/config/remote_config_service.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/firebase/app_check_service.dart';
import 'package:tashil_erp/core/firebase/firebase_bootstrap.dart';
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/features/home/home_screen.dart';
import 'package:tashil_erp/firebase_options_dev.dart';
import 'package:tashil_erp/firebase_options_prod.dart';
import 'package:tashil_erp/main.dart';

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
  _FakeFirebaseBootstrapper({
    AppCheckService? appCheck,
    InMemoryRemoteConfigService? remoteConfig,
  }) : appCheck = appCheck ?? const NoopAppCheckService(),
       remoteConfig = remoteConfig ?? InMemoryRemoteConfigService();

  final AppCheckService appCheck;
  final InMemoryRemoteConfigService remoteConfig;
  final List<AppConfig> initializedConfigs = [];

  @override
  Future<FirebaseBootstrapResult> initialize(AppConfig config) async {
    initializedConfigs.add(config);
    await appCheck.activate();
    await remoteConfig.initialize();
    return FirebaseBootstrapResult(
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
  });

  group('Firebase bootstrap', () {
    testWidgets(
      'boots TashilApp cleanly with fake Firebase, App Check, and Remote Config',
      (tester) async {
        final remoteConfig = InMemoryRemoteConfigService();
        addTearDown(remoteConfig.dispose);
        final fakeFirebase = _FakeFirebaseBootstrapper(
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
              (ref) => Stream.value(const <Product>[]),
            ),
            pendingSyncCountProvider.overrideWith((ref) => Stream.value(0)),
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
        expect(remoteConfig.initialized, isTrue);
        expect(find.byType(TashilApp), findsOneWidget);
        expect(find.byType(HomeScreen), findsOneWidget);
        expect(find.text('تسهيل ERP'), findsOneWidget);
        expect(find.text('عمليات في انتظار المزامنة'), findsOneWidget);
        expect(find.text('0'), findsOneWidget);
        expect(find.text('لا يوجد'), findsOneWidget);
      },
    );

    testWidgets(
      'boots TashilApp cleanly when App Check and Remote Config fail at startup',
      (tester) async {
        final config = AppConfig.fromEnvironment(AppFlavor.prod);
        final bootstrapper = DefaultFirebaseBootstrapper(
          skipFirebaseCoreInit: true,
          appCheckFactory: (_) => _ThrowingAppCheck(),
          remoteConfigFactory: (_) => _ThrowingRemoteConfig(),
        );

        final app = await buildBootstrappedApp(
          config: config,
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

        expect(find.byType(TashilApp), findsOneWidget);
        expect(find.byType(HomeScreen), findsOneWidget);
        expect(find.text('تسهيل ERP'), findsOneWidget);
      },
    );
  });
}
