import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/button_group.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/core/design/widgets/text_fields.dart';
import 'package:tashil_erp/core/money/money_math.dart';
import 'package:tashil_erp/features/pos/domain/cart_models.dart';
import 'package:tashil_erp/features/pos/presentation/pos_line_editor_sheet.dart';
import 'package:tashil_erp/features/products/domain/product_form_models.dart';

/// Output returned when applying or clearing an invoice-level discount in
/// [PosInvoiceDiscountSheet].
@immutable
class PosInvoiceDiscountResult {
  const new({
    required this.invoiceDiscountPiastres,
    this.approvedBy,
    this.approvedByName,
  });

  final int invoiceDiscountPiastres;
  final String? approvedBy;
  final String? approvedByName;
}

/// M3 RTL bottom sheet for applying or removing an invoice-level discount
/// (fixed EGP amount or `%` percentage) distributed proportionally across cart
/// lines per `core-schema §1.4` (`TAS2-22`).
///
/// Enforces the cashier boundary: cashiers cannot apply discounts directly
/// without Manager PIN Override via [onAuthorizeDiscount].
class PosInvoiceDiscountSheet extends StatefulWidget {
  const new({
    super.key,
    required this.cart,
    required this.canDiscount,
    this.maxDiscountBp = 0,
    this.onAuthorizeDiscount,
  });

  final PosCartState cart;
  final bool canDiscount;
  final int maxDiscountBp;
  final Future<PosOverrideApproval?> Function(int requestedDiscountBp)?
  onAuthorizeDiscount;

  @override
  State<PosInvoiceDiscountSheet> createState() =>
      _PosInvoiceDiscountSheetState();
}

class _PosInvoiceDiscountSheetState extends State<PosInvoiceDiscountSheet> {
  late final TextEditingController _amountController;
  late final TextEditingController _percentController;
  PosDiscountMode _mode = PosDiscountMode.amount;
  bool _isAuthorizing = false;
  String? _errorText;

  static const _quickPercents = <(String, int)>[
    ('5%', 500),
    ('10%', 1000),
    ('15%', 1500),
    ('20%', 2000),
  ];

  @override
  void initState() {
    super.initState();
    _amountController = TextEditingController(
      text: widget.cart.clampedInvoiceDiscount > 0
          ? formatPiastresForInput(widget.cart.clampedInvoiceDiscount)
          : '',
    );
    _percentController = TextEditingController();
  }

  @override
  void dispose() {
    _amountController.dispose();
    _percentController.dispose();
    super.dispose();
  }

  int get _preNetTotal => widget.cart.preNetTotal;

  int? get _parsedDiscountPiastres {
    if (_mode == PosDiscountMode.amount) {
      return Money.parsePiastres(_amountController.text);
    }
    final bp = parsePercentToBp(_percentController.text);
    if (bp == null) return null;
    return discountPiastresFromBp(basePiastres: _preNetTotal, rateBp: bp);
  }

  InvoicePriceResult get _previewTotals {
    final disc = _parsedDiscountPiastres ?? 0;
    final safeDisc = disc < 0 ? 0 : (disc > _preNetTotal ? _preNetTotal : disc);
    return widget.cart.copyWith(invoiceDiscount: safeDisc).totals;
  }

  Future<void> _submit() async {
    final discount = _parsedDiscountPiastres;
    if (discount == null || discount < 0) {
      setState(() => _errorText = 'أدخل قيمة خصم صحيحة.');
      return;
    }
    if (discount > _preNetTotal) {
      setState(
        () => _errorText = 'خصم الفاتورة لا يمكن أن يتجاوز صافي الأصناف.',
      );
      return;
    }

    String? approvedBy;
    String? approvedByName;

    if (discount > 0) {
      final preview = widget.cart.copyWith(invoiceDiscount: discount);
      final effectiveBp = preview.effectiveManualDiscountBp;
      final needsOverride =
          !widget.canDiscount ||
          (widget.maxDiscountBp < 10000 && effectiveBp > widget.maxDiscountBp);

      if (needsOverride) {
        final callback = widget.onAuthorizeDiscount;
        if (callback == null) {
          setState(
            () =>
                _errorText = 'تطبيق خصم الفاتورة يتطلب صلاحية أو موافقة مدير.',
          );
          return;
        }
        setState(() {
          _isAuthorizing = true;
          _errorText = null;
        });
        final approval = await callback(effectiveBp);
        if (!mounted) return;
        setState(() => _isAuthorizing = false);
        if (approval == null) return;
        approvedBy = approval.approverId;
        approvedByName = approval.approverName;
      }
    }

    if (!mounted) return;
    Navigator.of(context).pop(
      PosInvoiceDiscountResult(
        invoiceDiscountPiastres: discount,
        approvedBy: approvedBy,
        approvedByName: approvedByName,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = theme.textTheme;
    final preview = _previewTotals;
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
          key: const Key('pos_invoice_discount_sheet'),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: Text('خصم الفاتورة', style: text.titleLarge)),
                  ButtonGroup<PosDiscountMode>(
                    key: const Key('pos_invoice_discount_mode_group'),
                    variant: ButtonGroupVariant.connected,
                    size: ButtonGroupSize.xs,
                    selected: {_mode},
                    onSelectionChanged: (sel) {
                      if (sel.isEmpty) return;
                      setState(() {
                        _mode = sel.first;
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
              if (!widget.canDiscount) ...[
                const SizedBox(height: TashilSpacing.xs),
                Text(
                  'تطبيق الخصم سيطلب رمز PIN المدير عند التأكيد.',
                  style: text.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ] else if (widget.maxDiscountBp > 0 &&
                  widget.maxDiscountBp < 10000) ...[
                const SizedBox(height: TashilSpacing.xs),
                Text(
                  'حد الخصم اليدوي المسموح لدورك: '
                  '${_formatInvoiceCapBp(widget.maxDiscountBp)} '
                  '(الأعلى يطلب موافقة مدير).',
                  key: const Key('pos_invoice_discount_cap_hint'),
                  style: text.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: TashilSpacing.md),
              if (_mode == PosDiscountMode.amount)
                TashilTextField(
                  key: const Key('pos_invoice_discount_amount_field'),
                  controller: _amountController,
                  label: 'قيمة خصم الفاتورة',
                  suffixText: Money.currency,
                  textDirection: TextDirection.ltr,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (_) => setState(() => _errorText = null),
                )
              else ...[
                TashilTextField(
                  key: const Key('pos_invoice_discount_percent_field'),
                  controller: _percentController,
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
                    for (final (label, bp) in _quickPercents)
                      ActionChip(
                        key: Key('pos_invoice_discount_preset_$bp'),
                        label: Text(label),
                        onPressed: () => setState(() {
                          _percentController.text = '${bp ~/ 100}';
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
                  key: const Key('pos_invoice_discount_error'),
                  style: text.bodySmall?.copyWith(color: scheme.error),
                ),
              ],
              const SizedBox(height: TashilSpacing.md),
              Card(
                elevation: 0,
                color: scheme.surfaceContainerHigh,
                child: Padding(
                  padding: const EdgeInsets.all(TashilSpacing.md),
                  child: Column(
                    spacing: TashilSpacing.xs,
                    children: [
                      _SummaryRow(
                        label: 'المجموع الفرعي',
                        piastres: preview.subTotal,
                      ),
                      _SummaryRow(
                        label: 'إجمالي الخصم',
                        piastres: -preview.discount,
                        highlightColor: preview.discount > 0
                            ? scheme.error
                            : null,
                      ),
                      if (preview.tax > 0)
                        _SummaryRow(
                          label: widget.cart.pricesIncludeVat
                              ? 'الضريبة (شاملة)'
                              : 'الضريبة',
                          piastres: preview.tax,
                        ),
                      const Divider(height: TashilSpacing.sm),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'الإجمالي بعد الخصم',
                              style: text.titleSmall,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: TashilSpacing.sm),
                          MoneyText(
                            preview.total,
                            style: text.titleLarge?.copyWith(
                              color: scheme.primary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: TashilSpacing.md),
              Row(
                children: [
                  if (widget.cart.clampedInvoiceDiscount > 0)
                    TextButton(
                      key: const Key('pos_invoice_discount_clear_button'),
                      style: TextButton.styleFrom(
                        foregroundColor: scheme.error,
                      ),
                      onPressed: _isAuthorizing
                          ? null
                          : () => Navigator.of(context).pop(
                              const PosInvoiceDiscountResult(
                                invoiceDiscountPiastres: 0,
                              ),
                            ),
                      child: const Text('إزالة'),
                    ),
                  const Spacer(),
                  TextButton(
                    key: const Key('pos_invoice_discount_cancel_button'),
                    onPressed: _isAuthorizing
                        ? null
                        : () => Navigator.of(context).pop(),
                    child: const Text('إلغاء'),
                  ),
                  const SizedBox(width: TashilSpacing.sm),
                  FilledButton(
                    key: const Key('pos_invoice_discount_apply_button'),
                    onPressed: _isAuthorizing ? null : _submit,
                    child: const Text('تطبيق'),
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

class _SummaryRow extends StatelessWidget {
  const new({required this.label, required this.piastres, this.highlightColor});

  final String label;
  final int piastres;
  final Color? highlightColor;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: text.bodyMedium,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: TashilSpacing.sm),
        MoneyText(
          piastres,
          style: text.bodyMedium?.copyWith(color: highlightColor),
        ),
      ],
    );
  }
}

String _formatInvoiceCapBp(int bp) {
  final whole = bp ~/ 100;
  final frac = bp % 100;
  if (frac == 0) return '$whole%';
  final fracStr = frac
      .toString()
      .padLeft(2, '0')
      .replaceAll(RegExp(r'0+$'), '');
  return '$whole.$fracStr%';
}
