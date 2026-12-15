import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/text_fields.dart';
import 'package:tashil_erp/core/money/money_math.dart';
import 'package:tashil_erp/core/printing/printing_provider.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';
import 'package:tashil_erp/features/parties/presentation/parties_provider.dart';
import 'package:tashil_erp/features/receiving/domain/purchase_models.dart';
import 'package:tashil_erp/features/receiving/domain/purchase_return_receipt.dart';
import 'package:tashil_erp/features/receiving/presentation/receiving_provider.dart';

/// M3 RTL screen for creating a partial or full supplier purchase return
/// (`purchaseReturns/{id}`, `TAS2-43`) from a committed receiving invoice.
///
/// - Computes exact pro-rata return totals at the original purchase `unitCost`.
/// - Displays supplier credit balance reduction for `credit` invoices.
/// - Follows `AGENTS.md` Rule #10: **Commit, then print** (a failed print
///   never loses or duplicates the committed return and offers
///   `"إعادة طباعة"`).
class PurchaseReturnScreen extends ConsumerStatefulWidget {
  const new({
    super.key,
    required this.purchase,
    this.initialAlreadyReturnedBaseByLine,
    this.initialSupplierBalancePiastres,
  });

  final CommittedPurchase purchase;

  /// Optional pre-loaded returned base quantities by `lineNo` (used by
  /// goldens/previews to skip async SQLite hydration).
  final Map<int, int>? initialAlreadyReturnedBaseByLine;

  /// Optional pre-loaded supplier balance in piastres (used by
  /// goldens/previews to skip async SQLite hydration).
  final int? initialSupplierBalancePiastres;

  @override
  ConsumerState<PurchaseReturnScreen> createState() =>
      _PurchaseReturnScreenState();
}

class _PurchaseReturnScreenState extends ConsumerState<PurchaseReturnScreen> {
  final _reasonController = TextEditingController();
  final Map<int, TextEditingController> _qtyControllers =
      <int, TextEditingController>{};
  final Map<int, int> _qtyMilliByLine = <int, int>{};

  Map<int, PurchaseLineReturnProgress> _priorProgressByLine =
      const <int, PurchaseLineReturnProgress>{};
  int? _supplierBalancePiastres;
  String _storeName = 'تسهيل';
  String? _branchName;
  bool _loading = true;
  bool _busy = false;
  String? _errorMessage;

  CommittedPurchaseReturn? _committedReturn;
  bool _printSucceeded = false;
  String? _printErrorMessage;

  late final bool _pricesIncludeVat;

  @override
  void initState() {
    super.initState();
    _pricesIncludeVat = inferPurchasePricesIncludeVat(widget.purchase.lines);
    for (final line in widget.purchase.lines) {
      _qtyControllers[line.lineNo] = TextEditingController();
      _qtyMilliByLine[line.lineNo] = 0;
    }
    if (widget.initialAlreadyReturnedBaseByLine != null) {
      _priorProgressByLine = <int, PurchaseLineReturnProgress>{
        for (final entry in widget.initialAlreadyReturnedBaseByLine!.entries)
          entry.key: PurchaseLineReturnProgress(baseQuantityMilli: entry.value),
      };
      _supplierBalancePiastres = widget.initialSupplierBalancePiastres;
      _loading = false;
    } else {
      unawaited(_loadInitialState());
    }
  }

  @override
  void dispose() {
    _reasonController.dispose();
    for (final c in _qtyControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadInitialState() async {
    try {
      final service = ref.read(purchaseServiceProvider);
      final db = ref.read(appDatabaseProvider);
      final progress = await service.getReturnedProgressByLine(
        widget.purchase.id,
      );

      int? supplierBal;
      if (widget.purchase.paymentMethod == PurchasePaymentMethod.credit &&
          widget.purchase.supplierId != null) {
        supplierBal = await ref
            .read(partiesRepositoryProvider)
            .getPartyBalance(PartyKind.supplier, widget.purchase.supplierId!);
      }

      final companyRow = await (db.select(
        db.company,
      )..limit(1)).getSingleOrNull();
      final branchRow = await (db.select(
        db.branches,
      )..where((t) => t.id.equals(widget.purchase.branchId))).getSingleOrNull();

      if (!mounted) return;
      setState(() {
        _priorProgressByLine = progress;
        _supplierBalancePiastres = supplierBal;
        if (companyRow != null && companyRow.tradeName.trim().isNotEmpty) {
          _storeName = companyRow.tradeName.trim();
        }
        _branchName = branchRow?.name;
        _loading = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorMessage = 'تعذّر تحميل بيانات فاتورة الاستلام.';
      });
    }
  }

  int _remainingPurchaseQtyMilli(PurchaseLineSnapshot line) {
    final alreadyBase =
        _priorProgressByLine[line.lineNo]?.baseQuantityMilli ?? 0;
    final remainingBase = math.max(0, line.baseQuantityMilli - alreadyBase);
    if (remainingBase == 0) return 0;
    return roundMulDiv(remainingBase, 1000, line.unitFactorMilli);
  }

  void _setLineQty(PurchaseLineSnapshot line, int qtyMilli) {
    final maxQty = _remainingPurchaseQtyMilli(line);
    final clamped = qtyMilli.clamp(0, maxQty);
    final controller = _qtyControllers[line.lineNo]!;
    final formatted = clamped == 0 ? '' : Money.qty(clamped);
    if (controller.text != formatted) {
      controller.value = TextEditingValue(
        text: formatted,
        selection: TextSelection.collapsed(offset: formatted.length),
      );
    }
    setState(() {
      _qtyMilliByLine[line.lineNo] = clamped;
      _errorMessage = null;
    });
  }

  void _onQtyTextChanged(PurchaseLineSnapshot line, String raw) {
    final trimmed = raw.trim().replaceAll(',', '.');
    if (trimmed.isEmpty) {
      setState(() {
        _qtyMilliByLine[line.lineNo] = 0;
        _errorMessage = null;
      });
      return;
    }
    final parsed = double.tryParse(trimmed);
    if (parsed == null || parsed < 0) return;
    final milli = (parsed * 1000).round();
    setState(() {
      _qtyMilliByLine[line.lineNo] = milli;
      _errorMessage = null;
    });
  }

  List<PurchaseReturnLineInput> _selectedInputs() => <PurchaseReturnLineInput>[
    for (final line in widget.purchase.lines)
      if ((_qtyMilliByLine[line.lineNo] ?? 0) > 0)
        PurchaseReturnLineInput(
          lineNo: line.lineNo,
          quantityMilli: _qtyMilliByLine[line.lineNo]!,
        ),
  ];

  _ReturnPreviewTotals _computePreview() {
    var subTotal = 0;
    var tax = 0;
    var total = 0;
    var selectedCount = 0;
    var hasOverQty = false;

    for (final line in widget.purchase.lines) {
      final qty = _qtyMilliByLine[line.lineNo] ?? 0;
      if (qty <= 0) continue;
      final maxQty = _remainingPurchaseQtyMilli(line);
      if (qty > maxQty) {
        hasOverQty = true;
      }
      final snap = computeProRataReturnLine(
        originalLine: line,
        quantityMilli: qty,
        pricesIncludeVat: _pricesIncludeVat,
        prior:
            _priorProgressByLine[line.lineNo] ??
            const PurchaseLineReturnProgress(),
      );
      subTotal += snap.lineNet;
      tax += snap.lineTax;
      total += snap.lineTotal;
      selectedCount++;
    }
    return _ReturnPreviewTotals(
      selectedCount: selectedCount,
      subTotal: subTotal,
      tax: tax,
      total: total,
      hasOverQty: hasOverQty,
    );
  }

  Future<void> _submitReturn() async {
    final inputs = _selectedInputs();
    if (inputs.isEmpty) {
      setState(() => _errorMessage = 'حدد كمية لصنف واحد على الأقل لإرجاعه.');
      return;
    }
    final preview = _computePreview();
    if (preview.hasOverQty) {
      setState(
        () =>
            _errorMessage = 'الكمية المرتجعة تتجاوز الكمية المتبقية في السطر.',
      );
      return;
    }
    final reason = _reasonController.text.trim();
    if (reason.isEmpty) {
      setState(() => _errorMessage = 'سبب مرتجع المشتريات مطلوب.');
      return;
    }

    final identity = ref.read(deviceActivationProvider).identity;
    final actor = ref.read(memberSessionProvider).activeMember;
    if (identity == null || actor == null) {
      setState(() => _errorMessage = 'بيانات الجهاز أو الموظف غير متوفرة.');
      return;
    }

    setState(() {
      _busy = true;
      _errorMessage = null;
    });

    try {
      final service = ref.read(purchaseServiceProvider);
      final precheck = await service.precheckPurchaseReturn(
        branchId: identity.branchId,
        purchaseId: widget.purchase.id,
        lines: inputs,
      );
      if (!mounted) return;

      if (precheck.purchaseVoided) {
        setState(
          () => _errorMessage = 'لا يمكن عمل مرتجع على فاتورة استلام ملغاة.',
        );
        return;
      }

      if (precheck.blockedProductNames.isNotEmpty) {
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            key: const Key('purchase_return_blocked_dialog'),
            icon: Icon(
              Icons.block_outlined,
              color: Theme.of(dialogContext).colorScheme.error,
            ),
            title: const Text('رصيد غير كافٍ'),
            content: Text(
              'لا يمكن إرجاع الكمية المطلوبة لأن الرصيد السالب غير مسموح '
              'للأصناف التالية:\n'
              '${precheck.blockedProductNames.join('، ')}',
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text(
                  'إغلاق',
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        );
        return;
      }

      if (precheck.negativeStockProductNames.isNotEmpty) {
        final confirmed = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) => AlertDialog(
            key: const Key('purchase_return_neg_warning_dialog'),
            icon: Icon(
              Icons.warning_amber_rounded,
              color: Theme.of(dialogContext).colorScheme.tertiary,
            ),
            title: const Text('تنبيه رصيد سالب'),
            content: Text(
              'سيصبح رصيد الأصناف التالية سالباً بعد المرتجع:\n'
              '${precheck.negativeStockProductNames.join('، ')}\n'
              'هل تريد المتابعة؟',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text(
                  'رجوع',
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text(
                  'تأكيد',
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        );
        if (!mounted || confirmed != true) return;
      }

      // 1) Commit atomically FIRST (`AGENTS.md` Rule #10: Commit, then print).
      final committed = await service.commitPurchaseReturn(
        branchId: identity.branchId,
        deviceId: identity.deviceId,
        createdBy: actor.id,
        purchaseId: widget.purchase.id,
        reason: reason,
        lines: inputs,
      );
      if (!mounted) return;

      setState(() {
        _committedReturn = committed;
        _printSucceeded = false;
        _printErrorMessage = null;
      });

      // 2) Print the 58mm return slip AFTER commit.
      await _attemptPrint(committed, operatorName: actor.displayName);
    } on PurchaseException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.messageAr);
    } on Object {
      if (!mounted) return;
      setState(() => _errorMessage = 'تعذّر تسجيل مرتجع المشتريات.');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _attemptPrint(
    CommittedPurchaseReturn ret, {
    String? operatorName,
  }) async {
    setState(() {
      _busy = true;
      _printErrorMessage = null;
    });
    try {
      await printPurchaseReturnSlip(
        ret: ret,
        renderer: ref.read(receiptRendererProvider),
        printer: ref.read(receiptPrinterProvider),
        storeName: _storeName,
        storeSubtitle: _branchName,
        operatorName:
            operatorName ??
            ref.read(memberSessionProvider).activeMember?.displayName,
      );
      if (!mounted) return;
      setState(() {
        _printSucceeded = true;
        _printErrorMessage = null;
      });
    } on PrinterException catch (e) {
      if (!mounted) return;
      setState(() {
        _printSucceeded = false;
        _printErrorMessage =
            'تم حفظ المرتجع، لكن تعذّرت الطباعة: ${e.messageAr}';
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _printSucceeded = false;
        _printErrorMessage =
            'تم حفظ المرتجع، لكن تعذّرت طباعة إذن المرتجع. '
            'يمكنك إعادة الطباعة.';
      });
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final canReturn = ref.watch(canReturnReceivingProvider);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    if (!canReturn) {
      return Scaffold(
        appBar: AppBar(title: const Text('مرتجع مشتريات')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(TashilSpacing.page),
            child: Text(
              'لا تملك صلاحية تسجيل مرتجع مشتريات للمورد.',
              key: const Key('purchase_return_forbidden'),
              style: textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    if (_committedReturn != null) {
      return _buildCommittedSummary(context, _committedReturn!);
    }

    final preview = _computePreview();
    final isCredit =
        widget.purchase.paymentMethod == PurchasePaymentMethod.credit;

    return Scaffold(
      key: const Key('purchase_return_screen'),
      appBar: AppBar(title: const Text('مرتجع مشتريات')),
      body: _loading
          ? const Center(child: DelayedLoadingIndicator())
          : ListView(
              padding: const EdgeInsets.all(TashilSpacing.page),
              children: [
                _PurchaseHeaderCard(
                  purchase: widget.purchase,
                  isCredit: isCredit,
                  supplierBalancePiastres: _supplierBalancePiastres,
                  returnTotalPiastres: preview.total,
                ),
                const SizedBox(height: TashilSpacing.md),
                if (_errorMessage != null) ...[
                  Container(
                    key: const Key('purchase_return_error_banner'),
                    padding: const EdgeInsets.all(TashilSpacing.sm),
                    decoration: BoxDecoration(
                      color: scheme.errorContainer,
                      borderRadius: BorderRadius.circular(TashilRadius.medium),
                    ),
                    child: Text(
                      _errorMessage!,
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onErrorContainer,
                      ),
                    ),
                  ),
                  const SizedBox(height: TashilSpacing.md),
                ],
                for (final line in widget.purchase.lines) ...[
                  _ReturnLineCard(
                    line: line,
                    priorProgress:
                        _priorProgressByLine[line.lineNo] ??
                        const PurchaseLineReturnProgress(),
                    remainingPurchaseQtyMilli: _remainingPurchaseQtyMilli(line),
                    selectedQtyMilli: _qtyMilliByLine[line.lineNo] ?? 0,
                    pricesIncludeVat: _pricesIncludeVat,
                    controller: _qtyControllers[line.lineNo]!,
                    enabled: !_busy,
                    onQtyChanged: (v) => _onQtyTextChanged(line, v),
                    onFillAll: () =>
                        _setLineQty(line, _remainingPurchaseQtyMilli(line)),
                  ),
                  const SizedBox(height: TashilSpacing.sm),
                ],
                const SizedBox(height: TashilSpacing.xs),
                TashilTextField(
                  key: const Key('purchase_return_reason_field'),
                  controller: _reasonController,
                  label: 'سبب المرتجع',
                  isRequired: true,
                  supportingText: 'مثال: عبوات تالفة أو منتهية الصلاحية',
                  lines: TextFieldLines.multi,
                  maxLines: 2,
                  enabled: !_busy,
                  onChanged: (_) {
                    if (_errorMessage != null) {
                      setState(() => _errorMessage = null);
                    }
                  },
                ),
                const SizedBox(height: TashilSpacing.md),
                _ReturnTotalsCard(preview: preview, isCredit: isCredit),
                const SizedBox(height: TashilSpacing.md),
                FilledButton.icon(
                  key: const Key('purchase_return_submit_button'),
                  onPressed: _busy ? null : _submitReturn,
                  icon: _busy
                      ? SizedBox(
                          width: TashilSpacing.lg,
                          height: TashilSpacing.lg,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: scheme.onPrimary,
                          ),
                        )
                      : const Icon(Icons.assignment_return_outlined),
                  label: const Text(
                    'تسجيل مرتجع',
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildCommittedSummary(
    BuildContext context,
    CommittedPurchaseReturn ret,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isCredit = ret.paymentMethod == PurchasePaymentMethod.credit;

    return Scaffold(
      key: const Key('purchase_return_committed_screen'),
      appBar: AppBar(title: const Text('إذن مرتجع مشتريات')),
      body: ListView(
        padding: const EdgeInsets.all(TashilSpacing.page),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(TashilSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.check_circle_outline, color: scheme.primary),
                      const SizedBox(width: TashilSpacing.xs),
                      Expanded(
                        child: Text(
                          'تم تسجيل المرتجع بنجاح',
                          style: textTheme.titleMedium,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: TashilSpacing.sm),
                  Text(
                    'رقم الإذن: ${Bidi.ltr(ret.returnNo)}',
                    key: const Key('purchase_return_committed_no'),
                    style: textTheme.bodyMedium,
                  ),
                  Text(
                    'الفاتورة الأصلية: ${Bidi.ltr(ret.purchaseNo)}',
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    'المورد: ${ret.supplierName}',
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const Divider(height: TashilSpacing.lg),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'إجمالي المرتجع',
                          style: textTheme.titleSmall,
                        ),
                      ),
                      Text(
                        Money.format(ret.total),
                        style: textTheme.titleMedium?.copyWith(
                          color: scheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  if (isCredit) ...[
                    const SizedBox(height: TashilSpacing.xs),
                    Text(
                      'يُخصم هذا المبلغ من مستحقات المورد الآجلة عند المزامنة.',
                      key: const Key('purchase_return_credit_note'),
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: TashilSpacing.md),
          if (_printSucceeded)
            Container(
              key: const Key('purchase_return_print_ok_banner'),
              padding: const EdgeInsets.all(TashilSpacing.sm),
              decoration: BoxDecoration(
                color: scheme.secondaryContainer,
                borderRadius: BorderRadius.circular(TashilRadius.medium),
              ),
              child: Text(
                'تمت طباعة إذن المرتجع بنجاح.',
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSecondaryContainer,
                ),
              ),
            ),
          if (_printErrorMessage != null)
            Container(
              key: const Key('purchase_return_print_error_banner'),
              padding: const EdgeInsets.all(TashilSpacing.sm),
              decoration: BoxDecoration(
                color: scheme.errorContainer,
                borderRadius: BorderRadius.circular(TashilRadius.medium),
              ),
              child: Text(
                _printErrorMessage!,
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onErrorContainer,
                ),
              ),
            ),
          const SizedBox(height: TashilSpacing.md),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('purchase_return_reprint_button'),
                  onPressed: _busy ? null : () => _attemptPrint(ret),
                  icon: const Icon(Icons.print_outlined),
                  label: const Text(
                    'إعادة طباعة',
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: TashilSpacing.sm),
              Expanded(
                child: FilledButton(
                  key: const Key('purchase_return_done_button'),
                  onPressed: () => Navigator.of(context).pop(ret),
                  child: const Text(
                    'رجوع',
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
    );
  }
}

class _PurchaseHeaderCard extends StatelessWidget {
  const new({
    required this.purchase,
    required this.isCredit,
    required this.supplierBalancePiastres,
    required this.returnTotalPiastres,
  });

  final CommittedPurchase purchase;
  final bool isCredit;
  final int? supplierBalancePiastres;
  final int returnTotalPiastres;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    // Per `tashil-erp.dbml`: balance = sum(debit - credit) where negative means
    // we owe the supplier (`payable = -balance`).
    final currentPayable = supplierBalancePiastres != null
        ? -supplierBalancePiastres!
        : null;
    final payableSummary = currentPayable == null
        ? null
        : returnTotalPiastres > 0
        ? 'المستحق للمورد: ${Money.format(currentPayable)} ← '
              '${Money.format(currentPayable - returnTotalPiastres)}'
        : 'المستحق للمورد: ${Money.format(currentPayable)}';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(TashilSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    Bidi.ltr(purchase.purchaseNo),
                    style: textTheme.titleMedium,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: TashilSpacing.xs,
                    vertical: TashilSpacing.xs / 2,
                  ),
                  decoration: BoxDecoration(
                    color: isCredit
                        ? scheme.tertiaryContainer
                        : scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(TashilRadius.small),
                  ),
                  child: Text(
                    isCredit ? 'آجل' : 'نقدي',
                    style: textTheme.labelSmall?.copyWith(
                      color: isCredit
                          ? scheme.onTertiaryContainer
                          : scheme.onSecondaryContainer,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: TashilSpacing.xs / 2),
            Text(
              'المورد: ${purchase.supplierName}',
              style: textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            if (isCredit && payableSummary != null) ...[
              const SizedBox(height: TashilSpacing.xs),
              Text(
                payableSummary,
                key: const Key('purchase_return_supplier_payable'),
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ReturnLineCard extends StatelessWidget {
  const new({
    required this.line,
    required this.priorProgress,
    required this.remainingPurchaseQtyMilli,
    required this.selectedQtyMilli,
    required this.pricesIncludeVat,
    required this.controller,
    required this.enabled,
    required this.onQtyChanged,
    required this.onFillAll,
  });

  final PurchaseLineSnapshot line;
  final PurchaseLineReturnProgress priorProgress;
  final int remainingPurchaseQtyMilli;
  final int selectedQtyMilli;
  final bool pricesIncludeVat;
  final TextEditingController controller;
  final bool enabled;
  final ValueChanged<String> onQtyChanged;
  final VoidCallback onFillAll;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final canReturnLine = remainingPurchaseQtyMilli > 0;
    final isOver = selectedQtyMilli > remainingPurchaseQtyMilli;
    final lineTotalPreview = selectedQtyMilli > 0
        ? computeProRataReturnLine(
            originalLine: line,
            quantityMilli: selectedQtyMilli,
            pricesIncludeVat: pricesIncludeVat,
            prior: priorProgress,
          ).lineTotal
        : 0;

    return Card(
      key: Key('purchase_return_line_${line.lineNo}'),
      child: Padding(
        padding: const EdgeInsets.all(TashilSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(line.productName, style: textTheme.titleSmall),
                      const SizedBox(height: TashilSpacing.xs / 2),
                      Text(
                        'الأصلي: ${Money.qty(line.quantityMilli)} '
                        '${line.unitName} · '
                        'المتبقي: ${Money.qty(remainingPurchaseQtyMilli)}',
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      Text(
                        'التكلفة الأصلية: ${Money.format(line.unitCost)} / '
                        'وحدة أساسية',
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (lineTotalPreview > 0)
                  Text(
                    Money.format(lineTotalPreview),
                    style: textTheme.titleSmall?.copyWith(
                      color: isOver ? scheme.error : scheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: TashilSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: TashilTextField(
                    key: Key('purchase_return_qty_field_${line.lineNo}'),
                    controller: controller,
                    enabled: enabled && canReturnLine,
                    label: 'الكمية المرتجعة (${line.unitName})',
                    supportingText: canReturnLine ? null : 'مُرتجع بالكامل',
                    errorText: isOver ? 'أكبر من المتبقي' : null,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.allow(RegExp('[0-9.]')),
                    ],
                    onChanged: onQtyChanged,
                  ),
                ),
                const SizedBox(width: TashilSpacing.xs),
                OutlinedButton(
                  key: Key('purchase_return_fill_all_${line.lineNo}'),
                  onPressed: enabled && canReturnLine ? onFillAll : null,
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

class _ReturnTotalsCard extends StatelessWidget {
  const new({required this.preview, required this.isCredit});

  final _ReturnPreviewTotals preview;
  final bool isCredit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Card(
      color: scheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(TashilSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('الأصناف المختارة', style: textTheme.bodyMedium),
                ),
                Text('${preview.selectedCount}', style: textTheme.titleSmall),
              ],
            ),
            if (preview.tax > 0) ...[
              const SizedBox(height: TashilSpacing.xs / 2),
              Row(
                children: [
                  Expanded(child: Text('الصافي', style: textTheme.bodySmall)),
                  Text(
                    Money.format(preview.subTotal),
                    style: textTheme.bodySmall,
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(child: Text('الضريبة', style: textTheme.bodySmall)),
                  Text(Money.format(preview.tax), style: textTheme.bodySmall),
                ],
              ),
            ],
            const Divider(height: TashilSpacing.md),
            Row(
              children: [
                Expanded(
                  child: Text('إجمالي المرتجع', style: textTheme.titleMedium),
                ),
                Text(
                  Money.format(preview.total),
                  key: const Key('purchase_return_total_text'),
                  style: textTheme.titleMedium?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            if (isCredit && preview.total > 0) ...[
              const SizedBox(height: TashilSpacing.xs),
              Text(
                'سيُخصم من مستحقات المورد الآجلة تلقائياً.',
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ReturnPreviewTotals {
  const new({
    required this.selectedCount,
    required this.subTotal,
    required this.tax,
    required this.total,
    required this.hasOverQty,
  });

  final int selectedCount;
  final int subTotal;
  final int tax;
  final int total;
  final bool hasOverQty;
}
