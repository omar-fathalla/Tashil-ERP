import 'package:material_ui/material_ui.dart';

/// Canonical device definitions for Tashil ERP golden tests (`TAS2-87`).
@immutable
class GoldenDevice {
  const GoldenDevice({
    required this.name,
    required this.size,
    required this.devicePixelRatio,
    this.textScaleFactor = 1.0,
  });

  final String name;
  final Size size;
  final double devicePixelRatio;
  final double textScaleFactor;

  /// Mandatory primary POS terminal: SUNMI V3 (720×1560 px @2x = 360×780 dp).
  static const sunmiV3 = GoldenDevice(
    name: 'sunmi_v3',
    size: Size(360, 780),
    devicePixelRatio: 2.0,
  );

  /// Tight width constraint matching [size.width] while letting height fit
  /// the component scenario naturally.
  BoxConstraints get widthConstraints =>
      BoxConstraints.tightFor(width: size.width);

  /// Full viewport constraints matching [size].
  BoxConstraints get viewportConstraints => BoxConstraints.tight(size);
}
