import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/role.dart' show formatCairoTimestamp;
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/layout.dart';
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/button_group.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/core/design/widgets/snackbars.dart';
import 'package:tashil_erp/core/design/widgets/text_fields.dart';
import 'package:tashil_erp/features/auth/presentation/manager_pin_override_dialog.dart';
import 'package:tashil_erp/features/pos/data/sales_service.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';
import 'package:tashil_erp/features/pos/presentation/pos_provider.dart';
import 'package:tashil_erp/features/pos/presentation/sale_receipt_preview_sheet.dart';
import 'package:tashil_erp/features/pos/presentation/sale_return_screen.dart';
import 'package:tashil_erp/features/scanning/camera_barcode_scanner_screen.dart';
import 'package:tashil_erp/features/shifts/presentation/shift_provider.dart';
import 'package:tashil_erp/features/shifts/presentation/shift_screen.dart';

/// M3 RTL POS invoice history & manager-only void screen (`TAS2-25`,
/// `docs/plan/steps/11-pos-shifts.md`).
///
/// Features:
/// - Lists today's committed invoices (`اليوم`, Cairo business day) by default
///   or all recent branch invoices (`الكل`), with live search by invoice number
///   (including receipt QR scan `tashil://inv/...`) or customer name.
/// - Displays full immutable invoice snapshots, line items, payments, and
///   linked voids/returns, with one-tap copy reprint (`إعادة طباعة`) via
///   [SaleReceiptPreviewSheet] (`isCopy: true`, `*** نسخة ***`).
/// - Manager-only invoice cancellation (`إلغاء فاتورة`) with mandatory reason
///   and optional restock via `SalesService.voidSale` (cashiers require Manager
///   PIN Override for `pos.cancel` and can never self-void).
class SalesHistoryScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<SalesHistoryScreen> createState() => _SalesHistoryScreenState();
}

class _SalesHistoryScreenState extends ConsumerState<SalesHistoryScreen> {
  final TextEditingController _searchController = TextEditingController();
  String? _selectedSaleId;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _scanReceiptQr() async {
    final event = await CameraBarcodeScannerScreen.scanOnce(
      context,
      title: 'مسح QR الفاتورة',
    );
    if (!mounted || event == null) return;
    final extracted = SalesService.extractInvoiceNoFromQuery(event.rawValue);
    _searchController.text = extracted;
    ref.read(salesHistoryRangeProvider.notifier).select(SalesHistoryRange.all);
    ref.read(salesHistoryQueryProvider.notifier).update(extracted);
  }

  Future<void> _openSaleDetailsSheet(CommittedSale sale) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) =>
          _SaleDetailsBottomSheet(saleId: sale.id, initialSale: sale),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canSell = ref.watch(canSellPosProvider);
    final range = ref.watch(salesHistoryRangeProvider);
    final searchQuery = ref.watch(salesHistoryQueryProvider);
    final salesAsync = ref.watch(filteredSalesHistoryProvider);
    final partialReturns =
        ref.watch(filteredPartialReturnsProvider).value ??
        const <CommittedSaleReturn>[];
    final isWide = TashilBreakpoint.of(context) >= TashilBreakpoint.expanded;

    if (!canSell) {
      return Scaffold(
        appBar: AppBar(title: const Text('سجل الفواتير')),
        body: const Center(
          child: EmptyState(
            icon: Icons.lock_outline,
            title: 'لا تملك صلاحية عرض سجل الفواتير.',
          ),
        ),
      );
    }

    return Scaffold(
      key: const Key('sales_history_screen'),
      appBar: AppBar(
        title: const Text('سجل الفواتير'),
        actions: [
          IconButton(
            key: const Key('sales_history_scan_qr_button'),
            tooltip: 'مسح QR الفاتورة',
            icon: const Icon(Icons.qr_code_scanner_outlined),
            onPressed: _scanReceiptQr,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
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
                  ButtonGroup<SalesHistoryRange>(
                    key: const Key('sales_history_range_group'),
                    variant: ButtonGroupVariant.connected,
                    expand: true,
                    selected: <SalesHistoryRange>{range},
                    onSelectionChanged: (next) {
                      if (next.isNotEmpty) {
                        ref
                            .read(salesHistoryRangeProvider.notifier)
                            .select(next.first);
                      }
                    },
                    items: const <ButtonGroupItem<SalesHistoryRange>>[
                      ButtonGroupItem(
                        value: SalesHistoryRange.today,
                        label: 'اليوم',
                      ),
                      ButtonGroupItem(
                        value: SalesHistoryRange.all,
                        label: 'الكل',
                      ),
                    ],
                  ),
                  TashilTextField(
                    key: const Key('sales_history_search_field'),
                    label: 'بحث برقم الفاتورة',
                    controller: _searchController,
                    leadingIcon: Icons.search,
                    clearable: true,
                    onChanged: (value) {
                      if (value.trim().startsWith('tashil://inv/') &&
                          ref.read(salesHistoryRangeProvider) !=
                              SalesHistoryRange.all) {
                        ref
                            .read(salesHistoryRangeProvider.notifier)
                            .select(SalesHistoryRange.all);
                      }
                      ref
                          .read(salesHistoryQueryProvider.notifier)
                          .update(value);
                    },
                  ),
                ],
              ),
            ),
            Expanded(
              child: salesAsync.when(
                loading: () => const Center(child: DelayedLoadingIndicator()),
                error: (_, _) => const Center(
                  child: EmptyState(
                    icon: Icons.error_outline,
                    title: 'تعذّر تحميل سجل الفواتير.',
                  ),
                ),
                data: (sales) {
                  if (sales.isEmpty) {
                    return Center(
                      child: EmptyState(
                        key: const Key('sales_history_empty'),
                        icon: Icons.receipt_long_outlined,
                        title: range == SalesHistoryRange.today
                            ? 'لا توجد فواتير اليوم بعد.'
                            : 'لا توجد فواتير مطابقة للبحث.',
                        message: range == SalesHistoryRange.today
                            ? 'ستظهر الفواتير فور إتمام أول عملية بيع.'
                            : 'جرّب رقم فاتورة آخر أو امسح رمز QR.',
                      ),
                    );
                  }

                  CommittedSale? activeWideSale;
                  if (isWide) {
                    activeWideSale = sales.firstWhere(
                      (s) => s.id == _selectedSaleId,
                      orElse: () => sales.first,
                    );
                  }

                  final visibleSaleIds = <String>{for (final s in sales) s.id};
                  final scopedReturns = searchQuery.trim().isEmpty
                      ? partialReturns
                      : [
                          for (final r in partialReturns)
                            if (visibleSaleIds.contains(r.saleId)) r,
                        ];

                  final listPane = Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          TashilSpacing.page,
                          0,
                          TashilSpacing.page,
                          TashilSpacing.sm,
                        ),
                        child: _SalesHistorySummaryBar(
                          sales: sales,
                          partialReturns: scopedReturns,
                        ),
                      ),
                      Expanded(
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(
                            TashilSpacing.page,
                            0,
                            TashilSpacing.page,
                            TashilSpacing.page,
                          ),
                          itemCount: sales.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: TashilSpacing.sm),
                          itemBuilder: (_, index) {
                            final sale = sales[index];
                            final isSelected =
                                isWide && activeWideSale?.id == sale.id;
                            return _SaleHistoryCard(
                              key: Key('sale_history_card_${sale.id}'),
                              sale: sale,
                              selected: isSelected,
                              onTap: () {
                                if (isWide) {
                                  setState(() => _selectedSaleId = sale.id);
                                } else {
                                  unawaited(_openSaleDetailsSheet(sale));
                                }
                              },
                            );
                          },
                        ),
                      ),
                    ],
                  );

                  if (!isWide) return listPane;

                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(flex: 5, child: listPane),
                      const VerticalDivider(width: 1),
                      Expanded(
                        flex: 6,
                        child: SaleDetailsPanel(sale: activeWideSale!),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SalesHistorySummaryBar extends StatelessWidget {
  const new({
    required this.sales,
    this.partialReturns = const <CommittedSaleReturn>[],
  });

  final List<CommittedSale> sales;
  final List<CommittedSaleReturn> partialReturns;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    var activeCount = 0;
    var voidedCount = 0;
    var activeTotalPiastres = 0;
    for (final s in sales) {
      if (s.isVoided) {
        voidedCount++;
      } else {
        activeCount++;
        activeTotalPiastres += s.total;
      }
    }

    var returnsTotalPiastres = 0;
    for (final r in partialReturns) {
      returnsTotalPiastres += r.total;
    }
    final netTotalPiastres = activeTotalPiastres - returnsTotalPiastres;

    return Container(
      key: const Key('sales_history_summary_bar'),
      padding: const EdgeInsets.symmetric(
        horizontal: TashilSpacing.md,
        vertical: TashilSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(TashilRadius.medium),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: TashilSpacing.xs,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$activeCount فاتورة'
                      '${voidedCount > 0 ? ' · $voidedCount ملغاة' : ''}',
                      style: text.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      'صافي المبيعات',
                      style: text.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              MoneyText(
                netTotalPiastres,
                key: const Key('sales_history_net_total'),
                style: text.titleLarge?.copyWith(color: scheme.primary),
              ),
            ],
          ),
          if (returnsTotalPiastres > 0)
            Row(
              key: const Key('sales_history_returns_summary'),
              children: [
                Expanded(
                  child: Text(
                    'المرتجعات (${partialReturns.length})',
                    style: text.labelSmall?.copyWith(color: scheme.error),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                MoneyText(
                  -returnsTotalPiastres,
                  style: text.labelMedium?.copyWith(color: scheme.error),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _SaleHistoryCard extends StatelessWidget {
  const new({
    super.key,
    required this.sale,
    required this.onTap,
    this.selected = false,
  });

  final CommittedSale sale;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final paymentSummary = _summarizePayments(sale.payments);

    return Card(
      margin: EdgeInsets.zero,
      color: selected ? scheme.secondaryContainer : null,
      child: InkWell(
        borderRadius: BorderRadius.circular(TashilRadius.medium),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(TashilSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: TashilSpacing.xs,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      Bidi.ltr(sale.invoiceNo),
                      style: text.titleSmall?.copyWith(
                        decoration: sale.isVoided
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: TashilSpacing.xs),
                  _SaleStatusBadge(isVoided: sale.isVoided),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${sale.customerName} · ${sale.items.length} صنف · '
                      '$paymentSummary',
                      style: text.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: TashilSpacing.sm),
                  MoneyText(
                    sale.total,
                    style: text.titleMedium?.copyWith(
                      color: sale.isVoided
                          ? scheme.onSurfaceVariant
                          : scheme.onSurface,
                      decoration: sale.isVoided
                          ? TextDecoration.lineThrough
                          : null,
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      formatCairoTimestamp(sale.deviceTimeMs),
                      style: text.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  SyncStatusLabel(_parseSyncState(sale.syncStatus)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SaleDetailsBottomSheet extends ConsumerWidget {
  const new({required this.saleId, required this.initialSale});

  final String saleId;
  final CommittedSale initialSale;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sales =
        ref.watch(filteredSalesHistoryProvider).value ??
        const <CommittedSale>[];
    final liveSale = sales.firstWhere(
      (s) => s.id == saleId,
      orElse: () => initialSale,
    );
    final maxHeight = MediaQuery.sizeOf(context).height * 0.88;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SaleDetailsPanel(sale: liveSale),
      ),
    );
  }
}

/// Reusable invoice detail, copy-reprint, and manager-only void panel
/// (`TAS2-25`). Used inside both the compact modal sheet and the wide
/// master-detail pane.
class SaleDetailsPanel extends ConsumerStatefulWidget {
  const new({super.key, required this.sale});

  final CommittedSale sale;

  @override
  ConsumerState<SaleDetailsPanel> createState() => _SaleDetailsPanelState();
}

class _SaleDetailsPanelState extends ConsumerState<SaleDetailsPanel> {
  bool _isVoiding = false;

  Future<void> _reprintCopy() async {
    await SaleReceiptPreviewSheet.show(context, sale: widget.sale);
  }

  Future<String?> _ensureOpenShiftId() async {
    final cachedId = ref.read(activeShiftIdProvider);
    if (cachedId != null) return cachedId;

    final identity = ref.read(deviceActivationProvider).identity;
    if (identity != null &&
        identity.branchId.isNotEmpty &&
        identity.deviceId.isNotEmpty) {
      final liveShift = await ref
          .read(shiftServiceProvider)
          .getActiveShift(
            branchId: identity.branchId,
            deviceId: identity.deviceId,
          );
      if (!mounted) return null;
      if (liveShift != null) return liveShift.id;
    }

    final opened = await ShiftScreen.showOpenShiftSheet(context);
    if (!mounted || opened == null) return null;
    return opened.id;
  }

  Future<void> _openPartialReturn() async {
    final shiftId = await _ensureOpenShiftId();
    if (!mounted || shiftId == null) return;
    await Navigator.of(context).push<CommittedSaleReturn>(
      MaterialPageRoute<CommittedSaleReturn>(
        builder: (_) => SaleReturnScreen(sale: widget.sale, shiftId: shiftId),
      ),
    );
  }

  Future<void> _reprintReturnReceipt(CommittedSaleReturn ret) async {
    final result = await ref
        .read(saleReceiptPrinterServiceProvider)
        .printSaleReturn(ret, isCopy: true);
    if (!mounted) return;
    showTashilSnackBar(
      context,
      result.isPrinted
          ? 'تمت إعادة طباعة إيصال المرتجع.'
          : (result.errorMessageAr ?? 'تعذّرت طباعة إيصال المرتجع.'),
    );
  }

  Future<void> _handleVoidSale() async {
    if (_isVoiding || widget.sale.isVoided) return;

    final identity = ref.read(deviceActivationProvider).identity;
    final activeMember = ref.read(memberSessionProvider).activeMember;
    if (identity == null || activeMember == null) {
      showTashilSnackBar(
        context,
        'يرجى التأكد من تفعيل الجهاز وتسجيل الدخول أولاً.',
      );
      return;
    }

    final shiftId = await _ensureOpenShiftId();
    if (!mounted || shiftId == null) return;

    // 1) Enforce manager-only `pos.cancel` authorization (`TAS2-25` AC #3).
    //    Managers/Owners pass directly; cashiers must obtain Manager PIN
    //    Override (`authorizeSensitiveAction`).
    final decision = await authorizeSensitiveAction(
      context,
      ref,
      permission: AppPermission.posCancel,
      action: 'sale.void',
      actionLabelAr: 'إلغاء فاتورة ${widget.sale.invoiceNo}',
      entityType: 'sale',
      entityId: widget.sale.id,
    );
    if (!mounted || !decision.isAllowed) return;

    // 2) Collect mandatory void reason + optional restock toggle.
    final form = await showDialog<_SaleVoidFormResult>(
      context: context,
      builder: (_) => _SaleVoidDialog(invoiceNo: widget.sale.invoiceNo),
    );
    if (!mounted || form == null) return;

    setState(() => _isVoiding = true);
    try {
      final voidReturn = await ref
          .read(salesServiceProvider)
          .voidSale(
            branchId: identity.branchId,
            deviceId: identity.deviceId,
            createdBy: activeMember.id,
            saleId: widget.sale.id,
            reason: form.reason,
            shiftId: shiftId,
            restock: form.restock,
            approvedBy: decision.approvedBy?.id,
          );
      if (!mounted) return;
      showTashilSnackBar(
        context,
        'تم إلغاء الفاتورة (${voidReturn.returnNo}).',
      );
    } on SaleException catch (e) {
      if (!mounted) return;
      showTashilSnackBar(context, e.messageAr);
    } on Object {
      if (!mounted) return;
      showTashilSnackBar(context, 'تعذّر إلغاء الفاتورة. حاول مرة أخرى.');
    } finally {
      if (mounted) {
        setState(() => _isVoiding = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final sale = widget.sale;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final canCancel = ref.watch(canCancelSaleProvider);
    final returnsAsync = ref.watch(saleReturnsForSaleProvider(sale.id));
    final etaStatus = ref.watch(etaReceiptStatusProvider(sale.invoiceNo)).value;
    final returns = returnsAsync.value ?? const <CommittedSaleReturn>[];
    final hasActiveNonVoidReturns = returns.any(
      (r) => r.kind != SaleReturnKind.voidSale && !r.hasSyncError,
    );
    final isSyncRejected =
        sale.syncStatus == 'failed' || sale.syncStatus == 'poison';
    final canAttemptVoid =
        !sale.isVoided && !isSyncRejected && !hasActiveNonVoidReturns;
    final returnedBaseByLine = <int, int>{};
    for (final ret in returns) {
      if (ret.hasSyncError) continue;
      for (final item in ret.items) {
        returnedBaseByLine[item.saleLineNo] =
            (returnedBaseByLine[item.saleLineNo] ?? 0) + item.baseQuantityMilli;
      }
    }
    final hasRemainingReturnableQty = sale.items.any(
      (item) => (returnedBaseByLine[item.lineNo] ?? 0) < item.baseQuantityMilli,
    );
    final canAttemptPartialReturn =
        !sale.isVoided && !isSyncRejected && hasRemainingReturnableQty;

    return Column(
      key: const Key('sale_details_panel'),
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(TashilSpacing.page),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: TashilSpacing.md,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            Bidi.ltr(sale.invoiceNo),
                            key: const Key('sale_detail_invoice_no'),
                            style: text.titleLarge,
                          ),
                          Text(
                            '${sale.customerName} · '
                            '${formatCairoTimestamp(sale.deviceTimeMs)}',
                            style: text.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _SaleStatusBadge(isVoided: sale.isVoided),
                  ],
                ),
                if (etaStatus != null)
                  Container(
                    key: const Key('sale_detail_eta_status_card'),
                    padding: const EdgeInsets.all(TashilSpacing.sm),
                    decoration: BoxDecoration(
                      color: etaStatus.status == 'valid'
                          ? scheme.secondaryContainer
                          : etaStatus.status == 'invalid'
                          ? scheme.errorContainer
                          : scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(TashilRadius.medium),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: TashilSpacing.xs,
                      children: [
                        Text(
                          switch (etaStatus.status) {
                            'valid' => 'الإيصال الإلكتروني (ETA): مُعتمد',
                            'invalid' => 'الإيصال الإلكتروني (ETA): مرفوض',
                            'submitted' || 'submitting' =>
                              'الإيصال الإلكتروني (ETA): قيد التحقق',
                            _ => 'الإيصال الإلكتروني (ETA): قيد الإرسال',
                          },
                          style: text.titleSmall?.copyWith(
                            color: etaStatus.status == 'valid'
                                ? scheme.onSecondaryContainer
                                : etaStatus.status == 'invalid'
                                ? scheme.onErrorContainer
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                        if (etaStatus.etaUuid != null &&
                            etaStatus.etaUuid!.isNotEmpty)
                          Text(
                            Bidi.ltr('UUID: ${etaStatus.etaUuid}'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodySmall?.copyWith(
                              color: etaStatus.status == 'valid'
                                  ? scheme.onSecondaryContainer
                                  : scheme.onSurfaceVariant,
                            ),
                          ),
                        if (etaStatus.errorSummary != null &&
                            etaStatus.errorSummary!.isNotEmpty)
                          Text(
                            etaStatus.errorSummary!,
                            style: text.bodySmall?.copyWith(
                              color: scheme.onErrorContainer,
                            ),
                          ),
                      ],
                    ),
                  ),
                if (sale.isVoided)
                  Container(
                    key: const Key('sale_detail_voided_banner'),
                    padding: const EdgeInsets.all(TashilSpacing.md),
                    decoration: BoxDecoration(
                      color: scheme.errorContainer,
                      borderRadius: BorderRadius.circular(TashilRadius.medium),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: TashilSpacing.xs,
                      children: [
                        Text(
                          'فاتورة ملغاة',
                          style: text.titleSmall?.copyWith(
                            color: scheme.onErrorContainer,
                          ),
                        ),
                        Text(
                          'السبب: ${sale.voidReason ?? '—'}',
                          style: text.bodySmall?.copyWith(
                            color: scheme.onErrorContainer,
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
                      spacing: TashilSpacing.sm,
                      children: [
                        Text(
                          'الأصناف (${sale.items.length})',
                          style: text.titleSmall,
                        ),
                        for (final line in sale.items)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      line.productName,
                                      style: text.bodyMedium,
                                    ),
                                    Text(
                                      '${Money.qty(line.quantityMilli)} '
                                      '${line.unitName} × '
                                      '${Money.amount(line.unitPrice)}',
                                      style: text.bodySmall?.copyWith(
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: TashilSpacing.sm),
                              MoneyText(line.lineTotal, style: text.titleSmall),
                            ],
                          ),
                      ],
                    ),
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
                        _DetailMoneyRow(
                          label: 'الإجمالي الفرعي',
                          piastres: sale.subTotal,
                        ),
                        if (sale.discount > 0)
                          _DetailMoneyRow(
                            label: 'الخصم',
                            piastres: -sale.discount,
                          ),
                        if (sale.tax > 0)
                          _DetailMoneyRow(
                            label: sale.pricesIncludeVat
                                ? 'يشمل ضريبة ق.م'
                                : 'ضريبة ق.م',
                            piastres: sale.tax,
                          ),
                        const Divider(height: TashilSpacing.md),
                        _DetailMoneyRow(
                          label: 'الإجمالي',
                          piastres: sale.total,
                          emphasize: true,
                        ),
                        _DetailMoneyRow(
                          label: 'المدفوع',
                          piastres: sale.paidTotal,
                        ),
                        if (sale.changeDue > 0)
                          _DetailMoneyRow(
                            label: 'الباقي للعميل',
                            piastres: sale.changeDue,
                          ),
                        const Divider(height: TashilSpacing.md),
                        for (final p in sale.payments)
                          _DetailMoneyRow(
                            label: p.reference == null
                                ? p.method.labelAr
                                : '${p.method.labelAr} · ${p.reference}',
                            piastres: p.amount,
                          ),
                      ],
                    ),
                  ),
                ),
                if (returns.isNotEmpty)
                  Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(TashilSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: TashilSpacing.xs,
                        children: [
                          Text(
                            'عمليات الإلغاء والمرتجعات',
                            style: text.titleSmall,
                          ),
                          for (final ret in returns)
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${ret.kind.labelAr} · '
                                        '${Bidi.ltr(ret.returnNo)}',
                                        style: text.bodyMedium,
                                      ),
                                      Text(
                                        'السبب: ${ret.reason}',
                                        style: text.bodySmall?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                MoneyText(
                                  ret.total,
                                  style: text.titleSmall?.copyWith(
                                    color: scheme.error,
                                  ),
                                ),
                                IconButton(
                                  key: Key('sale_return_reprint_${ret.id}'),
                                  tooltip: 'طباعة إيصال المرتجع',
                                  onPressed: () =>
                                      unawaited(_reprintReturnReceipt(ret)),
                                  icon: const Icon(
                                    Icons.print_outlined,
                                    size: 18,
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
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
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: TashilSpacing.sm,
              children: [
                Row(
                  spacing: TashilSpacing.sm,
                  children: [
                    Expanded(
                      child: FilledButton.tonalIcon(
                        key: const Key('sale_detail_reprint_button'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(
                            TashilSizes.posButtonHeight,
                          ),
                        ),
                        onPressed: _isVoiding ? null : _reprintCopy,
                        icon: const Icon(Icons.print_outlined),
                        label: const Text(
                          'إعادة طباعة',
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    if (canAttemptPartialReturn)
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const Key('sale_detail_return_button'),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(
                              TashilSizes.posButtonHeight,
                            ),
                          ),
                          onPressed: _isVoiding ? null : _openPartialReturn,
                          icon: const Icon(Icons.assignment_return_outlined),
                          label: const Text(
                            'مرتجع جزئي',
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                  ],
                ),
                if (canAttemptVoid)
                  OutlinedButton.icon(
                    key: const Key('sale_detail_void_button'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: scheme.error,
                      side: BorderSide(color: scheme.error),
                      minimumSize: const Size.fromHeight(
                        TashilSizes.posButtonHeight,
                      ),
                    ),
                    onPressed: _isVoiding ? null : _handleVoidSale,
                    icon: _isVoiding
                        ? const LoadingIndicator(size: 24)
                        : Icon(
                            canCancel
                                ? Icons.cancel_outlined
                                : Icons.lock_outline,
                          ),
                    label: const Text(
                      'إلغاء فاتورة',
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
    );
  }
}

class _SaleVoidFormResult {
  const new({required this.reason, required this.restock});

  final String reason;
  final bool restock;
}

class _SaleVoidDialog extends StatefulWidget {
  const new({required this.invoiceNo});

  final String invoiceNo;

  @override
  State<_SaleVoidDialog> createState() => _SaleVoidDialogState();
}

class _SaleVoidDialogState extends State<_SaleVoidDialog> {
  static const List<String> _quickReasons = <String>[
    'خطأ إدخال',
    'تراجع العميل',
    'فاتورة مكررة',
  ];

  final TextEditingController _reasonController = TextEditingController();
  bool _restock = true;
  String? _errorText;

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  void _confirm() {
    final clean = _reasonController.text.trim();
    if (clean.isEmpty) {
      setState(() => _errorText = 'سبب إلغاء الفاتورة مطلوب.');
      return;
    }
    Navigator.of(context)
        .pop(_SaleVoidFormResult(reason: clean, restock: _restock));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return AlertDialog(
      key: const Key('sale_void_dialog'),
      title: const Text('إلغاء فاتورة'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: TashilSpacing.sm,
          children: [
            Text(
              'سيتم تسجيل مستند إلغاء رسمي للفاتورة '
              '${Bidi.ltr(widget.invoiceNo)} دون حذف الفاتورة الأصلية.',
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
            Wrap(
              spacing: TashilSpacing.xs,
              runSpacing: TashilSpacing.xs,
              children: [
                for (final quick in _quickReasons)
                  ActionChip(
                    label: Text(quick),
                    onPressed: () {
                      _reasonController.text = quick;
                      setState(() => _errorText = null);
                    },
                  ),
              ],
            ),
            TashilTextField(
              key: const Key('sale_void_reason_field'),
              label: 'سبب الإلغاء',
              isRequired: true,
              controller: _reasonController,
              errorText: _errorText,
              onChanged: (_) {
                if (_errorText != null) {
                  setState(() => _errorText = null);
                }
              },
            ),
            SwitchListTile.adaptive(
              key: const Key('sale_void_restock_switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('إرجاع الكميات للمخزون'),
              value: _restock,
              onChanged: (value) => setState(() => _restock = value),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('sale_void_cancel_button'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(
            'تراجع',
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        FilledButton(
          key: const Key('sale_void_confirm_button'),
          style: FilledButton.styleFrom(
            backgroundColor: scheme.error,
            foregroundColor: scheme.onError,
          ),
          onPressed: _confirm,
          child: const Text(
            'تأكيد الإلغاء',
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

class _SaleStatusBadge extends StatelessWidget {
  const new({required this.isVoided});

  final bool isVoided;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sem = TashilSemanticColors.of(context);
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: TashilSpacing.sm,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: isVoided ? scheme.errorContainer : sem.successContainer,
        borderRadius: BorderRadius.circular(TashilRadius.small),
      ),
      child: Text(
        isVoided ? 'ملغاة' : 'مكتملة',
        style: text.labelSmall?.copyWith(
          color: isVoided ? scheme.onErrorContainer : sem.onSuccessContainer,
        ),
      ),
    );
  }
}

class _DetailMoneyRow extends StatelessWidget {
  const new({
    required this.label,
    required this.piastres,
    this.emphasize = false,
  });

  final String label;
  final int piastres;
  final bool emphasize;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: emphasize ? text.titleSmall : text.bodyMedium,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: TashilSpacing.sm),
        MoneyText(
          piastres,
          style: emphasize ? text.titleMedium : text.bodyMedium,
        ),
      ],
    );
  }
}

String _summarizePayments(List<SalePaymentSnapshot> payments) {
  if (payments.isEmpty) return SalePaymentMethod.cash.labelAr;
  if (payments.length == 1) return payments.first.method.labelAr;
  return 'دفع مقسّم';
}

SyncState _parseSyncState(String raw) => switch (raw) {
  'synced' => SyncState.synced,
  'failed' || 'poison' => SyncState.failed,
  _ => SyncState.pending,
};
