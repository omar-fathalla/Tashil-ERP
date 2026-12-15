import 'dart:async' show unawaited;

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/printing/fake_receipt_printer.dart';
import 'package:tashil_erp/core/printing/printing_provider.dart';
import 'package:tashil_erp/core/printing/receipt_document.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';

enum _ReceiptPreset { short, long10 }

enum _PrinterTarget { fake, sunmi }

/// Dev-only screen (`04b-printing-spike.md` / `TAS2-4`) for benchmarking and
/// verifying 58mm (`384 px`) Arabic receipt rasterization and printing.
class PrintingSpikeScreen extends ConsumerStatefulWidget {
  const new({super.key, this.fakePrinter});

  /// Optional test-injected fake printer instance.
  final FakeReceiptPrinter? fakePrinter;

  @override
  ConsumerState<PrintingSpikeScreen> createState() =>
      _PrintingSpikeScreenState();
}

class _PrintingSpikeScreenState extends ConsumerState<PrintingSpikeScreen> {
  final GlobalKey _receiptBoundaryKey = GlobalKey();
  late final FakeReceiptPrinter _fakePrinter =
      widget.fakePrinter ?? FakeReceiptPrinter();

  _ReceiptPreset _preset = _ReceiptPreset.long10;
  _PrinterTarget _target = _PrinterTarget.fake;
  ReceiptPrinterStatus _fakeStatus = ReceiptPrinterStatus.ready;
  bool _isPrinting = false;
  int _lastCopies = 0;
  Duration? _lastRenderDuration;
  Duration? _lastPrintDuration;
  int? _lastBitmapBytes;
  int? _lastHeightPx;
  String? _errorMessage;
  ReceiptPrinterStatus? _hardwareStatus;

  ReceiptDocument get _document => _preset == _ReceiptPreset.short
      ? ReceiptDocument.shortSample()
      : ReceiptDocument.longSample();

  ReceiptPrinter get _activePrinter => _target == _PrinterTarget.fake
      ? _fakePrinter
      : ref.read(receiptPrinterProvider);

  Future<void> _refreshStatus() async {
    final current = await _activePrinter.status();
    if (!mounted) return;
    setState(() {
      _hardwareStatus = current;
    });
  }

  Future<void> _runPrint({required int copies}) async {
    if (_isPrinting) return;
    setState(() {
      _isPrinting = true;
      _errorMessage = null;
    });

    final renderer = ref.read(receiptRendererProvider);
    final printer = _activePrinter;
    if (printer is FakeReceiptPrinter) {
      printer.simulatedStatus = _fakeStatus;
    }

    var totalRender = Duration.zero;
    var totalPrint = Duration.zero;
    var lastBytes = 0;
    var lastHeight = 0;
    var completed = 0;

    try {
      final useLiveBoundary = _receiptBoundaryKey.currentContext != null;
      final firstRaster = useLiveBoundary
          ? await renderer.renderFromBoundaryKey(_receiptBoundaryKey)
          : await renderer.renderDocument(_document);
      totalRender += firstRaster.renderDuration;
      lastBytes = firstRaster.pngBytes.length;
      lastHeight = firstRaster.heightPx;

      for (var i = 0; i < copies; i++) {
        final printWatch = Stopwatch()..start();
        await printer.printBitmap(firstRaster.pngBytes);
        await printer.feed();
        await printer.cut();
        printWatch.stop();
        totalPrint += printWatch.elapsed;
        completed += 1;
      }

      if (!mounted) return;
      setState(() {
        _lastCopies = completed;
        _lastRenderDuration = totalRender;
        _lastPrintDuration = totalPrint;
        _lastBitmapBytes = lastBytes;
        _lastHeightPx = lastHeight;
        _hardwareStatus = ReceiptPrinterStatus.ready;
      });
    } on PrinterException catch (error) {
      if (!mounted) return;
      setState(() {
        _lastCopies = completed;
        _hardwareStatus = error.status;
        _errorMessage = error.messageAr;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'تعذرت الطباعة: $error';
      });
    } finally {
      if (mounted) {
        setState(() => _isPrinting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final totalMs =
        (_lastRenderDuration?.inMilliseconds ?? 0) +
        (_lastPrintDuration?.inMilliseconds ?? 0);
    final withinSla = _lastCopies > 0 && (totalMs / _lastCopies) < 3000;

    return Scaffold(
      appBar: AppBar(
        title: const Text('تجربة الطباعة الحرارية 58mm'),
        actions: [
          IconButton(
            tooltip: 'فحص حالة الطابعة',
            icon: const Icon(Icons.refresh),
            onPressed: _refreshStatus,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(TashilSpacing.page),
        children: [
          if (!kDebugMode)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(TashilSpacing.md),
                child: Text('شاشة اختبار التطوير غير مفعلة في وضع الإنتاج.'),
              ),
            ),
          Card.outlined(
            child: Padding(
              padding: const EdgeInsets.all(TashilSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('إعدادات الاختبار', style: text.titleMedium),
                  const SizedBox(height: TashilSpacing.sm),
                  SegmentedButton<_ReceiptPreset>(
                    segments: const [
                      ButtonSegment(
                        value: _ReceiptPreset.short,
                        label: Text('قصيرة (3 أصناف)'),
                      ),
                      ButtonSegment(
                        value: _ReceiptPreset.long10,
                        label: Text('طويلة (10 أصناف)'),
                      ),
                    ],
                    selected: {_preset},
                    onSelectionChanged: (selection) =>
                        setState(() => _preset = selection.first),
                  ),
                  const SizedBox(height: TashilSpacing.sm),
                  SegmentedButton<_PrinterTarget>(
                    segments: const [
                      ButtonSegment(
                        value: _PrinterTarget.fake,
                        label: Text('FakePrinter'),
                      ),
                      ButtonSegment(
                        value: _PrinterTarget.sunmi,
                        label: Text('SUNMI V3'),
                      ),
                    ],
                    selected: {_target},
                    onSelectionChanged: (selection) =>
                        setState(() => _target = selection.first),
                  ),
                  if (_target == _PrinterTarget.fake) ...[
                    const SizedBox(height: TashilSpacing.sm),
                    Wrap(
                      spacing: TashilSpacing.xs,
                      runSpacing: TashilSpacing.xs,
                      children: [
                        for (final status in const [
                          ReceiptPrinterStatus.ready,
                          ReceiptPrinterStatus.outOfPaper,
                          ReceiptPrinterStatus.overheat,
                        ])
                          ChoiceChip(
                            label: Text(status.name),
                            selected: _fakeStatus == status,
                            onSelected: (_) =>
                                setState(() => _fakeStatus = status),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: TashilSpacing.md),
                  Wrap(
                    spacing: TashilSpacing.sm,
                    runSpacing: TashilSpacing.sm,
                    children: [
                      FilledButton.icon(
                        key: const Key('print_spike_single_btn'),
                        onPressed: _isPrinting
                            ? null
                            : () => _runPrint(copies: 1),
                        icon: const Icon(Icons.print_outlined),
                        label: const Text('طباعة نسخة واحدة'),
                      ),
                      FilledButton.tonalIcon(
                        key: const Key('print_spike_batch_btn'),
                        onPressed: _isPrinting
                            ? null
                            : () => _runPrint(copies: 20),
                        icon: const Icon(Icons.collections_bookmark_outlined),
                        label: const Text('اختبار 20 نسخة'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: TashilSpacing.md),
          if (_errorMessage != null)
            Card(
              color: scheme.errorContainer,
              child: ListTile(
                leading: Icon(Icons.error_outline, color: scheme.error),
                title: Text(
                  _errorMessage!,
                  style: text.titleSmall?.copyWith(
                    color: scheme.onErrorContainer,
                  ),
                ),
                trailing: TextButton(
                  onPressed: () {
                    setState(() => _fakeStatus = ReceiptPrinterStatus.ready);
                    unawaited(_runPrint(copies: 1));
                  },
                  child: const Text('إعادة المحاولة'),
                ),
              ),
            ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(TashilSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('مؤشرات الأداء والحالة', style: text.titleMedium),
                  const SizedBox(height: TashilSpacing.xs),
                  Text(
                    'الحالة: ${(_hardwareStatus ?? _fakeStatus).labelAr}',
                    style: text.bodyMedium,
                  ),
                  if (_lastCopies > 0) ...[
                    Text(
                      'النسخ: $_lastCopies · زمن الرسم: '
                      '${_lastRenderDuration?.inMilliseconds ?? 0} ms · '
                      'زمن الطباعة: '
                      '${_lastPrintDuration?.inMilliseconds ?? 0} ms',
                      style: text.bodyMedium,
                    ),
                    Text(
                      'الأبعاد: ${TashilSizes.receiptDots.toInt()}×'
                      '${_lastHeightPx ?? 0} px · الحجم: '
                      '${((_lastBitmapBytes ?? 0) / 1024).toStringAsFixed(1)}'
                      ' KB · هدف < 3 ثواني: '
                      '${withinSla ? 'متحقق' : 'مرفوض'}',
                      style: text.bodySmall?.copyWith(
                        color: withinSla ? scheme.primary : scheme.error,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: TashilSpacing.md),
          Text('معاينة Bitmap بعرض 384 نقطة', style: text.titleSmall),
          const SizedBox(height: TashilSpacing.xs),
          Center(
            child: RepaintBoundary(
              key: _receiptBoundaryKey,
              child: _document.toWidget(),
            ),
          ),
        ],
      ),
    );
  }
}
