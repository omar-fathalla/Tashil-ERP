import 'dart:async';

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/role.dart' show formatCairoTimestamp;
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/core/design/widgets/snackbars.dart';
import 'package:tashil_erp/features/shifts/data/shift_z_report_printer_service.dart';
import 'package:tashil_erp/features/shifts/domain/shift_models.dart';
import 'package:tashil_erp/features/shifts/presentation/shift_provider.dart';

/// Full end-of-shift Z-Report detail & 58mm thermal reprint screen (`TAS2-45`).
///
/// Displays every metric required by `TAS2-45` AC #2 (sales by payment method,
/// returns, discounts, expenses, cash-in/cash-out movements, opening/expected/
/// counted cash, variance, and banknote denominations), plus a pixel-identical
/// 58mm thermal preview toggle and one-tap `طباعة نسخة` reprint action.
class ShiftZReportScreen extends ConsumerStatefulWidget {
  const new({super.key, required this.shift, this.initialReport});

  final ShiftView shift;

  /// Optional prebuilt report (used in goldens/tests for synchronous display).
  final ShiftZReportData? initialReport;

  @override
  ConsumerState<ShiftZReportScreen> createState() => _ShiftZReportScreenState();
}

class _ShiftZReportScreenState extends ConsumerState<ShiftZReportScreen> {
  bool _showThermalPreview = false;
  bool _isPrinting = false;
  int _printAttempts = 0;
  ShiftZReportPrintResult? _lastPrintResult;

  Future<void> _reprint(ShiftZReportData report) async {
    if (_isPrinting) return;
    setState(() {
      _isPrinting = true;
      _printAttempts++;
    });

    final result = await ref
        .read(shiftZReportPrinterServiceProvider)
        .printZReport(
          widget.shift,
          isCopy: true,
          attemptCount: _printAttempts,
          prebuiltReport: report,
        );
    if (!mounted) return;
    setState(() {
      _isPrinting = false;
      _lastPrintResult = result;
    });
    if (result.isPrinted) {
      unawaited(HapticFeedback.mediumImpact());
      showTashilSnackBar(context, 'تمت طباعة نسخة تقرير Z بنجاح.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reportAsync = widget.initialReport != null
        ? AsyncData<ShiftZReportData>(widget.initialReport!)
        : ref.watch(
            shiftZReportDataProvider((
              shiftId: widget.shift.id,
              branchId: widget.shift.branchId,
            )),
          );

    return Scaffold(
      key: const Key('shift_z_report_screen'),
      appBar: AppBar(title: const Text('تقرير نهاية الوردية')),
      body: SafeArea(
        child: reportAsync.when(
          loading: () => const Center(child: DelayedLoadingIndicator()),
          error: (_, _) => const Center(
            child: EmptyState(
              icon: Icons.error_outline,
              title: 'تعذّر تحميل تقرير الوردية.',
            ),
          ),
          data: (report) => Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  TashilSpacing.page,
                  TashilSpacing.sm,
                  TashilSpacing.page,
                  TashilSpacing.xs,
                ),
                child: SegmentedButton<bool>(
                  key: const Key('z_report_view_mode'),
                  showSelectedIcon: false,
                  segments: const <ButtonSegment<bool>>[
                    ButtonSegment<bool>(
                      value: false,
                      label: Text(
                        'الملخص',
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    ButtonSegment<bool>(
                      value: true,
                      label: Text(
                        'معاينة 58mm',
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                  selected: <bool>{_showThermalPreview},
                  onSelectionChanged: (selected) {
                    setState(() => _showThermalPreview = selected.first);
                  },
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(TashilSpacing.page),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: TashilSpacing.md,
                    children: [
                      if (_lastPrintResult != null &&
                          _lastPrintResult!.isFailed)
                        _ZReportPrintErrorBanner(
                          messageAr:
                              _lastPrintResult!.errorMessageAr ??
                              'تعذّرت الطباعة. حاول مرة أخرى.',
                        ),
                      if (_showThermalPreview)
                        Center(
                          child: Card(
                            margin: EdgeInsets.zero,
                            clipBehavior: Clip.antiAlias,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child:
                                  ShiftZReportPrinterService.buildPreviewWidget(
                                    report.copyWith(isCopy: true),
                                  ),
                            ),
                          ),
                        )
                      else
                        ShiftZReportBreakdownCards(report: report),
                    ],
                  ),
                ),
              ),
              Material(
                color: scheme.surfaceContainer,
                child: Padding(
                  padding: const EdgeInsets.all(TashilSpacing.md),
                  child: FilledButton.icon(
                    key: const Key('z_report_reprint_button'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(
                        TashilSizes.posButtonHeight,
                      ),
                    ),
                    onPressed: _isPrinting ? null : () => _reprint(report),
                    icon: _isPrinting
                        ? const LoadingIndicator(size: 24)
                        : const Icon(Icons.print_outlined),
                    label: const Text(
                      'طباعة نسخة',
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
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

/// Reusable M3 RTL structured breakdown of a [ShiftZReportData] shared by
/// `ShiftZReportScreen` and `ShiftClosedSummaryView` (`TAS2-45` AC #2).
class ShiftZReportBreakdownCards extends StatelessWidget {
  const new({super.key, required this.report});

  final ShiftZReportData report;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sem = TashilSemanticColors.of(context);
    final text = Theme.of(context).textTheme;
    final shift = report.shift;
    final summary = report.summary;
    final diff = report.difference;

    final Color varBg;
    final Color varFg;
    final String varLabel;
    if (diff == 0) {
      varBg = sem.successContainer;
      varFg = sem.onSuccessContainer;
      varLabel = 'الدرج مطابق تماماً';
    } else if (diff < 0) {
      varBg = scheme.errorContainer;
      varFg = scheme.onErrorContainer;
      varLabel = 'عجز في الدرج';
    } else {
      varBg = sem.warningContainer;
      varFg = sem.onWarningContainer;
      varLabel = 'زيادة في الدرج';
    }

    final denomEntries =
        shift.denominations.entries
            .where((e) => e.key > 0 && e.value > 0)
            .toList()
          ..sort((a, b) => b.key.compareTo(a.key));

    return Column(
      key: const Key('z_report_breakdown_cards'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: TashilSpacing.md,
      children: [
        // Metadata header
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(TashilSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: TashilSpacing.xs,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(shift.cashierName, style: text.titleMedium),
                    ),
                    Text(
                      report.reportNo,
                      textDirection: TextDirection.ltr,
                      style: text.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                Text(
                  'الفتح: ${formatCairoTimestamp(shift.openedAtMs)}',
                  style: text.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                if (shift.closedAtMs != null)
                  Text(
                    'القفل: ${formatCairoTimestamp(shift.closedAtMs!)}',
                    style: text.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                if (report.closedByName != null &&
                    report.closedByName != shift.cashierName)
                  Text(
                    'قُفلت بواسطة: ${report.closedByName}',
                    style: text.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ),

        // Variance highlight
        Container(
          padding: const EdgeInsets.all(TashilSpacing.md),
          decoration: BoxDecoration(
            color: varBg,
            borderRadius: BorderRadius.circular(TashilRadius.medium),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      varLabel,
                      style: text.titleSmall?.copyWith(color: varFg),
                    ),
                    Text(
                      'الفعلي ${Money.amount(report.countedCash)} · '
                      'المتوقع ${Money.amount(report.expectedCash)}',
                      style: text.labelSmall?.copyWith(color: varFg),
                    ),
                  ],
                ),
              ),
              MoneyText(
                diff,
                key: const Key('z_report_variance_amount'),
                style: text.titleLarge?.copyWith(color: varFg),
              ),
            ],
          ),
        ),

        // 1. Sales by payment method
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(TashilSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: TashilSpacing.xs,
              children: [
                Text(
                  'المبيعات بطرق الدفع (${summary.salesCount})',
                  style: text.titleSmall,
                ),
                _ZRow(label: 'نقدي', piastres: summary.cashSalesNet),
                _ZRow(label: 'بطاقة', piastres: summary.cardSales),
                _ZRow(label: 'محفظة إلكترونية', piastres: summary.walletSales),
                _ZRow(label: 'آجل', piastres: summary.creditSales),
                const Divider(height: TashilSpacing.sm),
                _ZRow(
                  label: 'إجمالي المبيعات',
                  piastres: summary.grossSales,
                  isBold: true,
                ),
              ],
            ),
          ),
        ),

        // 2. Discounts & Returns
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(TashilSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: TashilSpacing.xs,
              children: [
                Text('الخصومات والمرتجعات', style: text.titleSmall),
                _ZRow(label: 'الخصومات', piastres: summary.discountsTotal),
                _ZRow(
                  label: 'المرتجعات (${summary.returnsCount})',
                  piastres: summary.totalRefunds > 0
                      ? -summary.totalRefunds
                      : 0,
                  isNegative: summary.totalRefunds > 0,
                ),
                if (summary.cashRefunds > 0)
                  _ZRow(
                    label: 'مرتجع نقدي',
                    piastres: -summary.cashRefunds,
                    isNegative: true,
                  ),
                if (summary.cardRefunds > 0)
                  _ZRow(
                    label: 'مرتجع بطاقة',
                    piastres: -summary.cardRefunds,
                    isNegative: true,
                  ),
                if (summary.walletRefunds > 0)
                  _ZRow(
                    label: 'مرتجع محفظة',
                    piastres: -summary.walletRefunds,
                    isNegative: true,
                  ),
                if (summary.creditRefunds > 0)
                  _ZRow(
                    label: 'مرتجع آجل',
                    piastres: -summary.creditRefunds,
                    isNegative: true,
                  ),
                const Divider(height: TashilSpacing.sm),
                _ZRow(
                  label: 'صافي المبيعات',
                  piastres: summary.netSales,
                  isBold: true,
                ),
              ],
            ),
          ),
        ),

        // 3. Expenses & Cash Drawer Movements
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(TashilSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: TashilSpacing.xs,
              children: [
                Text('المصروفات وحركات الدرج', style: text.titleSmall),
                _ZRow(
                  label: 'المصروفات',
                  piastres: summary.cashExpenses > 0
                      ? -summary.cashExpenses
                      : 0,
                  isNegative: summary.cashExpenses > 0,
                ),
                _ZRow(
                  label: 'إيداعات الدرج (${summary.cashInCount})',
                  piastres: summary.cashIn,
                ),
                _ZRow(
                  label: 'مسحوبات الدرج (${summary.cashOutCount})',
                  piastres: summary.cashOut > 0 ? -summary.cashOut : 0,
                  isNegative: summary.cashOut > 0,
                ),
                if (report.movements.isNotEmpty) ...[
                  const Divider(height: TashilSpacing.sm),
                  for (final m in report.movements)
                    _ZRow(
                      label: '${m.type.labelAr} · ${m.reason}',
                      piastres: m.type == CashMovementType.cashOut
                          ? -m.amount
                          : m.amount,
                      isNegative: m.type == CashMovementType.cashOut,
                    ),
                ],
              ],
            ),
          ),
        ),

        // 4. Drawer Reconciliation
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(TashilSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: TashilSpacing.xs,
              children: [
                Text('جرد الدرج', style: text.titleSmall),
                _ZRow(label: 'الرصيد الافتتاحي', piastres: shift.openingCash),
                _ZRow(
                  label: 'الكاش المتوقع',
                  piastres: report.expectedCash,
                  isBold: true,
                ),
                _ZRow(
                  label: 'الكاش الفعلي',
                  piastres: report.countedCash,
                  isBold: true,
                ),
                if (denomEntries.isNotEmpty) ...[
                  const Divider(height: TashilSpacing.sm),
                  Text('الفئات النقدية', style: text.labelLarge),
                  for (final e in denomEntries)
                    _ZRow(
                      label: '${e.key ~/ 100} ج.م × ${e.value}',
                      piastres: e.key * e.value,
                    ),
                ],
                if (shift.closeNotes != null &&
                    shift.closeNotes!.trim().isNotEmpty) ...[
                  const Divider(height: TashilSpacing.sm),
                  Text(
                    'ملاحظات: ${shift.closeNotes!.trim()}',
                    style: text.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ZReportPrintErrorBanner extends StatelessWidget {
  const new({required this.messageAr});

  final String messageAr;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Container(
      key: const Key('z_report_print_error_banner'),
      padding: const EdgeInsets.all(TashilSpacing.sm),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(TashilRadius.medium),
      ),
      child: Row(
        spacing: TashilSpacing.sm,
        children: [
          Icon(Icons.print_disabled_outlined, color: scheme.onErrorContainer),
          Expanded(
            child: Text(
              messageAr,
              style: text.bodySmall?.copyWith(color: scheme.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }
}

class _ZRow extends StatelessWidget {
  const new({
    required this.label,
    required this.piastres,
    this.isBold = false,
    this.isNegative = false,
  });

  final String label;
  final int piastres;
  final bool isBold;
  final bool isNegative;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final labelStyle = isBold
        ? text.titleSmall
        : text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);
    final valueStyle = (isBold ? text.titleSmall : text.bodyMedium)?.copyWith(
      color: isNegative ? scheme.error : scheme.onSurface,
    );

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
        MoneyText(piastres, style: valueStyle),
      ],
    );
  }
}
