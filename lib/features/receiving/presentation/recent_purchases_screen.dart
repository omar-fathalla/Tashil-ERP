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
import 'package:tashil_erp/core/printing/printing_provider.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/features/receiving/domain/purchase_models.dart';
import 'package:tashil_erp/features/receiving/domain/purchase_return_receipt.dart';
import 'package:tashil_erp/features/receiving/presentation/purchase_return_screen.dart';
import 'package:tashil_erp/features/receiving/presentation/receiving_provider.dart';

/// M3 RTL screen listing recent committed receiving invoices for the active
/// branch, with immutable voiding via `purchaseVoids` (`TAS2-20`).
class RecentPurchasesScreen extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canView = ref.watch(canViewReceivingProvider);
    final canVoid = ref.watch(canVoidReceivingProvider);
    final purchasesAsync = ref.watch(recentPurchasesProvider);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    if (!canView) {
      return Scaffold(
        appBar: AppBar(title: const Text('فواتير الاستلام')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(TashilSpacing.page),
            child: Text(
              'لا تملك صلاحية عرض فواتير الاستلام.',
              key: const Key('recent_purchases_forbidden'),
              style: textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    return Scaffold(
      key: const Key('recent_purchases_screen'),
      appBar: AppBar(title: const Text('فواتير الاستلام')),
      body: purchasesAsync.when(
        loading: () => const Center(child: DelayedLoadingIndicator()),
        error: (_, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(TashilSpacing.page),
            child: Text(
              'تعذّر تحميل فواتير الاستلام.',
              style: textTheme.bodyMedium?.copyWith(color: scheme.error),
            ),
          ),
        ),
        data: (purchases) {
          if (purchases.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(TashilSpacing.page),
                child: Text(
                  'لا توجد فواتير استلام مسجلة لهذا الفرع بعد.',
                  key: const Key('recent_purchases_empty'),
                  style: textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.all(TashilSpacing.page),
            itemCount: purchases.length,
            separatorBuilder: (_, _) =>
                const SizedBox(height: TashilSpacing.sm),
            itemBuilder: (itemContext, index) {
              final purchase = purchases[index];
              return _PurchaseListCard(
                key: Key('recent_purchase_card_${purchase.id}'),
                purchase: purchase,
                onTap: () => _showPurchaseDetails(
                  context: itemContext,
                  ref: ref,
                  purchase: purchase,
                  canVoid: canVoid,
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _showPurchaseDetails({
    required BuildContext context,
    required WidgetRef ref,
    required CommittedPurchase purchase,
    required bool canVoid,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final scheme = Theme.of(sheetContext).colorScheme;
        final textTheme = Theme.of(sheetContext).textTheme;
        final paymentLabel =
            purchase.paymentMethod == PurchasePaymentMethod.credit
            ? 'آجل'
            : 'نقدي';

        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              TashilSpacing.page,
              0,
              TashilSpacing.page,
              TashilSpacing.page,
            ),
            child: Column(
              key: const Key('purchase_details_sheet'),
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        Bidi.ltr(purchase.purchaseNo),
                        style: textTheme.titleLarge,
                      ),
                    ),
                    _PurchaseStatusChip(isVoided: purchase.isVoided),
                  ],
                ),
                const SizedBox(height: TashilSpacing.xs),
                Text(
                  '${purchase.supplierName} · $paymentLabel',
                  style: textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                if (purchase.supplierInvoiceNo != null &&
                    purchase.supplierInvoiceNo!.isNotEmpty) ...[
                  const SizedBox(height: TashilSpacing.xs / 2),
                  Text(
                    'فاتورة المورد: ${Bidi.ltr(purchase.supplierInvoiceNo!)}',
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
                if (purchase.isVoided) ...[
                  const SizedBox(height: TashilSpacing.sm),
                  Container(
                    key: const Key('purchase_voided_reason_banner'),
                    padding: const EdgeInsets.all(TashilSpacing.sm),
                    decoration: BoxDecoration(
                      color: scheme.errorContainer,
                      borderRadius: BorderRadius.circular(TashilRadius.medium),
                    ),
                    child: Text(
                      'ملغاة · السبب: ${purchase.voidReason ?? '—'}',
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onErrorContainer,
                      ),
                    ),
                  ),
                ],
                const Divider(height: TashilSpacing.lg),
                for (final line in purchase.lines) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(line.productName, style: textTheme.bodyMedium),
                            Text(
                              '${Money.qty(line.quantityMilli)} '
                              '${line.unitName} × '
                              '${Money.format(line.purchaseUnitCost)}',
                              style: textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: TashilSpacing.xs),
                      Text(
                        Money.format(line.lineTotal),
                        style: textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: TashilSpacing.xs),
                ],
                const Divider(height: TashilSpacing.lg),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'الإجمالي النهائي',
                        style: textTheme.titleMedium,
                      ),
                    ),
                    Text(
                      Money.format(purchase.total),
                      style: textTheme.titleMedium?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: TashilSpacing.md),
                Consumer(
                  builder: (innerContext, innerRef, _) {
                    final returns =
                        innerRef
                            .watch(
                              purchaseReturnsForPurchaseProvider(purchase.id),
                            )
                            .value ??
                        const <CommittedPurchaseReturn>[];
                    final hasReturns = returns.isNotEmpty;
                    final hasActiveReturns = returns.any(
                      (r) => !r.hasSyncError,
                    );

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (hasReturns) ...[
                          Text(
                            'مرتجعات المشتريات (${returns.length})',
                            style: textTheme.titleSmall,
                          ),
                          const SizedBox(height: TashilSpacing.xs),
                          for (final ret in returns) ...[
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${Bidi.ltr(ret.returnNo)} · '
                                    '${Money.format(ret.total)}',
                                    style: textTheme.bodySmall,
                                  ),
                                ),
                                TextButton(
                                  key: Key('purchase_return_reprint_${ret.id}'),
                                  onPressed: () => _reprintReturnSlip(
                                    context: context,
                                    ref: ref,
                                    ret: ret,
                                  ),
                                  child: const Text(
                                    'طباعة',
                                    maxLines: 1,
                                    softWrap: false,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            if (ret.hasSyncError) ...[
                              Container(
                                key: Key(
                                  'purchase_return_sync_error_${ret.id}',
                                ),
                                margin: const EdgeInsets.only(
                                  bottom: TashilSpacing.xs,
                                ),
                                padding: const EdgeInsets.all(TashilSpacing.sm),
                                decoration: BoxDecoration(
                                  color: scheme.errorContainer,
                                  borderRadius: BorderRadius.circular(
                                    TashilRadius.medium,
                                  ),
                                ),
                                child: Text(
                                  formatPurchaseReturnSyncErrorAr(
                                    ret.syncErrorReason,
                                  ),
                                  textAlign: TextAlign.start,
                                  style: textTheme.bodySmall?.copyWith(
                                    color: scheme.onErrorContainer,
                                  ),
                                ),
                              ),
                            ],
                          ],
                          const SizedBox(height: TashilSpacing.sm),
                        ],
                        if (!purchase.isVoided && canVoid) ...[
                          Row(
                            children: [
                              Expanded(
                                child: FilledButton.tonal(
                                  key: const Key(
                                    'purchase_details_return_button',
                                  ),
                                  onPressed: () async {
                                    Navigator.of(sheetContext).pop();
                                    await Navigator.of(context).push<void>(
                                      MaterialPageRoute<void>(
                                        builder: (_) => PurchaseReturnScreen(
                                          purchase: purchase,
                                        ),
                                      ),
                                    );
                                  },
                                  child: const Text(
                                    'مرتجع مورد',
                                    maxLines: 1,
                                    softWrap: false,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                              if (!hasActiveReturns) ...[
                                const SizedBox(width: TashilSpacing.sm),
                                Expanded(
                                  child: FilledButton(
                                    key: const Key(
                                      'purchase_details_void_button',
                                    ),
                                    style: FilledButton.styleFrom(
                                      backgroundColor: scheme.error,
                                      foregroundColor: scheme.onError,
                                    ),
                                    onPressed: () async {
                                      Navigator.of(sheetContext).pop();
                                      await _handleVoidFlow(
                                        context: context,
                                        ref: ref,
                                        purchase: purchase,
                                      );
                                    },
                                    child: const Text(
                                      'إلغاء فاتورة',
                                      maxLines: 1,
                                      softWrap: false,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: TashilSpacing.sm),
                        ],
                        OutlinedButton(
                          key: const Key('purchase_details_close_button'),
                          onPressed: () => Navigator.of(sheetContext).pop(),
                          child: const Text(
                            'إغلاق',
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _handleVoidFlow({
    required BuildContext context,
    required WidgetRef ref,
    required CommittedPurchase purchase,
  }) async {
    final identity = ref.read(deviceActivationProvider).identity;
    final actor = ref.read(memberSessionProvider).activeMember;
    if (identity == null || actor == null) return;

    final service = ref.read(purchaseServiceProvider);
    final precheck = await service.precheckVoidPurchase(
      branchId: identity.branchId,
      purchaseId: purchase.id,
    );
    if (!context.mounted) return;

    if (precheck.alreadyVoided) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم إلغاء هذه الفاتورة بالفعل.')),
      );
      return;
    }

    if (precheck.hasReturns) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'لا يمكن إلغاء الفاتورة بعد تسجيل مرتجع مشتريات عليها.',
          ),
        ),
      );
      return;
    }

    if (precheck.blockedProductNames.isNotEmpty) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          key: const Key('purchase_void_blocked_dialog'),
          icon: Icon(
            Icons.block_outlined,
            color: Theme.of(dialogContext).colorScheme.error,
          ),
          title: const Text('تعذّر إلغاء الفاتورة'),
          content: Text(
            'لا يمكن إلغاء الفاتورة لأن جزءاً من الكمية تم بيعه والرصيد '
            'السالب غير مسموح للأصناف التالية:\n'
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

    final reason = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => VoidPurchaseConfirmDialog(
        purchaseNo: purchase.purchaseNo,
        negativeStockProductNames: precheck.negativeStockProductNames,
      ),
    );
    if (!context.mounted || reason == null) return;

    try {
      await service.voidPurchase(
        branchId: identity.branchId,
        deviceId: identity.deviceId,
        createdBy: actor.id,
        purchaseId: purchase.id,
        reason: reason,
      );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'تم إلغاء فاتورة الاستلام ${purchase.purchaseNo} بنجاح.',
          ),
        ),
      );
    } on PurchaseException catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.messageAr)));
    } on Object catch (e, st) {
      debugPrint('Purchase void failed: $e\n$st');
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذّر إلغاء فاتورة الاستلام.')),
      );
    }
  }

  Future<void> _reprintReturnSlip({
    required BuildContext context,
    required WidgetRef ref,
    required CommittedPurchaseReturn ret,
  }) async {
    try {
      final db = ref.read(appDatabaseProvider);
      final companyRow = await (db.select(
        db.company,
      )..limit(1)).getSingleOrNull();
      final branchRow = await (db.select(
        db.branches,
      )..where((t) => t.id.equals(ret.branchId))).getSingleOrNull();
      await printPurchaseReturnSlip(
        ret: ret,
        renderer: ref.read(receiptRendererProvider),
        printer: ref.read(receiptPrinterProvider),
        storeName: companyRow?.tradeName ?? 'تسهيل',
        storeSubtitle: branchRow?.name,
        operatorName: ref.read(memberSessionProvider).activeMember?.displayName,
      );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تمت طباعة إذن المرتجع ${ret.returnNo}.')),
      );
    } on PrinterException catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('تعذّرت الطباعة: ${e.messageAr}')));
    } on Object {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذّرت طباعة إذن المرتجع.')),
      );
    }
  }
}

class _PurchaseListCard extends StatelessWidget {
  const new({super.key, required this.purchase, required this.onTap});

  final CommittedPurchase purchase;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(TashilRadius.medium),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(TashilSpacing.md),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            Bidi.ltr(purchase.purchaseNo),
                            style: textTheme.titleSmall,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: TashilSpacing.xs),
                        _PurchaseStatusChip(isVoided: purchase.isVoided),
                      ],
                    ),
                    const SizedBox(height: TashilSpacing.xs / 2),
                    Text(
                      '${purchase.supplierName} · '
                      '${purchase.lines.length} أصناف',
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: TashilSpacing.xs),
              Text(
                Money.format(purchase.total),
                style: textTheme.titleSmall?.copyWith(
                  color: purchase.isVoided ? scheme.error : scheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PurchaseStatusChip extends StatelessWidget {
  const new({required this.isVoided});

  final bool isVoided;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: TashilSpacing.xs,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: isVoided ? scheme.errorContainer : scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(TashilRadius.small),
      ),
      child: Text(
        isVoided ? 'ملغاة' : 'نشطة',
        style: textTheme.labelSmall?.copyWith(
          color: isVoided
              ? scheme.onErrorContainer
              : scheme.onSecondaryContainer,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Confirmation dialog for voiding a receiving invoice (`TAS2-20`).
class VoidPurchaseConfirmDialog extends StatefulWidget {
  const new({
    super.key,
    required this.purchaseNo,
    required this.negativeStockProductNames,
  });

  final String purchaseNo;
  final List<String> negativeStockProductNames;

  @override
  State<VoidPurchaseConfirmDialog> createState() =>
      _VoidPurchaseConfirmDialogState();
}

class _VoidPurchaseConfirmDialogState extends State<VoidPurchaseConfirmDialog> {
  final _reasonController = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  void _confirm() {
    final clean = _reasonController.text.trim();
    if (clean.isEmpty) {
      setState(() => _error = 'أدخل سبب إلغاء الفاتورة.');
      return;
    }
    Navigator.of(context).pop(clean);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return AlertDialog(
      key: const Key('purchase_void_confirm_dialog'),
      icon: Icon(Icons.cancel_outlined, color: scheme.error),
      title: const Text('إلغاء فاتورة الاستلام'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'سيتم إنشاء مستند إلغاء عكسي للفاتورة '
              '${Bidi.ltr(widget.purchaseNo)} وخصم كمياتها من المخزون دون '
              'حذف الفاتورة الأصلية.',
              style: textTheme.bodyMedium,
            ),
            if (widget.negativeStockProductNames.isNotEmpty) ...[
              const SizedBox(height: TashilSpacing.sm),
              Container(
                key: const Key('purchase_void_negative_warning'),
                padding: const EdgeInsets.all(TashilSpacing.sm),
                decoration: BoxDecoration(
                  color: scheme.tertiaryContainer,
                  borderRadius: BorderRadius.circular(TashilRadius.medium),
                ),
                child: Text(
                  'تنبيه: جزء من البضاعة تم بيعه، وسيصبح الرصيد سالباً '
                  'للأصناف: ${widget.negativeStockProductNames.join('، ')}',
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onTertiaryContainer,
                  ),
                ),
              ),
            ],
            const SizedBox(height: TashilSpacing.md),
            TashilTextField(
              key: const Key('purchase_void_reason_field'),
              controller: _reasonController,
              label: 'سبب الإلغاء',
              isRequired: true,
              errorText: _error,
              onChanged: (_) => setState(() => _error = null),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('purchase_void_cancel_button'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(
            'رجوع',
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        FilledButton(
          key: const Key('purchase_void_confirm_button'),
          style: FilledButton.styleFrom(
            backgroundColor: scheme.error,
            foregroundColor: scheme.onError,
          ),
          onPressed: _confirm,
          child: const Text(
            'تأكيد',
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
