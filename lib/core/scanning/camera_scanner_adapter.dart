import 'dart:async';

import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:tashil_erp/core/scanning/scale_barcode_parser.dart';
import 'package:tashil_erp/core/scanning/scanner_input.dart';

/// Barcode symbologies decoded offline by bundled Google ML Kit on SUNMI V3
/// (`TAS2-10` AC #1: EAN-13, EAN-8, Code128, QR).
const List<BarcodeFormat> kSupportedCameraBarcodeFormats = <BarcodeFormat>[
  BarcodeFormat.ean13,
  BarcodeFormat.ean8,
  BarcodeFormat.code128,
  BarcodeFormat.qrCode,
];

/// Maps a `mobile_scanner` [BarcodeFormat] to our canonical [ScanFormat].
ScanFormat mapMobileScannerFormat(BarcodeFormat format) {
  return switch (format) {
    BarcodeFormat.ean13 => ScanFormat.ean13,
    BarcodeFormat.ean8 => ScanFormat.ean8,
    BarcodeFormat.code128 => ScanFormat.code128,
    BarcodeFormat.qrCode => ScanFormat.qrCode,
    _ => ScanFormat.other,
  };
}

/// Camera-backed [ScannerInput] adapter wrapping `mobile_scanner` captures
/// with consecutive-duplicate suppression ([ScanDeduplicator]) and automatic
/// EAN-13 scale barcode parsing (`TAS2-10`, `Step 07 Task 4`).
class CameraScannerAdapter implements ScannerInput {
  new({
    this.scaleConfig = ScaleBarcodeConfig.defaultConfig,
    ScanDeduplicator? deduplicator,
    int Function()? nowMs,
  }) : _nowMs = nowMs ?? _defaultNowMs,
       _deduplicator = deduplicator ?? ScanDeduplicator(nowMs: nowMs);

  final ScaleBarcodeConfig scaleConfig;
  final int Function() _nowMs;
  final ScanDeduplicator _deduplicator;
  final StreamController<ScanEvent> _controller =
      StreamController<ScanEvent>.broadcast();
  bool _disposed = false;

  static int _defaultNowMs() => DateTime.now().toUtc().millisecondsSinceEpoch;

  @override
  ScanSource get source => ScanSource.camera;

  @override
  Stream<ScanEvent> get scans => _controller.stream;

  /// Processes a `mobile_scanner` [BarcodeCapture] frame and emits the first
  /// non-duplicate supported barcode in the frame.
  ///
  /// Returns the emitted [ScanEvent], or `null` if the frame had no accepted
  /// barcode.
  ScanEvent? handleCapture(BarcodeCapture capture) {
    if (_disposed) return null;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null || raw.trim().isEmpty) continue;
      final event = handleRawDetection(
        rawValue: raw,
        format: mapMobileScannerFormat(barcode.format),
      );
      if (event != null) return event;
    }
    return null;
  }

  /// Processes a raw barcode value & format through normalization,
  /// deduplication, and scale-barcode parsing.
  ScanEvent? handleRawDetection({
    required String rawValue,
    required ScanFormat format,
  }) {
    if (_disposed) return null;
    if (!_deduplicator.shouldAccept(rawValue)) return null;

    final event = ScanEvent.fromRaw(
      rawValue: rawValue,
      format: format,
      source: ScanSource.camera,
      scannedAtMs: _nowMs(),
      scaleConfig: scaleConfig,
    );
    if (event.normalizedCode.isEmpty) return null;
    _controller.add(event);
    return event;
  }

  /// Clears consecutive-duplicate suppression memory.
  void resetDeduplicator() => _deduplicator.reset();

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _controller.close();
  }
}
