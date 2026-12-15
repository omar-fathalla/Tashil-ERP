import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/scanning/keyboard_wedge_scanner.dart';
import 'package:tashil_erp/core/scanning/scale_barcode_parser.dart';
import 'package:tashil_erp/core/scanning/scan_feedback.dart';
import 'package:tashil_erp/core/scanning/scanner_input.dart';

/// Active scale barcode configuration (`core-schema §3.5`).
///
/// Defaults to `prefixes: ["20", "21"], itemDigits: 5, weight, 5 digits, 3
/// decimals` (`2012345015008 -> item 12345, 1.500 kg`).
final scaleBarcodeConfigProvider = Provider<ScaleBarcodeConfig>(
  (ref) => ScaleBarcodeConfig.defaultConfig,
);

/// Timing and framing configuration for external Bluetooth/USB keyboard-wedge
/// barcode scanners (`TAS2-11`).
final keyboardWedgeConfigProvider = Provider<KeyboardWedgeConfig>(
  (ref) => const KeyboardWedgeConfig(),
);

/// Monotonic UTC epoch-ms clock used by scanning adapters; overridable in
/// tests for deterministic inter-key timing verification.
final scannerClockProvider = Provider<int Function()>(
  (ref) =>
      () => DateTime.now().toUtc().millisecondsSinceEpoch,
);

/// Injectable audio/haptic scan feedback player (`TAS2-10` AC #3).
final scanFeedbackPlayerProvider = Provider<ScanFeedbackPlayer>(
  (ref) => const SystemScanFeedbackPlayer(),
);

/// Optional camera-preview builder override used in widget tests so
/// `CameraBarcodeScannerScreen` can be exercised deterministically without
/// physical camera hardware.
typedef CameraScannerPreviewBuilder = Widget Function(
  BuildContext context, {
  required bool torchEnabled,
  required void Function(String rawValue, ScanFormat format) onDetectRaw,
  required void Function(String messageAr) onCameraError,
});

/// When non-null, replaces the live `MobileScanner` widget in
/// `CameraBarcodeScannerScreen` (for tests and desktop previews).
final cameraScannerPreviewBuilderProvider =
    Provider<CameraScannerPreviewBuilder?>((ref) => null);
