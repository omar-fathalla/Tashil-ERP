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
        // Ahem lacks Arabic glyphs (U+0600–U+06FF), so CI falls back to the
        // bundled Cairo-Variable.ttf for Arabic widths. macOS CoreText and
        // Linux FreeType round variable-font advances by ~0.5px, shifting
        // shrink-wrapped StadiumBorder pill edges by <= 1px (~0.21% max on
        // button grids). Mac platform goldens keep strict 0.0 diffThreshold.
        diffThreshold: 0.003,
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
