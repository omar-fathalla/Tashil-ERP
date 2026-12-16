import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/printing/receipt_document.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';
import 'package:tashil_erp/features/pos/presentation/pos_provider.dart';

/// Modal bottom sheet displaying the pixel-identical 58mm thermal receipt
/// preview for any committed [CommittedSale] (original or `"نسخة"` copy
/// reprint), live printer hardware status, and one-tap thermal printing
/// (`TAS2-24`).
///
/// Reused by `PosPaymentScreen` (`TAS2-23`) and Invoice History (`TAS2-25`).
class SaleReceiptPreviewSheet extends ConsumerStatefulWidget {
  const new({super.key, required this.sale, this.isCopy = true});

  final CommittedSale sale;

  /// When `true`, displays and prints the monochrome `"نسخة"` watermark banner
  /// (`TAS2-24` AC #2).
  final bool isCopy;

  /// Presents the 58mm receipt preview sheet and returns whether a print
  /// succeeded during the sheet's lifecycle.
  static Future<bool?> show(
    BuildContext context, {
    required CommittedSale sale,
    bool isCopy = true,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => SaleReceiptPreviewSheet(sale: sale, isCopy: isCopy),
    );
  }

  @override
  ConsumerState<SaleReceiptPreviewSheet> createState() =>
      _SaleReceiptPreviewSheetState();
}

class _SaleReceiptPreviewSheetState
    extends ConsumerState<SaleReceiptPreviewSheet> {
  ReceiptDocument? _document;
  ReceiptPrinterStatus? _printerStatus;
  bool _isLoading = true;
  bool _isPrinting = false;
  bool _didPrintSuccessfully = false;
  int _attemptCount = 0;
  String? _statusMessageAr;
  bool _isErrorMessage = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadPreviewAndStatus());
  }

  Future<void> _loadPreviewAndStatus() async {
    setState(() {
      _isLoading = true;
    });
    try {
      final service = ref.read(saleReceiptPrinterServiceProvider);
      final fallbackCashier = ref
          .read(memberSessionProvider)
          .activeMember
          ?.displayName;
      final doc = await service.buildDocumentForSale(
        widget.sale,
        isCopy: widget.isCopy || _didPrintSuccessfully,
        fallbackCashierName: fallbackCashier,
      );
      final status = await service.checkPrinterStatus();
      if (!mounted) return;
      setState(() {
        _document = doc;
        _printerStatus = status;
        _isLoading = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _isErrorMessage = true;
        _statusMessageAr = 'تعذّر تجهيز معاينة الإيصال.';
      });
    }
  }

  Future<void> _refreshStatus() async {
    final service = ref.read(saleReceiptPrinterServiceProvider);
    final status = await service.checkPrinterStatus();
    if (!mounted) return;
    setState(() {
      _printerStatus = status;
    });
  }

  Future<void> _printNow() async {
    if (_isPrinting) return;
    final attempt = ++_attemptCount;
    final printAsCopy = widget.isCopy || _didPrintSuccessfully;

    setState(() {
      _isPrinting = true;
      _statusMessageAr = null;
      _isErrorMessage = false;
    });

    try {
      final service = ref.read(saleReceiptPrinterServiceProvider);
      final fallbackCashier = ref
          .read(memberSessionProvider)
          .activeMember
          ?.displayName;
      final result = await service.printSale(
        widget.sale,
        isCopy: printAsCopy,
        attemptCount: attempt,
        fallbackCashierName: fallbackCashier,
      );
      if (!mounted) return;
      setState(() {
        if (result.document != null) {
          _document = result.document;
        }
        if (result.printerStatus != null) {
          _printerStatus = result.printerStatus;
        }
        if (result.isPrinted) {
          _didPrintSuccessfully = true;
          _isErrorMessage = false;
          _statusMessageAr = printAsCopy
              ? 'تمت طباعة نسخة الإيصال بنجاح.'
              : 'تمت طباعة الإيصال بنجاح.';
        } else {
          _isErrorMessage = true;
          _statusMessageAr = result.errorMessageAr ?? 'تعذّرت طباعة الإيصال.';
        }
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _isErrorMessage = true;
        _statusMessageAr =
            'تعذّرت طباعة الإيصال. الفاتورة محفوظة ويمكنك الإعادة.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isPrinting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sem = TashilSemanticColors.of(context);
    final text = Theme.of(context).textTheme;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.88;
    final effectiveCopy = widget.isCopy || _didPrintSuccessfully;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          key: const Key('sale_receipt_preview_sheet'),
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: TashilSpacing.page,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          effectiveCopy
                              ? 'معاينة الإيصال (نسخة)'
                              : 'معاينة الإيصال',
                          style: text.titleMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          Bidi.ltr(widget.sale.invoiceNo),
                          style: text.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const Key('receipt_preview_refresh_status'),
                    tooltip: 'فحص الطابعة',
                    onPressed: _isPrinting ? null : _refreshStatus,
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
            ),
            if (_printerStatus != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  TashilSpacing.page,
                  TashilSpacing.xs,
                  TashilSpacing.page,
                  TashilSpacing.xs,
                ),
                child: _PrinterHardwareBadge(status: _printerStatus!),
              ),
            if (_statusMessageAr != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  TashilSpacing.page,
                  TashilSpacing.xs,
                  TashilSpacing.page,
                  TashilSpacing.xs,
                ),
                child: Container(
                  key: Key(
                    _isErrorMessage
                        ? 'receipt_preview_error_banner'
                        : 'receipt_preview_success_banner',
                  ),
                  padding: const EdgeInsets.all(TashilSpacing.sm),
                  decoration: BoxDecoration(
                    color: _isErrorMessage
                        ? scheme.errorContainer
                        : sem.successContainer,
                    borderRadius: BorderRadius.circular(TashilRadius.medium),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        _isErrorMessage
                            ? Icons.print_disabled_outlined
                            : Icons.check_circle_outline,
                        size: 20,
                        color: _isErrorMessage
                            ? scheme.onErrorContainer
                            : sem.onSuccessContainer,
                      ),
                      const SizedBox(width: TashilSpacing.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: TashilSpacing.xs,
                          children: [
                            Text(
                              _statusMessageAr!,
                              style: text.bodyMedium?.copyWith(
                                color: _isErrorMessage
                                    ? scheme.onErrorContainer
                                    : sem.onSuccessContainer,
                              ),
                            ),
                            if (_isErrorMessage)
                              Text(
                                'الفاتورة محفوظة برقم '
                                '${Bidi.ltr(widget.sale.invoiceNo)} '
                                'ولن تتكرر عند إعادة الطباعة.',
                                style: text.bodySmall?.copyWith(
                                  color: scheme.onErrorContainer,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Expanded(
              child: _isLoading
                  ? const Center(child: LoadingIndicator())
                  : _document == null
                  ? Center(
                      child: Text('تعذّر عرض الإيصال.', style: text.bodyMedium),
                    )
                  : SingleChildScrollView(
                      padding: const EdgeInsets.all(TashilSpacing.page),
                      child: Center(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border.all(color: scheme.outlineVariant),
                            borderRadius: BorderRadius.circular(
                              TashilRadius.medium,
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(
                              TashilRadius.medium,
                            ),
                            child: _document!.toWidget(),
                          ),
                        ),
                      ),
                    ),
            ),
            Material(
              color: scheme.surfaceContainer,
              child: Padding(
                padding: const EdgeInsets.all(TashilSpacing.md),
                child: Row(
                  spacing: TashilSpacing.sm,
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        key: const Key('receipt_preview_close_button'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(
                            TashilSizes.posButtonHeight,
                          ),
                        ),
                        onPressed: _isPrinting
                            ? null
                            : () =>
                                  Navigator.of(context)
                                      .pop<bool>(_didPrintSuccessfully),
                        child: const Text(
                          'إغلاق',
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    Expanded(
                      child: FilledButton.icon(
                        key: const Key('receipt_preview_print_button'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(
                            TashilSizes.posButtonHeight,
                          ),
                        ),
                        onPressed: _isLoading || _isPrinting ? null : _printNow,
                        icon: _isPrinting
                            ? const LoadingIndicator(size: 24)
                            : const Icon(Icons.print_outlined),
                        label: Text(
                          effectiveCopy ? 'طباعة نسخة' : 'طباعة',
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PrinterHardwareBadge extends StatelessWidget {
  const new({required this.status});

  final ReceiptPrinterStatus status;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sem = TashilSemanticColors.of(context);
    final text = Theme.of(context).textTheme;

    final isReady = status == ReceiptPrinterStatus.ready;
    final isUnknown = status == ReceiptPrinterStatus.unknown;
    final bg = isReady
        ? sem.successContainer
        : isUnknown
        ? scheme.surfaceContainerHigh
        : scheme.errorContainer;
    final fg = isReady
        ? sem.onSuccessContainer
        : isUnknown
        ? scheme.onSurfaceVariant
        : scheme.onErrorContainer;
    final icon = isReady
        ? Icons.print_outlined
        : isUnknown
        ? Icons.help_outline
        : Icons.warning_amber_rounded;

    return Container(
      key: const Key('receipt_printer_status_badge'),
      padding: const EdgeInsets.symmetric(
        horizontal: TashilSpacing.md,
        vertical: TashilSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(TashilRadius.small),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: fg),
          const SizedBox(width: TashilSpacing.sm),
          Expanded(
            child: Text(
              status.labelAr,
              style: text.labelMedium?.copyWith(color: fg),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
