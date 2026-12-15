import 'dart:async';

import 'package:flutter/services.dart' show HardwareKeyboard;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/scanning/keyboard_wedge_scanner.dart';
import 'package:tashil_erp/core/scanning/scanner_input.dart';
import 'package:tashil_erp/features/scanning/camera_scanner_provider.dart';
import 'package:tashil_erp/features/settings/presentation/settings_provider.dart';

/// Wraps a screen so external Bluetooth HID and USB OTG keyboard-wedge barcode
/// scanners are captured globally — **even when no text field is focused**
/// (`TAS2-11`, `docs/plan/steps/07-products.md` Task 4).
///
/// - Only active while [enabled] is `true` and this widget's [ModalRoute] is
///   the current (topmost) route, so pushing another screen or dialog does not
///   cause background screens to double-handle scans.
/// - Normal cashier typing in any focused `TextField` passes through untouched.
/// - When [stripFromFocusedField] is `true` (default) and a fast scanner burst
///   completes while a `TextField` happened to have focus, the leaked trailing
///   burst characters are cleanly stripped from that `EditableText` controller
///   so the cashier's prior text is preserved.
class BarcodeScannerListener extends ConsumerStatefulWidget {
  const new({
    super.key,
    required this.onScan,
    required this.child,
    this.enabled = true,
    this.playFeedback = true,
    this.stripFromFocusedField = true,
    this.config,
  });

  /// Invoked for every accepted external-scanner [ScanEvent].
  final ValueChanged<ScanEvent> onScan;

  /// Screen subtree.
  final Widget child;

  /// Set to `false` to temporarily suspend global scan capture.
  final bool enabled;

  /// Plays audio/haptic scan feedback respecting `local_settings.sound_on_scan`.
  final bool playFeedback;

  /// Removes leaked fast-burst characters from a focused `EditableText` when
  /// an external scanner fires while a text input happens to be focused.
  final bool stripFromFocusedField;

  /// Optional timing config override; defaults to
  /// [keyboardWedgeConfigProvider].
  final KeyboardWedgeConfig? config;

  @override
  ConsumerState<BarcodeScannerListener> createState() =>
      _BarcodeScannerListenerState();
}

class _BarcodeScannerListenerState
    extends ConsumerState<BarcodeScannerListener> {
  late KeyboardWedgeScanner _scanner;
  StreamSubscription<ScanEvent>? _subscription;

  @override
  void initState() {
    super.initState();
    _initScanner();
  }

  void _initScanner() {
    final defaultConfig = ref.read(keyboardWedgeConfigProvider);
    final config = widget.config ?? defaultConfig;
    final scaleConfig = ref.read(scaleBarcodeConfigProvider);
    final nowMs = ref.read(scannerClockProvider);

    _scanner = KeyboardWedgeScanner(
      config: config,
      scaleConfig: scaleConfig,
      nowMs: nowMs,
      onRawScanCommitted: _handleRawCommitted,
    );
    _subscription = _scanner.scans.listen(_handleScanEvent);
    HardwareKeyboard.instance.addHandler(_onHardwareKey);
  }

  @override
  void didUpdateWidget(covariant BarcodeScannerListener oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && oldWidget.enabled) {
      _scanner.reset();
    }
    if (widget.config != oldWidget.config) {
      HardwareKeyboard.instance.removeHandler(_onHardwareKey);
      unawaited(_subscription?.cancel());
      unawaited(_scanner.dispose());
      _initScanner();
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onHardwareKey);
    unawaited(_subscription?.cancel());
    unawaited(_scanner.dispose());
    super.dispose();
  }

  bool _isRouteActive() {
    if (!mounted || !widget.enabled) return false;
    final route = ModalRoute.of(context);
    return route == null || route.isCurrent;
  }

  bool _onHardwareKey(KeyEvent event) {
    if (!_isRouteActive()) {
      _scanner.reset();
      return false;
    }
    return _scanner.handleKeyEvent(event);
  }

  void _handleRawCommitted(String rawBuffer) {
    if (!widget.stripFromFocusedField || rawBuffer.isEmpty) return;
    _stripBurstFromFocusedEditableText(rawBuffer);
  }

  void _handleScanEvent(ScanEvent event) {
    if (!_isRouteActive()) return;

    if (widget.playFeedback) {
      final soundEnabled =
          ref.read(localSettingsProvider).value?.soundOnScan ?? true;
      unawaited(
        ref
            .read(scanFeedbackPlayerProvider)
            .playScanSuccess(soundEnabled: soundEnabled),
      );
    }

    widget.onScan(event);
  }

  @override
  Widget build(BuildContext context) {
    // Keep local_settings subscribed so `soundOnScan` is live when a scan hits.
    ref.watch(localSettingsProvider);
    return widget.child;
  }
}

EditableTextState? _findFocusedEditableText(BuildContext focusContext) {
  if (focusContext is StatefulElement &&
      focusContext.state is EditableTextState) {
    return focusContext.state as EditableTextState;
  }
  final ancestor = focusContext.findAncestorStateOfType<EditableTextState>();
  if (ancestor != null) return ancestor;

  EditableTextState? found;
  void visit(Element element) {
    if (found != null) return;
    if (element is StatefulElement && element.state is EditableTextState) {
      found = element.state as EditableTextState;
      return;
    }
    element.visitChildren(visit);
  }

  if (focusContext is Element) {
    focusContext.visitChildren(visit);
  }
  return found;
}

/// If the primary focus is currently an [EditableText], strips [rawBuffer]
/// immediately preceding the caret (or at the end of the text) so a fast
/// keyboard-wedge scan never corrupts an unrelated text field.
void _stripBurstFromFocusedEditableText(String rawBuffer) {
  final focusContext = FocusManager.instance.primaryFocus?.context;
  if (focusContext == null) return;
  final state = _findFocusedEditableText(focusContext);
  if (state == null) return;

  final controller = state.widget.controller;
  final value = controller.value;
  final text = value.text;
  final rawLen = rawBuffer.length;
  if (text.length < rawLen) return;

  final caret = value.selection.isValid
      ? value.selection.baseOffset
      : text.length;

  // Prefer stripping right before the current caret position.
  if (caret >= rawLen && text.substring(caret - rawLen, caret) == rawBuffer) {
    final cleaned = text.substring(0, caret - rawLen) + text.substring(caret);
    controller.value = TextEditingValue(
      text: cleaned,
      selection: TextSelection.collapsed(offset: caret - rawLen),
    );
    return;
  }

  // Fallback: strip from the end of the field if the buffer landed there.
  if (text.endsWith(rawBuffer)) {
    final cleaned = text.substring(0, text.length - rawLen);
    controller.value = TextEditingValue(
      text: cleaned,
      selection: TextSelection.collapsed(offset: cleaned.length),
    );
  }
}
