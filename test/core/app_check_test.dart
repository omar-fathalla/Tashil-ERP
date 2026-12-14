import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/config/app_flavor.dart';
import 'package:tashil_erp/core/firebase/app_check_service.dart';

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
}
