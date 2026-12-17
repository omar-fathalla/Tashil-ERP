import 'dart:async' show unawaited;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/role.dart' show cairoBusinessDay;
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/daily_sales_report_preview.dart';
import 'package:tashil_erp/core/design/widgets/dialogs.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/features/reports/domain/daily_sales_report_models.dart';
import 'package:tashil_erp/features/reports/presentation/daily_sales_report_provider.dart';
import 'package:tashil_erp/features/reports/presentation/widgets/report_branch_filter_bar.dart';

enum _RangePreset { today, yesterday, last7Days, custom }

/// Offline-first "Today's sales" report screen (`TAS2-26`, Step 12).
///
/// Reads directly from local Drift `sales` and `sale_returns` so it works
/// completely offline on SUNMI V3, supports single-day and custom date-range
/// filtering, shows an optional "server figures" comparison row when online,
/// gates COGS & estimated gross profit on `reports.view_profit`, and prints
/// a 58mm thermal slip.
class DailySalesReportScreen extends ConsumerStatefulWidget {
  const new({super.key, this.branchIdOverride, this.now});

  /// Optional branch override (useful in tests or multi-branch views).
  final String? branchIdOverride;

  /// Optional clock override for deterministic tests and goldens.
  final DateTime Function()? now;

  @override
  ConsumerState<DailySalesReportScreen> createState() =>
      _DailySalesReportScreenState();
}

class _DailySalesReportScreenState
    extends ConsumerState<DailySalesReportScreen> {
  _RangePreset _preset = _RangePreset.today;
  late String _fromBusinessDay;
  late String _toBusinessDay;
  String? _selectedBranchId;
  bool _printing = false;

  DateTime _todayCairoDate() {
    final current = (widget.now ?? DateTime.now)().toUtc();
    return parseBusinessDayDate(cairoBusinessDay(current));
  }

  @override
  void initState() {
    super.initState();
    final today = formatCalendarBusinessDay(_todayCairoDate());
    _fromBusinessDay = today;
    _toBusinessDay = today;
  }

  void _selectPreset(_RangePreset preset) {
    final today = _todayCairoDate();
    setState(() {
      _preset = preset;
      switch (preset) {
        case _RangePreset.today:
          final day = formatCalendarBusinessDay(today);
          _fromBusinessDay = day;
          _toBusinessDay = day;
        case _RangePreset.yesterday:
          final yest = DateTime(today.year, today.month, today.day - 1);
          final day = formatCalendarBusinessDay(yest);
          _fromBusinessDay = day;
          _toBusinessDay = day;
        case _RangePreset.last7Days:
          final start = DateTime(today.year, today.month, today.day - 6);
          _fromBusinessDay = formatCalendarBusinessDay(start);
          _toBusinessDay = formatCalendarBusinessDay(today);
        case _RangePreset.custom:
          break;
      }
    });
  }

  Future<void> _pickCustomRange() async {
    final today = _todayCairoDate();
    final initialStart = parseBusinessDayDate(_fromBusinessDay);
    final initialEnd = parseBusinessDayDate(_toBusinessDay);
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2024),
      lastDate: DateTime(today.year + 1, 12, 31),
      initialDateRange: DateTimeRange(start: initialStart, end: initialEnd),
      helpText: 'اختر فترة التقرير',
      saveText: 'تطبيق',
      cancelText: 'إلغاء',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _preset = _RangePreset.custom;
      _fromBusinessDay = formatCalendarBusinessDay(picked.start);
      _toBusinessDay = formatCalendarBusinessDay(picked.end);
    });
  }

  Future<void> _printReport(
    DailySalesReportData report, {
    required String branchId,
    required bool includeProfit,
  }) async {
    if (_printing) return;
    setState(() => _printing = true);
    try {
      final member = ref.read(memberSessionProvider).activeMember;
      final result = await ref
          .read(dailySalesReportPrinterServiceProvider)
          .printReport(
            report: report,
            branchId: branchId,
            printedByName: member?.displayName,
            includeProfit: includeProfit,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              result.isPrinted
                  ? 'تمت طباعة تقرير المبيعات بنجاح.'
                  : (result.errorMessageAr ?? 'تعذر طباعة التقرير.'),
            ),
          ),
        );
    } finally {
      if (mounted) {
        setState(() => _printing = false);
      }
    }
  }

  Future<void> _openPreview(
    DailySalesReportData report, {
    required String branchId,
    required bool includeProfit,
  }) async {
    final member = ref.read(memberSessionProvider).activeMember;
    final doc = await ref
        .read(dailySalesReportPrinterServiceProvider)
        .buildDocument(
          report: report,
          branchId: branchId,
          printedByName: member?.displayName,
          includeProfit: includeProfit,
        );
    if (!mounted) return;
    await showTashilDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('معاينة الطباعة'),
        content: SingleChildScrollView(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: DailySalesReportPreview(document: doc),
          ),
        ),
        actions: [
          TextButton(
            key: const Key('daily_report_preview_close_button'),
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text(
              'إغلاق',
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          FilledButton(
            key: const Key('daily_report_preview_print_button'),
            onPressed: () {
              Navigator.of(dialogContext).pop();
              unawaited(
                _printReport(
                  report,
                  branchId: branchId,
                  includeProfit: includeProfit,
                ),
              );
            },
            child: const Text(
              'طباعة',
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final activation = ref.watch(deviceActivationProvider);
    final defaultBranchId =
        widget.branchIdOverride ?? activation.identity?.branchId ?? '';
    final branchId = _selectedBranchId ?? defaultBranchId;
    final canViewSales = ref.watch(canViewSalesReportsProvider);
    final canViewProfit = ref.watch(canViewProfitReportsProvider);

    final rangeKey = (
      branchId: branchId,
      fromBusinessDay: _fromBusinessDay,
      toBusinessDay: _toBusinessDay,
    );
    final reportAsync = ref.watch(dailySalesReportProvider(rangeKey));
    final serverAsync = ref.watch(serverDailySummaryProvider(rangeKey));

    final periodDisplay = _fromBusinessDay == _toBusinessDay
        ? formatBusinessDayDisplay(_fromBusinessDay)
        : '${formatBusinessDayDisplay(_fromBusinessDay)} — '
              '${formatBusinessDayDisplay(_toBusinessDay)}';

    return Scaffold(
      appBar: AppBar(title: const Text('تقرير مبيعات اليوم')),
      body: !canViewSales
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(TashilSpacing.page),
                child: Text(
                  'لا تملك صلاحية عرض تقارير المبيعات.',
                  key: const Key('daily_report_forbidden_message'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyLarge,
                ),
              ),
            )
          : branchId.trim().isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(TashilSpacing.page),
                child: Text(
                  'يجب تفعيل الجهاز على فرع لعرض تقرير المبيعات.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyLarge,
                ),
              ),
            )
          : ListView(
              key: const Key('daily_sales_report_list'),
              padding: const EdgeInsets.all(TashilSpacing.page),
              children: [
                ReportBranchFilterBar(
                  selectedBranchId: branchId,
                  onBranchSelected: (bid) =>
                      setState(() => _selectedBranchId = bid),
                ),
                // 1) Date range controls (1-2 word single-line labels)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(TashilSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SegmentedButton<_RangePreset>(
                          key: const Key('daily_report_preset_segment'),
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment<_RangePreset>(
                              value: _RangePreset.today,
                              label: Text(
                                'اليوم',
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            ButtonSegment<_RangePreset>(
                              value: _RangePreset.yesterday,
                              label: Text(
                                'أمس',
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            ButtonSegment<_RangePreset>(
                              value: _RangePreset.last7Days,
                              label: Text(
                                '7 أيام',
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                          selected: <_RangePreset>{
                            if (_preset == _RangePreset.custom)
                              _RangePreset.today
                            else
                              _preset,
                          },
                          onSelectionChanged: (selected) {
                            if (selected.isNotEmpty) {
                              _selectPreset(selected.first);
                            }
                          },
                        ),
                        const SizedBox(height: TashilSpacing.sm),
                        Row(
                          children: [
                            Expanded(
                              child: Container(
                                key: const Key('report_selected_range_box'),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: TashilSpacing.sm,
                                  vertical: TashilSpacing.xs,
                                ),
                                decoration: BoxDecoration(
                                  color: cs.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(
                                    TashilRadius.small,
                                  ),
                                ),
                                child: Text(
                                  Bidi.ltr(periodDisplay),
                                  key: const Key('report_selected_range_label'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyMedium,
                                ),
                              ),
                            ),
                            const SizedBox(width: TashilSpacing.sm),
                            OutlinedButton.icon(
                              key: const Key('daily_report_custom_range_btn'),
                              onPressed: _pickCustomRange,
                              icon: const Icon(Icons.date_range_outlined),
                              label: const Text(
                                'فترة مخصصة',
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
                ),
                const SizedBox(height: TashilSpacing.sm),

                // 2) Report body from local Drift
                reportAsync.when(
                  loading: () => const Padding(
                    padding: EdgeInsets.all(TashilSpacing.xl),
                    child: Center(child: LoadingIndicator()),
                  ),
                  error: (error, _) => Card(
                    child: Padding(
                      padding: const EdgeInsets.all(TashilSpacing.md),
                      child: Text(
                        'تعذر تحميل التقرير المحلي.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: cs.error,
                        ),
                      ),
                    ),
                  ),
                  data: (report) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Print & preview action row
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              key: const Key('daily_report_preview_btn'),
                              onPressed: _printing
                                  ? null
                                  : () => _openPreview(
                                      report,
                                      branchId: branchId,
                                      includeProfit: canViewProfit,
                                    ),
                              icon: const Icon(Icons.visibility_outlined),
                              label: const Text(
                                'معاينة',
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                          const SizedBox(width: TashilSpacing.sm),
                          Expanded(
                            child: FilledButton.icon(
                              key: const Key('daily_report_print_btn'),
                              onPressed: _printing
                                  ? null
                                  : () => _printReport(
                                      report,
                                      branchId: branchId,
                                      includeProfit: canViewProfit,
                                    ),
                              icon: const Icon(Icons.print_outlined),
                              label: const Text(
                                'طباعة',
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: TashilSpacing.sm),

                      // Hero net sales + core totals
                      _SummaryTotalsCard(report: report),
                      const SizedBox(height: TashilSpacing.sm),

                      // Optional online server figures comparison row
                      serverAsync.maybeWhen(
                        data: (server) {
                          if (!server.isVisible) {
                            return const SizedBox.shrink();
                          }
                          return Padding(
                            padding: const EdgeInsets.only(
                              bottom: TashilSpacing.sm,
                            ),
                            child: _ServerFiguresCard(
                              local: report,
                              server: server,
                              onRefresh: () => ref.invalidate(
                                serverDailySummaryProvider(rangeKey),
                              ),
                            ),
                          );
                        },
                        orElse: () => const SizedBox.shrink(),
                      ),

                      // Estimated gross profit — gated on reports.view_profit
                      if (canViewProfit) ...[
                        _ProfitCard(report: report),
                        const SizedBox(height: TashilSpacing.sm),
                      ],

                      // Breakdown by payment method
                      _PaymentBreakdownCard(report: report),
                      const SizedBox(height: TashilSpacing.sm),

                      // Breakdown by cashier
                      _CashierBreakdownCard(report: report),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _SummaryTotalsCard extends StatelessWidget {
  const new({required this.report});

  final DailySalesReportData report;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Card(
      key: const Key('daily_report_totals_card'),
      child: Padding(
        padding: const EdgeInsets.all(TashilSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(TashilSpacing.md),
              decoration: BoxDecoration(
                color: cs.primaryContainer,
                borderRadius: BorderRadius.circular(TashilRadius.medium),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'صافي المبيعات',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: cs.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(height: TashilSpacing.xs),
                  Text(
                    Money.format(report.netSalesTotal),
                    key: const Key('daily_report_net_sales_value'),
                    textDirection: TextDirection.ltr,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      color: cs.onPrimaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: TashilSpacing.md),
            _MetricRow(
              label: 'عدد الفواتير',
              value: '${report.salesCount}',
              valueKey: const Key('daily_report_sales_count'),
            ),
            _MetricRow(
              label: 'إجمالي قبل الخصم',
              value: Money.format(report.grossTotal),
            ),
            _MetricRow(
              label: 'الخصومات',
              value: Money.format(report.discountsTotal),
              valueKey: const Key('daily_report_discounts_value'),
            ),
            _MetricRow(
              label: 'صافي الضريبة',
              value: Money.format(report.taxTotal),
              valueKey: const Key('daily_report_tax_value'),
            ),
            _MetricRow(
              label: 'إجمالي المبيعات',
              value: Money.format(report.salesTotal),
            ),
            const Divider(height: TashilSpacing.md),
            _MetricRow(
              label: 'الملغي (${report.voidsCount})',
              value: Money.format(report.voidsTotal),
              valueKey: const Key('daily_report_voids_value'),
              isDestructive: report.voidsTotal > 0,
            ),
            _MetricRow(
              label: 'المرتجعات (${report.partialReturnsCount})',
              value: Money.format(report.partialReturnsTotal),
              valueKey: const Key('daily_report_returns_value'),
              isDestructive: report.partialReturnsTotal > 0,
            ),
            if (report.pendingSyncCount > 0) ...[
              const SizedBox(height: TashilSpacing.xs),
              Text(
                'فواتير ومرتجعات بانتظار المزامنة: ${report.pendingSyncCount}',
                key: const Key('daily_report_pending_sync_note'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ServerFiguresCard extends StatelessWidget {
  const new({
    required this.local,
    required this.server,
    required this.onRefresh,
  });

  final DailySalesReportData local;
  final ServerDailySummarySnapshot server;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final matched = server.matchesLocal(local);

    return Card(
      key: const Key('daily_report_server_card'),
      child: Padding(
        padding: const EdgeInsets.all(TashilSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  matched
                      ? Icons.cloud_done_outlined
                      : Icons.cloud_sync_outlined,
                  color: matched ? cs.primary : cs.tertiary,
                ),
                const SizedBox(width: TashilSpacing.xs),
                Expanded(
                  child: Text(
                    'أرقام الخادم',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                TextButton(
                  key: const Key('daily_report_server_refresh_btn'),
                  onPressed: onRefresh,
                  child: const Text(
                    'تحديث',
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: TashilSpacing.xs),
            if (server.status == ServerDailySummaryStatus.empty)
              Text(
                'لا توجد أرقام متزامنة على الخادم لهذه الفترة بعد.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              )
            else ...[
              _MetricRow(
                label: 'فواتير الخادم',
                value: '${server.salesCount}',
                valueKey: const Key('daily_report_server_sales_count'),
              ),
              _MetricRow(
                label: 'صافي الخادم',
                value: Money.format(server.netSalesTotal),
                valueKey: const Key('daily_report_server_net_sales'),
              ),
              _MetricRow(
                label: 'مرتجعات الخادم',
                value: Money.format(server.returnsTotal),
              ),
              if (server.expensesTotal != 0 || local.expensesTotal != 0)
                _MetricRow(
                  label: 'مصروفات الخادم',
                  value: Money.format(server.expensesTotal),
                ),
              const SizedBox(height: TashilSpacing.xs),
              Text(
                matched
                    ? 'مطابق مع أرقام الجهاز بالكامل.'
                    : 'يوجد فرق مؤقت لحين اكتمال المزامنة أو من أجهزة أخرى.',
                key: const Key('daily_report_server_match_status'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: matched ? cs.primary : cs.tertiary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ProfitCard extends StatelessWidget {
  const new({required this.report});

  final DailySalesReportData report;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Card(
      key: const Key('daily_report_profit_card'),
      child: Padding(
        padding: const EdgeInsets.all(TashilSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'الربح التقريبي (Snapshot)',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: TashilSpacing.sm),
            _MetricRow(
              label: 'صافي الإيراد بدون ضريبة',
              value: Money.format(report.netRevenueExVat),
            ),
            _MetricRow(
              label: 'تكلفة المبيعات',
              value: Money.format(report.costTotal),
              valueKey: const Key('daily_report_cost_value'),
            ),
            const Divider(height: TashilSpacing.md),
            _MetricRow(
              label: 'الربح التقريبي',
              value: Money.format(report.grossProfit),
              valueKey: const Key('daily_report_gross_profit_value'),
              isDestructive: report.grossProfit < 0,
            ),
            _MetricRow(
              label: 'المصروفات',
              value: report.expensesTotal > 0
                  ? '-${Money.format(report.expensesTotal)}'
                  : Money.format(report.expensesTotal),
              valueKey: const Key('daily_report_expenses_value'),
              isDestructive: report.expensesTotal > 0,
            ),
            const Divider(height: TashilSpacing.md),
            _MetricRow(
              label: 'صافي الربح',
              value: Money.format(report.netProfit),
              valueKey: const Key('daily_report_net_profit_value'),
              emphasize: true,
              isDestructive: report.netProfit < 0,
            ),
            const SizedBox(height: TashilSpacing.xs),
            Text(
              'محسوب على أساس تكلفة الـ Snapshot المسجّلة وقت كل فاتورة.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PaymentBreakdownCard extends StatelessWidget {
  const new({required this.report});

  final DailySalesReportData report;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final net = report.byPayment;

    return Card(
      key: const Key('daily_report_payments_card'),
      child: Padding(
        padding: const EdgeInsets.all(TashilSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'حسب طريقة الدفع (صافي)',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: TashilSpacing.sm),
            _MetricRow(
              label: 'نقدي',
              value: Money.format(net.cash),
              valueKey: const Key('daily_report_pay_cash'),
            ),
            _MetricRow(
              label: 'بطاقة',
              value: Money.format(net.card),
              valueKey: const Key('daily_report_pay_card'),
            ),
            _MetricRow(
              label: 'محفظة',
              value: Money.format(net.wallet),
              valueKey: const Key('daily_report_pay_wallet'),
            ),
            _MetricRow(
              label: 'آجل',
              value: Money.format(net.credit),
              valueKey: const Key('daily_report_pay_credit'),
            ),
          ],
        ),
      ),
    );
  }
}

class _CashierBreakdownCard extends StatelessWidget {
  const new({required this.report});

  final DailySalesReportData report;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Card(
      key: const Key('daily_report_cashiers_card'),
      child: Padding(
        padding: const EdgeInsets.all(TashilSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'حسب الكاشير',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: TashilSpacing.sm),
            if (report.byCashier.isEmpty)
              Text(
                'لا توجد فواتير في الفترة المحددة.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              )
            else
              for (var i = 0; i < report.byCashier.length; i++) ...[
                if (i > 0) const Divider(height: TashilSpacing.md),
                _CashierRow(cashier: report.byCashier[i]),
              ],
          ],
        ),
      ),
    );
  }
}

class _CashierRow extends StatelessWidget {
  const new({required this.cashier});

  final DailySalesCashierBreakdown cashier;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                cashier.memberName,
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                'فواتير: ${cashier.salesCount} • '
                'مرتجعات: ${cashier.returnsCount}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: TashilSpacing.sm),
        Text(
          Money.format(cashier.netSalesTotal),
          textDirection: TextDirection.ltr,
          style: theme.textTheme.bodyLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _MetricRow extends StatelessWidget {
  const new({
    required this.label,
    required this.value,
    this.valueKey,
    this.emphasize = false,
    this.isDestructive = false,
  });

  final String label;
  final String value;
  final Key? valueKey;
  final bool emphasize;
  final bool isDestructive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final valueStyle =
        (emphasize ? theme.textTheme.titleMedium : theme.textTheme.bodyMedium)
            ?.copyWith(
              fontWeight: emphasize ? FontWeight.w700 : FontWeight.w600,
              color: isDestructive ? cs.error : cs.onSurface,
            );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: TashilSpacing.xs),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: emphasize
                  ? theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    )
                  : theme.textTheme.bodyMedium,
            ),
          ),
          const SizedBox(width: TashilSpacing.sm),
          Text(
            value,
            key: valueKey,
            textDirection: TextDirection.ltr,
            style: valueStyle,
          ),
        ],
      ),
    );
  }
}
