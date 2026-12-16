import 'dart:async';

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/layout.dart';
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/button_group.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/core/design/widgets/text_fields.dart';
import 'package:tashil_erp/core/errors.dart';
import 'package:tashil_erp/features/pos/data/sale_receipt_printer_service.dart';
import 'package:tashil_erp/features/pos/domain/cart_models.dart';
import 'package:tashil_erp/features/pos/domain/payment_models.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';
import 'package:tashil_erp/features/pos/presentation/pos_provider.dart';
import 'package:tashil_erp/features/pos/presentation/sale_receipt_preview_sheet.dart';

/// Thermal receipt print status displayed on [PosSaleCompletedView] after the
/// sale is committed (`AGENTS.md` Rule #10: Commit, then print).
enum PosSalePrintStatus { printing, printed, skippedAutoPrint, failed }

/// POS checkout payment & change-due screen optimized for one-handed speed on
/// SUNMI V3 (`360×780` dp portrait, RTL) and two-pane desktop/tablet viewports
/// (`>= 840dp`) (`TAS2-23`, `docs/plan/steps/11-pos-shifts.md`).
///
/// Enforces `AGENTS.md` Rule #10 (**Commit, then print**):
/// 1. Commits the sale atomically in Drift via `SalesService.commitSale`.
/// 2. Immediately clears `posCartProvider` so the sale can never be duplicated.
/// 3. Renders and prints the 58mm thermal receipt via `receiptRendererProvider`
///    + `receiptPrinterProvider`, surfacing a safe `إعادة طباعة` retry if the
///    printer is out of paper or offline.
class PosPaymentScreen extends ConsumerStatefulWidget {
  const new({
    super.key,
    required this.cart,
    this.shiftId,
    this.onSaleCompleted,
  });

  /// Snapshot of the non-empty cart being checked out.
  final PosCartState cart;

  /// Optional active shift ULID (`TAS2-35`).
  final String? shiftId;

  /// Optional callback invoked right after the sale commits atomically.
  final ValueChanged<CommittedSale>? onSaleCompleted;

  @override
  ConsumerState<PosPaymentScreen> createState() => _PosPaymentScreenState();
}

class _PosPaymentScreenState extends ConsumerState<PosPaymentScreen> {
  late PosPaymentState _paymentState;
  final TextEditingController _referenceController = TextEditingController();

  bool _isCommitting = false;
  String? _submitErrorAr;

  CommittedSale? _committedSale;
  PosSalePrintStatus _printStatus = PosSalePrintStatus.printing;
  String? _printErrorAr;
  bool _hasPrintedOnce = false;
  int _printAttempts = 0;

  @override
  void initState() {
    super.initState();
    _paymentState = PosPaymentState.initial(
      totalPiastres: widget.cart.totals.total,
    );
  }

  @override
  void dispose() {
    _referenceController.dispose();
    super.dispose();
  }

  void _selectMethod(SalePaymentMethod method) {
    if (_isCommitting) return;
    setState(() {
      _submitErrorAr = null;
      _paymentState = _paymentState.selectMethod(method);
      if (method == SalePaymentMethod.cash) {
        _referenceController.clear();
      }
    });
  }

  void _selectWalletProvider(PosWalletProvider provider) {
    if (_isCommitting) return;
    setState(() {
      _submitErrorAr = null;
      _paymentState = _paymentState.selectWalletProvider(provider);
    });
  }

  void _handleKeypadKey(KeypadKey key) {
    if (_isCommitting) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _submitErrorAr = null;
      _paymentState = _paymentState.applyKeypadKey(key);
    });
  }

  void _applyQuickAmount(int amountPiastres) {
    if (_isCommitting) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _submitErrorAr = null;
      _paymentState = _paymentState.applyQuickAmount(amountPiastres);
    });
  }

  void _addSplitTender() {
    if (_isCommitting || !_paymentState.canAddSplitTender) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _submitErrorAr = null;
      _paymentState = _paymentState.addCurrentTenderAndContinue();
      _referenceController.clear();
    });
  }

  void _removeSplitTender(int index) {
    if (_isCommitting) return;
    setState(() {
      _submitErrorAr = null;
      _paymentState = _paymentState.removeCommittedTenderAt(index);
    });
  }

  Future<void> _commitAndPrint() async {
    if (_isCommitting || !_paymentState.canSubmit || _committedSale != null) {
      return;
    }

    final identity = ref.read(deviceActivationProvider).identity;
    final activeMember = ref.read(memberSessionProvider).activeMember;
    if (identity == null) {
      setState(() {
        _submitErrorAr = 'الجهاز غير مفعّل. يرجى تفعيل الجهاز أولاً.';
      });
      return;
    }
    if (activeMember == null) {
      setState(() {
        _submitErrorAr = 'لا يوجد مستخدم مسجّل الدخول حالياً.';
      });
      return;
    }

    setState(() {
      _isCommitting = true;
      _submitErrorAr = null;
    });

    // 1) Commit atomically FIRST (`AGENTS.md` Rule #10: Commit, then print).
    //    Only `commitSale` runs in this pre-commit try block so any post-commit
    //    failure can NEVER show "تعذّر حفظ الفاتورة" or allow re-submitting the
    //    same cart.
    final effectiveShiftId = widget.shiftId ?? ref.read(activeShiftIdProvider);
    final CommittedSale sale;
    try {
      sale = await ref
          .read(salesServiceProvider)
          .commitSale(
            branchId: identity.branchId,
            deviceId: identity.deviceId,
            createdBy: activeMember.id,
            shiftId: effectiveShiftId,
            customerId: widget.cart.customer.id,
            lines: widget.cart.toSaleLineInputs(),
            payments: _paymentState.toSalePaymentInputs(),
            invoiceDiscount: widget.cart.clampedInvoiceDiscount,
            approvedBy: widget.cart.approvedBy,
            notes: widget.cart.notes,
            pricesIncludeVat: widget.cart.pricesIncludeVat,
            defaultVatRateBp: widget.cart.defaultVatRateBp,
          );
    } on SaleException catch (e) {
      if (!mounted) return;
      setState(() {
        _isCommitting = false;
        _submitErrorAr = e.messageAr;
      });
      return;
    } on InsufficientStockException catch (e) {
      if (!mounted) return;
      setState(() {
        _isCommitting = false;
        _submitErrorAr = e.toString();
      });
      return;
    } on Object {
      if (!mounted) return;
      setState(() {
        _isCommitting = false;
        _submitErrorAr = 'تعذّر حفظ الفاتورة. يرجى المحاولة مرة أخرى.';
      });
      return;
    }

    // 2) Sale is committed in Drift. Lock `_committedSale` immediately and
    //    isolate post-commit side effects so a callback or cart error can NEVER
    //    revert to the payment form or duplicate the sale.
    try {
      ref.read(posCartProvider.notifier).clearCart();
    } on Object {
      // Cart cleanup is best-effort; never revert past the committed sale.
    }

    if (mounted) {
      setState(() {
        _isCommitting = false;
        _committedSale = sale;
        _printStatus = PosSalePrintStatus.printing;
        _printErrorAr = null;
      });
    } else {
      _isCommitting = false;
      _committedSale = sale;
    }

    try {
      widget.onSaleCompleted?.call(sale);
    } on Object {
      // External completion hooks must never roll back or block post-commit UI.
    }

    if (!mounted) return;
    unawaited(HapticFeedback.mediumImpact());

    // 3) Print 58mm thermal receipt AFTER commit (respects autoPrintReceipt).
    await _printCommittedSale(sale, respectAutoPrint: true);
  }

  Future<void> _printCommittedSale(
    CommittedSale sale, {
    bool respectAutoPrint = false,
  }) async {
    if (!mounted) return;
    final attempt = ++_printAttempts;
    final isCopy = _hasPrintedOnce;

    setState(() {
      _printStatus = PosSalePrintStatus.printing;
      _printErrorAr = null;
    });

    var nextStatus = PosSalePrintStatus.failed;
    String? nextErrorAr =
        'تعذّرت طباعة الإيصال. الفاتورة محفوظة ويمكنك الإعادة.';
    var printedSuccessfully = false;

    try {
      final service = ref.read(saleReceiptPrinterServiceProvider);
      final fallbackCashier = ref
          .read(memberSessionProvider)
          .activeMember
          ?.displayName;
      final result = await service.printSale(
        sale,
        isCopy: isCopy,
        respectAutoPrint: respectAutoPrint,
        attemptCount: attempt,
        fallbackCashierName: fallbackCashier,
      );
      switch (result.outcome) {
        case SaleReceiptPrintOutcome.printed:
          printedSuccessfully = true;
          nextStatus = PosSalePrintStatus.printed;
          nextErrorAr = null;
        case SaleReceiptPrintOutcome.skippedAutoPrint:
          nextStatus = PosSalePrintStatus.skippedAutoPrint;
          nextErrorAr = null;
        case SaleReceiptPrintOutcome.failed:
          nextStatus = PosSalePrintStatus.failed;
          nextErrorAr =
              result.errorMessageAr ??
              'تعذّرت طباعة الإيصال. الفاتورة محفوظة ويمكنك الإعادة.';
      }
    } on Object {
      nextStatus = PosSalePrintStatus.failed;
      nextErrorAr = 'تعذّرت طباعة الإيصال. الفاتورة محفوظة ويمكنك الإعادة.';
    } finally {
      // Always leave `printing` state so PopScope and retry/new-sale buttons
      // are never left stuck even if receipt building or printing throws.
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

  Future<void> _openReceiptPreview(CommittedSale sale) async {
    final printedInSheet = await SaleReceiptPreviewSheet.show(
      context,
      sale: sale,
      isCopy: _hasPrintedOnce,
    );
    if (!mounted || printedInSheet != true) return;
    setState(() {
      _hasPrintedOnce = true;
      _printStatus = PosSalePrintStatus.printed;
      _printErrorAr = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final committed = _committedSale;
    if (committed != null) {
      return PopScope(
        canPop: _printStatus != PosSalePrintStatus.printing,
        child: Scaffold(
          key: const Key('pos_payment_completed_screen'),
          appBar: AppBar(
            title: const Text('تم البيع'),
            automaticallyImplyLeading: false,
            actions: [
              IconButton(
                key: const Key('pos_preview_receipt_button'),
                tooltip: 'معاينة الإيصال',
                onPressed: _printStatus == PosSalePrintStatus.printing
                    ? null
                    : () => unawaited(_openReceiptPreview(committed)),
                icon: const Icon(Icons.receipt_long_outlined),
              ),
            ],
          ),
          body: PosSaleCompletedView(
            sale: committed,
            printStatus: _printStatus,
            printErrorAr: _printErrorAr,
            onReprint: _printStatus == PosSalePrintStatus.printing
                ? null
                : () => unawaited(_printCommittedSale(committed)),
            onNewSale: _printStatus == PosSalePrintStatus.printing
                ? null
                : () => Navigator.of(context).pop<CommittedSale>(committed),
          ),
        ),
      );
    }

    final isWide = TashilBreakpoint.of(context) >= TashilBreakpoint.expanded;

    return PopScope(
      canPop: !_isCommitting,
      child: Scaffold(
        key: const Key('pos_payment_screen'),
        appBar: AppBar(title: const Text('الدفع')),
        body: SafeArea(
          child: isWide
              ? _WidePaymentBody(
                  cart: widget.cart,
                  state: _paymentState,
                  referenceController: _referenceController,
                  isCommitting: _isCommitting,
                  submitErrorAr: _submitErrorAr,
                  onSelectMethod: _selectMethod,
                  onSelectWalletProvider: _selectWalletProvider,
                  onReferenceChanged: (v) => setState(
                    () => _paymentState = _paymentState.setReference(v),
                  ),
                  onKeypadKey: _handleKeypadKey,
                  onQuickAmount: _applyQuickAmount,
                  onAddSplitTender: _addSplitTender,
                  onRemoveSplitTender: _removeSplitTender,
                  onCommitAndPrint: _commitAndPrint,
                )
              : _CompactPaymentBody(
                  cart: widget.cart,
                  state: _paymentState,
                  referenceController: _referenceController,
                  isCommitting: _isCommitting,
                  submitErrorAr: _submitErrorAr,
                  onSelectMethod: _selectMethod,
                  onSelectWalletProvider: _selectWalletProvider,
                  onReferenceChanged: (v) => setState(
                    () => _paymentState = _paymentState.setReference(v),
                  ),
                  onKeypadKey: _handleKeypadKey,
                  onQuickAmount: _applyQuickAmount,
                  onAddSplitTender: _addSplitTender,
                  onRemoveSplitTender: _removeSplitTender,
                  onCommitAndPrint: _commitAndPrint,
                ),
        ),
      ),
    );
  }
}

class _CompactPaymentBody extends StatelessWidget {
  const new({
    required this.cart,
    required this.state,
    required this.referenceController,
    required this.isCommitting,
    required this.submitErrorAr,
    required this.onSelectMethod,
    required this.onSelectWalletProvider,
    required this.onReferenceChanged,
    required this.onKeypadKey,
    required this.onQuickAmount,
    required this.onAddSplitTender,
    required this.onRemoveSplitTender,
    required this.onCommitAndPrint,
  });

  final PosCartState cart;
  final PosPaymentState state;
  final TextEditingController referenceController;
  final bool isCommitting;
  final String? submitErrorAr;
  final ValueChanged<SalePaymentMethod> onSelectMethod;
  final ValueChanged<PosWalletProvider> onSelectWalletProvider;
  final ValueChanged<String> onReferenceChanged;
  final ValueChanged<KeypadKey> onKeypadKey;
  final ValueChanged<int> onQuickAmount;
  final VoidCallback onAddSplitTender;
  final ValueChanged<int> onRemoveSplitTender;
  final VoidCallback onCommitAndPrint;

  @override
  Widget build(BuildContext context) {
    final errorText = submitErrorAr ?? state.validationErrorAr;
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              TashilSpacing.page,
              TashilSpacing.sm,
              TashilSpacing.page,
              TashilSpacing.sm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: TashilSpacing.sm,
              children: [
                _PaymentSummaryCard(cart: cart, state: state),
                _PaymentMethodSelector(
                  selected: state.activeMethod,
                  enabled: !isCommitting,
                  onSelect: onSelectMethod,
                ),
                if (state.activeMethod == SalePaymentMethod.wallet)
                  _WalletProviderSelector(
                    selected: state.activeWalletProvider,
                    enabled: !isCommitting,
                    onSelect: onSelectWalletProvider,
                  ),
                if (state.activeMethod != SalePaymentMethod.cash)
                  TashilTextField(
                    key: const Key('pos_payment_reference_field'),
                    label: state.activeMethod == SalePaymentMethod.wallet
                        ? 'رقم العملية (اختياري)'
                        : 'آخر 4 أرقام / المرجع (اختياري)',
                    controller: referenceController,
                    enabled: !isCommitting,
                    clearable: true,
                    textDirection: TextDirection.ltr,
                    onChanged: onReferenceChanged,
                  ),
                if (state.committedTenders.isNotEmpty)
                  _SplitTendersList(
                    tenders: state.committedTenders,
                    enabled: !isCommitting,
                    onRemoveAt: onRemoveSplitTender,
                  ),
                _TenderInputDisplay(
                  state: state,
                  enabled: !isCommitting,
                  onAddSplitTender: onAddSplitTender,
                ),
                _QuickDenominationsRow(
                  state: state,
                  enabled: !isCommitting,
                  onQuickAmount: onQuickAmount,
                ),
                if (errorText != null) _ErrorBanner(message: errorText),
                NumericKeypad(onKey: onKeypadKey),
              ],
            ),
          ),
        ),
        _CommitPrintFooter(
          canSubmit: state.canSubmit && !isCommitting,
          isCommitting: isCommitting,
          onCommitAndPrint: onCommitAndPrint,
        ),
      ],
    );
  }
}

class _WidePaymentBody extends StatelessWidget {
  const new({
    required this.cart,
    required this.state,
    required this.referenceController,
    required this.isCommitting,
    required this.submitErrorAr,
    required this.onSelectMethod,
    required this.onSelectWalletProvider,
    required this.onReferenceChanged,
    required this.onKeypadKey,
    required this.onQuickAmount,
    required this.onAddSplitTender,
    required this.onRemoveSplitTender,
    required this.onCommitAndPrint,
  });

  final PosCartState cart;
  final PosPaymentState state;
  final TextEditingController referenceController;
  final bool isCommitting;
  final String? submitErrorAr;
  final ValueChanged<SalePaymentMethod> onSelectMethod;
  final ValueChanged<PosWalletProvider> onSelectWalletProvider;
  final ValueChanged<String> onReferenceChanged;
  final ValueChanged<KeypadKey> onKeypadKey;
  final ValueChanged<int> onQuickAmount;
  final VoidCallback onAddSplitTender;
  final ValueChanged<int> onRemoveSplitTender;
  final VoidCallback onCommitAndPrint;

  @override
  Widget build(BuildContext context) {
    final errorText = submitErrorAr ?? state.validationErrorAr;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(TashilSpacing.page),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: TashilSpacing.md,
              children: [
                _PaymentSummaryCard(cart: cart, state: state),
                _PaymentMethodSelector(
                  selected: state.activeMethod,
                  enabled: !isCommitting,
                  onSelect: onSelectMethod,
                ),
                if (state.activeMethod == SalePaymentMethod.wallet)
                  _WalletProviderSelector(
                    selected: state.activeWalletProvider,
                    enabled: !isCommitting,
                    onSelect: onSelectWalletProvider,
                  ),
                if (state.activeMethod != SalePaymentMethod.cash)
                  TashilTextField(
                    key: const Key('pos_payment_reference_field'),
                    label: state.activeMethod == SalePaymentMethod.wallet
                        ? 'رقم العملية (اختياري)'
                        : 'آخر 4 أرقام / المرجع (اختياري)',
                    controller: referenceController,
                    enabled: !isCommitting,
                    clearable: true,
                    textDirection: TextDirection.ltr,
                    onChanged: onReferenceChanged,
                  ),
                if (state.committedTenders.isNotEmpty)
                  _SplitTendersList(
                    tenders: state.committedTenders,
                    enabled: !isCommitting,
                    onRemoveAt: onRemoveSplitTender,
                  ),
                if (errorText != null) _ErrorBanner(message: errorText),
              ],
            ),
          ),
        ),
        const VerticalDivider(width: 1),
        Expanded(
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(TashilSpacing.page),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: TashilSpacing.md,
                    children: [
                      _TenderInputDisplay(
                        state: state,
                        enabled: !isCommitting,
                        onAddSplitTender: onAddSplitTender,
                      ),
                      _QuickDenominationsRow(
                        state: state,
                        enabled: !isCommitting,
                        onQuickAmount: onQuickAmount,
                      ),
                      NumericKeypad(onKey: onKeypadKey),
                    ],
                  ),
                ),
              ),
              _CommitPrintFooter(
                canSubmit: state.canSubmit && !isCommitting,
                isCommitting: isCommitting,
                onCommitAndPrint: onCommitAndPrint,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PaymentSummaryCard extends StatelessWidget {
  const new({required this.cart, required this.state});

  final PosCartState cart;
  final PosPaymentState state;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sem = TashilSemanticColors.of(context);
    final text = Theme.of(context).textTheme;

    final isUnderpaid = state.shortfallPiastres > 0;
    final badgeBg = isUnderpaid ? sem.warningContainer : sem.successContainer;
    final badgeFg = isUnderpaid
        ? sem.onWarningContainer
        : sem.onSuccessContainer;
    final statusLabel = isUnderpaid ? 'المتبقي' : 'الباقي للعميل';
    final statusAmount = isUnderpaid
        ? state.shortfallPiastres
        : state.changeDuePiastres;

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
                        'الإجمالي (${cart.lineCount} صنف)',
                        style: text.labelMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      MoneyText(
                        state.totalPiastres,
                        key: const Key('pos_payment_total_amount'),
                        style: text.headlineSmall?.copyWith(
                          color: scheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: TashilSpacing.sm),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      'المدفوع',
                      style: text.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    MoneyText(
                      state.paidTotalPiastres,
                      key: const Key('pos_payment_paid_amount'),
                      style: text.titleLarge?.copyWith(color: scheme.primary),
                    ),
                  ],
                ),
              ],
            ),
            Container(
              key: const Key('pos_payment_change_banner'),
              padding: const EdgeInsets.symmetric(
                horizontal: TashilSpacing.md,
                vertical: TashilSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: badgeBg,
                borderRadius: BorderRadius.circular(TashilRadius.medium),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      statusLabel,
                      style: text.titleSmall?.copyWith(color: badgeFg),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  MoneyText(
                    statusAmount,
                    key: const Key('pos_payment_change_amount'),
                    style: text.titleLarge?.copyWith(color: badgeFg),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PaymentMethodSelector extends StatelessWidget {
  const new({
    required this.selected,
    required this.enabled,
    required this.onSelect,
  });

  final SalePaymentMethod selected;
  final bool enabled;
  final ValueChanged<SalePaymentMethod> onSelect;

  @override
  Widget build(BuildContext context) {
    return ButtonGroup<SalePaymentMethod>(
      key: const Key('pos_payment_method_group'),
      variant: ButtonGroupVariant.connected,
      expand: true,
      selected: <SalePaymentMethod>{selected},
      onSelectionChanged: enabled
          ? (next) {
              if (next.isNotEmpty) onSelect(next.first);
            }
          : null,
      items: const <ButtonGroupItem<SalePaymentMethod>>[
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
      ],
    );
  }
}

class _WalletProviderSelector extends StatelessWidget {
  const new({
    required this.selected,
    required this.enabled,
    required this.onSelect,
  });

  final PosWalletProvider selected;
  final bool enabled;
  final ValueChanged<PosWalletProvider> onSelect;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      key: const Key('pos_wallet_provider_chips'),
      spacing: TashilSpacing.sm,
      runSpacing: TashilSpacing.xs,
      children: [
        for (final provider in PosWalletProvider.values)
          ChoiceChip(
            key: Key('pos_wallet_${provider.name}'),
            label: Text(provider.labelAr),
            selected: selected == provider,
            onSelected: enabled ? (_) => onSelect(provider) : null,
          ),
      ],
    );
  }
}

class _SplitTendersList extends StatelessWidget {
  const new({
    required this.tenders,
    required this.enabled,
    required this.onRemoveAt,
  });

  final List<PosPaymentDraftLine> tenders;
  final bool enabled;
  final ValueChanged<int> onRemoveAt;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Column(
      key: const Key('pos_split_tenders_list'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: TashilSpacing.xs,
      children: [
        for (var i = 0; i < tenders.length; i++)
          Container(
            padding: const EdgeInsetsDirectional.fromSTEB(
              TashilSpacing.md,
              TashilSpacing.xs,
              TashilSpacing.xs,
              TashilSpacing.xs,
            ),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(TashilRadius.medium),
            ),
            child: Row(
              children: [
                Icon(
                  _methodIcon(tenders[i].method),
                  size: 18,
                  color: scheme.primary,
                ),
                const SizedBox(width: TashilSpacing.sm),
                Expanded(
                  child: Text(
                    tenders[i].formattedReference == null
                        ? tenders[i].method.labelAr
                        : '${tenders[i].method.labelAr} · '
                              '${tenders[i].formattedReference}',
                    style: text.bodyMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                MoneyText(tenders[i].amountPiastres, style: text.titleSmall),
                IconButton(
                  key: Key('pos_split_remove_$i'),
                  tooltip: 'إزالة الدفعة',
                  onPressed: enabled ? () => onRemoveAt(i) : null,
                  icon: const Icon(Icons.close, size: 18),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _TenderInputDisplay extends StatelessWidget {
  const new({
    required this.state,
    required this.enabled,
    required this.onAddSplitTender,
  });

  final PosPaymentState state;
  final bool enabled;
  final VoidCallback onAddSplitTender;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    final displayRaw = state.activeAmountRaw.isEmpty
        ? '0'
        : state.activeAmountRaw;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: TashilSpacing.md,
        vertical: TashilSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(TashilRadius.medium),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'مبلغ ${state.activeMethod.labelAr}',
                  style: text.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  '$displayRaw ${Money.currency}',
                  key: const Key('pos_payment_active_input'),
                  textDirection: TextDirection.ltr,
                  style: text.headlineSmall?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (state.canAddSplitTender) ...[
            const SizedBox(width: TashilSpacing.sm),
            FilledButton.tonalIcon(
              key: const Key('pos_add_split_tender_button'),
              onPressed: enabled ? onAddSplitTender : null,
              icon: const Icon(Icons.add, size: 18),
              label: const Text(
                'إضافة دفعة',
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _QuickDenominationsRow extends StatelessWidget {
  const new({
    required this.state,
    required this.enabled,
    required this.onQuickAmount,
  });

  final PosPaymentState state;
  final bool enabled;
  final ValueChanged<int> onQuickAmount;

  @override
  Widget build(BuildContext context) {
    final exactRemaining = state.remainingBeforeActivePiastres;
    final isCash = state.activeMethod == SalePaymentMethod.cash;

    return Row(
      key: const Key('pos_quick_denominations_row'),
      spacing: TashilSpacing.xs,
      children: [
        Expanded(
          child: FilledButton.tonal(
            key: const Key('pos_quick_exact_button'),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: TashilSpacing.xs),
            ),
            onPressed: enabled ? () => onQuickAmount(exactRemaining) : null,
            child: const Text(
              'مضبوط',
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        for (final denom in kPosQuickDenominationsPiastres)
          Expanded(
            child: OutlinedButton(
              key: Key('pos_quick_denom_${denom ~/ 100}'),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: TashilSpacing.xs,
                ),
              ),
              onPressed: enabled && (isCash || denom <= exactRemaining)
                  ? () => onQuickAmount(denom)
                  : null,
              child: Text(
                '${denom ~/ 100}',
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
      ],
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const new({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Container(
      key: const Key('pos_payment_error_banner'),
      padding: const EdgeInsets.all(TashilSpacing.sm),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(TashilRadius.medium),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, color: scheme.onErrorContainer, size: 20),
          const SizedBox(width: TashilSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: text.bodyMedium?.copyWith(color: scheme.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }
}

class _CommitPrintFooter extends StatelessWidget {
  const new({
    required this.canSubmit,
    required this.isCommitting,
    required this.onCommitAndPrint,
  });

  final bool canSubmit;
  final bool isCommitting;
  final VoidCallback onCommitAndPrint;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainer,
      child: Padding(
        padding: const EdgeInsets.all(TashilSpacing.md),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            key: const Key('pos_commit_and_print_button'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(TashilSizes.posButtonHeight),
            ),
            onPressed: canSubmit ? onCommitAndPrint : null,
            icon: isCommitting
                ? const LoadingIndicator(size: 24)
                : const Icon(Icons.print_outlined),
            label: Text(
              isCommitting ? 'جارٍ الحفظ' : 'حفظ وطباعة',
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ),
    );
  }
}

/// Post-commit confirmation view shown immediately after `SalesService`
/// persists the sale atomically (`AGENTS.md` Rule #10: Commit, then print).
class PosSaleCompletedView extends StatelessWidget {
  const new({
    super.key,
    required this.sale,
    required this.printStatus,
    this.printErrorAr,
    this.onReprint,
    this.onNewSale,
  });

  final CommittedSale sale;
  final PosSalePrintStatus printStatus;
  final String? printErrorAr;
  final VoidCallback? onReprint;
  final VoidCallback? onNewSale;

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
                              Icons.check_rounded,
                              size: 32,
                              color: sem.onSuccessContainer,
                            ),
                          ),
                          Text('تم حفظ الفاتورة', style: text.titleLarge),
                          Text(
                            Bidi.ltr(sale.invoiceNo),
                            key: const Key('pos_completed_invoice_no'),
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
                      color: sem.successContainer,
                      borderRadius: BorderRadius.circular(TashilRadius.large),
                    ),
                    child: Column(
                      spacing: TashilSpacing.xs,
                      children: [
                        Text(
                          'الباقي للعميل',
                          style: text.titleMedium?.copyWith(
                            color: sem.onSuccessContainer,
                          ),
                        ),
                        MoneyText(
                          sale.changeDue,
                          key: const Key('pos_completed_change_due'),
                          style: text.headlineLarge?.copyWith(
                            color: sem.onSuccessContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(TashilSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: TashilSpacing.xs,
                        children: [
                          _SummaryRow(
                            label: 'الإجمالي',
                            amountPiastres: sale.total,
                            emphasize: true,
                          ),
                          _SummaryRow(
                            label: 'المدفوع',
                            amountPiastres: sale.paidTotal,
                          ),
                          const Divider(height: TashilSpacing.md),
                          for (final payment in sale.payments)
                            _SummaryRow(
                              label: payment.reference == null
                                  ? payment.method.labelAr
                                  : '${payment.method.labelAr} · '
                                        '${payment.reference}',
                              amountPiastres: payment.amount,
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (sale.negativeStockProductIds.isNotEmpty)
                    Container(
                      key: const Key('pos_completed_negative_stock_warning'),
                      padding: const EdgeInsets.all(TashilSpacing.md),
                      decoration: BoxDecoration(
                        color: sem.warningContainer,
                        borderRadius: BorderRadius.circular(
                          TashilRadius.medium,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.inventory_2_outlined,
                            color: sem.onWarningContainer,
                          ),
                          const SizedBox(width: TashilSpacing.sm),
                          Expanded(
                            child: Text(
                              'تنبيه: ${sale.negativeStockProductIds.length} '
                              'صنف أصبح رصيده سالباً بعد البيع.',
                              style: text.bodyMedium?.copyWith(
                                color: sem.onWarningContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  _PrintStatusCard(
                    status: printStatus,
                    errorAr: printErrorAr,
                    invoiceNo: sale.invoiceNo,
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
                      key: const Key('pos_reprint_button'),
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
                    child: FilledButton.icon(
                      key: const Key('pos_new_sale_button'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(
                          TashilSizes.posButtonHeight,
                        ),
                      ),
                      onPressed: onNewSale,
                      icon: const Icon(Icons.add_shopping_cart_outlined),
                      label: const Text(
                        'بيع جديد',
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

class _PrintStatusCard extends StatelessWidget {
  const new({
    required this.status,
    required this.errorAr,
    required this.invoiceNo,
  });

  final PosSalePrintStatus status;
  final String? errorAr;
  final String invoiceNo;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sem = TashilSemanticColors.of(context);
    final text = Theme.of(context).textTheme;

    return switch (status) {
      PosSalePrintStatus.printing => Container(
        key: const Key('pos_print_status_printing'),
        padding: const EdgeInsets.all(TashilSpacing.md),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(TashilRadius.medium),
        ),
        child: Row(
          children: [
            const LoadingIndicator(size: 24),
            const SizedBox(width: TashilSpacing.md),
            Expanded(
              child: Text('جارٍ طباعة الإيصال...', style: text.bodyMedium),
            ),
          ],
        ),
      ),
      PosSalePrintStatus.printed => Container(
        key: const Key('pos_print_status_printed'),
        padding: const EdgeInsets.all(TashilSpacing.md),
        decoration: BoxDecoration(
          color: sem.successContainer,
          borderRadius: BorderRadius.circular(TashilRadius.medium),
        ),
        child: Row(
          children: [
            Icon(Icons.print_outlined, color: sem.onSuccessContainer),
            const SizedBox(width: TashilSpacing.sm),
            Expanded(
              child: Text(
                'تمت طباعة الإيصال بنجاح.',
                style: text.bodyMedium?.copyWith(color: sem.onSuccessContainer),
              ),
            ),
          ],
        ),
      ),
      PosSalePrintStatus.skippedAutoPrint => Container(
        key: const Key('pos_print_status_skipped'),
        padding: const EdgeInsets.all(TashilSpacing.md),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(TashilRadius.medium),
        ),
        child: Row(
          children: [
            Icon(Icons.print_outlined, color: scheme.onSurfaceVariant),
            const SizedBox(width: TashilSpacing.sm),
            Expanded(
              child: Text(
                'الطباعة التلقائية متوقفة. يمكنك طباعة الإيصال عند الحاجة.',
                style: text.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
      PosSalePrintStatus.failed => Container(
        key: const Key('pos_print_status_failed'),
        padding: const EdgeInsets.all(TashilSpacing.md),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(TashilRadius.medium),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.print_disabled_outlined, color: scheme.onErrorContainer),
            const SizedBox(width: TashilSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: TashilSpacing.xs,
                children: [
                  Text(
                    errorAr ?? 'تعذّرت طباعة الإيصال.',
                    style: text.titleSmall?.copyWith(
                      color: scheme.onErrorContainer,
                    ),
                  ),
                  Text(
                    'الفاتورة محفوظة برقم ${Bidi.ltr(invoiceNo)} ولن تتكرر '
                    'عند إعادة الطباعة.',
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
    };
  }
}

class _SummaryRow extends StatelessWidget {
  const new({
    required this.label,
    required this.amountPiastres,
    this.emphasize = false,
  });

  final String label;
  final int amountPiastres;
  final bool emphasize;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final labelStyle = emphasize ? text.titleSmall : text.bodyMedium;
    final amountStyle = emphasize ? text.titleMedium : text.bodyMedium;
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: labelStyle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: TashilSpacing.sm),
        MoneyText(amountPiastres, style: amountStyle),
      ],
    );
  }
}

IconData _methodIcon(SalePaymentMethod method) => switch (method) {
  SalePaymentMethod.cash => Icons.payments_outlined,
  SalePaymentMethod.card => Icons.credit_card_outlined,
  SalePaymentMethod.wallet => Icons.account_balance_wallet_outlined,
  SalePaymentMethod.credit => Icons.receipt_long_outlined,
};
