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
  const FocusedGoldenWrapper({super.key, required this.builder});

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
    final theme = brightness == Brightness.light
        ? TashilTheme.light()
        : TashilTheme.dark();
    AlchemistConfig.runWithConfig(
      config: AlchemistConfig.current().copyWith(
        theme: theme,
        goldenTestTheme: tashilGoldenTestTheme(theme),
      ),
      run: () {
        goldenTest(
          '$description (${brightness.name})',
          fileName: '${fileNamePrefix}_${brightness.name}',
          tags: tags,
          skip: skip,
          pumpBeforeTest: pumpBeforeTest,
          whilePerforming: whilePerforming,
          builder: () => builder(brightness),
        );
      },
    );
  }
}
