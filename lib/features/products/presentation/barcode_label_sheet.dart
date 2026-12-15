import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/barcode_label_preview.dart';
import 'package:tashil_erp/core/printing/barcode_encoder.dart';
import 'package:tashil_erp/core/printing/barcode_label_document.dart';
import 'package:tashil_erp/core/printing/barcode_label_service.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/features/products/domain/product_search_models.dart';
import 'package:tashil_erp/features/settings/presentation/settings_provider.dart';

/// One saved, printable barcode option (base unit or packaging unit) for
/// [BarcodeLabelPrintSheet].
@immutable
class PrintableBarcodeOption {
  const new({
    required this.barcode,
    required this.pricePiastres,
    this.unitName,
  });

  final String barcode;

  /// Resolved selling price in integer piastres (`> 0` when displaying price).
  final int pricePiastres;
  final String? unitName;
}

/// Modal bottom sheet for previewing and printing 58mm thermal barcode labels
/// on the SUNMI V3 printer (`TAS2-13`).
///
/// Only prints barcodes that have already been saved on the product so every
/// printed label scans back to the product at POS. When a product has no saved
/// barcodes yet, directs the user to open the edit product form to generate and
/// save an internal `29...` EAN-13 barcode first.
class BarcodeLabelPrintSheet extends ConsumerStatefulWidget {
  const new({
    super.key,
    required this.productName,
    required this.options,
    this.canEditProduct = false,
    this.isOnline = true,
    this.onOpenEditProduct,
  });

  /// Convenience factory building label options directly from a
  /// [ProductDetailsView] (using resolved branch/unit prices).
  factory fromProductDetails(
    ProductDetailsView details, {
    bool canEditProduct = false,
    bool isOnline = true,
    VoidCallback? onOpenEditProduct,
  }) {
    final basePrice =
        details.branchBasePrice ?? details.summary.baseSellingPrice;
    final unitById = <String, ProductUnitOption>{
      for (final u in details.units) u.id: u,
    };

    final options = <PrintableBarcodeOption>[
      for (final b in details.barcodes)
        PrintableBarcodeOption(
          barcode: b.barcode,
          unitName: b.productUnitName ?? details.summary.baseUnitName,
          pricePiastres:
              b.productUnitId != null && unitById.containsKey(b.productUnitId)
              ? unitById[b.productUnitId]!.resolvedPrice
              : basePrice,
        ),
    ];

    return BarcodeLabelPrintSheet(
      productName: details.summary.name,
      options: options,
      canEditProduct: canEditProduct,
      isOnline: isOnline,
      onOpenEditProduct: onOpenEditProduct,
    );
  }

  /// Opens [BarcodeLabelPrintSheet] as an M3 modal bottom sheet.
  static Future<BarcodeLabelPrintResult?> show(
    BuildContext context, {
    required BarcodeLabelPrintSheet sheet,
  }) {
    return showModalBottomSheet<BarcodeLabelPrintResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => sheet,
    );
  }

  final String productName;
  final List<PrintableBarcodeOption> options;
  final bool canEditProduct;
  final bool isOnline;

  /// Optional callback invoked when the product has no saved barcodes and the
  /// user chooses to open the product edit form to generate and save one.
  final VoidCallback? onOpenEditProduct;

  @override
  ConsumerState<BarcodeLabelPrintSheet> createState() =>
      _BarcodeLabelPrintSheetState();
}

class _BarcodeLabelPrintSheetState
    extends ConsumerState<BarcodeLabelPrintSheet> {
  static const List<int> _presetCopies = <int>[1, 5, 10, 20];

  int _selectedIndex = 0;
  int _copies = 1;
  bool _showPrice = true;
  bool _printing = false;
  String? _errorMessage;

  PrintableBarcodeOption? get _selectedOption =>
      widget.options.isEmpty ? null : widget.options[_selectedIndex];

  void _setCopies(int next) {
    final clamped = next.clamp(1, kMaxBarcodeLabelCopies);
    if (clamped == _copies) return;
    setState(() => _copies = clamped);
  }

  Future<void> _print(String? storeName) async {
    final option = _selectedOption;
    if (option == null || _printing) return;
    if (encodeBarcodeModules(option.barcode) == null) {
      setState(
        () => _errorMessage = 'الباركود يحتوي على أحرف غير مدعومة للطباعة.',
      );
      return;
    }
    final showPrice = _showPrice && option.pricePiastres > 0;

    setState(() {
      _printing = true;
      _errorMessage = null;
    });

    try {
      final document = BarcodeLabelDocument(
        productName: widget.productName,
        barcode: option.barcode,
        pricePiastres: option.pricePiastres,
        unitName: option.unitName,
        storeName: storeName,
        showPrice: showPrice,
      );
      final result = await ref
          .read(barcodeLabelPrinterProvider)
          .printLabels(label: document, copies: _copies);
      if (!mounted) return;
      Navigator.of(context).pop(result);
    } on PrinterException catch (error) {
      if (!mounted) return;
      setState(() {
        _printing = false;
        _errorMessage = error.messageAr;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _printing = false;
        _errorMessage = 'تعذّرت طباعة الليبل. تأكد من جاهزية طابعة SUNMI.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final storeName = ref.watch(companyProfileProvider).value?.tradeName;
    final selected = _selectedOption;
    final hasValidPrice = selected != null && selected.pricePiastres > 0;
    final effectiveShowPrice = _showPrice && hasValidPrice;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          TashilSpacing.page,
          0,
          TashilSpacing.page,
          TashilSpacing.xl,
        ),
        child: SingleChildScrollView(
          key: const Key('barcode_label_sheet'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('طباعة ليبل باركود', style: textTheme.titleLarge),
              const SizedBox(height: TashilSpacing.xs),
              Text(
                widget.productName,
                style: textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: TashilSpacing.md),

              if (selected == null) ...[
                Card(
                  key: const Key('barcode_label_no_saved_barcode_card'),
                  color: scheme.secondaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(TashilSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'لا يوجد باركود محفوظ لهذا الصنف بعد.',
                          style: textTheme.titleSmall?.copyWith(
                            color: scheme.onSecondaryContainer,
                          ),
                        ),
                        const SizedBox(height: TashilSpacing.xs),
                        Text(
                          'يجب توليد باركود داخلي وحفظه على الصنف أولاً من '
                          'شاشة تعديل الصنف حتى يتمكن الكاشير من مسحه عند '
                          'البيع.',
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSecondaryContainer,
                          ),
                        ),
                        if (widget.canEditProduct &&
                            widget.onOpenEditProduct != null) ...[
                          const SizedBox(height: TashilSpacing.sm),
                          FilledButton.tonalIcon(
                            key: const Key('barcode_label_open_edit_button'),
                            onPressed: widget.isOnline
                                ? () {
                                    Navigator.of(context).pop();
                                    widget.onOpenEditProduct!();
                                  }
                                : null,
                            icon: const Icon(Icons.edit_outlined),
                            label: const Text('تعديل الصنف'),
                          ),
                          if (!widget.isOnline) ...[
                            const SizedBox(height: TashilSpacing.xs),
                            Text(
                              'حفظ الباركود الجديد يتطلب اتصالاً بالإنترنت.',
                              style: textTheme.bodySmall?.copyWith(
                                color: scheme.onSecondaryContainer,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                ),
              ] else ...[
                // Barcode picker when product has multiple saved barcodes.
                if (widget.options.length > 1) ...[
                  DropdownButtonFormField<int>(
                    key: const Key('barcode_label_selector'),
                    initialValue: _selectedIndex,
                    decoration: const InputDecoration(
                      labelText: 'اختر الباركود',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      for (var i = 0; i < widget.options.length; i++)
                        DropdownMenuItem<int>(
                          value: i,
                          child: Text(
                            widget.options[i].unitName == null
                                ? Bidi.ltr(widget.options[i].barcode)
                                : '${Bidi.ltr(widget.options[i].barcode)} — '
                                      '${widget.options[i].unitName}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: _printing
                        ? null
                        : (v) {
                            if (v != null) setState(() => _selectedIndex = v);
                          },
                  ),
                  const SizedBox(height: TashilSpacing.md),
                ],

                // Live 58mm thermal label preview (scaled cleanly to width).
                DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: scheme.outlineVariant),
                    borderRadius: BorderRadius.circular(TashilRadius.medium),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(TashilRadius.medium),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: BarcodeLabelPreview(
                        productName: widget.productName,
                        barcode: selected.barcode,
                        pricePiastres: selected.pricePiastres,
                        unitName: selected.unitName,
                        storeName: storeName,
                        showPrice: effectiveShowPrice,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: TashilSpacing.md),

                // Copies stepper (`1..100`) + quick presets.
                Row(
                  children: [
                    Expanded(
                      child: Text('عدد النسخ', style: textTheme.titleSmall),
                    ),
                    IconButton.filledTonal(
                      key: const Key('barcode_label_copies_minus'),
                      tooltip: 'تقليل عدد النسخ',
                      onPressed: !_printing && _copies > 1
                          ? () => _setCopies(_copies - 1)
                          : null,
                      icon: const Icon(Icons.remove),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: TashilSpacing.md,
                      ),
                      child: Text(
                        '$_copies',
                        key: const Key('barcode_label_copies_value'),
                        style: textTheme.titleLarge,
                      ),
                    ),
                    IconButton.filledTonal(
                      key: const Key('barcode_label_copies_plus'),
                      tooltip: 'زيادة عدد النسخ',
                      onPressed: !_printing && _copies < kMaxBarcodeLabelCopies
                          ? () => _setCopies(_copies + 1)
                          : null,
                      icon: const Icon(Icons.add),
                    ),
                  ],
                ),
                const SizedBox(height: TashilSpacing.xs),
                Wrap(
                  spacing: TashilSpacing.xs,
                  children: [
                    for (final preset in _presetCopies)
                      ChoiceChip(
                        key: Key('barcode_label_preset_$preset'),
                        label: Text('$preset'),
                        selected: _copies == preset,
                        onSelected: _printing
                            ? null
                            : (_) => _setCopies(preset),
                      ),
                  ],
                ),
                const SizedBox(height: TashilSpacing.xs),
                SwitchListTile(
                  key: const Key('barcode_label_show_price_switch'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('إظهار السعر على الليبل'),
                  subtitle: !hasValidPrice
                      ? const Text('سعر الصنف غير محدد — سيُطبع بدون سعر.')
                      : null,
                  value: effectiveShowPrice,
                  onChanged: _printing || !hasValidPrice
                      ? null
                      : (v) => setState(() => _showPrice = v),
                ),

                if (_errorMessage != null) ...[
                  const SizedBox(height: TashilSpacing.xs),
                  Text(
                    _errorMessage!,
                    key: const Key('barcode_label_error'),
                    style: textTheme.bodySmall?.copyWith(color: scheme.error),
                    textAlign: TextAlign.center,
                  ),
                ],
                const SizedBox(height: TashilSpacing.md),

                Row(
                  children: [
                    Text(
                      _copies == 1 ? 'نسخة واحدة' : '$_copies نسخة',
                      key: const Key('barcode_label_copies_summary'),
                      style: textTheme.labelLarge?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: TashilSpacing.md),
                    Expanded(
                      child: FilledButton.icon(
                        key: const Key('barcode_label_print_button'),
                        onPressed: _printing ? null : () => _print(storeName),
                        icon: _printing
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.print_outlined),
                        label: const Text('طباعة'),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
