import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/config/app_flavor.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/firebase/firebase_bootstrap.dart';
import 'package:tashil_erp/features/home/home_screen.dart';
import 'package:tashil_erp/firebase_options_dev.dart';
import 'package:tashil_erp/firebase_options_prod.dart';
import 'package:tashil_erp/main.dart';

import 'helpers/test_env.dart';

class _FakeFirebaseBootstrapper implements FirebaseBootstrapper {
  final List<AppConfig> initializedConfigs = [];

  @override
  Future<void> initialize(AppConfig config) async {
    initializedConfigs.add(config);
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
    testWidgets('boots TashilApp cleanly with fake Firebase (no network)', (
      tester,
    ) async {
      final env = TestEnv();
      addTearDown(env.dispose);

      final fakeFirebase = _FakeFirebaseBootstrapper();
      final config = AppConfig.fromEnvironment(
        AppFlavor.dev,
        useEmulator: true,
      );

      final app = await buildBootstrappedApp(
        config: config,
        bootstrapper: fakeFirebase,
        overrides: [
          appDatabaseProvider.overrideWithValue(env.db),
          clockProvider.overrideWithValue(env.clock),
        ],
      );

      await tester.pumpWidget(app);
      await tester.pumpAndSettle();

      expect(fakeFirebase.initializedConfigs, hasLength(1));
      expect(
        fakeFirebase.initializedConfigs.single.projectId,
        'tashil-erp-dev',
      );
      expect(fakeFirebase.initializedConfigs.single.useEmulator, isTrue);
      expect(find.byType(TashilApp), findsOneWidget);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.text('تسهيل ERP'), findsOneWidget);
      expect(find.text('عمليات في انتظار المزامنة'), findsOneWidget);
    });
  });
}
