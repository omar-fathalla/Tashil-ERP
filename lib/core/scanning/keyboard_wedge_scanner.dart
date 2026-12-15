import 'dart:async';

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter/services.dart';
import 'package:tashil_erp/core/scanning/scale_barcode_parser.dart';
import 'package:tashil_erp/core/scanning/scanner_input.dart';
import 'package:tashil_erp/features/products/domain/product_search_models.dart';

/// Timing and framing configuration for external Bluetooth HID / USB OTG
/// keyboard-wedge barcode scanners (`TAS2-11`, `docs/plan/steps/07-products.md`
/// Task 4).
///
/// Hardware scanners emit characters rapidly (~5–45 ms apart) followed by an
/// Enter (or optional Tab) terminator, whereas human cashier typing typically
/// averages >100 ms per keystroke.
@immutable
class KeyboardWedgeConfig {
  const new({
    this.maxInterKeyGapMs = 80,
    this.maxAverageInterKeyMs = 60,
    this.minLength = 4,
    this.maxLength = 64,
    this.acceptTabTerminator = false,
  }) : assert(maxInterKeyGapMs > 0, 'maxInterKeyGapMs must be positive'),
       assert(
         maxAverageInterKeyMs > 0,
         'maxAverageInterKeyMs must be positive',
       ),
       assert(minLength >= 1, 'minLength must be at least 1'),
       assert(maxLength >= minLength, 'maxLength must be >= minLength');

  /// Maximum allowed elapsed ms between two consecutive characters (or between
  /// the last character and the terminator key).
  final int maxInterKeyGapMs;

  /// Maximum allowed average ms per inter-key interval across the entire scan
  /// burst, checked with integer arithmetic (`totalSpan <= maxAvg * (n-1)`).
  final int maxAverageInterKeyMs;

  /// Minimum barcode length (rejects accidental short key bursts + Enter).
  final int minLength;

  /// Maximum buffered barcode length to avoid unbounded growth.
  final int maxLength;

  /// When `true`, `Tab` is accepted as a scan terminator in addition to
  /// `Enter` and `NumpadEnter`. Defaults to `false` so form Tab navigation is
  /// unaffected.
  final bool acceptTabTerminator;
}

/// Infers a canonical [ScanFormat] for a keyboard-wedge barcode string, where
/// HID devices transmit characters without symbology metadata.
ScanFormat inferKeyboardWedgeFormat(String normalizedCode) {
  if (normalizedCode.isEmpty) return ScanFormat.other;
  final digitsOnly = RegExp(r'^\d+$').hasMatch(normalizedCode);
  if (digitsOnly && normalizedCode.length == 13) return ScanFormat.ean13;
  if (digitsOnly && normalizedCode.length == 8) return ScanFormat.ean8;
  return ScanFormat.code128;
}

/// Keyboard-wedge [ScannerInput] implementation for external Bluetooth HID and
/// USB OTG barcode scanners (`TAS2-11`).
///
/// Feed raw [KeyEvent]s from `HardwareKeyboard.instance.addHandler` into
/// [handleKeyEvent]. Only fast hardware-scanner bursts terminated by Enter (or
/// optional Tab) emit a [ScanEvent]; normal human typing is ignored so text
/// fields work seamlessly.
class KeyboardWedgeScanner implements ScannerInput {
  new({
    this.config = const KeyboardWedgeConfig(),
    this.scaleConfig = ScaleBarcodeConfig.defaultConfig,
    this.deduplicator,
    int Function()? nowMs,
    this.onRawScanCommitted,
  }) : _nowMs = nowMs ?? _defaultNowMs;

  final KeyboardWedgeConfig config;
  final ScaleBarcodeConfig scaleConfig;
  final ScanDeduplicator? deduplicator;
  final int Function() _nowMs;

  /// Optional synchronous hook invoked with the exact raw character buffer
  /// immediately when a scanner burst commits (used by `BarcodeScannerListener`
  /// to clean up any leaked characters if an `EditableText` had focus).
  final void Function(String rawBuffer)? onRawScanCommitted;

  final StreamController<ScanEvent> _controller =
      StreamController<ScanEvent>.broadcast();
  final StringBuffer _buffer = StringBuffer();

  int? _firstCharMs;
  int? _lastCharMs;
  bool _disposed = false;
  bool _attached = false;

  static int _defaultNowMs() => DateTime.now().toUtc().millisecondsSinceEpoch;

  @override
  ScanSource get source => ScanSource.keyboardWedge;

  @override
  Stream<ScanEvent> get scans => _controller.stream;

  /// Registers [handleKeyEvent] on [HardwareKeyboard.instance].
  void attachToHardwareKeyboard() {
    if (_disposed || _attached) return;
    HardwareKeyboard.instance.addHandler(handleKeyEvent);
    _attached = true;
  }

  /// Unregisters [handleKeyEvent] from [HardwareKeyboard.instance].
  void detachFromHardwareKeyboard() {
    if (!_attached) return;
    HardwareKeyboard.instance.removeHandler(handleKeyEvent);
    _attached = false;
    reset();
  }

  /// Clears any partially buffered keystrokes.
  void reset() {
    _buffer.clear();
    _firstCharMs = null;
    _lastCharMs = null;
  }

  /// Processes a Flutter [KeyEvent].
  ///
  /// Returns `true` ONLY when a valid scanner burst was just terminated and
  /// emitted (consuming the trailing Enter/Tab so it does not activate a
  /// focused button or submit an unrelated form). Returns `false` for all
  /// character keys and human typing so normal text entry is never blocked.
  bool handleKeyEvent(KeyEvent event) {
    if (_disposed) return false;
    if (event is! KeyDownEvent) return false;

    final logicalKey = event.logicalKey;

    // Ignore Shift / Lock modifiers without clearing the buffer — Bluetooth and
    // USB HID scanners emit ShiftDown + char + ShiftUp for uppercase Code128
    // letters and symbols.
    if (_isPassiveModifier(logicalKey)) {
      return false;
    }

    // Ignore Ctrl / Alt / Meta shortcuts and clear any pending scan buffer.
    if (_isCommandModifier(logicalKey) ||
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isAltPressed ||
        HardwareKeyboard.instance.isMetaPressed) {
      reset();
      return false;
    }

    final now = _nowMs();

    if (_isTerminator(logicalKey)) {
      return _tryCommit(now);
    }

    final ch = _extractPrintableChar(event);
    if (ch == null) {
      reset();
      return false;
    }

    if (_buffer.isNotEmpty) {
      final gap = now - (_lastCharMs ?? now);
      if (gap < 0 ||
          gap > config.maxInterKeyGapMs ||
          _buffer.length >= config.maxLength) {
        reset();
      }
    }

    _firstCharMs ??= now;
    _lastCharMs = now;
    _buffer.write(ch);
    return false;
  }

  bool _tryCommit(int now) {
    if (_buffer.isEmpty || _firstCharMs == null || _lastCharMs == null) {
      reset();
      return false;
    }

    final raw = _buffer.toString();
    final firstMs = _firstCharMs!;
    final lastMs = _lastCharMs!;
    reset();

    final termGap = now - lastMs;
    if (termGap < 0 || termGap > config.maxInterKeyGapMs) {
      return false;
    }

    if (raw.length < config.minLength || raw.length > config.maxLength) {
      return false;
    }

    final intervals = raw.length - 1;
    final totalSpanMs = lastMs - firstMs;
    if (intervals > 0 &&
        (totalSpanMs < 0 ||
            totalSpanMs > config.maxAverageInterKeyMs * intervals)) {
      return false;
    }

    final normalized = normalizeBarcodeInput(raw);
    if (normalized.length < config.minLength) {
      return false;
    }

    onRawScanCommitted?.call(raw);

    if (deduplicator != null && !deduplicator!.shouldAccept(normalized)) {
      return true;
    }

    final scanEvent = ScanEvent.fromRaw(
      rawValue: raw,
      format: inferKeyboardWedgeFormat(normalized),
      source: ScanSource.keyboardWedge,
      scannedAtMs: now,
      scaleConfig: scaleConfig,
    );
    _controller.add(scanEvent);
    return true;
  }

  bool _isTerminator(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      return true;
    }
    return config.acceptTabTerminator && key == LogicalKeyboardKey.tab;
  }

  static bool _isPassiveModifier(LogicalKeyboardKey key) {
    return key == LogicalKeyboardKey.shiftLeft ||
        key == LogicalKeyboardKey.shiftRight ||
        key == LogicalKeyboardKey.shift ||
        key == LogicalKeyboardKey.capsLock ||
        key == LogicalKeyboardKey.numLock;
  }

  static bool _isCommandModifier(LogicalKeyboardKey key) {
    return key == LogicalKeyboardKey.controlLeft ||
        key == LogicalKeyboardKey.controlRight ||
        key == LogicalKeyboardKey.control ||
        key == LogicalKeyboardKey.altLeft ||
        key == LogicalKeyboardKey.altRight ||
        key == LogicalKeyboardKey.alt ||
        key == LogicalKeyboardKey.metaLeft ||
        key == LogicalKeyboardKey.metaRight ||
        key == LogicalKeyboardKey.meta;
  }

  static String? _extractPrintableChar(KeyDownEvent event) {
    final char = event.character;
    if (char != null && char.length == 1) {
      final codeUnit = char.codeUnitAt(0);
      if (codeUnit >= 0x20 && codeUnit != 0x7F) {
        return char;
      }
    }

    // Fallback for HID scanners sending Numpad digits with null character.
    return _numpadFallback(event.logicalKey);
  }

  static String? _numpadFallback(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.numpad0) return '0';
    if (key == LogicalKeyboardKey.numpad1) return '1';
    if (key == LogicalKeyboardKey.numpad2) return '2';
    if (key == LogicalKeyboardKey.numpad3) return '3';
    if (key == LogicalKeyboardKey.numpad4) return '4';
    if (key == LogicalKeyboardKey.numpad5) return '5';
    if (key == LogicalKeyboardKey.numpad6) return '6';
    if (key == LogicalKeyboardKey.numpad7) return '7';
    if (key == LogicalKeyboardKey.numpad8) return '8';
    if (key == LogicalKeyboardKey.numpad9) return '9';
    if (key == LogicalKeyboardKey.numpadSubtract) return '-';
    if (key == LogicalKeyboardKey.numpadDecimal) return '.';
    return null;
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    detachFromHardwareKeyboard();
    await _controller.close();
  }
}
