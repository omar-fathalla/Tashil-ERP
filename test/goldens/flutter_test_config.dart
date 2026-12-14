import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'harness.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) {
  final lightTheme = tashilGoldenTheme(Brightness.light);
  return AlchemistConfig.runWithConfig(
    config: AlchemistConfig(
      theme: lightTheme,
      goldenTestTheme: tashilGoldenTestTheme(lightTheme),
      // CI goldens (`goldens/ci/*.png`) are Linux-rendered and run in CI
      // (`CI=true`) with strict 0.0 pixel tolerance. Platform goldens
      // (`goldens/macos/*.png`) run locally on macOS with real Cairo fonts and
      // strict 0.0 pixel tolerance, so `--update-goldens` on Mac never
      // overwrites Linux CI baselines.
      ciGoldensConfig: CiGoldensConfig(
        enabled: isRunningInCi,
        theme: tashilCiGoldenTheme(lightTheme),
      ),
      platformGoldensConfig: PlatformGoldensConfig(
        enabled: runPlatformGoldens,
        platforms: {HostPlatform.macOS},
        theme: lightTheme,
      ),
    ),
    run: () async {
      await testMain();
    },
  );
}
