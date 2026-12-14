import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/config/app_flavor.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/firebase/firebase_bootstrap.dart';
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/core/telemetry/telemetry_service.dart';
import 'package:tashil_erp/features/home/home_screen.dart';
import 'package:tashil_erp/firebase_options_dev.dart';
import 'package:tashil_erp/firebase_options_prod.dart';
import 'package:tashil_erp/main.dart';

class _RecordingTelemetry extends NoopTelemetryService {
  _RecordingTelemetry({this.throwOnBootstrapInit = false});

  final bool throwOnBootstrapInit;
  final List<(int durationMs, String flavor)> bootstraps = [];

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
}

class _FakeFirebaseBootstrapper implements FirebaseBootstrapper {
  _FakeFirebaseBootstrapper(this.telemetry);

  final _RecordingTelemetry telemetry;
  final List<AppConfig> initializedConfigs = [];

  @override
  Future<TelemetryService> initialize(AppConfig config) async {
    initializedConfigs.add(config);
    return telemetry;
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
    testWidgets('boots TashilApp cleanly with fake Firebase and telemetry', (
      tester,
    ) async {
      final telemetry = _RecordingTelemetry();
      final fakeFirebase = _FakeFirebaseBootstrapper(telemetry);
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
      expect(telemetry.bootstraps, hasLength(1));
      expect(telemetry.bootstraps.single.$1, greaterThanOrEqualTo(0));
      expect(telemetry.bootstraps.single.$2, 'dev');
      expect(find.byType(TashilApp), findsOneWidget);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.text('تسهيل ERP'), findsOneWidget);
      expect(find.text('عمليات في انتظار المزامنة'), findsOneWidget);
      expect(find.text('0'), findsOneWidget);
      expect(find.text('لا يوجد'), findsOneWidget);
    });

    testWidgets('boots TashilApp even if bootstrap_init telemetry throws', (
      tester,
    ) async {
      final telemetry = _RecordingTelemetry(throwOnBootstrapInit: true);
      final fakeFirebase = _FakeFirebaseBootstrapper(telemetry);
      final config = AppConfig.fromEnvironment(AppFlavor.dev);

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

      expect(find.byType(HomeScreen), findsOneWidget);
    });
  });
}
