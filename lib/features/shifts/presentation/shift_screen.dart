import 'dart:async';

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/role.dart' show formatCairoTimestamp;
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/core/design/widgets/snackbars.dart';
import 'package:tashil_erp/core/design/widgets/text_fields.dart';
import 'package:tashil_erp/features/pos/domain/payment_models.dart';
import 'package:tashil_erp/features/shifts/data/shift_z_report_printer_service.dart';
import 'package:tashil_erp/features/shifts/domain/shift_models.dart';
import 'package:tashil_erp/features/shifts/presentation/cash_movement_sheet.dart';
import 'package:tashil_erp/features/shifts/presentation/shift_provider.dart';
import 'package:tashil_erp/features/shifts/presentation/shift_z_report_screen.dart';

/// Cash-drawer & shifts hub screen (`TAS2-35`, SUNMI V3 360dp RTL + wide):
/// - Shows the active open shift (opening float, cash sales, cash refunds,
///   live expected drawer cash) with direct **قفل الوردية** action.
/// - When no shift is open, shows an empty state with **فتح وردية**.
/// - Lists recent shifts with opening/expected/counted cash & variance badges.
class ShiftScreen extends ConsumerWidget {
  const new({super.key});

  /// Opens the interactive shift-open bottom sheet and returns the newly
  /// committed [ShiftView] (or `null` if cancelled).
  static Future<ShiftView?> showOpenShiftSheet(BuildContext context) {
    return showModalBottomSheet<ShiftView>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const OpenShiftSheet(),
    );
  }

  /// Pushes the full-screen drawer-count & shift-close flow and returns the
  /// closed [ShiftView] (or `null` if cancelled).
  static Future<ShiftView?> showCloseShiftScreen(
    BuildContext context, {
    required ShiftView shift,
  }) {
    return Navigator.of(context).push<ShiftView>(
      MaterialPageRoute<ShiftView>(
        builder: (_) => CloseShiftScreen(shift: shift),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canOpenClose = ref.watch(canOpenCloseShiftProvider);
    final activeAsync = ref.watch(activeShiftProvider);
    final historyAsync = ref.watch(shiftsHistoryProvider);

    return Scaffold(
      key: const Key('shift_screen'),
      appBar: AppBar(title: const Text('الوردية والدرج')),
      body: SafeArea(
        child: !canOpenClose
            ? const Center(
                child: EmptyState(
                  icon: Icons.lock_outline,
                  title: 'لا تملك صلاحية إدارة الورديات.',
                ),
              )
            : activeAsync.when(
                loading: () => const Center(child: DelayedLoadingIndicator()),
                error: (_, _) => const Center(
                  child: EmptyState(
                    icon: Icons.error_outline,
                    title: 'تعذّر تحميل بيانات الوردية.',
                  ),
                ),
                data: (activeShift) {
                  final history = historyAsync.value ?? const <ShiftView>[];
                  final closedHistory = history
                      .where((s) => s.isClosed)
                      .toList(growable: false);

                  return ListView(
                    padding: const EdgeInsets.all(TashilSpacing.page),
                    children: [
                      if (activeShift != null)
                        _ActiveShiftCard(shift: activeShift)
                      else
                        _NoOpenShiftCard(
                          onOpenShift: () =>
                              unawaited(showOpenShiftSheet(context)),
                        ),
                      const SizedBox(height: TashilSpacing.lg),
                      _ShiftHistorySection(closedHistory: closedHistory),
                    ],
                  );
                },
              ),
      ),
    );
  }
}

enum _ShiftHistoryFilter {
  all('الكل'),
  shortage('بعجز'),
  overage('بزيادة'),
  exact('مطابقة');

  new(this.labelAr);
  final String labelAr;
}

class _ShiftHistorySection extends ConsumerStatefulWidget {
  const new({required this.closedHistory});

  final List<ShiftView> closedHistory;

  @override
  ConsumerState<_ShiftHistorySection> createState() =>
      _ShiftHistorySectionState();
}

class _ShiftHistorySectionState extends ConsumerState<_ShiftHistorySection> {
  _ShiftHistoryFilter _filter = _ShiftHistoryFilter.all;
  String? _reprintingShiftId;

  Future<void> _reprintFromHistory(ShiftView shift) async {
    if (_reprintingShiftId != null) return;
    setState(() => _reprintingShiftId = shift.id);
    final result = await ref
        .read(shiftZReportPrinterServiceProvider)
        .printZReport(shift, isCopy: true);
    if (!mounted) return;
    setState(() => _reprintingShiftId = null);
    if (result.isPrinted) {
      unawaited(HapticFeedback.mediumImpact());
      showTashilSnackBar(context, 'تمت طباعة نسخة تقرير Z بنجاح.');
    } else {
      showTashilSnackBar(
        context,
        result.errorMessageAr ?? 'تعذّرت طباعة تقرير Z.',
      );
    }
  }

  void _openZReportDetail(ShiftView shift) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => ShiftZReportScreen(shift: shift)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canViewAll = ref.watch(canViewAllShiftsHistoryProvider);
    final activeMemberId = ref.watch(
      memberSessionProvider.select((s) => s.activeMember?.id),
    );

    // Managers/owners/accountants see the full branch archive across all
    // cashiers (`TAS2-45` AC #3); cashiers only see their own closed shifts.
    final scoped = canViewAll || activeMemberId == null
        ? widget.closedHistory
        : widget.closedHistory
              .where((s) => s.openedBy == activeMemberId)
              .toList(growable: false);

    final filtered = scoped
        .where((s) {
          final diff = s.difference ?? 0;
          return switch (_filter) {
            _ShiftHistoryFilter.all => true,
            _ShiftHistoryFilter.shortage => diff < 0,
            _ShiftHistoryFilter.overage => diff > 0,
            _ShiftHistoryFilter.exact => diff == 0,
          };
        })
        .toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                canViewAll ? 'سجل الورديات السابقة' : 'الورديات السابقة',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            if (canViewAll && scoped.isNotEmpty)
              Text(
                '${filtered.length} وردية',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
        if (canViewAll && scoped.isNotEmpty) ...[
          const SizedBox(height: TashilSpacing.xs),
          Wrap(
            key: const Key('shift_history_filters'),
            spacing: TashilSpacing.xs,
            runSpacing: TashilSpacing.xs,
            children: [
              for (final f in _ShiftHistoryFilter.values)
                ChoiceChip(
                  key: Key('shift_filter_${f.name}'),
                  label: Text(f.labelAr),
                  selected: _filter == f,
                  onSelected: (_) => setState(() => _filter = f),
                ),
            ],
          ),
        ],
        const SizedBox(height: TashilSpacing.sm),
        if (filtered.isEmpty)
          const EmptyState(
            key: Key('shift_history_empty'),
            icon: Icons.history_outlined,
            title: 'لا توجد ورديات مغلقة بعد.',
          )
        else
          for (final past in filtered) ...[
            _ClosedShiftCard(
              shift: past,
              isPrinting: _reprintingShiftId == past.id,
              onTap: () => _openZReportDetail(past),
              onReprint: () => unawaited(_reprintFromHistory(past)),
            ),
            const SizedBox(height: TashilSpacing.sm),
          ],
      ],
    );
  }
}

class _NoOpenShiftCard extends StatelessWidget {
  const new({required this.onOpenShift});

  final VoidCallback onOpenShift;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Card(
      key: const Key('no_open_shift_card'),
      margin: EdgeInsets.zero,
      color: scheme.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.all(TashilSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: TashilSpacing.md,
          children: [
            Row(
              spacing: TashilSpacing.sm,
              children: [
                Icon(Icons.point_of_sale_outlined, color: scheme.primary),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('لا توجد وردية مفتوحة', style: text.titleMedium),
                      Text(
                        'افتح وردية وحدّد رصيد البداية في الدرج '
                        'للبدء في البيع.',
                        style: text.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            FilledButton.icon(
              key: const Key('open_shift_button'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(TashilSizes.posButtonHeight),
              ),
              onPressed: onOpenShift,
              icon: const Icon(Icons.play_arrow_outlined),
              label: const Text(
                'فتح وردية',
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActiveShiftCard extends ConsumerWidget {
  const new({required this.shift});

  final ShiftView shift;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final sem = TashilSemanticColors.of(context);
    final text = Theme.of(context).textTheme;
    final summaryAsync = ref.watch(shiftCashSummaryProvider(shift.id));
    final summary =
        summaryAsync.value ?? ShiftCashSummary(openingCash: shift.openingCash);
    final movements =
        ref.watch(cashMovementsForShiftProvider(shift.id)).value ??
        const <CashMovementView>[];
    final canCashOut = ref.watch(canCashOutShiftProvider);

    return Card(
      key: const Key('active_shift_card'),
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
                      Text('الوردية المفتوحة', style: text.titleMedium),
                      Text(
                        '${shift.cashierName} · '
                        '${formatCairoTimestamp(shift.openedAtMs)}',
                        style: text.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: TashilSpacing.sm,
                    vertical: TashilSpacing.xs,
                  ),
                  decoration: BoxDecoration(
                    color: sem.successContainer,
                    borderRadius: BorderRadius.circular(TashilRadius.full),
                  ),
                  child: Text(
                    ShiftStatus.open.labelAr,
                    style: text.labelSmall?.copyWith(
                      color: sem.onSuccessContainer,
                    ),
                  ),
                ),
              ],
            ),
            const Divider(height: TashilSpacing.sm),
            _ShiftMetricRow(
              label: 'الرصيد الافتتاحي',
              piastres: summary.openingCash,
            ),
            _ShiftMetricRow(
              label: 'مبيعات نقدية (${summary.salesCount} فاتورة)',
              piastres: summary.cashSalesNet,
            ),
            if (summary.cashRefunds > 0)
              _ShiftMetricRow(
                label: 'مرتجعات نقدية (${summary.returnsCount})',
                piastres: -summary.cashRefunds,
                isNegativeHighlight: true,
              ),
            if (summary.cashIn > 0)
              _ShiftMetricRow(label: 'إيداعات الدرج', piastres: summary.cashIn),
            if (summary.cashOut > 0)
              _ShiftMetricRow(
                label: 'مسحوبات الدرج',
                piastres: -summary.cashOut,
                isNegativeHighlight: true,
              ),
            if (summary.cashVoucherReceipts > 0)
              _ShiftMetricRow(
                label: 'تحصيل عملاء نقدي (${summary.voucherReceiptsCount})',
                piastres: summary.cashVoucherReceipts,
              ),
            if (summary.cashVoucherPayments > 0)
              _ShiftMetricRow(
                label: 'سداد موردين نقدي (${summary.voucherPaymentsCount})',
                piastres: -summary.cashVoucherPayments,
                isNegativeHighlight: true,
              ),
            if (summary.cashExpenses > 0)
              _ShiftMetricRow(
                label: 'مصروفات الدرج',
                piastres: -summary.cashExpenses,
                isNegativeHighlight: true,
              ),
            if (summary.cardSales > 0)
              _ShiftMetricRow(
                label: 'مبيعات بطاقة (خارج الدرج)',
                piastres: summary.cardSales,
              ),
            if (summary.walletSales > 0)
              _ShiftMetricRow(
                label: 'مبيعات محفظة (خارج الدرج)',
                piastres: summary.walletSales,
              ),
            const Divider(height: TashilSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: Text('المتوقع في الدرج', style: text.titleSmall),
                ),
                MoneyText(
                  summary.expectedCash,
                  key: const Key('active_shift_expected_cash'),
                  style: text.titleLarge?.copyWith(color: scheme.primary),
                ),
              ],
            ),
            const SizedBox(height: TashilSpacing.xs),
            Row(
              spacing: TashilSpacing.sm,
              children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    key: const Key('shift_cash_in_button'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(
                        TashilSizes.posButtonHeight,
                      ),
                    ),
                    onPressed: () => unawaited(
                      CashMovementSheet.show(
                        context,
                        shift: shift,
                        type: CashMovementType.cashIn,
                      ),
                    ),
                    icon: const Icon(Icons.arrow_downward_outlined),
                    label: const Text(
                      'إيداع',
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('shift_cash_out_button'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(
                        TashilSizes.posButtonHeight,
                      ),
                    ),
                    onPressed: () => unawaited(
                      CashMovementSheet.show(
                        context,
                        shift: shift,
                        type: CashMovementType.cashOut,
                      ),
                    ),
                    icon: Icon(
                      canCashOut
                          ? Icons.arrow_upward_outlined
                          : Icons.lock_outline,
                    ),
                    label: const Text(
                      'سحب',
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
            FilledButton.icon(
              key: const Key('close_shift_button'),
              style: FilledButton.styleFrom(
                backgroundColor: scheme.error,
                foregroundColor: scheme.onError,
                minimumSize: const Size.fromHeight(TashilSizes.posButtonHeight),
              ),
              onPressed: () => unawaited(
                ShiftScreen.showCloseShiftScreen(context, shift: shift),
              ),
              icon: const Icon(Icons.lock_clock_outlined),
              label: const Text(
                'قفل الوردية',
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (movements.isNotEmpty) ...[
              const Divider(height: TashilSpacing.sm),
              Text('حركات الدرج (${movements.length})', style: text.labelLarge),
              for (final m in movements)
                Row(
                  key: Key('cash_movement_row_${m.id}'),
                  children: [
                    Icon(
                      m.type == CashMovementType.cashOut
                          ? Icons.arrow_upward_outlined
                          : Icons.arrow_downward_outlined,
                      size: 16,
                      color: m.type == CashMovementType.cashOut
                          ? scheme.error
                          : scheme.primary,
                    ),
                    const SizedBox(width: TashilSpacing.xs),
                    Expanded(
                      child: Text(
                        '${m.type.labelAr} · ${m.reason}',
                        style: text.bodySmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    MoneyText(
                      m.type == CashMovementType.cashOut ? -m.amount : m.amount,
                      style: text.labelLarge?.copyWith(
                        color: m.type == CashMovementType.cashOut
                            ? scheme.error
                            : scheme.primary,
                      ),
                    ),
                  ],
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ClosedShiftCard extends StatelessWidget {
  const new({
    required this.shift,
    required this.onTap,
    required this.onReprint,
    this.isPrinting = false,
  });

  final ShiftView shift;
  final VoidCallback onTap;
  final VoidCallback onReprint;
  final bool isPrinting;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final diff = shift.difference ?? 0;

    return Card(
      key: Key('closed_shift_card_${shift.id}'),
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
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
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(shift.cashierName, style: text.titleSmall),
                        Text(
                          '${formatCairoTimestamp(shift.openedAtMs)} — '
                          '${formatCairoTimestamp(shift.closedAtMs!)}',
                          style: text.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _DifferenceBadge(differencePiastres: diff),
                ],
              ),
              _ShiftMetricRow(
                label: 'الرصيد الافتتاحي',
                piastres: shift.openingCash,
              ),
              _ShiftMetricRow(
                label: 'المتوقع في الدرج',
                piastres: shift.expectedCash ?? 0,
              ),
              _ShiftMetricRow(
                label: 'الفعلي بالعد',
                piastres: shift.countedCash ?? 0,
              ),
              Row(
                children: [
                  TextButton.icon(
                    key: Key('reprint_shift_z_${shift.id}'),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: TashilSpacing.xs,
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: isPrinting ? null : onReprint,
                    icon: isPrinting
                        ? const LoadingIndicator(size: 24)
                        : const Icon(Icons.print_outlined, size: 18),
                    label: const Text(
                      'طباعة Z',
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: TashilSpacing.xs),
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: SyncStatusLabel(
                          _parseSyncState(shift.effectiveSyncStatus),
                        ),
                      ),
                    ),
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

/// Bottom sheet to open a new shift with an opening cash float (`TAS2-35`).
class OpenShiftSheet extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<OpenShiftSheet> createState() => _OpenShiftSheetState();
}

class _OpenShiftSheetState extends ConsumerState<OpenShiftSheet> {
  final TextEditingController _notesController = TextEditingController();
  String _rawInput = '';
  bool _isSubmitting = false;
  String? _errorAr;

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  int get _openingCashPiastres => PosPaymentKeypadBuffer.toPiastres(_rawInput);

  void _setAmountPiastres(int piastres) {
    if (_isSubmitting) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _errorAr = null;
      _rawInput = PosPaymentKeypadBuffer.fromPiastres(piastres);
    });
  }

  void _onKeypad(KeypadKey key) {
    if (_isSubmitting) return;
    setState(() {
      _errorAr = null;
      _rawInput = PosPaymentKeypadBuffer.applyKey(_rawInput, key);
    });
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    final identity = ref.read(deviceActivationProvider).identity;
    final member = ref.read(memberSessionProvider).activeMember;
    if (identity == null || member == null) {
      setState(() {
        _errorAr = 'يرجى التأكد من تفعيل الجهاز وتسجيل الدخول أولاً.';
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorAr = null;
    });

    try {
      final opened = await ref
          .read(shiftServiceProvider)
          .openShift(
            branchId: identity.branchId,
            deviceId: identity.deviceId,
            createdBy: member.id,
            openingCash: _openingCashPiastres,
            notes: _notesController.text,
          );
      if (!mounted) return;
      unawaited(HapticFeedback.mediumImpact());
      Navigator.of(context).pop<ShiftView>(opened);
    } on ShiftException catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _errorAr = e.messageAr;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _errorAr = 'تعذّر فتح الوردية. حاول مرة أخرى.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          TashilSpacing.page,
          0,
          TashilSpacing.page,
          TashilSpacing.page + bottomInset,
        ),
        child: SingleChildScrollView(
          child: Column(
            key: const Key('open_shift_sheet'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: TashilSpacing.md,
            children: [
              Text('فتح وردية جديدة', style: text.titleLarge),
              Container(
                padding: const EdgeInsets.all(TashilSpacing.md),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(TashilRadius.medium),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: TashilSpacing.xs,
                  children: [
                    Text(
                      'رصيد بداية الدرج (العهدة الافتتاحية)',
                      style: text.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    MoneyText(
                      _openingCashPiastres,
                      key: const Key('open_shift_amount_display'),
                      style: text.headlineMedium?.copyWith(
                        color: scheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
              Wrap(
                spacing: TashilSpacing.xs,
                runSpacing: TashilSpacing.xs,
                children: [
                  for (final preset in const <int>[0, 20000, 50000, 100000])
                    ActionChip(
                      key: Key('open_shift_preset_$preset'),
                      label: Text('${preset ~/ 100} ج.م'),
                      onPressed: _isSubmitting
                          ? null
                          : () => _setAmountPiastres(preset),
                    ),
                ],
              ),
              NumericKeypad(
                key: const Key('open_shift_keypad'),
                onKey: _onKeypad,
              ),
              TashilTextField(
                key: const Key('open_shift_notes_field'),
                label: 'ملاحظات (اختياري)',
                controller: _notesController,
                enabled: !_isSubmitting,
              ),
              if (_errorAr != null)
                Container(
                  key: const Key('open_shift_error_banner'),
                  padding: const EdgeInsets.all(TashilSpacing.sm),
                  decoration: BoxDecoration(
                    color: scheme.errorContainer,
                    borderRadius: BorderRadius.circular(TashilRadius.medium),
                  ),
                  child: Text(
                    _errorAr!,
                    style: text.bodyMedium?.copyWith(
                      color: scheme.onErrorContainer,
                    ),
                  ),
                ),
              FilledButton.icon(
                key: const Key('open_shift_confirm_button'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(
                    TashilSizes.posButtonHeight,
                  ),
                ),
                onPressed: _isSubmitting ? null : _submit,
                icon: _isSubmitting
                    ? const LoadingIndicator(size: 24)
                    : const Icon(Icons.check_outlined),
                label: const Text(
                  'تأكيد الفتح',
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Full-screen cash-drawer count & shift close workflow (`TAS2-35` AC #3):
/// - Displays expected cash breakdown (opening + cash sales - cash refunds).
/// - Supports direct numeric entry OR optional Egyptian banknote denomination
///   counting (`200`, `100`, `50`, `20`, `10`, `5`, `1` EGP).
/// - Computes live variance (`countedCash - expectedCash`: عجز / زيادة / مطابق)
///   and commits an immutable `shiftCloses/{shiftId}` document offline or online.
class CloseShiftScreen extends ConsumerStatefulWidget {
  const new({super.key, required this.shift, this.initialSummary});

  final ShiftView shift;

  /// Optional pre-loaded summary (used in goldens to avoid async hydration).
  final ShiftCashSummary? initialSummary;

  @override
  ConsumerState<CloseShiftScreen> createState() => _CloseShiftScreenState();
}

class _CloseShiftScreenState extends ConsumerState<CloseShiftScreen> {
  final TextEditingController _notesController = TextEditingController();
  final Map<int, int> _denomCounts = <int, int>{
    for (final d in kEgyptianBanknotesPiastres) d: 0,
  };

  bool _useDenominations = false;
  String _directRawInput = '';
  bool _isSubmitting = false;
  String? _errorAr;
  ShiftView? _closedShift;

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  int get _countedCashPiastres => _useDenominations
      ? computeDenominationTotalPiastres(_denomCounts)
      : PosPaymentKeypadBuffer.toPiastres(_directRawInput);

  void _onDirectKeypad(KeypadKey key) {
    if (_isSubmitting) return;
    setState(() {
      _errorAr = null;
      _directRawInput = PosPaymentKeypadBuffer.applyKey(_directRawInput, key);
    });
  }

  void _stepDenom(int denomPiastres, int delta) {
    if (_isSubmitting) return;
    final current = _denomCounts[denomPiastres] ?? 0;
    final next = current + delta;
    if (next < 0) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _errorAr = null;
      _denomCounts[denomPiastres] = next;
    });
  }

  Future<void> _submitClose(ShiftCashSummary summary) async {
    if (_isSubmitting || _closedShift != null) return;
    final identity = ref.read(deviceActivationProvider).identity;
    final member = ref.read(memberSessionProvider).activeMember;
    if (identity == null || member == null) {
      setState(() {
        _errorAr = 'يرجى التأكد من تفعيل الجهاز وتسجيل الدخول أولاً.';
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorAr = null;
    });

    try {
      final closed = await ref
          .read(shiftServiceProvider)
          .closeShift(
            shiftId: widget.shift.id,
            branchId: identity.branchId,
            deviceId: identity.deviceId,
            createdBy: member.id,
            countedCash: _countedCashPiastres,
            denominations: _useDenominations ? _denomCounts : null,
            notes: _notesController.text,
          );
      if (!mounted) return;
      unawaited(HapticFeedback.mediumImpact());
      setState(() {
        _isSubmitting = false;
        _closedShift = closed;
      });
    } on ShiftException catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _errorAr = e.messageAr;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _errorAr = 'تعذّر إغلاق الوردية. حاول مرة أخرى.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final closed = _closedShift;
    if (closed != null) {
      return Scaffold(
        key: const Key('close_shift_completed_screen'),
        appBar: AppBar(
          title: const Text('تم قفل الوردية'),
          automaticallyImplyLeading: false,
        ),
        body: ShiftClosedSummaryView(
          shift: closed,
          onDone: () => Navigator.of(context).pop<ShiftView>(closed),
        ),
      );
    }

    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final summaryAsync = widget.initialSummary != null
        ? AsyncData<ShiftCashSummary>(widget.initialSummary!)
        : ref.watch(shiftCashSummaryProvider(widget.shift.id));

    return PopScope(
      canPop: !_isSubmitting,
      child: Scaffold(
        key: const Key('close_shift_screen'),
        appBar: AppBar(title: const Text('جرد الدرج وقفل الوردية')),
        body: SafeArea(
          child: summaryAsync.when(
            loading: () => const Center(child: DelayedLoadingIndicator()),
            error: (_, _) => const Center(
              child: EmptyState(
                icon: Icons.error_outline,
                title: 'تعذّر حساب ملخص الدرج.',
              ),
            ),
            data: (summary) {
              final counted = _countedCashPiastres;
              final difference = counted - summary.expectedCash;

              return Column(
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
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                spacing: TashilSpacing.xs,
                                children: [
                                  Text(
                                    'ملخص الدرج المتوقع',
                                    style: text.titleSmall,
                                  ),
                                  _ShiftMetricRow(
                                    label: 'الرصيد الافتتاحي',
                                    piastres: summary.openingCash,
                                  ),
                                  _ShiftMetricRow(
                                    label:
                                        'مبيعات نقدية (${summary.salesCount})',
                                    piastres: summary.cashSalesNet,
                                  ),
                                  if (summary.cashRefunds > 0)
                                    _ShiftMetricRow(
                                      label:
                                          'مرتجعات نقدية '
                                          '(${summary.returnsCount})',
                                      piastres: -summary.cashRefunds,
                                      isNegativeHighlight: true,
                                    ),
                                  if (summary.cashIn > 0)
                                    _ShiftMetricRow(
                                      label: 'إيداعات الدرج',
                                      piastres: summary.cashIn,
                                    ),
                                  if (summary.cashOut > 0)
                                    _ShiftMetricRow(
                                      label: 'مسحوبات الدرج',
                                      piastres: -summary.cashOut,
                                      isNegativeHighlight: true,
                                    ),
                                  if (summary.cashVoucherReceipts > 0)
                                    _ShiftMetricRow(
                                      label:
                                          'تحصيل عملاء نقدي '
                                          '(${summary.voucherReceiptsCount})',
                                      piastres: summary.cashVoucherReceipts,
                                    ),
                                  if (summary.cashVoucherPayments > 0)
                                    _ShiftMetricRow(
                                      label:
                                          'سداد موردين نقدي '
                                          '(${summary.voucherPaymentsCount})',
                                      piastres: -summary.cashVoucherPayments,
                                      isNegativeHighlight: true,
                                    ),
                                  if (summary.cashExpenses > 0)
                                    _ShiftMetricRow(
                                      label: 'مصروفات الدرج',
                                      piastres: -summary.cashExpenses,
                                      isNegativeHighlight: true,
                                    ),
                                  const Divider(height: TashilSpacing.sm),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          'المتوقع في الدرج',
                                          style: text.titleSmall,
                                        ),
                                      ),
                                      MoneyText(
                                        summary.expectedCash,
                                        key: const Key(
                                          'close_shift_expected_cash',
                                        ),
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
                          SwitchListTile.adaptive(
                            key: const Key('close_shift_denom_toggle'),
                            contentPadding: EdgeInsets.zero,
                            title: const Text('العد بالفئات النقدية (اختياري)'),
                            value: _useDenominations,
                            onChanged: _isSubmitting
                                ? null
                                : (v) => setState(() {
                                    _errorAr = null;
                                    _useDenominations = v;
                                  }),
                          ),
                          if (_useDenominations)
                            Card(
                              key: const Key('close_shift_denoms_card'),
                              margin: EdgeInsets.zero,
                              child: Padding(
                                padding: const EdgeInsets.all(TashilSpacing.md),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  spacing: TashilSpacing.xs,
                                  children: [
                                    for (final d in kEgyptianBanknotesPiastres)
                                      _DenominationRow(
                                        denominationPiastres: d,
                                        count: _denomCounts[d] ?? 0,
                                        enabled: !_isSubmitting,
                                        onIncrement: () => _stepDenom(d, 1),
                                        onDecrement: () => _stepDenom(d, -1),
                                      ),
                                  ],
                                ),
                              ),
                            )
                          else ...[
                            Container(
                              padding: const EdgeInsets.all(TashilSpacing.md),
                              decoration: BoxDecoration(
                                color: scheme.surfaceContainerHigh,
                                borderRadius: BorderRadius.circular(
                                  TashilRadius.medium,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                spacing: TashilSpacing.xs,
                                children: [
                                  Text(
                                    'النقدية الفعلية في الدرج',
                                    style: text.labelMedium?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                  MoneyText(
                                    counted,
                                    key: const Key('close_shift_counted_cash'),
                                    style: text.headlineMedium?.copyWith(
                                      color: scheme.onSurface,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            NumericKeypad(
                              key: const Key('close_shift_keypad'),
                              onKey: _onDirectKeypad,
                            ),
                          ],
                          _VarianceBanner(
                            key: const Key('close_shift_variance_banner'),
                            expectedPiastres: summary.expectedCash,
                            countedPiastres: counted,
                            differencePiastres: difference,
                          ),
                          TashilTextField(
                            key: const Key('close_shift_notes_field'),
                            label: 'ملاحظات القفل (اختياري)',
                            controller: _notesController,
                            enabled: !_isSubmitting,
                          ),
                          if (_errorAr != null)
                            Container(
                              key: const Key('close_shift_error_banner'),
                              padding: const EdgeInsets.all(TashilSpacing.sm),
                              decoration: BoxDecoration(
                                color: scheme.errorContainer,
                                borderRadius: BorderRadius.circular(
                                  TashilRadius.medium,
                                ),
                              ),
                              child: Text(
                                _errorAr!,
                                style: text.bodyMedium?.copyWith(
                                  color: scheme.onErrorContainer,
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
                      child: FilledButton.icon(
                        key: const Key('close_shift_confirm_button'),
                        style: FilledButton.styleFrom(
                          backgroundColor: scheme.error,
                          foregroundColor: scheme.onError,
                          minimumSize: const Size.fromHeight(
                            TashilSizes.posButtonHeight,
                          ),
                        ),
                        onPressed: _isSubmitting
                            ? null
                            : () => _submitClose(summary),
                        icon: _isSubmitting
                            ? const LoadingIndicator(size: 24)
                            : const Icon(Icons.lock_outline),
                        label: const Text(
                          'تأكيد القفل',
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Post-close summary view that commits first, then automatically prints the
/// 58mm Z-Report (`TAS2-45` AC #1 & #2, `AGENTS.md` Rule #10) and allows clean
/// reprinting without ever losing or duplicating the shift close.
class ShiftClosedSummaryView extends ConsumerStatefulWidget {
  const new({
    super.key,
    required this.shift,
    required this.onDone,
    this.autoPrint = true,
  });

  final ShiftView shift;
  final VoidCallback onDone;
  final bool autoPrint;

  @override
  ConsumerState<ShiftClosedSummaryView> createState() =>
      _ShiftClosedSummaryViewState();
}

class _ShiftClosedSummaryViewState
    extends ConsumerState<ShiftClosedSummaryView> {
  bool _isPrinting = false;
  bool _hasPrintedOnce = false;
  int _printAttempts = 0;
  ShiftZReportPrintResult? _lastPrintResult;

  @override
  void initState() {
    super.initState();
    if (widget.autoPrint) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(_printZReport(isCopy: false));
      });
    }
  }

  Future<void> _printZReport({required bool isCopy}) async {
    if (_isPrinting) return;
    setState(() {
      _isPrinting = true;
      _printAttempts++;
    });

    final result = await ref
        .read(shiftZReportPrinterServiceProvider)
        .printZReport(
          widget.shift,
          isCopy: isCopy,
          attemptCount: _printAttempts,
          prebuiltReport: _lastPrintResult?.report,
        );
    if (!mounted) return;
    setState(() {
      _isPrinting = false;
      _lastPrintResult = result;
      if (result.isPrinted || result.bitmapSent) {
        _hasPrintedOnce = true;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sem = TashilSemanticColors.of(context);
    final text = Theme.of(context).textTheme;
    final shift = widget.shift;
    final expected = shift.expectedCash ?? 0;
    final counted = shift.countedCash ?? 0;
    final diff = shift.difference ?? (counted - expected);
    final report = _lastPrintResult?.report;
    final printRes = _lastPrintResult;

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
                              Icons.lock_clock_outlined,
                              size: 32,
                              color: sem.onSuccessContainer,
                            ),
                          ),
                          Text('تم قفل الوردية بنجاح', style: text.titleLarge),
                          Text(
                            shift.cashierName,
                            style: text.bodyMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_isPrinting)
                    Container(
                      key: const Key('close_shift_printing_banner'),
                      padding: const EdgeInsets.all(TashilSpacing.sm),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(
                          TashilRadius.medium,
                        ),
                      ),
                      child: Row(
                        spacing: TashilSpacing.sm,
                        children: [
                          const LoadingIndicator(size: 24),
                          Expanded(
                            child: Text(
                              'جاري طباعة تقرير Z...',
                              style: text.bodyMedium,
                            ),
                          ),
                        ],
                      ),
                    )
                  else if (printRes != null && printRes.isPrinted)
                    Container(
                      key: const Key('close_shift_printed_banner'),
                      padding: const EdgeInsets.all(TashilSpacing.sm),
                      decoration: BoxDecoration(
                        color: sem.successContainer,
                        borderRadius: BorderRadius.circular(
                          TashilRadius.medium,
                        ),
                      ),
                      child: Row(
                        spacing: TashilSpacing.sm,
                        children: [
                          Icon(
                            Icons.print_outlined,
                            color: sem.onSuccessContainer,
                          ),
                          Expanded(
                            child: Text(
                              printRes.isCopy
                                  ? 'تمت طباعة نسخة تقرير Z.'
                                  : 'تمت طباعة تقرير Z بنجاح.',
                              style: text.bodyMedium?.copyWith(
                                color: sem.onSuccessContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  else if (printRes != null && printRes.isFailed)
                    Container(
                      key: const Key('close_shift_print_error_banner'),
                      padding: const EdgeInsets.all(TashilSpacing.sm),
                      decoration: BoxDecoration(
                        color: scheme.errorContainer,
                        borderRadius: BorderRadius.circular(
                          TashilRadius.medium,
                        ),
                      ),
                      child: Row(
                        spacing: TashilSpacing.sm,
                        children: [
                          Icon(
                            Icons.print_disabled_outlined,
                            color: scheme.onErrorContainer,
                          ),
                          Expanded(
                            child: Text(
                              printRes.errorMessageAr ??
                                  'تعذّرت طباعة تقرير Z. قفل الوردية محفوظ.',
                              style: text.bodySmall?.copyWith(
                                color: scheme.onErrorContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (report != null)
                    ShiftZReportBreakdownCards(report: report)
                  else ...[
                    _VarianceBanner(
                      expectedPiastres: expected,
                      countedPiastres: counted,
                      differencePiastres: diff,
                    ),
                    Card(
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.all(TashilSpacing.md),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: TashilSpacing.xs,
                          children: [
                            _ShiftMetricRow(
                              label: 'الرصيد الافتتاحي',
                              piastres: shift.openingCash,
                            ),
                            _ShiftMetricRow(
                              label: 'مبيعات نقدية',
                              piastres: shift.cashSalesNet,
                            ),
                            if (shift.cashRefunds > 0)
                              _ShiftMetricRow(
                                label: 'مرتجعات نقدية',
                                piastres: -shift.cashRefunds,
                                isNegativeHighlight: true,
                              ),
                            if (shift.cashIn > 0)
                              _ShiftMetricRow(
                                label: 'إيداعات الدرج',
                                piastres: shift.cashIn,
                              ),
                            if (shift.cashOut > 0)
                              _ShiftMetricRow(
                                label: 'مسحوبات الدرج',
                                piastres: -shift.cashOut,
                                isNegativeHighlight: true,
                              ),
                            const Divider(height: TashilSpacing.sm),
                            _ShiftMetricRow(
                              label: 'المتوقع في الدرج',
                              piastres: expected,
                            ),
                            _ShiftMetricRow(
                              label: 'الفعلي بالعد',
                              piastres: counted,
                            ),
                          ],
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
              child: Row(
                spacing: TashilSpacing.sm,
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('close_shift_reprint_z_button'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(
                          TashilSizes.posButtonHeight,
                        ),
                      ),
                      onPressed: _isPrinting
                          ? null
                          : () => unawaited(
                              _printZReport(isCopy: _hasPrintedOnce),
                            ),
                      icon: _isPrinting
                          ? const LoadingIndicator(size: 24)
                          : const Icon(Icons.print_outlined),
                      label: Text(
                        _hasPrintedOnce ? 'إعادة الطباعة' : 'طباعة Z',
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  Expanded(
                    child: FilledButton(
                      key: const Key('close_shift_done_button'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(
                          TashilSizes.posButtonHeight,
                        ),
                      ),
                      onPressed: widget.onDone,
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

class _DenominationRow extends StatelessWidget {
  const new({
    required this.denominationPiastres,
    required this.count,
    required this.enabled,
    required this.onIncrement,
    required this.onDecrement,
  });

  final int denominationPiastres;
  final int count;
  final bool enabled;
  final VoidCallback onIncrement;
  final VoidCallback onDecrement;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final egp = denominationPiastres ~/ 100;
    final subtotal = denominationPiastres * count;

    return Row(
      children: [
        SizedBox(width: 56, child: Text('$egp ج.م', style: text.titleSmall)),
        Container(
          decoration: BoxDecoration(
            border: Border.all(color: scheme.outlineVariant),
            borderRadius: BorderRadius.circular(TashilRadius.full),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                key: Key('denom_inc_$denominationPiastres'),
                tooltip: 'زيادة',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                onPressed: enabled ? onIncrement : null,
                icon: const Icon(Icons.add, size: 18),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 28),
                child: Text(
                  '$count',
                  key: Key('denom_count_$denominationPiastres'),
                  textAlign: TextAlign.center,
                  style: text.titleSmall,
                ),
              ),
              IconButton(
                key: Key('denom_dec_$denominationPiastres'),
                tooltip: 'تقليل',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                onPressed: enabled && count > 0 ? onDecrement : null,
                icon: const Icon(Icons.remove, size: 18),
              ),
            ],
          ),
        ),
        const SizedBox(width: TashilSpacing.xs),
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: MoneyText(
                subtotal,
                style: text.bodyMedium?.copyWith(
                  color: count > 0 ? scheme.onSurface : scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _VarianceBanner extends StatelessWidget {
  const new({
    super.key,
    required this.expectedPiastres,
    required this.countedPiastres,
    required this.differencePiastres,
  });

  final int expectedPiastres;
  final int countedPiastres;
  final int differencePiastres;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sem = TashilSemanticColors.of(context);
    final text = Theme.of(context).textTheme;

    final Color bg;
    final Color fg;
    final String label;
    if (differencePiastres == 0) {
      bg = sem.successContainer;
      fg = sem.onSuccessContainer;
      label = 'الدرج مطابق تماماً';
    } else if (differencePiastres < 0) {
      bg = scheme.errorContainer;
      fg = scheme.onErrorContainer;
      label = 'عجز في الدرج';
    } else {
      bg = sem.warningContainer;
      fg = sem.onWarningContainer;
      label = 'زيادة في الدرج';
    }

    return Container(
      padding: const EdgeInsets.all(TashilSpacing.md),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(TashilRadius.medium),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: text.titleSmall?.copyWith(color: fg)),
                Text(
                  'الفعلي ${Money.amount(countedPiastres)} · '
                  'المتوقع ${Money.amount(expectedPiastres)}',
                  style: text.labelSmall?.copyWith(color: fg),
                ),
              ],
            ),
          ),
          MoneyText(
            differencePiastres,
            key: const Key('shift_variance_amount'),
            style: text.titleLarge?.copyWith(color: fg),
          ),
        ],
      ),
    );
  }
}

class _DifferenceBadge extends StatelessWidget {
  const new({required this.differencePiastres});

  final int differencePiastres;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sem = TashilSemanticColors.of(context);
    final text = Theme.of(context).textTheme;

    final Color bg;
    final Color fg;
    final String label;
    if (differencePiastres == 0) {
      bg = sem.successContainer;
      fg = sem.onSuccessContainer;
      label = 'مطابق';
    } else if (differencePiastres < 0) {
      bg = scheme.errorContainer;
      fg = scheme.onErrorContainer;
      label = 'عجز ${Money.amount(differencePiastres.abs())}';
    } else {
      bg = sem.warningContainer;
      fg = sem.onWarningContainer;
      label = 'زيادة ${Money.amount(differencePiastres)}';
    }

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: TashilSpacing.sm,
        vertical: TashilSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(TashilRadius.full),
      ),
      child: Text(label, style: text.labelSmall?.copyWith(color: fg)),
    );
  }
}

class _ShiftMetricRow extends StatelessWidget {
  const new({
    required this.label,
    required this.piastres,
    this.isNegativeHighlight = false,
  });

  final String label;
  final int piastres;
  final bool isNegativeHighlight;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: TashilSpacing.sm),
        MoneyText(
          piastres,
          style: text.bodyMedium?.copyWith(
            color: isNegativeHighlight ? scheme.error : scheme.onSurface,
          ),
        ),
      ],
    );
  }
}

SyncState _parseSyncState(String status) {
  switch (status) {
    case 'synced':
      return SyncState.synced;
    case 'failed':
    case 'poison':
      return SyncState.failed;
    default:
      return SyncState.pending;
  }
}
