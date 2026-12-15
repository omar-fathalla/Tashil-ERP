import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/text_fields.dart';
import 'package:tashil_erp/core/money/money_math.dart';
import 'package:tashil_erp/features/products/domain/product_form_models.dart';
import 'package:tashil_erp/features/receiving/domain/purchase_models.dart';

/// Selectable unit option on [ReceivingLineEditorSheet] (base unit or a
/// packaging unit such as a carton of 12).
@immutable
class ReceivingUnitChoice {
  const new({
    required this.name,
    required this.factorMilli,
    this.productUnitId,
  });

  /// `null` for the product's base unit, or `product_units.id` for packaging.
  final String? productUnitId;
  final String name;
  final int factorMilli;
}

/// Output returned when the user saves edits from [ReceivingLineEditorSheet].
@immutable
class ReceivingLineEditorResult {
  const new({
    required this.productUnitId,
    required this.unitName,
    required this.unitFactorMilli,
    required this.quantityMilli,
    required this.purchaseUnitCost,
    required this.lineDiscount,
    this.deleted = false,
  });

  const new deleted()
    : productUnitId = null,
      unitName = '',
      unitFactorMilli = 1000,
      quantityMilli = 0,
      purchaseUnitCost = 0,
      lineDiscount = 0,
      deleted = true;

  final String? productUnitId;
  final String unitName;
  final int unitFactorMilli;
  final int quantityMilli;
  final int purchaseUnitCost;
  final int lineDiscount;
  final bool deleted;
}

/// M3 RTL modal sheet to configure a receiving invoice line's unit, quantity,
/// unit cost, and optional line discount, with a live weighted-average cost
/// preview (`TAS2-19`, `core-schema §5.3`).
class ReceivingLineEditorSheet extends StatefulWidget {
  const new({
    super.key,
    required this.productName,
    required this.baseUnitName,
    required this.currentStockMilli,
    required this.currentCostPrice,
    required this.unitChoices,
    required this.initialUnitId,
    required this.initialQuantityMilli,
    required this.initialPurchaseUnitCost,
    this.initialLineDiscount = 0,
    this.allowsFractional = false,
    this.isEditingExisting = false,
  });

  final String productName;
  final String baseUnitName;
  final int currentStockMilli;
  final int currentCostPrice;
  final List<ReceivingUnitChoice> unitChoices;
  final String? initialUnitId;
  final int initialQuantityMilli;
  final int initialPurchaseUnitCost;
  final int initialLineDiscount;
  final bool allowsFractional;
  final bool isEditingExisting;

  @override
  State<ReceivingLineEditorSheet> createState() =>
      _ReceivingLineEditorSheetState();
}

class _ReceivingLineEditorSheetState extends State<ReceivingLineEditorSheet> {
  late ReceivingUnitChoice _selectedUnit;
  late final TextEditingController _qtyController;
  late final TextEditingController _costController;
  late final TextEditingController _discountController;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _selectedUnit = widget.unitChoices.firstWhere(
      (u) => u.productUnitId == widget.initialUnitId,
      orElse: () => widget.unitChoices.first,
    );
    _qtyController = TextEditingController(
      text: Money.qty(widget.initialQuantityMilli),
    );
    _costController = TextEditingController(
      text: widget.initialPurchaseUnitCost > 0
          ? formatPiastresForInput(widget.initialPurchaseUnitCost)
          : '',
    );
    _discountController = TextEditingController(
      text: widget.initialLineDiscount > 0
          ? formatPiastresForInput(widget.initialLineDiscount)
          : '',
    );
  }

  @override
  void dispose() {
    _qtyController.dispose();
    _costController.dispose();
    _discountController.dispose();
    super.dispose();
  }

  int? get _parsedQtyMilli => parseQuantityToMilli(_qtyController.text);
  int? get _parsedUnitCost => Money.parsePiastres(_costController.text);
  int? get _parsedDiscount => Money.parsePiastres(_discountController.text);

  void _selectUnit(ReceivingUnitChoice choice) {
    if (choice.productUnitId == _selectedUnit.productUnitId) return;
    final currentCost = _parsedUnitCost;
    final oldFactor = _selectedUnit.factorMilli;
    setState(() {
      _selectedUnit = choice;
      // Scale unit cost proportionally when switching units if a cost was
      // already entered (e.g. 10.00/piece -> 120.00/carton of 12).
      if (currentCost != null && currentCost > 0 && oldFactor > 0) {
        final scaled = roundMulDiv(currentCost, choice.factorMilli, oldFactor);
        _costController.text = formatPiastresForInput(scaled);
      }
      _errorText = null;
    });
  }

  void _submit() {
    final qtyMilli = _parsedQtyMilli;
    if (qtyMilli == null || qtyMilli <= 0) {
      setState(() => _errorText = 'أدخل كمية صحيحة أكبر من صفر.');
      return;
    }
    if (!widget.allowsFractional && qtyMilli % 1000 != 0) {
      setState(() => _errorText = 'هذا الصنف يقبل كميات صحيحة فقط.');
      return;
    }
    final unitCost = _parsedUnitCost;
    if (unitCost == null || unitCost < 0) {
      setState(() => _errorText = 'أدخل تكلفة صحيحة (قرش أو جنيه).');
      return;
    }
    final discount = _parsedDiscount;
    if (discount == null || discount < 0) {
      setState(() => _errorText = 'قيمة الخصم غير صالحة.');
      return;
    }
    final lineGross = roundMulDiv(unitCost, qtyMilli, 1000);
    if (discount > lineGross) {
      setState(() => _errorText = 'خصم السطر أكبر من إجمالي السطر.');
      return;
    }

    Navigator.of(context).pop(
      ReceivingLineEditorResult(
        productUnitId: _selectedUnit.productUnitId,
        unitName: _selectedUnit.name,
        unitFactorMilli: _selectedUnit.factorMilli,
        quantityMilli: qtyMilli,
        purchaseUnitCost: unitCost,
        lineDiscount: discount,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final qtyMilli = _parsedQtyMilli;
    final unitCost = _parsedUnitCost;
    final discount = _parsedDiscount ?? 0;

    int? baseQtyMilli;
    int? lineNet;
    int? netBaseUnitCost;
    int? projectedWeightedCost;

    if (qtyMilli != null && qtyMilli > 0 && unitCost != null && unitCost >= 0) {
      baseQtyMilli = computeBaseQuantityMilli(
        quantityMilli: qtyMilli,
        unitFactorMilli: _selectedUnit.factorMilli,
      );
      final gross = roundMulDiv(unitCost, qtyMilli, 1000);
      if (discount >= 0 && discount <= gross && baseQtyMilli > 0) {
        lineNet = gross - discount;
        netBaseUnitCost = computeNetBaseUnitCost(
          lineNet: lineNet,
          baseQuantityMilli: baseQtyMilli,
        );
        projectedWeightedCost = computeWeightedAverageCost(
          oldQtyMilli: widget.currentStockMilli,
          oldCostPiastres: widget.currentCostPrice,
          inQtyMilli: baseQtyMilli,
          inCostPiastres: netBaseUnitCost,
        );
      }
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          TashilSpacing.page,
          TashilSpacing.sm,
          TashilSpacing.page,
          MediaQuery.viewInsetsOf(context).bottom + TashilSpacing.page,
        ),
        child: Column(
          key: const Key('receiving_line_editor_sheet'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.productName,
              style: textTheme.titleLarge,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: TashilSpacing.xs),
            Text(
              'الرصيد الحالي: ${Money.qty(widget.currentStockMilli)} '
              '${widget.baseUnitName} · التكلفة الحالية: '
              '${Money.format(widget.currentCostPrice)}',
              style: textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            if (widget.unitChoices.length > 1) ...[
              const SizedBox(height: TashilSpacing.md),
              Text('وحدة الاستلام', style: textTheme.labelLarge),
              const SizedBox(height: TashilSpacing.xs),
              Wrap(
                spacing: TashilSpacing.xs,
                runSpacing: TashilSpacing.xs,
                children: [
                  for (final choice in widget.unitChoices)
                    ChoiceChip(
                      key: Key(
                        'receiving_unit_chip_${choice.productUnitId ?? 'base'}',
                      ),
                      label: Text(
                        choice.factorMilli == 1000
                            ? choice.name
                            : '${choice.name} '
                                  '(×${Money.qty(choice.factorMilli)})',
                      ),
                      selected:
                          choice.productUnitId == _selectedUnit.productUnitId,
                      onSelected: (_) => _selectUnit(choice),
                    ),
                ],
              ),
            ],
            const SizedBox(height: TashilSpacing.md),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TashilTextField(
                    key: const Key('receiving_line_qty_field'),
                    controller: _qtyController,
                    label: 'الكمية',
                    isRequired: true,
                    suffixText: _selectedUnit.name,
                    textDirection: TextDirection.ltr,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (_) => setState(() => _errorText = null),
                  ),
                ),
                const SizedBox(width: TashilSpacing.sm),
                Expanded(
                  child: TashilTextField(
                    key: const Key('receiving_line_cost_field'),
                    controller: _costController,
                    label: 'تكلفة الوحدة',
                    isRequired: true,
                    suffixText: Money.currency,
                    textDirection: TextDirection.ltr,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (_) => setState(() => _errorText = null),
                  ),
                ),
              ],
            ),
            const SizedBox(height: TashilSpacing.sm),
            TashilTextField(
              key: const Key('receiving_line_discount_field'),
              controller: _discountController,
              label: 'خصم السطر (اختياري)',
              suffixText: Money.currency,
              textDirection: TextDirection.ltr,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => setState(() => _errorText = null),
            ),
            if (baseQtyMilli != null &&
                netBaseUnitCost != null &&
                projectedWeightedCost != null &&
                lineNet != null) ...[
              const SizedBox(height: TashilSpacing.md),
              Container(
                key: const Key('receiving_line_cost_preview_card'),
                padding: const EdgeInsets.all(TashilSpacing.sm),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(TashilRadius.medium),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'الكمية بالوحدة الأساسية',
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        Text(
                          '${Money.qty(baseQtyMilli)} ${widget.baseUnitName}',
                          key: const Key('receiving_line_base_qty_preview'),
                          style: textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: TashilSpacing.xs / 2),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'صافي السطر',
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        Text(
                          Money.format(lineNet),
                          style: textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: TashilSpacing.xs / 2),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'متوسط التكلفة المتوقع',
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        Text(
                          Money.format(projectedWeightedCost),
                          key: const Key('receiving_line_wac_preview'),
                          style: textTheme.titleSmall?.copyWith(
                            color: scheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
            if (_errorText != null) ...[
              const SizedBox(height: TashilSpacing.sm),
              Text(
                _errorText!,
                style: textTheme.bodySmall?.copyWith(color: scheme.error),
              ),
            ],
            const SizedBox(height: TashilSpacing.md),
            Row(
              children: [
                if (widget.isEditingExisting) ...[
                  OutlinedButton(
                    key: const Key('receiving_line_delete_button'),
                    onPressed: () =>
                        Navigator.of(context)
                            .pop(const ReceivingLineEditorResult.deleted()),
                    child: const Text(
                      'حذف',
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: TashilSpacing.xs),
                ],
                Expanded(
                  child: OutlinedButton(
                    key: const Key('receiving_line_cancel_button'),
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text(
                      'إلغاء',
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(width: TashilSpacing.sm),
                Expanded(
                  child: FilledButton(
                    key: const Key('receiving_line_save_button'),
                    onPressed: _submit,
                    child: const Text(
                      'حفظ',
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens [ReceivingLineEditorSheet] and returns the updated line values or
/// `null` when cancelled.
Future<ReceivingLineEditorResult?> showReceivingLineEditorSheet(
  BuildContext context, {
  required String productName,
  required String baseUnitName,
  required int currentStockMilli,
  required int currentCostPrice,
  required List<ReceivingUnitChoice> unitChoices,
  required String? initialUnitId,
  required int initialQuantityMilli,
  required int initialPurchaseUnitCost,
  int initialLineDiscount = 0,
  bool allowsFractional = false,
  bool isEditingExisting = false,
}) {
  return showModalBottomSheet<ReceivingLineEditorResult>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => ReceivingLineEditorSheet(
      productName: productName,
      baseUnitName: baseUnitName,
      currentStockMilli: currentStockMilli,
      currentCostPrice: currentCostPrice,
      unitChoices: unitChoices,
      initialUnitId: initialUnitId,
      initialQuantityMilli: initialQuantityMilli,
      initialPurchaseUnitCost: initialPurchaseUnitCost,
      initialLineDiscount: initialLineDiscount,
      allowsFractional: allowsFractional,
      isEditingExisting: isEditingExisting,
    ),
  );
}
