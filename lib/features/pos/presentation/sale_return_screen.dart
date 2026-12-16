import 'dart:async';

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/role.dart' show formatCairoTimestamp;
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/button_group.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/core/design/widgets/text_fields.dart';
import 'package:tashil_erp/features/auth/presentation/manager_pin_override_dialog.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';
import 'package:tashil_erp/features/pos/presentation/pos_payment_screen.dart'
    show PosSalePrintStatus;
import 'package:tashil_erp/features/pos/presentation/pos_provider.dart';

/// M3 RTL screen for partial or full POS sales returns (`saleReturns/{id}`,
/// `kind = 'return'`, `TAS2-34`).
///
/// Enforces:
/// - Remaining returnable quantity per line computed from cumulative active
///   prior `sale_returns` (`SalesService.getReturnedProgressByLine`).
/// - Strict manager-only `pos.refund` authorization via
///   [authorizeSensitiveAction] (cashiers require Manager PIN Override).
/// - Exact pro-rata integer refund totals via [computeProRataSaleReturnLine].
/// - `AGENTS.md` Rule #10 (**Commit, then print**): commits atomically in
///   Drift first, locks `_committedReturn`, then prints the 58mm return receipt
///   with a `finally` guard so the UI never stays stuck in `printing`.
class SaleReturnScreen extends ConsumerStatefulWidget {
  const new({
    super.key,
    required this.sale,
    this.shiftId,
    this.initialPriorByLine,
    this.onReturnCompleted,
  });

  final CommittedSale sale;

  /// Optional active shift ULID (`TAS2-35`).
  final String? shiftId;

  /// Optional pre-loaded prior returned progress (used in goldens/previews to
  /// skip async Drift hydration).
  final Map<int, SaleLineReturnProgress>? initialPriorByLine;

  /// Optional callback invoked right after commit.
  final ValueChanged<CommittedSaleReturn>? onReturnCompleted;

  @override
  ConsumerState<SaleReturnScreen> createState() => _SaleReturnScreenState();
}

class _SaleReturnScreenState extends ConsumerState<SaleReturnScreen> {
  static const List<String> _quickReasons = <String>[
    'منتج تالف',
    'تغيير رأي',
    'صنف خطأ',
  ];

  static const List<ButtonGroupItem<SalePaymentMethod>> _refundMethodItems =
      <ButtonGroupItem<SalePaymentMethod>>[
        ButtonGroupItem(
          value: SalePaymentMethod.cash,
          label: 'نقدي',
          icon: Icons.payments_outlined,
        ),
        ButtonGroupItem(
          value: SalePaymentMethod.card,
          label: 'بطاقة',
          icon: Icons.credit_card_outlined,
        ),
        ButtonGroupItem(
          value: SalePaymentMethod.wallet,
          label: 'محفظة',
          icon: Icons.account_balance_wallet_outlined,
        ),
      ];

  final TextEditingController _reasonController = TextEditingController();
  final TextEditingController _referenceController = TextEditingController();
  final Map<int, int> _qtyMilliByLine = <int, int>{};

  Map<int, SaleLineReturnProgress> _priorByLine =
      const <int, SaleLineReturnProgress>{};
  bool _isLoading = true;
  bool _isCommitting = false;
  bool _restock = true;
  SalePaymentMethod _refundMethod = SalePaymentMethod.cash;
  String? _reasonErrorAr;
  String? _submitErrorAr;

  CommittedSaleReturn? _committedReturn;
  PosSalePrintStatus _printStatus = PosSalePrintStatus.printing;
  String? _printErrorAr;
  bool _hasPrintedOnce = false;
  int _printAttempts = 0;

  @override
  void initState() {
    super.initState();
    for (final line in widget.sale.items) {
      _qtyMilliByLine[line.lineNo] = 0;
    }
    if (widget.initialPriorByLine != null) {
      _priorByLine = widget.initialPriorByLine!;
      _isLoading = false;
    } else {
      unawaited(_loadPriorProgress());
    }
  }

  @override
  void dispose() {
    _reasonController.dispose();
    _referenceController.dispose();
    super.dispose();
  }

  Future<void> _loadPriorProgress() async {
    try {
      final prior = await ref
          .read(salesServiceProvider)
          .getReturnedProgressByLine(widget.sale.id);
      if (!mounted) return;
      setState(() {
        _priorByLine = prior;
        _isLoading = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _submitErrorAr = 'تعذّر تحميل بيانات المرتجعات السابقة.';
      });
    }
  }

  /// Remaining returnable quantity in the original line's sale unit (`*Milli`).
  int _remainingSaleQtyMilli(SaleLineSnapshot line) {
    final priorBase = _priorByLine[line.lineNo]?.baseQuantityMilli ?? 0;
    final remainingBase = line.baseQuantityMilli - priorBase;
    if (remainingBase <= 0) return 0;
    if (line.unitFactorMilli == 1000) return remainingBase;
    return (remainingBase * 1000) ~/ line.unitFactorMilli;
  }

  int _stepForLine(SaleLineSnapshot line, int remainingMilli) {
    // Fractional/weighed items step by 250g (0.250) when remaining isn't whole.
    final isWhole =
        line.quantityMilli % 1000 == 0 && remainingMilli % 1000 == 0;
    return isWhole ? 1000 : 250;
  }

  void _setLineQty(SaleLineSnapshot line, int nextQtyMilli) {
    if (_isCommitting) return;
    final maxMilli = _remainingSaleQtyMilli(line);
    final clamped = nextQtyMilli < 0
        ? 0
        : (nextQtyMilli > maxMilli ? maxMilli : nextQtyMilli);
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _submitErrorAr = null;
      _qtyMilliByLine[line.lineNo] = clamped;
    });
  }

  int _previewLineRefundTotal(SaleLineSnapshot line) {
    final qty = _qtyMilliByLine[line.lineNo] ?? 0;
    if (qty <= 0) return 0;
    final prior = _priorByLine[line.lineNo] ?? const SaleLineReturnProgress();
    return computeProRataSaleReturnLine(
      lineNo: 1,
      originalLine: line,
      quantityMilli: qty,
      pricesIncludeVat: widget.sale.pricesIncludeVat,
      restock: _restock,
      prior: prior,
    ).lineTotal;
  }

  int get _selectedLinesCount {
    var count = 0;
    for (final qty in _qtyMilliByLine.values) {
      if (qty > 0) count++;
    }
    return count;
  }

  int get _totalRefundPiastres {
    var sum = 0;
    for (final line in widget.sale.items) {
      sum += _previewLineRefundTotal(line);
    }
    return sum;
  }

  bool get _hasAnyReturnableRemaining {
    for (final line in widget.sale.items) {
      if (_remainingSaleQtyMilli(line) > 0) return true;
    }
    return false;
  }

  Future<void> _commitAndPrintReturn() async {
    if (_isCommitting || _committedReturn != null) return;

    final inputs = <SaleReturnLineInput>[
      for (final line in widget.sale.items)
        if ((_qtyMilliByLine[line.lineNo] ?? 0) > 0)
          SaleReturnLineInput(
            saleLineNo: line.lineNo,
            quantityMilli: _qtyMilliByLine[line.lineNo]!,
          ),
    ];
    if (inputs.isEmpty) {
      setState(() {
        _submitErrorAr = 'اختر كمية للإرجاع من صنف واحد على الأقل.';
      });
      return;
    }

    final cleanReason = _reasonController.text.trim();
    if (cleanReason.isEmpty) {
      setState(() {
        _reasonErrorAr = 'سبب المرتجع مطلوب.';
      });
      return;
    }

    final identity = ref.read(deviceActivationProvider).identity;
    final activeMember = ref.read(memberSessionProvider).activeMember;
    if (identity == null || activeMember == null) {
      setState(() {
        _submitErrorAr = 'يرجى التأكد من تفعيل الجهاز وتسجيل الدخول أولاً.';
      });
      return;
    }

    // 1) Enforce manager-only `pos.refund` authorization.
    final decision = await authorizeSensitiveAction(
      context,
      ref,
      permission: AppPermission.posRefund,
      action: 'sale.refund',
      actionLabelAr: 'مرتجع جزئي للفاتورة ${widget.sale.invoiceNo}',
      entityType: 'sale',
      entityId: widget.sale.id,
    );
    if (!mounted || !decision.isAllowed) return;

    setState(() {
      _isCommitting = true;
      _reasonErrorAr = null;
      _submitErrorAr = null;
    });

    // 2) Commit atomically FIRST (`AGENTS.md` Rule #10: Commit, then print).
    final CommittedSaleReturn committed;
    try {
      committed = await ref
          .read(salesServiceProvider)
          .createPartialReturn(
            branchId: identity.branchId,
            deviceId: identity.deviceId,
            createdBy: activeMember.id,
            saleId: widget.sale.id,
            lines: inputs,
            reason: cleanReason,
            refundMethod: _refundMethod,
            refundReference: _referenceController.text,
            shiftId: widget.shiftId,
            restock: _restock,
            approvedBy: decision.approvedBy?.id,
          );
    } on SaleException catch (e) {
      if (!mounted) return;
      setState(() {
        _isCommitting = false;
        _submitErrorAr = e.messageAr;
      });
      return;
    } on Object {
      if (!mounted) return;
      setState(() {
        _isCommitting = false;
        _submitErrorAr = 'تعذّر حفظ المرتجع. حاول مرة أخرى.';
      });
      return;
    }

    // 3) Lock `_committedReturn` immediately so it can NEVER be duplicated.
    if (mounted) {
      setState(() {
        _isCommitting = false;
        _committedReturn = committed;
        _printStatus = PosSalePrintStatus.printing;
        _printErrorAr = null;
      });
    } else {
      _isCommitting = false;
      _committedReturn = committed;
    }

    try {
      widget.onReturnCompleted?.call(committed);
    } on Object {
      // External hooks must never roll back post-commit UI.
    }

    if (!mounted) return;
    unawaited(HapticFeedback.mediumImpact());

    // 4) Print 58mm thermal return receipt AFTER commit.
    await _printReturnReceipt(committed);
  }

  Future<void> _printReturnReceipt(CommittedSaleReturn saleReturn) async {
    if (!mounted) return;
    final attempt = ++_printAttempts;
    final isCopy = _hasPrintedOnce;

    setState(() {
      _printStatus = PosSalePrintStatus.printing;
      _printErrorAr = null;
    });

    var nextStatus = PosSalePrintStatus.failed;
    String? nextErrorAr =
        'تعذّرت طباعة إيصال المرتجع. المرتجع محفوظ ويمكنك الإعادة.';
    var printedSuccessfully = false;

    try {
      final service = ref.read(saleReceiptPrinterServiceProvider);
      final fallbackCashier = ref
          .read(memberSessionProvider)
          .activeMember
          ?.displayName;
      final result = await service.printSaleReturn(
        saleReturn,
        isCopy: isCopy,
        attemptCount: attempt,
        fallbackCashierName: fallbackCashier,
      );
      if (result.isPrinted) {
        printedSuccessfully = true;
        nextStatus = PosSalePrintStatus.printed;
        nextErrorAr = null;
      } else {
        nextStatus = PosSalePrintStatus.failed;
        nextErrorAr =
            result.errorMessageAr ??
            'تعذّرت طباعة إيصال المرتجع. المرتجع محفوظ ويمكنك الإعادة.';
      }
    } on Object {
      nextStatus = PosSalePrintStatus.failed;
      nextErrorAr = 'تعذّرت طباعة إيصال المرتجع. المرتجع محفوظ ويمكنك الإعادة.';
    } finally {
      if (mounted) {
        setState(() {
          if (printedSuccessfully) {
            _hasPrintedOnce = true;
          }
          _printStatus = nextStatus;
          _printErrorAr = nextErrorAr;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final committed = _committedReturn;
    if (committed != null) {
      return PopScope(
        canPop: _printStatus != PosSalePrintStatus.printing,
        child: Scaffold(
          key: const Key('sale_return_completed_screen'),
          appBar: AppBar(
            title: const Text('تم المرتجع'),
            automaticallyImplyLeading: false,
          ),
          body: SaleReturnCompletedView(
            saleReturn: committed,
            printStatus: _printStatus,
            printErrorAr: _printErrorAr,
            onReprint: _printStatus == PosSalePrintStatus.printing
                ? null
                : () => unawaited(_printReturnReceipt(committed)),
            onDone: _printStatus == PosSalePrintStatus.printing
                ? null
                : () =>
                      Navigator.of(context).pop<CommittedSaleReturn>(committed),
          ),
        ),
      );
    }

    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final canRefund = ref.watch(canRefundSaleProvider);
    final saleTimestamp = formatCairoTimestamp(widget.sale.deviceTimeMs);

    return PopScope(
      canPop: !_isCommitting,
      child: Scaffold(
        key: const Key('sale_return_screen'),
        appBar: AppBar(title: const Text('مرتجع جزئي')),
        body: SafeArea(
          child: _isLoading
              ? const Center(child: DelayedLoadingIndicator())
              : Column(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(TashilSpacing.page),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: TashilSpacing.md,
                          children: [
                            Card(
                              margin: EdgeInsets.zero,
                              child: Padding(
                                padding: const EdgeInsets.all(TashilSpacing.md),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  spacing: TashilSpacing.xs,
                                  children: [
                                    Text(
                                      'فاتورة '
                                      '${Bidi.ltr(widget.sale.invoiceNo)}',
                                      style: text.titleMedium,
                                    ),
                                    Text(
                                      '${widget.sale.customerName} · '
                                      '$saleTimestamp',
                                      style: text.bodySmall?.copyWith(
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (!_hasAnyReturnableRemaining)
                              const EmptyState(
                                key: Key('sale_return_nothing_remaining'),
                                icon: Icons.check_circle_outline,
                                title: 'تم إرجاع كامل كميات هذه الفاتورة.',
                              )
                            else ...[
                              for (final line in widget.sale.items)
                                _ReturnLineCard(
                                  key: Key('sale_return_line_${line.lineNo}'),
                                  line: line,
                                  selectedQtyMilli:
                                      _qtyMilliByLine[line.lineNo] ?? 0,
                                  remainingMilli: _remainingSaleQtyMilli(line),
                                  priorReturnedBaseMilli:
                                      _priorByLine[line.lineNo]
                                          ?.baseQuantityMilli ??
                                      0,
                                  stepMilli: _stepForLine(
                                    line,
                                    _remainingSaleQtyMilli(line),
                                  ),
                                  refundPreviewPiastres:
                                      _previewLineRefundTotal(line),
                                  enabled: !_isCommitting,
                                  onChanged: (next) => _setLineQty(line, next),
                                ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                spacing: TashilSpacing.xs,
                                children: [
                                  Text(
                                    'طريقة رد المبلغ',
                                    style: text.labelLarge,
                                  ),
                                  ButtonGroup<SalePaymentMethod>(
                                    key: const Key('sale_return_method_group'),
                                    variant: ButtonGroupVariant.connected,
                                    expand: true,
                                    selected: <SalePaymentMethod>{
                                      _refundMethod,
                                    },
                                    onSelectionChanged: _isCommitting
                                        ? null
                                        : (next) {
                                            if (next.isNotEmpty) {
                                              setState(() {
                                                _refundMethod = next.first;
                                                if (_refundMethod ==
                                                    SalePaymentMethod.cash) {
                                                  _referenceController.clear();
                                                }
                                              });
                                            }
                                          },
                                    items: _refundMethodItems,
                                  ),
                                ],
                              ),
                              if (_refundMethod != SalePaymentMethod.cash)
                                TashilTextField(
                                  key: const Key('sale_return_reference_field'),
                                  label: 'مرجع العملية (اختياري)',
                                  controller: _referenceController,
                                  enabled: !_isCommitting,
                                  textDirection: TextDirection.ltr,
                                ),
                              SwitchListTile.adaptive(
                                key: const Key('sale_return_restock_switch'),
                                contentPadding: EdgeInsets.zero,
                                title: const Text('إرجاع الكميات للمخزون'),
                                value: _restock,
                                onChanged: _isCommitting
                                    ? null
                                    : (v) => setState(() => _restock = v),
                              ),
                              Wrap(
                                spacing: TashilSpacing.xs,
                                runSpacing: TashilSpacing.xs,
                                children: [
                                  for (final quick in _quickReasons)
                                    ActionChip(
                                      label: Text(quick),
                                      onPressed: _isCommitting
                                          ? null
                                          : () {
                                              _reasonController.text = quick;
                                              setState(
                                                () => _reasonErrorAr = null,
                                              );
                                            },
                                    ),
                                ],
                              ),
                              TashilTextField(
                                key: const Key('sale_return_reason_field'),
                                label: 'سبب المرتجع',
                                isRequired: true,
                                controller: _reasonController,
                                enabled: !_isCommitting,
                                errorText: _reasonErrorAr,
                                onChanged: (_) {
                                  if (_reasonErrorAr != null) {
                                    setState(() => _reasonErrorAr = null);
                                  }
                                },
                              ),
                              if (_submitErrorAr != null)
                                Container(
                                  key: const Key('sale_return_error_banner'),
                                  padding: const EdgeInsets.all(
                                    TashilSpacing.sm,
                                  ),
                                  decoration: BoxDecoration(
                                    color: scheme.errorContainer,
                                    borderRadius: BorderRadius.circular(
                                      TashilRadius.medium,
                                    ),
                                  ),
                                  child: Text(
                                    _submitErrorAr!,
                                    style: text.bodyMedium?.copyWith(
                                      color: scheme.onErrorContainer,
                                    ),
                                  ),
                                ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    Material(
                      color: scheme.surfaceContainer,
                      child: Padding(
                        padding: const EdgeInsets.all(TashilSpacing.md),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: TashilSpacing.sm,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'إجمالي المسترد ($_selectedLinesCount صنف)',
                                    style: text.titleSmall,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                MoneyText(
                                  _totalRefundPiastres,
                                  key: const Key('sale_return_total_refund'),
                                  style: text.titleLarge?.copyWith(
                                    color: scheme.error,
                                  ),
                                ),
                              ],
                            ),
                            FilledButton.icon(
                              key: const Key('sale_return_confirm_button'),
                              style: FilledButton.styleFrom(
                                minimumSize: const Size.fromHeight(
                                  TashilSizes.posButtonHeight,
                                ),
                              ),
                              onPressed:
                                  _isCommitting ||
                                      !_hasAnyReturnableRemaining ||
                                      _selectedLinesCount == 0
                                  ? null
                                  : _commitAndPrintReturn,
                              icon: _isCommitting
                                  ? const LoadingIndicator(size: 24)
                                  : Icon(
                                      canRefund
                                          ? Icons.assignment_return_outlined
                                          : Icons.lock_outline,
                                    ),
                              label: const Text(
                                'تأكيد المرتجع',
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _ReturnLineCard extends StatelessWidget {
  const new({
    super.key,
    required this.line,
    required this.selectedQtyMilli,
    required this.remainingMilli,
    required this.priorReturnedBaseMilli,
    required this.stepMilli,
    required this.refundPreviewPiastres,
    required this.enabled,
    required this.onChanged,
  });

  final SaleLineSnapshot line;
  final int selectedQtyMilli;
  final int remainingMilli;
  final int priorReturnedBaseMilli;
  final int stepMilli;
  final int refundPreviewPiastres;
  final bool enabled;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final isFullyReturned = remainingMilli <= 0;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(TashilSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: TashilSpacing.sm,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        line.productName,
                        style: text.titleSmall,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        'مباع: ${Money.qty(line.quantityMilli)} '
                        '${line.unitName} · '
                        'متاح للإرجاع: ${Money.qty(remainingMilli)}',
                        style: text.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (refundPreviewPiastres > 0)
                  MoneyText(
                    refundPreviewPiastres,
                    style: text.titleMedium?.copyWith(color: scheme.error),
                  ),
              ],
            ),
            if (isFullyReturned)
              Text(
                'تم إرجاع كامل كمية هذا الصنف مسبقاً.',
                style: text.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              )
            else
              Row(
                children: [
                  Container(
                    decoration: BoxDecoration(
                      border: Border.all(color: scheme.outlineVariant),
                      borderRadius: BorderRadius.circular(TashilRadius.full),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          key: Key('sale_return_inc_${line.lineNo}'),
                          tooltip: 'زيادة',
                          onPressed:
                              enabled && selectedQtyMilli < remainingMilli
                              ? () => onChanged(selectedQtyMilli + stepMilli)
                              : null,
                          icon: const Icon(Icons.add),
                        ),
                        ConstrainedBox(
                          constraints: const BoxConstraints(minWidth: 44),
                          child: Text(
                            Money.qty(selectedQtyMilli),
                            key: Key('sale_return_qty_${line.lineNo}'),
                            textAlign: TextAlign.center,
                            style: text.titleMedium,
                          ),
                        ),
                        IconButton(
                          key: Key('sale_return_dec_${line.lineNo}'),
                          tooltip: 'تقليل',
                          onPressed: enabled && selectedQtyMilli > 0
                              ? () => onChanged(selectedQtyMilli - stepMilli)
                              : null,
                          icon: const Icon(Icons.remove),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  OutlinedButton(
                    key: Key('sale_return_max_${line.lineNo}'),
                    onPressed: enabled && selectedQtyMilli < remainingMilli
                        ? () => onChanged(remainingMilli)
                        : null,
                    child: const Text(
                      'الكل',
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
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

/// Post-commit confirmation view displayed after a partial sale return commits
/// atomically (`AGENTS.md` Rule #10: Commit, then print; `TAS2-34`).
class SaleReturnCompletedView extends StatelessWidget {
  const new({
    super.key,
    required this.saleReturn,
    required this.printStatus,
    this.printErrorAr,
    this.onReprint,
    this.onDone,
  });

  final CommittedSaleReturn saleReturn;
  final PosSalePrintStatus printStatus;
  final String? printErrorAr;
  final VoidCallback? onReprint;
  final VoidCallback? onDone;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sem = TashilSemanticColors.of(context);
    final text = Theme.of(context).textTheme;

    return SafeArea(
      child: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(TashilSpacing.page),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: TashilSpacing.md,
                children: [
                  Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(TashilSpacing.lg),
                      child: Column(
                        spacing: TashilSpacing.sm,
                        children: [
                          CircleAvatar(
                            radius: 28,
                            backgroundColor: sem.successContainer,
                            child: Icon(
                              Icons.assignment_return_outlined,
                              size: 32,
                              color: sem.onSuccessContainer,
                            ),
                          ),
                          Text('تم حفظ المرتجع', style: text.titleLarge),
                          Text(
                            Bidi.ltr(saleReturn.returnNo),
                            key: const Key('sale_return_completed_no'),
                            style: text.titleMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.all(TashilSpacing.lg),
                    decoration: BoxDecoration(
                      color: scheme.errorContainer,
                      borderRadius: BorderRadius.circular(TashilRadius.large),
                    ),
                    child: Column(
                      spacing: TashilSpacing.xs,
                      children: [
                        Text(
                          'المبلغ المسترد (${saleReturn.refundMethod.labelAr})',
                          style: text.titleMedium?.copyWith(
                            color: scheme.onErrorContainer,
                          ),
                        ),
                        MoneyText(
                          saleReturn.total,
                          key: const Key('sale_return_completed_amount'),
                          style: text.headlineLarge?.copyWith(
                            color: scheme.onErrorContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (printStatus == PosSalePrintStatus.printing)
                    Container(
                      key: const Key('sale_return_print_printing'),
                      padding: const EdgeInsets.all(TashilSpacing.md),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(
                          TashilRadius.medium,
                        ),
                      ),
                      child: Row(
                        children: [
                          const LoadingIndicator(size: 24),
                          const SizedBox(width: TashilSpacing.md),
                          Expanded(
                            child: Text(
                              'جارٍ طباعة إيصال المرتجع...',
                              style: text.bodyMedium,
                            ),
                          ),
                        ],
                      ),
                    )
                  else if (printStatus == PosSalePrintStatus.printed)
                    Container(
                      key: const Key('sale_return_print_printed'),
                      padding: const EdgeInsets.all(TashilSpacing.md),
                      decoration: BoxDecoration(
                        color: sem.successContainer,
                        borderRadius: BorderRadius.circular(
                          TashilRadius.medium,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.print_outlined,
                            color: sem.onSuccessContainer,
                          ),
                          const SizedBox(width: TashilSpacing.sm),
                          Expanded(
                            child: Text(
                              'تمت طباعة إيصال المرتجع بنجاح.',
                              style: text.bodyMedium?.copyWith(
                                color: sem.onSuccessContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    Container(
                      key: const Key('sale_return_print_failed'),
                      padding: const EdgeInsets.all(TashilSpacing.md),
                      decoration: BoxDecoration(
                        color: scheme.errorContainer,
                        borderRadius: BorderRadius.circular(
                          TashilRadius.medium,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: TashilSpacing.xs,
                        children: [
                          Text(
                            printErrorAr ?? 'تعذّرت طباعة إيصال المرتجع.',
                            style: text.titleSmall?.copyWith(
                              color: scheme.onErrorContainer,
                            ),
                          ),
                          Text(
                            'المرتجع محفوظ برقم '
                            '${Bidi.ltr(saleReturn.returnNo)} '
                            'ولن يتكرر عند إعادة الطباعة.',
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
          Material(
            color: scheme.surfaceContainer,
            child: Padding(
              padding: const EdgeInsets.all(TashilSpacing.md),
              child: Row(
                spacing: TashilSpacing.sm,
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('sale_return_reprint_button'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(
                          TashilSizes.posButtonHeight,
                        ),
                      ),
                      onPressed: onReprint,
                      icon: const Icon(Icons.print_outlined),
                      label: const Text(
                        'إعادة طباعة',
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  Expanded(
                    child: FilledButton(
                      key: const Key('sale_return_done_button'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(
                          TashilSizes.posButtonHeight,
                        ),
                      ),
                      onPressed: onDone,
                      child: const Text(
                        'تم',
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
    );
  }
}
