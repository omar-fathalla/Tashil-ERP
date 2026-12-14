import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/config/app_flavor.dart';
import 'package:tashil_erp/core/firebase/app_check_service.dart';

class _FakeFirebaseAppCheck extends Fake implements FirebaseAppCheck {
  final List<AndroidAppCheckProvider> activatedAndroidProviders = [];
  final List<bool> autoRefreshCalls = [];

  @override
  Future<void> activate({
    WebProvider? providerWeb,
    AndroidAppCheckProvider providerAndroid =
        const AndroidPlayIntegrityProvider(),
    AppleAppCheckProvider providerApple = const AppleDeviceCheckProvider(),
    WindowsAppCheckProvider providerWindows = const WindowsDebugProvider(),
  }) async {
    activatedAndroidProviders.add(providerAndroid);
  }

  @override
  Future<void> setTokenAutoRefreshEnabled(
    bool isTokenAutoRefreshEnabled,
  ) async {
    autoRefreshCalls.add(isTokenAutoRefreshEnabled);
  }
}

void main() {
  group('resolveAppCheckMode', () {
    test('uses Play Integrity for prod flavor', () {
      final config = AppConfig.fromEnvironment(AppFlavor.prod);
      expect(resolveAppCheckMode(config), AppCheckMode.playIntegrity);
    });

    test('uses Play Integrity for prod even if USE_EMULATOR is requested', () {
      final config = AppConfig.fromEnvironment(
        AppFlavor.prod,
        useEmulator: true,
      );
      expect(resolveAppCheckMode(config), AppCheckMode.playIntegrity);
    });

    test('uses debug provider for dev flavor without emulator', () {
      final config = AppConfig.fromEnvironment(
        AppFlavor.dev,
        useEmulator: false,
      );
      expect(resolveAppCheckMode(config), AppCheckMode.debug);
    });

    test('disables external App Check when running against local emulator', () {
      final config = AppConfig.fromEnvironment(
        AppFlavor.dev,
        useEmulator: true,
      );
      expect(resolveAppCheckMode(config), AppCheckMode.disabled);
    });
  });

  group('FirebaseAppCheckService', () {
    test('activates Play Integrity with auto-refresh on prod', () async {
      final fake = _FakeFirebaseAppCheck();
      final service = FirebaseAppCheckService(
        config: AppConfig.fromEnvironment(AppFlavor.prod),
        appCheck: fake,
      );

      await service.activate();

      expect(service.isActivated, isTrue);
      expect(fake.activatedAndroidProviders, hasLength(1));
      expect(
        fake.activatedAndroidProviders.single,
        isA<AndroidPlayIntegrityProvider>(),
      );
      expect(fake.autoRefreshCalls, [true]);
    });

    test('activates Debug provider with optional token on dev', () async {
      final fake = _FakeFirebaseAppCheck();
      final service = FirebaseAppCheckService(
        config: AppConfig.fromEnvironment(AppFlavor.dev, useEmulator: false),
        appCheck: fake,
        debugToken: '  11111111-2222-3333-4444-555555555555  ',
      );

      await service.activate();

      expect(service.isActivated, isTrue);
      final provider =
          fake.activatedAndroidProviders.single as AndroidDebugProvider;
      expect(provider.debugToken, '11111111-2222-3333-4444-555555555555');
      expect(fake.autoRefreshCalls, [true]);
    });

    test('skips activation when USE_EMULATOR is true', () async {
      final fake = _FakeFirebaseAppCheck();
      final service = FirebaseAppCheckService(
        config: AppConfig.fromEnvironment(AppFlavor.dev, useEmulator: true),
        appCheck: fake,
      );

      await service.activate();

      expect(service.isActivated, isFalse);
      expect(fake.activatedAndroidProviders, isEmpty);
      expect(fake.autoRefreshCalls, isEmpty);
    });
  });
}
