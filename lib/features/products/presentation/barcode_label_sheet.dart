import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/barcode_label_preview.dart';
import 'package:tashil_erp/core/printing/barcode_encoder.dart';
import 'package:tashil_erp/core/printing/barcode_label_document.dart';
import 'package:tashil_erp/core/printing/barcode_label_service.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/features/products/domain/product_search_models.dart';
import 'package:tashil_erp/features/settings/presentation/settings_provider.dart';

/// One printable barcode option (base unit or packaging unit) for
/// [BarcodeLabelPrintSheet].
@immutable
class PrintableBarcodeOption {
  const new({
    required this.barcode,
    required this.pricePiastres,
    this.unitName,
  });

  final String barcode;

  /// Resolved selling price in integer piastres.
  final int pricePiastres;
  final String? unitName;
}

/// Modal bottom sheet for previewing and printing 58mm thermal barcode labels
/// on the SUNMI V3 printer (`TAS2-13`).
///
/// Supports:
/// - Selecting among a product's barcodes or generating an in-store `29...`
///   EAN-13 barcode when none exists yet.
/// - Choosing the copy count (`1..100`) via quick presets (`1, 5, 10, 20`) or
///   `-` / `+` stepper controls.
/// - Toggling price visibility on the label.
/// - Live pixel-identical 58mm monochrome preview.
class BarcodeLabelPrintSheet extends ConsumerStatefulWidget {
  const new({
    super.key,
    required this.productName,
    required this.options,
    required this.defaultPricePiastres,
    this.defaultUnitName,
    this.onInternalBarcodeGenerated,
  });

  /// Convenience factory building label options directly from a
  /// [ProductDetailsView] (using resolved branch/unit prices).
  factory fromProductDetails(ProductDetailsView details) {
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
      defaultPricePiastres: basePrice,
      defaultUnitName: details.summary.baseUnitName,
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
  final int defaultPricePiastres;
  final String? defaultUnitName;

  /// Optional callback invoked if the user generates an internal barcode inside
  /// the sheet (e.g. from `ProductFormScreen` so it can be persisted on save).
  final ValueChanged<String>? onInternalBarcodeGenerated;

  @override
  ConsumerState<BarcodeLabelPrintSheet> createState() =>
      _BarcodeLabelPrintSheetState();
}

class _BarcodeLabelPrintSheetState
    extends ConsumerState<BarcodeLabelPrintSheet> {
  static const List<int> _presetCopies = <int>[1, 5, 10, 20];

  late List<PrintableBarcodeOption> _options;
  int _selectedIndex = 0;
  int _copies = 1;
  bool _showPrice = true;
  bool _printing = false;
  bool _generatedTransient = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _options = List<PrintableBarcodeOption>.of(widget.options);
  }

  PrintableBarcodeOption? get _selectedOption =>
      _options.isEmpty ? null : _options[_selectedIndex];

  void _setCopies(int next) {
    final clamped = next.clamp(1, kMaxBarcodeLabelCopies);
    if (clamped == _copies) return;
    setState(() => _copies = clamped);
  }

  Future<void> _generateInternalBarcode() async {
    final db = ref.read(appDatabaseProvider);
    final existingCodes = _options.map((o) => o.barcode).toSet();
    final generated = await generateUniqueInternalBarcode(
      db,
      exclude: existingCodes,
    );
    if (!mounted) return;
    setState(() {
      _options.add(
        PrintableBarcodeOption(
          barcode: generated,
          pricePiastres: widget.defaultPricePiastres,
          unitName: widget.defaultUnitName,
        ),
      );
      _selectedIndex = _options.length - 1;
      _generatedTransient = widget.onInternalBarcodeGenerated == null;
      _errorMessage = null;
    });
    widget.onInternalBarcodeGenerated?.call(generated);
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
        showPrice: _showPrice,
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
                  color: scheme.secondaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(TashilSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'لا يوجد باركود مسجّل لهذا الصنف بعد.',
                          style: textTheme.titleSmall?.copyWith(
                            color: scheme.onSecondaryContainer,
                          ),
                        ),
                        const SizedBox(height: TashilSpacing.xs),
                        Text(
                          'يمكنك توليد باركود داخلي (EAN-13 يبدأ بـ 29) '
                          'لطباعته على الملصق.',
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSecondaryContainer,
                          ),
                        ),
                        const SizedBox(height: TashilSpacing.sm),
                        FilledButton.tonalIcon(
                          key: const Key('barcode_label_generate_button'),
                          onPressed: _generateInternalBarcode,
                          icon: const Icon(Icons.auto_awesome_outlined),
                          label: const Text('توليد باركود داخلي'),
                        ),
                      ],
                    ),
                  ),
                ),
              ] else ...[
                // Barcode picker when product has multiple barcodes.
                if (_options.length > 1) ...[
                  DropdownButtonFormField<int>(
                    key: const Key('barcode_label_selector'),
                    initialValue: _selectedIndex,
                    decoration: const InputDecoration(
                      labelText: 'اختر الباركود',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      for (var i = 0; i < _options.length; i++)
                        DropdownMenuItem<int>(
                          value: i,
                          child: Text(
                            _options[i].unitName == null
                                ? Bidi.ltr(_options[i].barcode)
                                : '${Bidi.ltr(_options[i].barcode)} — '
                                      '${_options[i].unitName}',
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

                if (_generatedTransient) ...[
                  Card(
                    color: scheme.tertiaryContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(TashilSpacing.sm),
                      child: Text(
                        'ملاحظة: احفظ هذا الباركود الداخلي من شاشة "تعديل '
                        'الصنف" عند الاتصال بالإنترنت ليتعرف عليه الكاشير.',
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.onTertiaryContainer,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: TashilSpacing.sm),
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
                        showPrice: _showPrice,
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
                  value: _showPrice,
                  onChanged: _printing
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

                FilledButton.icon(
                  key: const Key('barcode_label_print_button'),
                  onPressed: _printing ? null : () => _print(storeName),
                  icon: _printing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.print_outlined),
                  label: Text(
                    _copies == 1 ? 'طباعة ليبل واحد' : 'طباعة ($_copies نسخة)',
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
