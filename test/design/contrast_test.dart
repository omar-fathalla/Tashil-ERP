import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/design/tokens.dart';

/// Independent WCAG 2.1 relative luminance computation (no external package).
double _linearizeChannel(double channel) {
  return channel <= 0.03928
      ? channel / 12.92
      : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();
}

double _relativeLuminance(Color color) {
  final r = _linearizeChannel(color.r);
  final g = _linearizeChannel(color.g);
  final b = _linearizeChannel(color.b);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

double _wcagContrastRatio(Color a, Color b) {
  final la = _relativeLuminance(a);
  final lb = _relativeLuminance(b);
  final lighter = math.max(la, lb);
  final darker = math.min(la, lb);
  return (lighter + 0.05) / (darker + 0.05);
}

List<(String name, Color bg, Color fg)> _textPairs(ThemeData theme) {
  final s = theme.colorScheme;
  final sem = theme.extension<TashilSemanticColors>()!;
  return [
    ('primary / onPrimary', s.primary, s.onPrimary),
    (
      'primaryContainer / onPrimaryContainer',
      s.primaryContainer,
      s.onPrimaryContainer,
    ),
    ('secondary / onSecondary', s.secondary, s.onSecondary),
    (
      'secondaryContainer / onSecondaryContainer',
      s.secondaryContainer,
      s.onSecondaryContainer,
    ),
    ('tertiary / onTertiary', s.tertiary, s.onTertiary),
    (
      'tertiaryContainer / onTertiaryContainer',
      s.tertiaryContainer,
      s.onTertiaryContainer,
    ),
    ('error / onError', s.error, s.onError),
    ('errorContainer / onErrorContainer', s.errorContainer, s.onErrorContainer),
    ('surface / onSurface', s.surface, s.onSurface),
    (
      'surfaceContainerLowest / onSurface',
      s.surfaceContainerLowest,
      s.onSurface,
    ),
    ('surfaceContainerLow / onSurface', s.surfaceContainerLow, s.onSurface),
    ('surfaceContainer / onSurface', s.surfaceContainer, s.onSurface),
    ('surfaceContainerHigh / onSurface', s.surfaceContainerHigh, s.onSurface),
    (
      'surfaceContainerHighest / onSurface',
      s.surfaceContainerHighest,
      s.onSurface,
    ),
    ('surface / onSurfaceVariant', s.surface, s.onSurfaceVariant),
    (
      'surfaceContainerHighest / onSurfaceVariant',
      s.surfaceContainerHighest,
      s.onSurfaceVariant,
    ),
    ('inverseSurface / onInverseSurface', s.inverseSurface, s.onInverseSurface),
    ('primaryFixed / onPrimaryFixed', s.primaryFixed, s.onPrimaryFixed),
    (
      'primaryFixedDim / onPrimaryFixedVariant',
      s.primaryFixedDim,
      s.onPrimaryFixedVariant,
    ),
    ('secondaryFixed / onSecondaryFixed', s.secondaryFixed, s.onSecondaryFixed),
    ('tertiaryFixed / onTertiaryFixed', s.tertiaryFixed, s.onTertiaryFixed),
    ('success / onSuccess', sem.success, sem.onSuccess),
    (
      'successContainer / onSuccessContainer',
      sem.successContainer,
      sem.onSuccessContainer,
    ),
    ('warning / onWarning', sem.warning, sem.onWarning),
    (
      'warningContainer / onWarningContainer',
      sem.warningContainer,
      sem.onWarningContainer,
    ),
  ];
}

List<(String name, Color bg, Color fg)> _iconAndLargeTextPairs(
  ThemeData theme,
  TashilContrast contrast,
) {
  final s = theme.colorScheme;
  return [
    ('surface / outline', s.surface, s.outline),
    ('inverseSurface / inversePrimary', s.inverseSurface, s.inversePrimary),
    if (contrast != TashilContrast.standard)
      ('surface / outlineVariant', s.surface, s.outlineVariant),
  ];
}

void main() {
  group('WCAG 2.1 color scheme contrast matrix (TAS2-88)', () {
    for (final brightness in Brightness.values) {
      for (final contrast in TashilContrast.values) {
        test(
          '${brightness.name} / ${contrast.name}: every on-X/X text pair >= 4.5 (high >= 7.0) and icons/boundaries >= 3.0',
          () {
            final theme = brightness == Brightness.light
                ? TashilTheme.light(contrast: contrast)
                : TashilTheme.dark(contrast: contrast);

            final minTextRatio = contrast == TashilContrast.high ? 7.0 : 4.5;
            for (final (name, bg, fg) in _textPairs(theme)) {
              final ratio = _wcagContrastRatio(bg, fg);
              expect(
                ratio,
                greaterThanOrEqualTo(minTextRatio),
                reason:
                    '$name in ${brightness.name}/${contrast.name} had contrast '
                    '${ratio.toStringAsFixed(2)}:1 '
                    '(required >= $minTextRatio:1)',
              );
              // Cross-check independent formula against tokens.contrastRatio.
              expect(ratio, closeTo(contrastRatio(bg, fg), 0.05));
            }

            for (final (name, bg, fg) in _iconAndLargeTextPairs(
              theme,
              contrast,
            )) {
              final ratio = _wcagContrastRatio(bg, fg);
              expect(
                ratio,
                greaterThanOrEqualTo(3.0),
                reason:
                    '$name in ${brightness.name}/${contrast.name} had contrast '
                    '${ratio.toStringAsFixed(2)}:1 (required >= 3.0:1)',
              );
            }
          },
        );
      }
    }
  });
}
