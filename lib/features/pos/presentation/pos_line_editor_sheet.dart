import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/button_group.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/core/design/widgets/text_fields.dart';
import 'package:tashil_erp/core/money/money_math.dart';
import 'package:tashil_erp/features/pos/domain/cart_models.dart';
import 'package:tashil_erp/features/pos/domain/offer_engine.dart';
import 'package:tashil_erp/features/pos/domain/offer_models.dart';
import 'package:tashil_erp/features/products/domain/product_form_models.dart';

/// Selectable packaging/base unit option inside [PosLineEditorSheet].
@immutable
class PosUnitChoice {
  const new({
    required this.name,
    required this.factorMilli,
    required this.catalogPricePiastres,
    this.productUnitId,
  });

  final String? productUnitId;
  final String name;
  final int factorMilli;
  final int catalogPricePiastres;
}

/// Manager override approval details returned to [PosLineEditorSheet] or
/// invoice discount sheets.
@immutable
class PosOverrideApproval {
  const new({required this.approverId, required this.approverName});

  final String approverId;
  final String approverName;
}

/// Output returned when saving or deleting a line in [PosLineEditorSheet].
@immutable
class PosLineEditorResult {
  const new({
    required this.productUnitId,
    required this.unitName,
    required this.unitFactorMilli,
    required this.quantityMilli,
    required this.catalogUnitPrice,
    required this.unitPrice,
    required this.lineDiscount,
    this.approvedBy,
    this.approvedByName,
    this.deleted = false,
  });

  const new deleted()
    : productUnitId = null,
      unitName = '',
      unitFactorMilli = 1000,
      quantityMilli = 0,
      catalogUnitPrice = 0,
      unitPrice = 0,
      lineDiscount = 0,
      approvedBy = null,
      approvedByName = null,
      deleted = true;

  final String? productUnitId;
  final String unitName;
  final int unitFactorMilli;
  final int quantityMilli;
  final int catalogUnitPrice;
  final int unitPrice;
  final int lineDiscount;
  final String? approvedBy;
  final String? approvedByName;
  final bool deleted;
}

/// M3 RTL bottom sheet for editing a POS cart line's quantity (including
/// decimal quantities for weighed/fractional units), packaging unit, unit
/// price (permission-gated), line discount (permission-gated), or removing the
/// line (`TAS2-22`).
class PosLineEditorSheet extends StatefulWidget {
  const new({
    super.key,
    required this.line,
    required this.unitChoices,
    required this.pricesIncludeVat,
    required this.canOverridePrice,
    required this.canDiscount,
    this.maxDiscountBp = 0,
    this.activeOffers = const <ScheduledOffer>[],
    this.nowMs,
    this.branchId,
    this.onRequestPriceOverride,
    this.onRequestDiscountOverride,
  });

  final PosCartLine line;
  final List<PosUnitChoice> unitChoices;
  final bool pricesIncludeVat;
  final bool canOverridePrice;
  final bool canDiscount;

  /// Active member's role discount cap in basis points (`0..10000`).
  final int maxDiscountBp;

  /// Active scheduled offers for live automatic discount preview (`TAS2-38`).
  final List<ScheduledOffer> activeOffers;
  final int? nowMs;
  final String? branchId;

  /// Invoked when a member without `pos.price_override` requests manager
  /// approval to unlock unit price editing.
  final Future<PosOverrideApproval?> Function()? onRequestPriceOverride;

  /// Invoked when a member without `pos.discount` (or exceeding
  /// [maxDiscountBp]) requests manager approval for a line discount.
  final Future<PosOverrideApproval?> Function(int requestedDiscountBp)?
  onRequestDiscountOverride;

  @override
  State<PosLineEditorSheet> createState() => _PosLineEditorSheetState();
}

class _PosLineEditorSheetState extends State<PosLineEditorSheet> {
  late PosUnitChoice _selectedUnit;
  late final TextEditingController _qtyController;
  late final TextEditingController _priceController;
  late final TextEditingController _discountAmountController;
  late final TextEditingController _discountPercentController;
  PosDiscountMode _discountMode = PosDiscountMode.amount;

  String? _approvedBy;
  String? _approvedByName;
  bool _priceUnlockedByOverride = false;
  bool _discountUnlockedByOverride = false;
  bool _isAuthorizing = false;
  String? _errorText;

  static const _weighedQuickQtys = <(String, int)>[
    ('0.25', 250),
    ('0.5', 500),
    ('1', 1000),
    ('1.5', 1500),
    ('2', 2000),
  ];

  static const _quickDiscountBps = <(String, int)>[
    ('5%', 500),
    ('10%', 1000),
    ('15%', 1500),
  ];

  bool get _canEditPrice => widget.canOverridePrice || _priceUnlockedByOverride;

  bool get _canEditDiscount =>
      widget.canDiscount || _discountUnlockedByOverride;

  @override
  void initState() {
    super.initState();
    _selectedUnit = widget.unitChoices.firstWhere(
      (u) => u.productUnitId == widget.line.productUnitId,
      orElse: () => widget.unitChoices.first,
    );
    _qtyController = TextEditingController(
      text: Money.qty(widget.line.quantityMilli),
    );
    _priceController = TextEditingController(
      text: formatPiastresForInput(widget.line.unitPrice),
    );
    _discountAmountController = TextEditingController(
      text: widget.line.lineDiscount > 0
          ? formatPiastresForInput(widget.line.lineDiscount)
          : '',
    );
    _discountPercentController = TextEditingController();
  }

  @override
  void dispose() {
    _qtyController.dispose();
    _priceController.dispose();
    _discountAmountController.dispose();
    _discountPercentController.dispose();
    super.dispose();
  }

  int? get _parsedQtyMilli => parseQuantityToMilli(_qtyController.text);

  int? get _parsedUnitPrice => Money.parsePiastres(_priceController.text);

  bool get _keepsScaleLabelLock {
    if (!widget.line.isScalePriceLabel) return false;
    return _parsedQtyMilli == widget.line.quantityMilli &&
        _parsedUnitPrice == widget.line.unitPrice &&
        _selectedUnit.productUnitId == widget.line.productUnitId;
  }

  int get _previewGross {
    if (_keepsScaleLabelLock) return widget.line.scaleLabelPricePiastres!;
    final qty = _parsedQtyMilli;
    final price = _parsedUnitPrice;
    if (qty == null || qty <= 0 || price == null || price < 0) return 0;
    return roundMulDiv(price, qty, 1000);
  }

  AppliedOfferResult? get _previewOffer {
    final qty = _parsedQtyMilli;
    final price = _parsedUnitPrice;
    final gross = _previewGross;
    if (qty == null || qty <= 0 || price == null || price < 0 || gross <= 0) {
      return null;
    }
    if (widget.activeOffers.isEmpty) return null;
    return OfferEngine.evaluateBestOffer(
      offers: widget.activeOffers,
      productId: widget.line.productId,
      categoryId: widget.line.categoryId,
      unitPrice: price,
      quantityMilli: qty,
      lineGross: gross,
      nowMs: widget.nowMs ?? DateTime.now().toUtc().millisecondsSinceEpoch,
      branchId: widget.branchId,
    );
  }

  int get _previewOfferDiscount =>
      _previewOffer?.discountPiastres ??
      (widget.activeOffers.isEmpty ? widget.line.offerDiscount : 0);

  String? get _previewOfferName =>
      _previewOffer?.offerName ??
      (widget.activeOffers.isEmpty ? widget.line.offerName : null);

  int get _previewManualBase {
    final base = _previewGross - _previewOfferDiscount;
    return base < 0 ? 0 : base;
  }

  int? get _parsedLineDiscountPiastres {
    if (_discountMode == PosDiscountMode.amount) {
      return Money.parsePiastres(_discountAmountController.text);
    }
    final bp = parsePercentToBp(_discountPercentController.text);
    if (bp == null) return null;
    return discountPiastresFromBp(basePiastres: _previewManualBase, rateBp: bp);
  }

  LinePriceResult? get _previewResult {
    final qty = _parsedQtyMilli;
    final price = _parsedUnitPrice;
    final manualDisc = _parsedLineDiscountPiastres;
    if (qty == null ||
        qty <= 0 ||
        price == null ||
        price < 0 ||
        manualDisc == null) {
      return null;
    }
    final offerDisc = _previewOfferDiscount;
    final totalDisc = (offerDisc + manualDisc) > _previewGross
        ? _previewGross
        : (offerDisc + manualDisc);
    return computeLine(
      LinePriceInput(
        unitPrice: price,
        quantityMilli: qty,
        lineDiscount: totalDisc,
        vatRateBp: widget.line.vatRateBp,
        lineGrossOverride: _keepsScaleLabelLock
            ? widget.line.scaleLabelPricePiastres
            : null,
      ),
      pricesIncludeVat: widget.pricesIncludeVat,
    );
  }

  void _selectUnit(PosUnitChoice choice) {
    if (choice.productUnitId == _selectedUnit.productUnitId) return;
    setState(() {
      _selectedUnit = choice;
      _priceController.text = formatPiastresForInput(
        choice.catalogPricePiastres,
      );
      _errorText = null;
    });
  }

  void _stepQty(int deltaMilli) {
    final current = _parsedQtyMilli ?? 0;
    final minMilli = widget.line.allowsFractional ? 250 : 1000;
    final next = current + deltaMilli;
    final clamped = next < minMilli ? minMilli : next;
    setState(() {
      _qtyController.text = Money.qty(clamped);
      _errorText = null;
    });
  }

  Future<void> _unlockPriceOverride() async {
    final callback = widget.onRequestPriceOverride;
    if (callback == null || _isAuthorizing) return;
    setState(() {
      _isAuthorizing = true;
      _errorText = null;
    });
    final approval = await callback();
    if (!mounted) return;
    setState(() {
      _isAuthorizing = false;
      if (approval != null) {
        _priceUnlockedByOverride = true;
        _approvedBy = approval.approverId;
        _approvedByName = approval.approverName;
      }
    });
  }

  Future<void> _unlockDiscountOverride() async {
    final callback = widget.onRequestDiscountOverride;
    if (callback == null || _isAuthorizing) return;
    setState(() {
      _isAuthorizing = true;
      _errorText = null;
    });
    final approval = await callback(100);
    if (!mounted) return;
    setState(() {
      _isAuthorizing = false;
      if (approval != null) {
        _discountUnlockedByOverride = true;
        _approvedBy = approval.approverId;
        _approvedByName = approval.approverName;
      }
    });
  }

  Future<void> _submit() async {
    final qtyMilli = _parsedQtyMilli;
    if (qtyMilli == null || qtyMilli <= 0) {
      setState(() => _errorText = 'أدخل كمية صحيحة أكبر من صفر.');
      return;
    }
    if (!widget.line.allowsFractional && qtyMilli % 1000 != 0) {
      setState(() => _errorText = 'هذا الصنف يقبل كميات صحيحة فقط.');
      return;
    }

    final unitPrice = _parsedUnitPrice;
    if (unitPrice == null || unitPrice < 0) {
      setState(() => _errorText = 'أدخل سعراً صحيحاً.');
      return;
    }

    final priceChangedFromCatalog =
        unitPrice != _selectedUnit.catalogPricePiastres;
    if (priceChangedFromCatalog && !_canEditPrice) {
      setState(() => _errorText = 'تعديل السعر يتطلب صلاحية أو موافقة مدير.');
      return;
    }

    final lineDiscount = _parsedLineDiscountPiastres;
    if (lineDiscount == null || lineDiscount < 0) {
      setState(() => _errorText = 'أدخل قيمة خصم صحيحة.');
      return;
    }
    final gross = _keepsScaleLabelLock
        ? widget.line.scaleLabelPricePiastres!
        : roundMulDiv(unitPrice, qtyMilli, 1000);
    final offerDisc = _previewOfferDiscount;
    final manualBase = gross - offerDisc;
    if (lineDiscount > manualBase) {
      setState(
        () =>
            _errorText = 'الخصم اليدوي لا يمكن أن يتجاوز صافي السطر بعد العرض.',
      );
      return;
    }

    if (lineDiscount > 0) {
      if (!_canEditDiscount) {
        setState(() => _errorText = 'الخصم يتطلب صلاحية أو موافقة مدير.');
        return;
      }
      final requestedBp = discountBpFromPiastres(
        grossPiastres: manualBase,
        discountPiastres: lineDiscount,
      );
      final exceedsCap =
          widget.canDiscount &&
          !_discountUnlockedByOverride &&
          widget.maxDiscountBp < 10000 &&
          requestedBp > widget.maxDiscountBp;
      if (exceedsCap) {
        final callback = widget.onRequestDiscountOverride;
        if (callback == null) {
          setState(
            () => _errorText = 'الخصم يتجاوز الحد المسموح لدورك الحالي.',
          );
          return;
        }
        setState(() => _isAuthorizing = true);
        final approval = await callback(requestedBp);
        if (!mounted) return;
        setState(() => _isAuthorizing = false);
        if (approval == null) return;
        _discountUnlockedByOverride = true;
        _approvedBy = approval.approverId;
        _approvedByName = approval.approverName;
      }
    }

    if (!mounted) return;
    Navigator.of(context).pop(
      PosLineEditorResult(
        productUnitId: _selectedUnit.productUnitId,
        unitName: _selectedUnit.name,
        unitFactorMilli: _selectedUnit.factorMilli,
        quantityMilli: qtyMilli,
        catalogUnitPrice: _selectedUnit.catalogPricePiastres,
        unitPrice: unitPrice,
        lineDiscount: lineDiscount,
        approvedBy: _approvedBy,
        approvedByName: _approvedByName,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = theme.textTheme;
    final preview = _previewResult;
    final catalogPriceText = Money.format(_selectedUnit.catalogPricePiastres);
    final viewInsets = MediaQuery.viewInsetsOf(context);

    return SafeArea(
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(
          TashilSpacing.page,
          0,
          TashilSpacing.page,
          TashilSpacing.md + viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          key: const Key('pos_line_editor_sheet'),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.line.productName,
                          style: text.titleMedium,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: TashilSpacing.xs),
                        Wrap(
                          spacing: TashilSpacing.sm,
                          runSpacing: TashilSpacing.xs,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'السعر الأساسي: $catalogPriceText',
                              style: text.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            if (widget.line.trackStock &&
                                widget.line.availableStockMilli != null)
                              StockBadge(
                                quantityMilli: widget.line.availableStockMilli!,
                                minStockMilli: widget.line.minStockMilli,
                                unit: widget.line.unitName,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (widget.unitChoices.length > 1) ...[
                const SizedBox(height: TashilSpacing.md),
                Text('وحدة البيع', style: text.labelLarge),
                const SizedBox(height: TashilSpacing.xs),
                Wrap(
                  spacing: TashilSpacing.sm,
                  runSpacing: TashilSpacing.xs,
                  children: [
                    for (final choice in widget.unitChoices)
                      FilterChip(
                        key: Key(
                          'pos_unit_choice_${choice.productUnitId ?? "base"}',
                        ),
                        selected:
                            choice.productUnitId == _selectedUnit.productUnitId,
                        label: Text(
                          '${choice.name} '
                          '(${Money.amount(choice.catalogPricePiastres)})',
                        ),
                        onSelected: (_) => _selectUnit(choice),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: TashilSpacing.md),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  IconButton.filledTonal(
                    key: const Key('pos_line_qty_minus_button'),
                    tooltip: 'تقليل الكمية',
                    onPressed: () =>
                        _stepQty(widget.line.allowsFractional ? -250 : -1000),
                    icon: const Icon(Icons.remove),
                  ),
                  const SizedBox(width: TashilSpacing.sm),
                  Expanded(
                    child: TashilTextField(
                      key: const Key('pos_line_qty_field'),
                      controller: _qtyController,
                      label: widget.line.allowsFractional
                          ? 'الكمية (عشري حتى 3 أرقام)'
                          : 'الكمية',
                      suffixText: _selectedUnit.name,
                      textDirection: TextDirection.ltr,
                      keyboardType: TextInputType.numberWithOptions(
                        decimal: widget.line.allowsFractional,
                      ),
                      onChanged: (_) => setState(() => _errorText = null),
                    ),
                  ),
                  const SizedBox(width: TashilSpacing.sm),
                  IconButton.filledTonal(
                    key: const Key('pos_line_qty_plus_button'),
                    tooltip: 'زيادة الكمية',
                    onPressed: () =>
                        _stepQty(widget.line.allowsFractional ? 250 : 1000),
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
              if (widget.line.allowsFractional) ...[
                const SizedBox(height: TashilSpacing.xs),
                Wrap(
                  spacing: TashilSpacing.xs,
                  runSpacing: TashilSpacing.xs,
                  children: [
                    for (final (label, milli) in _weighedQuickQtys)
                      ActionChip(
                        key: Key('pos_quick_qty_$milli'),
                        label: Text('$label ${_selectedUnit.name}'.trim()),
                        onPressed: () => setState(() {
                          _qtyController.text = label;
                          _errorText = null;
                        }),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: TashilSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: TashilTextField(
                      key: const Key('pos_line_price_field'),
                      controller: _priceController,
                      label: 'سعر الوحدة',
                      suffixText: Money.currency,
                      readOnly: !_canEditPrice,
                      textDirection: TextDirection.ltr,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      supportingText: _canEditPrice
                          ? (_priceUnlockedByOverride
                                ? 'معتمد من المدير ($_approvedByName)'
                                : null)
                          : 'مقفول لصلاحية الكاشير',
                      onChanged: (_) => setState(() => _errorText = null),
                    ),
                  ),
                  if (!_canEditPrice && widget.onRequestPriceOverride != null)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        start: TashilSpacing.sm,
                      ),
                      child: OutlinedButton.icon(
                        key: const Key('pos_unlock_price_button'),
                        onPressed: _isAuthorizing ? null : _unlockPriceOverride,
                        icon: const Icon(Icons.lock_open_outlined, size: 18),
                        label: const Text('موافقة مدير'),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: TashilSpacing.md),
              if (_previewOfferDiscount > 0 && _previewOfferName != null) ...[
                Container(
                  key: const Key('pos_line_editor_offer_banner'),
                  padding: const EdgeInsets.all(TashilSpacing.sm),
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(TashilRadius.medium),
                  ),
                  child: Row(
                    spacing: TashilSpacing.xs,
                    children: [
                      Icon(
                        Icons.local_offer_outlined,
                        size: 18,
                        color: scheme.onSecondaryContainer,
                      ),
                      Expanded(
                        child: Text(
                          'عرض تلقائي: $_previewOfferName '
                          '(-${Money.format(_previewOfferDiscount)})',
                          style: text.labelMedium?.copyWith(
                            color: scheme.onSecondaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: TashilSpacing.sm),
              ],
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('خصم السطر اليدوي', style: text.labelLarge),
                        if (_canEditDiscount &&
                            !_discountUnlockedByOverride &&
                            widget.maxDiscountBp > 0 &&
                            widget.maxDiscountBp < 10000)
                          Text(
                            'الحد المسموح بدون موافقة: '
                            '${_formatManualCapBp(widget.maxDiscountBp)}',
                            key: const Key('pos_line_discount_cap_hint'),
                            style: text.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: TashilSpacing.sm),
                  if (!_canEditDiscount &&
                      widget.onRequestDiscountOverride != null)
                    OutlinedButton.icon(
                      key: const Key('pos_unlock_line_discount_button'),
                      onPressed: _isAuthorizing
                          ? null
                          : _unlockDiscountOverride,
                      icon: const Icon(Icons.lock_open_outlined, size: 18),
                      label: const Text('موافقة مدير'),
                    )
                  else if (_canEditDiscount)
                    ButtonGroup<PosDiscountMode>(
                      key: const Key('pos_line_discount_mode_group'),
                      variant: ButtonGroupVariant.connected,
                      size: ButtonGroupSize.xs,
                      selected: {_discountMode},
                      onSelectionChanged: (sel) {
                        if (sel.isEmpty) return;
                        setState(() {
                          _discountMode = sel.first;
                          _errorText = null;
                        });
                      },
                      items: const [
                        ButtonGroupItem(
                          value: PosDiscountMode.amount,
                          label: 'مبلغ',
                        ),
                        ButtonGroupItem(
                          value: PosDiscountMode.percent,
                          label: 'نسبة',
                        ),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: TashilSpacing.xs),
              if (!_canEditDiscount)
                Text(
                  'تطبيق الخصم غير متاح لدور الكاشير بدون موافقة المدير.',
                  style: text.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                )
              else if (_discountMode == PosDiscountMode.amount)
                TashilTextField(
                  key: const Key('pos_line_discount_amount_field'),
                  controller: _discountAmountController,
                  label: 'قيمة الخصم',
                  suffixText: Money.currency,
                  textDirection: TextDirection.ltr,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (_) => setState(() => _errorText = null),
                )
              else ...[
                TashilTextField(
                  key: const Key('pos_line_discount_percent_field'),
                  controller: _discountPercentController,
                  label: 'نسبة الخصم',
                  suffixText: '%',
                  textDirection: TextDirection.ltr,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (_) => setState(() => _errorText = null),
                ),
                const SizedBox(height: TashilSpacing.xs),
                Wrap(
                  spacing: TashilSpacing.xs,
                  children: [
                    for (final (label, bp) in _quickDiscountBps)
                      ActionChip(
                        key: Key('pos_line_discount_preset_$bp'),
                        label: Text(label),
                        onPressed: () => setState(() {
                          _discountPercentController.text = '${bp ~/ 100}';
                          _errorText = null;
                        }),
                      ),
                  ],
                ),
              ],
              if (_errorText != null) ...[
                const SizedBox(height: TashilSpacing.sm),
                Text(
                  _errorText!,
                  key: const Key('pos_line_editor_error'),
                  style: text.bodySmall?.copyWith(color: scheme.error),
                ),
              ],
              const SizedBox(height: TashilSpacing.md),
              Card(
                elevation: 0,
                color: scheme.surfaceContainerHigh,
                child: Padding(
                  padding: const EdgeInsets.all(TashilSpacing.md),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'صافي السطر',
                          style: text.titleSmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: TashilSpacing.sm),
                      MoneyText(
                        preview?.lineTotal ?? 0,
                        style: text.titleLarge?.copyWith(color: scheme.primary),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: TashilSpacing.md),
              Row(
                children: [
                  TextButton.icon(
                    key: const Key('pos_line_delete_button'),
                    style: TextButton.styleFrom(foregroundColor: scheme.error),
                    onPressed: _isAuthorizing
                        ? null
                        : () =>
                              Navigator.of(context)
                                  .pop(const PosLineEditorResult.deleted()),
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: const Text('حذف'),
                  ),
                  const Spacer(),
                  TextButton(
                    key: const Key('pos_line_cancel_button'),
                    onPressed: _isAuthorizing
                        ? null
                        : () => Navigator.of(context).pop(),
                    child: const Text('إلغاء'),
                  ),
                  const SizedBox(width: TashilSpacing.sm),
                  FilledButton(
                    key: const Key('pos_line_save_button'),
                    onPressed: _isAuthorizing ? null : _submit,
                    child: const Text('حفظ'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _formatManualCapBp(int bp) {
  final whole = bp ~/ 100;
  final frac = bp % 100;
  if (frac == 0) return '$whole%';
  final fracStr = frac
      .toString()
      .padLeft(2, '0')
      .replaceAll(RegExp(r'0+$'), '');
  return '$whole.$fracStr%';
}
