import 'dart:async' show unawaited;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/printing/fake_receipt_printer.dart';
import 'package:tashil_erp/core/printing/printing_provider.dart';
import 'package:tashil_erp/core/printing/receipt_document.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/core/printing/receipt_renderer.dart';

enum _ReceiptPreset { short, long15 }

enum _PrinterTarget { fake, sunmi, network }

/// Dev-flavor-only screen (`04b-printing-spike.md` / `TAS2-4`) for
/// benchmarking and verifying 58mm (`384 px`) Arabic receipt rasterization and
/// printing in debug or profile builds.
class PrintingSpikeScreen extends ConsumerStatefulWidget {
  const new({super.key, this.fakePrinter});

  /// Optional test-injected fake printer instance.
  final FakeReceiptPrinter? fakePrinter;

  @override
  ConsumerState<PrintingSpikeScreen> createState() =>
      _PrintingSpikeScreenState();
}

class _PrintingSpikeScreenState extends ConsumerState<PrintingSpikeScreen> {
  static const int _budgetMsPerCopy = 2000;

  late final FakeReceiptPrinter _fakePrinter =
      widget.fakePrinter ?? FakeReceiptPrinter();

  _ReceiptPreset _preset = _ReceiptPreset.long15;
  _PrinterTarget _target = _PrinterTarget.fake;
  ReceiptPrinterStatus _fakeStatus = ReceiptPrinterStatus.ready;
  bool _isPrinting = false;
  int _lastCopies = 0;
  Duration? _lastRenderDuration;
  Duration? _lastPrintDuration;
  int? _lastBitmapBytes;
  int? _lastWidthPx;
  int? _lastHeightPx;
  String? _errorMessage;
  ReceiptPrinterStatus? _hardwareStatus;

  ReceiptDocument get _document => _preset == _ReceiptPreset.short
      ? ReceiptDocument.shortSample()
      : ReceiptDocument.longSample();

  ReceiptPrinter get _activePrinter => switch (_target) {
    _PrinterTarget.fake => _fakePrinter,
    _PrinterTarget.sunmi => ref.read(receiptPrinterProvider),
    _PrinterTarget.network => ref.read(networkEscPosPrinterProvider),
  };

  Future<void> _refreshStatus() async {
    final current = await _activePrinter.status();
    if (!mounted) return;
    setState(() {
      _hardwareStatus = current;
    });
  }

  Future<void> _runPrint({required int copies}) async {
    if (_isPrinting || !ref.read(isDevFlavorProvider)) return;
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
    var lastWidth = 0;
    var lastHeight = 0;
    var completed = 0;

    try {
      for (var i = 0; i < copies; i++) {
        final metrics = await renderer.renderAndPrint(
          document: _document,
          printer: printer,
        );
        totalRender += metrics.renderDuration;
        totalPrint += metrics.printDuration;
        lastBytes = metrics.bitmapBytes;
        lastWidth = metrics.widthPx;
        lastHeight = metrics.heightPx;
        completed += 1;
      }

      final postPrintStatus = await printer.status();
      if (!mounted) return;
      setState(() {
        _lastCopies = completed;
        _lastRenderDuration = totalRender;
        _lastPrintDuration = totalPrint;
        _lastBitmapBytes = lastBytes;
        _lastWidthPx = lastWidth;
        _lastHeightPx = lastHeight;
        _hardwareStatus = postPrintStatus;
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
    final isDevFlavor = ref.watch(isDevFlavorProvider);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final totalRenderMs = _lastRenderDuration?.inMilliseconds ?? 0;
    final totalPrintMs = _lastPrintDuration?.inMilliseconds ?? 0;
    final perCopyRenderMs = _lastCopies > 0
        ? (totalRenderMs / _lastCopies).round()
        : 0;
    final perCopyPrintMs = _lastCopies > 0
        ? (totalPrintMs / _lastCopies).round()
        : 0;
    final perCopyTotalMs = perCopyRenderMs + perCopyPrintMs;
    final withinSla = _lastCopies > 0 && perCopyTotalMs < _budgetMsPerCopy;
    final sizeKb = ((_lastBitmapBytes ?? 0) / 1024).toStringAsFixed(1);

    return Scaffold(
      appBar: AppBar(
        title: const Text('تجربة الطباعة الحرارية 58mm'),
        actions: [
          if (isDevFlavor)
            IconButton(
              tooltip: 'فحص حالة الطابعة',
              icon: const Icon(Icons.refresh),
              onPressed: _refreshStatus,
            ),
        ],
      ),
      body: !isDevFlavor
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(TashilSpacing.page),
                child: Card(
                  child: Padding(
                    padding: EdgeInsets.all(TashilSpacing.md),
                    child: Text(
                      'شاشة اختبار الطباعة مفعلة لنسخة التطوير (dev) فقط.',
                    ),
                  ),
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(TashilSpacing.page),
              children: [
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
                              label: Text(
                                'قصيرة',
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            ButtonSegment(
                              value: _ReceiptPreset.long15,
                              label: Text(
                                'طويلة',
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                          selected: {_preset},
                          onSelectionChanged: (selection) =>
                              setState(() => _preset = selection.first),
                        ),
                        const SizedBox(height: TashilSpacing.sm),
                        Wrap(
                          spacing: TashilSpacing.xs,
                          runSpacing: TashilSpacing.xs,
                          children: [
                            for (final entry in const [
                              (_PrinterTarget.fake, 'FakePrinter'),
                              (_PrinterTarget.sunmi, 'SUNMI V3'),
                              (_PrinterTarget.network, 'Network (emulator)'),
                            ])
                              ChoiceChip(
                                label: Text(
                                  entry.$2,
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                selected: _target == entry.$1,
                                onSelected: (_) =>
                                    setState(() => _target = entry.$1),
                              ),
                          ],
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
                              label: const Text('طباعة نسخة'),
                            ),
                            FilledButton.tonalIcon(
                              key: const Key('print_spike_batch_btn'),
                              onPressed: _isPrinting
                                  ? null
                                  : () => _runPrint(copies: 20),
                              icon: const Icon(
                                Icons.collections_bookmark_outlined,
                              ),
                              label: const Text('طباعة 20'),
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
                          setState(
                            () => _fakeStatus = ReceiptPrinterStatus.ready,
                          );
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
                            'النسخ: $_lastCopies · زمن الرسم/نسخة: '
                            '$perCopyRenderMs ms · زمن الطباعة/نسخة: '
                            '$perCopyPrintMs ms (الإجمالي: '
                            '${totalRenderMs + totalPrintMs} ms)',
                            style: text.bodyMedium,
                          ),
                          Text(
                            'الأبعاد: '
                            '${_lastWidthPx ?? ReceiptRenderer.expectedWidthPx}'
                            '×${_lastHeightPx ?? 0} px · الحجم: '
                            '$sizeKb KB · هدف < 2 ثانية: '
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
                Center(child: _document.toWidget()),
              ],
            ),
    );
  }
}
