import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/core/scanning/camera_scanner_adapter.dart';
import 'package:tashil_erp/core/scanning/scale_barcode_parser.dart';
import 'package:tashil_erp/core/scanning/scanner_input.dart';
import 'package:tashil_erp/features/products/domain/product_search_models.dart';
import 'package:tashil_erp/features/scanning/camera_scanner_provider.dart';
import 'package:tashil_erp/features/settings/presentation/settings_provider.dart';

/// Maps a [MobileScannerErrorCode] to a concise Arabic user-facing message.
String arabicCameraScannerError(MobileScannerErrorCode code) {
  return switch (code) {
    MobileScannerErrorCode.permissionDenied =>
      'تم رفض صلاحية الكاميرا. فعّل صلاحية الكاميرا من إعدادات الجهاز.',
    MobileScannerErrorCode.unsupported =>
      'قراءة الباركود بالكاميرا غير مدعومة على هذا الجهاز.',
    _ => 'تعذّر تشغيل الكاميرا. تأكد من عدم استخدامها في تطبيق آخر.',
  };
}

/// Full-screen rear-camera barcode scanner powered by bundled offline Google
/// ML Kit (`mobile_scanner`, `TAS2-10`, `docs/plan/steps/07-products.md`
/// Task 4).
///
/// Features:
/// - Decodes EAN-13, EAN-8, Code128, and QR offline on SUNMI V3.
/// - Flash/torch toggle button in the app bar.
/// - Sound + haptic feedback (respecting `local_settings.sound_on_scan`).
/// - Consecutive-duplicate suppression via [ScanDeduplicator].
/// - Automatic scale barcode parsing (`2012345015008 -> 12345, 1.500 kg`).
class CameraBarcodeScannerScreen extends ConsumerStatefulWidget {
  const new({
    super.key,
    this.title = 'مسح الباركود',
    this.returnFirstScan = true,
    this.onScan,
    this.dedupCooldown = const Duration(milliseconds: 1500),
  });

  final String title;

  /// When `true` (default), pops the route returning the first accepted
  /// [ScanEvent]. When `false`, stays open and invokes [onScan] for each
  /// accepted event (continuous POS scanning).
  final bool returnFirstScan;

  /// Optional callback invoked on every accepted [ScanEvent].
  final ValueChanged<ScanEvent>? onScan;

  /// Cooldown suppressing consecutive reads of the identical barcode.
  final Duration dedupCooldown;

  /// Opens [CameraBarcodeScannerScreen] in single-scan mode and returns the
  /// scanned [ScanEvent], or `null` if cancelled.
  static Future<ScanEvent?> scanOnce(
    BuildContext context, {
    String title = 'مسح الباركود',
  }) {
    return Navigator.of(context).push<ScanEvent>(
      MaterialPageRoute<ScanEvent>(
        builder: (_) => CameraBarcodeScannerScreen(title: title),
      ),
    );
  }

  @override
  ConsumerState<CameraBarcodeScannerScreen> createState() =>
      _CameraBarcodeScannerScreenState();
}

class _CameraBarcodeScannerScreenState
    extends ConsumerState<CameraBarcodeScannerScreen> {
  late final CameraScannerAdapter _adapter;
  StreamSubscription<ScanEvent>? _subscription;
  MobileScannerController? _controller;
  bool _torchEnabled = false;
  bool _hasReturned = false;
  String? _cameraError;
  ScanEvent? _lastScan;

  @override
  void initState() {
    super.initState();
    final scaleConfig = ref.read(scaleBarcodeConfigProvider);
    _adapter = CameraScannerAdapter(
      scaleConfig: scaleConfig,
      deduplicator: ScanDeduplicator(cooldown: widget.dedupCooldown),
    );
    _subscription = _adapter.scans.listen(_onAcceptedScan);

    if (ref.read(cameraScannerPreviewBuilderProvider) == null) {
      _controller = MobileScannerController(
        formats: kSupportedCameraBarcodeFormats,
        detectionSpeed: DetectionSpeed.unrestricted,
      );
    }
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    unawaited(_adapter.dispose());
    unawaited(_controller?.dispose());
    super.dispose();
  }

  void _onAcceptedScan(ScanEvent event) {
    if (!mounted || (_hasReturned && widget.returnFirstScan)) return;

    final soundEnabled =
        ref.read(localSettingsProvider).value?.soundOnScan ?? true;
    unawaited(
      ref
          .read(scanFeedbackPlayerProvider)
          .playScanSuccess(soundEnabled: soundEnabled),
    );

    widget.onScan?.call(event);

    if (widget.returnFirstScan) {
      _hasReturned = true;
      Navigator.of(context).pop(event);
    } else {
      setState(() => _lastScan = event);
    }
  }

  Future<void> _toggleTorch() async {
    final controller = _controller;
    if (controller != null) {
      try {
        await controller.toggleTorch();
      } on Object {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('الفلاش غير متاح على هذا الجهاز.')),
        );
      }
      return;
    }
    if (!mounted) return;
    setState(() => _torchEnabled = !_torchEnabled);
  }

  Widget _buildTorchButton() {
    final controller = _controller;
    if (controller == null) {
      return IconButton(
        key: const Key('camera_scanner_torch_button'),
        tooltip: _torchEnabled ? 'إيقاف الفلاش' : 'تشغيل الفلاش',
        icon: Icon(_torchEnabled ? Icons.flash_on : Icons.flash_off_outlined),
        onPressed: _toggleTorch,
      );
    }

    return ValueListenableBuilder<MobileScannerState>(
      valueListenable: controller,
      builder: (context, state, _) {
        final isOn = state.torchState == TorchState.on;
        return IconButton(
          key: const Key('camera_scanner_torch_button'),
          tooltip: isOn ? 'إيقاف الفلاش' : 'تشغيل الفلاش',
          icon: Icon(isOn ? Icons.flash_on : Icons.flash_off_outlined),
          onPressed: _toggleTorch,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    // Keep local_settings subscribed so `soundOnScan` is live when a scan hits.
    ref.watch(localSettingsProvider);
    final previewBuilder = ref.watch(cameraScannerPreviewBuilderProvider);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: Text(widget.title), actions: [_buildTorchButton()]),
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (_cameraError != null)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(TashilSpacing.xl),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.videocam_off_outlined,
                      size: 48,
                      color: scheme.error,
                    ),
                    const SizedBox(height: TashilSpacing.md),
                    Text(
                      _cameraError!,
                      key: const Key('camera_scanner_error_text'),
                      style: textTheme.titleMedium,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: TashilSpacing.lg),
                    FilledButton.tonal(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('إغلاق'),
                    ),
                  ],
                ),
              ),
            )
          else if (previewBuilder != null)
            previewBuilder(
              context,
              torchEnabled: _torchEnabled,
              onDetectRaw: (raw, format) {
                _adapter.handleRawDetection(rawValue: raw, format: format);
              },
              onCameraError: (messageAr) {
                if (mounted) setState(() => _cameraError = messageAr);
              },
            )
          else
            MobileScanner(
              controller: _controller,
              onDetect: _adapter.handleCapture,
              errorBuilder: (context, error) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(TashilSpacing.xl),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.videocam_off_outlined,
                          size: 48,
                          color: scheme.error,
                        ),
                        const SizedBox(height: TashilSpacing.md),
                        Text(
                          arabicCameraScannerError(error.errorCode),
                          key: const Key('camera_scanner_error_text'),
                          style: textTheme.titleMedium,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),

          if (_cameraError == null) ...[
            // Center reticle guide (ignores pointer events).
            IgnorePointer(
              child: Center(
                child: Container(
                  width: 240,
                  height: 150,
                  decoration: BoxDecoration(
                    border: Border.all(color: scheme.primary, width: 2.5),
                    borderRadius: BorderRadius.circular(TashilRadius.medium),
                  ),
                ),
              ),
            ),

            // Bottom instruction & last-scan status card.
            Positioned(
              left: TashilSpacing.page,
              right: TashilSpacing.page,
              bottom: TashilSpacing.xl,
              child: SafeArea(
                top: false,
                child: Card(
                  color: scheme.surfaceContainerHigh,
                  child: Padding(
                    padding: const EdgeInsets.all(TashilSpacing.md),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'وجّه الكاميرا نحو الباركود',
                          style: textTheme.titleSmall,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: TashilSpacing.xs),
                        Text(
                          'يدعم EAN-13 · EAN-8 · Code128 · QR (بدون إنترنت)',
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        if (_lastScan != null) ...[
                          const SizedBox(height: TashilSpacing.sm),
                          _LastScanChip(event: _lastScan!),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _LastScanChip extends StatelessWidget {
  const new({required this.event});

  final ScanEvent event;

  @override
  Widget build(BuildContext context) {
    final scale = event.parsedScale;
    final textTheme = Theme.of(context).textTheme;
    return Row(
      key: const Key('camera_scanner_last_scan'),
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Icon(Icons.check_circle_outline, size: 18),
        const SizedBox(width: TashilSpacing.xs),
        Flexible(
          child: Text(
            Bidi.ltr(event.normalizedCode),
            style: textTheme.labelLarge,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (scale != null && scale.valueType == ScaleValueType.weight) ...[
          const SizedBox(width: TashilSpacing.sm),
          Text(
            '${formatQuantityMilli(scale.weightMilli!)} كجم',
            style: textTheme.labelMedium,
          ),
        ] else if (scale != null && scale.pricePiastres != null) ...[
          const SizedBox(width: TashilSpacing.sm),
          MoneyText(scale.pricePiastres!, style: textTheme.labelMedium),
        ],
      ],
    );
  }
}
