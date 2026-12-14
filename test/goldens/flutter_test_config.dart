import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'harness.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  final lightTheme = tashilGoldenTheme(Brightness.light);
  return AlchemistConfig.runWithConfig(
    config: AlchemistConfig(
      theme: lightTheme,
      goldenTestTheme: tashilGoldenTestTheme(lightTheme),
      ciGoldensConfig: CiGoldensConfig(
        enabled: true,
        theme: tashilCiGoldenTheme(lightTheme),
      ),
      platformGoldensConfig: PlatformGoldensConfig(
        enabled: runPlatformGoldens,
        platforms: {HostPlatform.macOS},
        theme: lightTheme,
      ),
    ),
    run: testMain,
  );
}
