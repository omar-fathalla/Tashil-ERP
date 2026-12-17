import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/role.dart'
    show cairoBusinessDay, formatCairoTimestamp;
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/features/expenses/domain/expense_models.dart';
import 'package:tashil_erp/features/expenses/domain/expenses_report_models.dart';
import 'package:tashil_erp/features/expenses/presentation/expenses_provider.dart';
import 'package:tashil_erp/features/reports/domain/daily_sales_report_models.dart';
import 'package:tashil_erp/features/reports/presentation/widgets/report_branch_filter_bar.dart';

enum _ExpenseRangePreset { today, yesterday, last7Days, custom }

/// Offline-first branch expenses report screen grouped by category & period
/// optimized for SUNMI V3 (`360×780` dp portrait, RTL, `TAS2-48`).
class ExpensesReportScreen extends ConsumerStatefulWidget {
  const new({super.key, this.initialBusinessDayOverride});

  /// Deterministic override for widget & golden tests (`yyyyMMdd`).
  final String? initialBusinessDayOverride;

  @override
  ConsumerState<ExpensesReportScreen> createState() =>
      _ExpensesReportScreenState();
}

class _ExpensesReportScreenState extends ConsumerState<ExpensesReportScreen> {
  _ExpenseRangePreset _preset = _ExpenseRangePreset.today;
  late String _fromBusinessDay;
  late String _toBusinessDay;
  String? _selectedCategoryId;
  String? _selectedBranchId;

  @override
  void initState() {
    super.initState();
    final today = _todayBusinessDay();
    _fromBusinessDay = today;
    _toBusinessDay = today;
  }

  String _todayBusinessDay() {
    final override = widget.initialBusinessDayOverride;
    if (override != null && override.length == 8) return override;
    final now = ref.read(clockProvider)();
    return cairoBusinessDay(now);
  }

  void _selectPreset(_ExpenseRangePreset preset) {
    final today = parseBusinessDayDate(_todayBusinessDay());
    setState(() {
      _preset = preset;
      switch (preset) {
        case _ExpenseRangePreset.today:
          final d = formatCalendarBusinessDay(today);
          _fromBusinessDay = d;
          _toBusinessDay = d;
        case _ExpenseRangePreset.yesterday:
          final y = DateTime(today.year, today.month, today.day - 1);
          final d = formatCalendarBusinessDay(y);
          _fromBusinessDay = d;
          _toBusinessDay = d;
        case _ExpenseRangePreset.last7Days:
          final s = DateTime(today.year, today.month, today.day - 6);
          _fromBusinessDay = formatCalendarBusinessDay(s);
          _toBusinessDay = formatCalendarBusinessDay(today);
        case _ExpenseRangePreset.custom:
          break;
      }
    });
  }

  Future<void> _pickCustomRange() async {
    final today = parseBusinessDayDate(_todayBusinessDay());
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(today.year - 2),
      lastDate: today,
      initialDateRange: DateTimeRange(
        start: parseBusinessDayDate(_fromBusinessDay),
        end: parseBusinessDayDate(_toBusinessDay),
      ),
    );
    if (!mounted || picked == null) return;
    setState(() {
      _preset = _ExpenseRangePreset.custom;
      _fromBusinessDay = formatCalendarBusinessDay(picked.start);
      _toBusinessDay = formatCalendarBusinessDay(picked.end);
    });
  }

  @override
  Widget build(BuildContext context) {
    final canView = ref.watch(canViewExpensesProvider);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    if (!canView) {
      return Scaffold(
        appBar: AppBar(title: const Text('تقرير المصروفات')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(TashilSpacing.lg),
            child: Column(
              key: const Key('expenses_report_forbidden'),
              mainAxisSize: MainAxisSize.min,
              spacing: TashilSpacing.md,
              children: [
                Icon(
                  Icons.lock_outline,
                  size: TashilSizes.posButtonHeight,
                  color: scheme.onSurfaceVariant,
                ),
                Text(
                  'لا تملك صلاحية عرض تقرير المصروفات.',
                  style: text.titleMedium,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      );
    }

    final defaultBranchId = ref.watch(
      deviceActivationProvider.select((s) => s.identity?.branchId ?? ''),
    );
    final branchId = _selectedBranchId ?? defaultBranchId;
    final categories =
        ref.watch(allExpenseCategoriesProvider).value ??
        const <ExpenseCategoryView>[];
    final queryKey = (
      branchId: branchId,
      fromBusinessDay: _fromBusinessDay,
      toBusinessDay: _toBusinessDay,
      categoryIdFilter: _selectedCategoryId,
    );
    final reportAsync = ref.watch(expensesReportProvider(queryKey));

    final periodDisplay = _fromBusinessDay == _toBusinessDay
        ? formatBusinessDayDisplay(_fromBusinessDay)
        : '${formatBusinessDayDisplay(_fromBusinessDay)} إلى '
              '${formatBusinessDayDisplay(_toBusinessDay)}';

    return Scaffold(
      appBar: AppBar(title: const Text('تقرير المصروفات')),
      body: ListView(
        key: const Key('expenses_report_list'),
        padding: const EdgeInsets.all(TashilSpacing.page),
        children: [
          ReportBranchFilterBar(
            selectedBranchId: branchId,
            onBranchSelected: (bid) => setState(() => _selectedBranchId = bid),
          ),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(TashilSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: TashilSpacing.sm,
                children: [
                  SegmentedButton<_ExpenseRangePreset>(
                    key: const Key('expenses_report_preset_segment'),
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment<_ExpenseRangePreset>(
                        value: _ExpenseRangePreset.today,
                        label: Text(
                          'اليوم',
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      ButtonSegment<_ExpenseRangePreset>(
                        value: _ExpenseRangePreset.yesterday,
                        label: Text(
                          'أمس',
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      ButtonSegment<_ExpenseRangePreset>(
                        value: _ExpenseRangePreset.last7Days,
                        label: Text(
                          '7 أيام',
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                    selected: <_ExpenseRangePreset>{
                      if (_preset == _ExpenseRangePreset.custom)
                        _ExpenseRangePreset.today
                      else
                        _preset,
                    },
                    onSelectionChanged: (next) {
                      if (next.isNotEmpty) _selectPreset(next.first);
                    },
                  ),
                  Row(
                    spacing: TashilSpacing.sm,
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: TashilSpacing.sm,
                            vertical: TashilSpacing.xs,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(
                              TashilRadius.small,
                            ),
                          ),
                          child: Text(
                            periodDisplay,
                            key: const Key('expenses_report_period_label'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodyMedium,
                          ),
                        ),
                      ),
                      OutlinedButton.icon(
                        key: const Key('expenses_report_custom_range_btn'),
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
                  if (categories.isNotEmpty) ...[
                    Text('تصفية حسب النوع', style: text.labelLarge),
                    Wrap(
                      key: const Key('expenses_report_category_filter'),
                      spacing: TashilSpacing.xs,
                      runSpacing: TashilSpacing.xs,
                      children: [
                        ChoiceChip(
                          key: const Key('expenses_report_filter_all'),
                          label: const Text(
                            'الكل',
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                          ),
                          selected: _selectedCategoryId == null,
                          onSelected: (_) =>
                              setState(() => _selectedCategoryId = null),
                        ),
                        for (final cat in categories)
                          ChoiceChip(
                            key: Key('expenses_report_filter_${cat.id}'),
                            label: Text(
                              cat.name,
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.ellipsis,
                            ),
                            selected: _selectedCategoryId == cat.id,
                            onSelected: (_) =>
                                setState(() => _selectedCategoryId = cat.id),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: TashilSpacing.sm),
          reportAsync.when(
            loading: () => const Center(
              child: Padding(
                padding: EdgeInsets.all(TashilSpacing.xl),
                child: LoadingIndicator(),
              ),
            ),
            error: (_, _) => Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(TashilSpacing.md),
                child: Text(
                  'تعذّر تحميل تقرير المصروفات.',
                  style: text.bodyMedium?.copyWith(color: scheme.error),
                ),
              ),
            ),
            data: (report) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: TashilSpacing.sm,
              children: [
                _ExpensesSummaryCard(report: report),
                if (report.byCategory.isNotEmpty)
                  _CategoryBreakdownCard(rows: report.byCategory),
                _ExpensesItemsCard(items: report.items),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ExpensesSummaryCard extends StatelessWidget {
  const new({required this.report});

  final ExpensesReportData report;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Card(
      key: const Key('expenses_report_summary_card'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(TashilSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: TashilSpacing.xs,
          children: [
            Text('إجمالي المصروفات', style: text.labelLarge),
            MoneyText(
              report.totalExpenses,
              key: const Key('expenses_report_total_value'),
              style: text.headlineMedium?.copyWith(
                color: report.totalExpenses > 0
                    ? scheme.error
                    : scheme.onSurface,
              ),
            ),
            const Divider(height: TashilSpacing.md),
            _ReportRow(
              label: 'من درج الكاش',
              value: Money.format(report.drawerExpenses),
              valueKey: const Key('expenses_report_drawer_value'),
            ),
            _ReportRow(
              label: 'من الخزنة',
              value: Money.format(report.safeExpenses),
              valueKey: const Key('expenses_report_safe_value'),
            ),
            _ReportRow(
              label: 'عدد القيود (ملغي: ${report.voidsCount})',
              value: '${report.activeCount}',
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryBreakdownCard extends StatelessWidget {
  const new({required this.rows});

  final List<ExpenseCategoryBreakdown> rows;

  static String _formatShareBp(int bp) {
    final whole = bp ~/ 100;
    final frac = (bp % 100) ~/ 10;
    return frac == 0 ? '$whole%' : '$whole.$frac%';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Card(
      key: const Key('expenses_report_by_category_card'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(TashilSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: TashilSpacing.sm,
          children: [
            Text('التفصيل حسب النوع', style: text.titleMedium),
            for (final row in rows)
              Row(
                key: Key('expenses_report_cat_row_${row.categoryId}'),
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(row.categoryName, style: text.titleSmall),
                        Text(
                          '${row.activeCount} قيد · '
                          '${_formatShareBp(row.shareBp)}',
                          style: text.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  MoneyText(
                    row.netAmount,
                    style: text.titleSmall?.copyWith(
                      color: row.netAmount > 0
                          ? scheme.error
                          : scheme.onSurface,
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

class _ExpensesItemsCard extends StatelessWidget {
  const new({required this.items});

  final List<CommittedExpense> items;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(TashilSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: TashilSpacing.sm,
          children: [
            Text('القيود (${items.length})', style: text.titleMedium),
            if (items.isEmpty)
              Text(
                'لا توجد مصروفات مطابقة للفترة والنوع المحدد.',
                key: const Key('expenses_report_empty'),
                style: text.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              )
            else
              for (final item in items)
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.isVoid
                                ? 'إلغاء: ${item.categoryName}'
                                : item.categoryName,
                            style: text.titleSmall,
                          ),
                          Text(
                            <String>[
                              item.source.labelAr,
                              formatCairoTimestamp(item.deviceTimeMs),
                              if (item.note != null && item.note!.isNotEmpty)
                                item.note!,
                            ].join(' · '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: TashilSpacing.sm),
                    MoneyText(
                      item.amount,
                      style: text.titleSmall?.copyWith(
                        color: item.isVoid ? scheme.primary : scheme.error,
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

class _ReportRow extends StatelessWidget {
  const new({required this.label, required this.value, this.valueKey});

  final String label;
  final String value;
  final Key? valueKey;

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
          ),
        ),
        Text(value, key: valueKey, style: text.titleSmall),
      ],
    );
  }
}
