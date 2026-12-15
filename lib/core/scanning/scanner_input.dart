import 'package:flutter/foundation.dart' show immutable;
import 'package:tashil_erp/core/scanning/scale_barcode_parser.dart';
import 'package:tashil_erp/features/products/domain/product_search_models.dart';

/// Origin hardware/input source for a barcode scan (`Step 07 Task 4`).
enum ScanSource {
  /// Rear camera via Google ML Kit (`mobile_scanner`, `TAS2-10`).
  camera,

  /// External Bluetooth / USB HID keyboard-wedge scanner (`TAS2-11`).
  keyboardWedge,
}

/// Canonical barcode symbologies supported by Tashil ERP (`TAS2-10`).
enum ScanFormat { ean13, ean8, code128, qrCode, other }

/// Immutable barcode scan event emitted by any [ScannerInput] implementation.
@immutable
class ScanEvent {
  const new({
    required this.rawValue,
    required this.normalizedCode,
    required this.format,
    required this.source,
    required this.scannedAtMs,
    this.parsedScale,
  });

  /// Constructs a normalized [ScanEvent], automatically attempting scale
  /// barcode parsing when [scaleConfig] is provided.
  factory fromRaw({
    required String rawValue,
    required ScanFormat format,
    required ScanSource source,
    required int scannedAtMs,
    ScaleBarcodeConfig scaleConfig = ScaleBarcodeConfig.defaultConfig,
  }) {
    final normalized = normalizeBarcodeInput(rawValue);
    final parsedScale = parseScaleBarcode(normalized, config: scaleConfig);
    return ScanEvent(
      rawValue: rawValue,
      normalizedCode: normalized,
      format: format,
      source: source,
      scannedAtMs: scannedAtMs,
      parsedScale: parsedScale,
    );
  }

  final String rawValue;
  final String normalizedCode;
  final ScanFormat format;
  final ScanSource source;
  final int scannedAtMs;

  /// Non-null when [normalizedCode] matched the company's EAN-13 scale barcode
  /// layout (`core-schema §3.5`).
  final ParsedScaleBarcode? parsedScale;

  /// The barcode key to look up in `product_barcodes` (`prefix + item` for
  /// scale barcodes, otherwise [normalizedCode]).
  String get lookupBarcode => parsedScale?.lookupBarcode ?? normalizedCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ScanEvent &&
          rawValue == other.rawValue &&
          normalizedCode == other.normalizedCode &&
          format == other.format &&
          source == other.source &&
          scannedAtMs == other.scannedAtMs &&
          parsedScale == other.parsedScale;

  @override
  int get hashCode => Object.hash(
    rawValue,
    normalizedCode,
    format,
    source,
    scannedAtMs,
    parsedScale,
  );
}

/// Unified barcode scanner interface implemented by both the camera ML Kit
/// scanner (`TAS2-10`) and external keyboard-wedge scanner (`TAS2-11`).
abstract interface class ScannerInput {
  ScanSource get source;

  Stream<ScanEvent> get scans;

  Future<void> dispose();
}

/// Prevents accidental double-reads when the same barcode stays in front of
/// the camera across consecutive frames (`TAS2-10` AC #3).
///
/// Different barcodes pass immediately with zero cooldown; the exact same
/// barcode is suppressed until [cooldown] has elapsed since its last accepted
/// read.
class ScanDeduplicator {
  new({
    this.cooldown = const Duration(milliseconds: 1500),
    int Function()? nowMs,
  }) : _nowMs = nowMs ?? _defaultNowMs;

  final Duration cooldown;
  final int Function() _nowMs;

  String? _lastCode;
  int? _lastAcceptedMs;

  static int _defaultNowMs() => DateTime.now().toUtc().millisecondsSinceEpoch;

  /// Returns `true` if [rawCode] should be accepted now, or `false` if it is
  /// blank or a consecutive duplicate within [cooldown].
  bool shouldAccept(String rawCode) {
    final normalized = normalizeBarcodeInput(rawCode);
    if (normalized.isEmpty) return false;

    final now = _nowMs();
    if (_lastCode == normalized &&
        _lastAcceptedMs != null &&
        now - _lastAcceptedMs! < cooldown.inMilliseconds) {
      return false;
    }

    _lastCode = normalized;
    _lastAcceptedMs = now;
    return true;
  }

  /// Clears deduplication memory (e.g. when reopening the scanner).
  void reset() {
    _lastCode = null;
    _lastAcceptedMs = null;
  }
}
