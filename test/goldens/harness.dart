import 'dart:async' show unawaited;
import 'dart:io';

import 'package:alchemist/alchemist.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/design/tokens.dart';

import 'devices.dart';

export 'package:alchemist/alchemist.dart';

export 'devices.dart';

/// True when running in GitHub Actions or when `--dart-define=CI=true` is set.
bool get isRunningInCi =>
    const bool.fromEnvironment('CI') || Platform.environment['CI'] == 'true';

/// Platform goldens (real Cairo font + shadows) run locally on macOS only.
bool get runPlatformGoldens => !isRunningInCi && Platform.isMacOS;

bool _cairoLoaded = false;

/// Explicitly loads the bundled Cairo variable font from assets so standalone
/// platform goldens render real Arabic shaping, lam-alef ligatures, and
/// tashkeel deterministically.
Future<void> loadCairoFont() async {
  if (_cairoLoaded) return;
  TestWidgetsFlutterBinding.ensureInitialized();
  final loader = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/cairo/Cairo-Variable.ttf'));
  await loader.load();
  _cairoLoaded = true;
}

/// Builds an Alchemist [GoldenTestTheme] styled with Tashil M3 surface and
/// outline tokens for the given [theme].
GoldenTestTheme tashilGoldenTestTheme(ThemeData theme) {
  final scheme = theme.colorScheme;
  return GoldenTestTheme(
    backgroundColor: scheme.surfaceContainerLowest,
    borderColor: scheme.outlineVariant,
    nameTextStyle: (theme.textTheme.labelMedium ?? const TextStyle()).copyWith(
      color: scheme.onSurface,
    ),
    padding: const EdgeInsets.all(TashilSpacing.md),
  );
}

/// Wraps a component scenario with SUNMI V3 [MediaQuery], Arabic/English
/// [Localizations], [Directionality], and a themed M3 surface container
/// constrained to [GoldenDevice.sunmiV3] width (`360dp`).
Widget tashilScenarioFrame({
  required Widget child,
  TextDirection textDirection = TextDirection.rtl,
  GoldenDevice device = GoldenDevice.sunmiV3,
  EdgeInsetsGeometry padding = const EdgeInsets.all(TashilSpacing.md),
  double? width,
  double? height,
}) {
  final locale = textDirection == TextDirection.rtl
      ? TashilLocale.arabic
      : const Locale('en');
  return Builder(
    builder: (context) {
      final baseMedia = MediaQuery.of(context);
      final scheme = Theme.of(context).colorScheme;
      return MediaQuery(
        data: baseMedia.copyWith(
          size: device.size,
          devicePixelRatio: device.devicePixelRatio,
        ),
        child: Localizations(
          locale: locale,
          delegates: TashilLocale.delegates,
          child: Directionality(
            textDirection: textDirection,
            child: SizedBox(
              width: width ?? device.size.width,
              height: height,
              child: Material(
                color: scheme.surface,
                child: Padding(padding: padding, child: child),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// Convenience wrapper for a single [GoldenTestScenario] framed at SUNMI V3
/// width in the given [textDirection].
GoldenTestScenario tashilScenario({
  required String name,
  required Widget child,
  TextDirection textDirection = TextDirection.rtl,
  GoldenDevice device = GoldenDevice.sunmiV3,
  EdgeInsetsGeometry padding = const EdgeInsets.all(TashilSpacing.md),
  double? width,
  double? height,
}) {
  return GoldenTestScenario(
    name: name,
    child: tashilScenarioFrame(
      textDirection: textDirection,
      device: device,
      padding: padding,
      width: width,
      height: height,
      child: child,
    ),
  );
}

/// Focuses its child's [FocusNode] on the first frame so focused visual states
/// render deterministically in golden tests without pointer gestures.
class FocusedGoldenWrapper extends StatefulWidget {
  const new({super.key, required this.builder});

  final Widget Function(BuildContext context, FocusNode focusNode) builder;

  @override
  State<FocusedGoldenWrapper> createState() => _FocusedGoldenWrapperState();
}

class _FocusedGoldenWrapperState extends State<FocusedGoldenWrapper> {
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _focusNode);
}

/// Resolves a [TashilTheme] pinned to [TargetPlatform.android] (SUNMI V3) so
/// Material layout metrics never drift between macOS and Linux runners.
ThemeData tashilGoldenTheme(Brightness brightness) {
  final base = brightness == Brightness.light
      ? TashilTheme.light()
      : TashilTheme.dark();
  return base.copyWith(platform: TargetPlatform.android);
}

TextTheme _applyCiFont(TextTheme tt) {
  TextStyle? patch(TextStyle? style) => style?.copyWith(
    fontFamily: 'Ahem',
    // Ahem lacks Arabic code points; fall back to the bundled Cairo asset so
    // macOS and Linux measure identical Arabic box widths before Alchemist's
    // BlockedTextPaintingContext obscures text into solid blocks.
    fontFamilyFallback: const [TashilTheme.fontFamily],
  );
  return tt.copyWith(
    displayLarge: patch(tt.displayLarge),
    displayMedium: patch(tt.displayMedium),
    displaySmall: patch(tt.displaySmall),
    headlineLarge: patch(tt.headlineLarge),
    headlineMedium: patch(tt.headlineMedium),
    headlineSmall: patch(tt.headlineSmall),
    titleLarge: patch(tt.titleLarge),
    titleMedium: patch(tt.titleMedium),
    titleSmall: patch(tt.titleSmall),
    bodyLarge: patch(tt.bodyLarge),
    bodyMedium: patch(tt.bodyMedium),
    bodySmall: patch(tt.bodySmall),
    labelLarge: patch(tt.labelLarge),
    labelMedium: patch(tt.labelMedium),
    labelSmall: patch(tt.labelSmall),
  );
}

/// Builds the CI-variant theme from [theme], ensuring button themes and
/// fallback lists also use deterministic Ahem + bundled Cairo metrics across
/// macOS and Linux.
ThemeData tashilCiGoldenTheme(ThemeData theme) {
  final text = _applyCiFont(theme.textTheme);
  final primaryText = _applyCiFont(theme.primaryTextTheme);
  final buttonText = WidgetStatePropertyAll(text.labelLarge);
  return theme.copyWith(
    textTheme: text,
    primaryTextTheme: primaryText,
    filledButtonTheme: FilledButtonThemeData(
      style: theme.filledButtonTheme.style?.copyWith(textStyle: buttonText),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: theme.elevatedButtonTheme.style?.copyWith(textStyle: buttonText),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: theme.outlinedButtonTheme.style?.copyWith(textStyle: buttonText),
    ),
    textButtonTheme: TextButtonThemeData(
      style: theme.textButtonTheme.style?.copyWith(textStyle: buttonText),
    ),
  );
}

/// Registers both Light and Dark Alchemist golden tests for a component suite,
/// passing the resolved [TashilTheme] through [AlchemistConfig] so Alchemist's
/// CI mode cleanly obscures fonts while Mac platform goldens render real Cairo.
void tashilBrightnessGoldenTests({
  required String description,
  required String fileNamePrefix,
  required Widget Function(Brightness brightness) builder,
  List<String> tags = const ['golden'],
  PumpAction pumpBeforeTest = onlyPumpAndSettle,
  Interaction? whilePerforming,
  bool skip = false,
}) {
  for (final brightness in Brightness.values) {
    final theme = tashilGoldenTheme(brightness);
    final current = AlchemistConfig.current();
    AlchemistConfig.runWithConfig(
      config: current.copyWith(
        theme: theme,
        goldenTestTheme: tashilGoldenTestTheme(theme),
        ciGoldensConfig: current.ciGoldensConfig.copyWith(
          theme: tashilCiGoldenTheme(theme),
        ),
        platformGoldensConfig: current.platformGoldensConfig.copyWith(
          theme: theme,
        ),
      ),
      run: () {
        unawaited(
          goldenTest(
            '$description (${brightness.name})',
            fileName: '${fileNamePrefix}_${brightness.name}',
            tags: tags,
            skip: skip,
            pumpBeforeTest: pumpBeforeTest,
            whilePerforming: whilePerforming,
            builder: () => builder(brightness),
          ),
        );
      },
    );
  }
}
