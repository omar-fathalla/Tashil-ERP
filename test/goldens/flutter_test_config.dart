import 'dart:async';

import 'package:tashil_erp/core/design/app_theme.dart';

import 'harness.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  return AlchemistConfig.runWithConfig(
    config: AlchemistConfig(
      theme: TashilTheme.light(),
      goldenTestTheme: tashilGoldenTestTheme(TashilTheme.light()),
      ciGoldensConfig: const CiGoldensConfig(enabled: true),
      platformGoldensConfig: PlatformGoldensConfig(
        enabled: runPlatformGoldens,
        platforms: {HostPlatform.macOS},
      ),
    ),
    run: testMain,
  );
}
