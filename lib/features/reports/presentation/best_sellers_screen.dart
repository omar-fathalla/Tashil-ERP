import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/role.dart' show cairoBusinessDay;
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/features/reports/domain/best_sellers_models.dart';
import 'package:tashil_erp/features/reports/domain/stock_report_models.dart'
    show kUncategorizedKey;
import 'package:tashil_erp/features/reports/presentation/best_sellers_provider.dart';
import 'package:tashil_erp/features/reports/presentation/widgets/report_branch_filter_bar.dart';

enum _RangePreset {
  today(1, 'اليوم'),
  week(7, '7 أيام'),
  month(30, '30 يوم');

  new(this.days, this.labelAr);

  final int days;
  final String labelAr;
}

/// Offline-first Best Sellers (Top 20) & Profit by Product/Category screen
/// optimized for SUNMI V3 (`360×780` dp portrait, RTL, `TAS2-28`).
class BestSellersScreen extends ConsumerStatefulWidget {
  const new({super.key, this.asOfDateOverride});

  /// Optional deterministic UTC date override for widget & golden tests.
  final DateTime? asOfDateOverride;

  @override
  ConsumerState<BestSellersScreen> createState() => _BestSellersScreenState();
}

class _BestSellersScreenState extends ConsumerState<BestSellersScreen> {
  _RangePreset _preset = _RangePreset.month;
  BestSellersSortBy _sortBy = BestSellersSortBy.quantity;
  String? _selectedCategoryId;
  String? _selectedBranchId;

  ({String fromDay, String toDay}) _computeRange() {
    final nowUtc = (widget.asOfDateOverride ?? DateTime.now()).toUtc();
    final toDay = cairoBusinessDay(nowUtc);
    final startUtc = nowUtc.subtract(Duration(days: _preset.days - 1));
    final fromDay = cairoBusinessDay(startUtc);
    return (fromDay: fromDay, toDay: toDay);
  }

  static String _formatQtyMilli(int milli, int decimals) {
    final neg = milli < 0;
    final abs = milli.abs();
    final whole = abs ~/ 1000;
    final frac = abs % 1000;
    final sign = neg ? '-' : '';
    if (decimals <= 0 && frac == 0) return '$sign$whole';
    final d = decimals > 0 ? decimals.clamp(1, 3) : 3;
    final fracStr = frac.toString().padLeft(3, '0').substring(0, d);
    final trimmed = fracStr.replaceFirst(RegExp(r'0+$'), '');
    if (trimmed.isEmpty) return '$sign$whole';
    return '$sign$whole.$trimmed';
  }

  static String _formatRowQty(BestSellerProductRow item) =>
      '${_formatQtyMilli(item.netQuantityMilli, item.unitDecimals)} '
      '${item.unitName}';

  @override
  Widget build(BuildContext context) {
    final canView = ref.watch(canViewBestSellersProvider);
    final canViewProfit = ref.watch(canViewBestSellersProfitProvider);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    if (!canView) {
      return Scaffold(
        appBar: AppBar(title: const Text('الأكثر مبيعًا')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(TashilSpacing.lg),
            child: Column(
              key: const Key('best_sellers_forbidden'),
              mainAxisSize: MainAxisSize.min,
              spacing: TashilSpacing.md,
              children: [
                Icon(
                  Icons.lock_outline,
                  size: TashilSizes.posButtonHeight,
                  color: scheme.onSurfaceVariant,
                ),
                Text(
                  'لا تملك صلاحية عرض تقرير الأكثر مبيعًا.',
                  style: text.titleMedium,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      );
    }

    final effectiveSort = !canViewProfit && _sortBy == BestSellersSortBy.profit
        ? BestSellersSortBy.revenue
        : _sortBy;
    final defaultBranchId = ref.watch(activeBestSellersBranchIdProvider);
    final branchId = _selectedBranchId ?? defaultBranchId;
    final range = _computeRange();
    final reportAsync = ref.watch(
      bestSellersReportProvider((
        branchId: branchId,
        fromBusinessDay: range.fromDay,
        toBusinessDay: range.toDay,
      )),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('الأكثر مبيعًا')),
      body: reportAsync.when(
        loading: () => const Center(child: LoadingIndicator()),
        error: (_, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(TashilSpacing.lg),
            child: Text(
              'تعذّر تحميل تقرير الأكثر مبيعًا.',
              style: text.bodyMedium?.copyWith(color: scheme.error),
            ),
          ),
        ),
        data: (report) {
          final topRows = report.topItems(
            sortBy: effectiveSort,
            categoryId: _selectedCategoryId,
          );

          return ListView(
            key: const Key('best_sellers_list'),
            padding: const EdgeInsets.all(TashilSpacing.page),
            children: [
              ReportBranchFilterBar(
                selectedBranchId: branchId,
                onBranchSelected: (bid) =>
                    setState(() => _selectedBranchId = bid),
              ),
              _SummaryHeroCard(report: report, showProfit: canViewProfit),
              const SizedBox(height: TashilSpacing.sm),
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(TashilSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: TashilSpacing.sm,
                    children: [
                      Text('الفترة', style: text.labelLarge),
                      Wrap(
                        key: const Key('best_sellers_range_chips'),
                        spacing: TashilSpacing.xs,
                        runSpacing: TashilSpacing.xs,
                        children: [
                          for (final preset in _RangePreset.values)
                            ChoiceChip(
                              key: Key('best_sellers_range_${preset.name}'),
                              label: Text(preset.labelAr),
                              selected: _preset == preset,
                              onSelected: (_) =>
                                  setState(() => _preset = preset),
                            ),
                        ],
                      ),
                      Text('الترتيب', style: text.labelLarge),
                      Wrap(
                        key: const Key('best_sellers_sort_chips'),
                        spacing: TashilSpacing.xs,
                        runSpacing: TashilSpacing.xs,
                        children: [
                          ChoiceChip(
                            key: const Key('best_sellers_sort_quantity'),
                            label: Text(BestSellersSortBy.quantity.labelAr),
                            selected:
                                effectiveSort == BestSellersSortBy.quantity,
                            onSelected: (_) => setState(
                              () => _sortBy = BestSellersSortBy.quantity,
                            ),
                          ),
                          ChoiceChip(
                            key: const Key('best_sellers_sort_revenue'),
                            label: Text(BestSellersSortBy.revenue.labelAr),
                            selected:
                                effectiveSort == BestSellersSortBy.revenue,
                            onSelected: (_) => setState(
                              () => _sortBy = BestSellersSortBy.revenue,
                            ),
                          ),
                          if (canViewProfit)
                            ChoiceChip(
                              key: const Key('best_sellers_sort_profit'),
                              label: Text(BestSellersSortBy.profit.labelAr),
                              selected:
                                  effectiveSort == BestSellersSortBy.profit,
                              onSelected: (_) => setState(
                                () => _sortBy = BestSellersSortBy.profit,
                              ),
                            ),
                        ],
                      ),
                      if (report.byCategory.isNotEmpty) ...[
                        Text('التصنيف', style: text.labelLarge),
                        Wrap(
                          key: const Key('best_sellers_category_chips'),
                          spacing: TashilSpacing.xs,
                          runSpacing: TashilSpacing.xs,
                          children: [
                            ChoiceChip(
                              key: const Key('best_sellers_cat_all'),
                              label: const Text('كل التصنيفات'),
                              selected: _selectedCategoryId == null,
                              onSelected: (_) =>
                                  setState(() => _selectedCategoryId = null),
                            ),
                            for (final cat in report.byCategory)
                              ChoiceChip(
                                key: Key(
                                  'best_sellers_cat_'
                                  '${cat.categoryId ?? kUncategorizedKey}',
                                ),
                                label: Text(cat.categoryName),
                                selected:
                                    _selectedCategoryId ==
                                    (cat.categoryId ?? kUncategorizedKey),
                                onSelected: (_) => setState(
                                  () => _selectedCategoryId =
                                      cat.categoryId ?? kUncategorizedKey,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (report.byCategory.isNotEmpty &&
                  _selectedCategoryId == null) ...[
                const SizedBox(height: TashilSpacing.sm),
                _CategoryProfitCard(
                  categories: report.byCategory,
                  showProfit: canViewProfit,
                ),
              ],
              const SizedBox(height: TashilSpacing.sm),
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(TashilSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: TashilSpacing.sm,
                    children: [
                      Text(
                        'أعلى ${topRows.length} صنف',
                        style: text.titleMedium,
                      ),
                      if (topRows.isEmpty)
                        Text(
                          'لا توجد مبيعات في الفترة أو التصنيف المحدد.',
                          key: const Key('best_sellers_empty'),
                          style: text.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        )
                      else
                        for (var i = 0; i < topRows.length; i++)
                          _RankedProductRow(
                            rank: i + 1,
                            item: topRows[i],
                            qtyText: _formatRowQty(topRows[i]),
                            showProfit: canViewProfit,
                          ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SummaryHeroCard extends StatelessWidget {
  const new({required this.report, required this.showProfit});

  final BestSellersReportData report;
  final bool showProfit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Card(
      key: const Key('best_sellers_summary_card'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(TashilSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: TashilSpacing.xs,
          children: [
            Text('ملخص المبيعات', style: text.titleMedium),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'صافي المبيعات',
                    style: text.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                MoneyText(
                  report.totalNetSales,
                  key: const Key('best_sellers_total_sales'),
                  style: text.titleLarge?.copyWith(color: scheme.primary),
                ),
              ],
            ),
            if (showProfit)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'إجمالي الربح',
                      style: text.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  MoneyText(
                    report.totalGrossProfit,
                    key: const Key('best_sellers_total_profit'),
                    style: text.titleMedium,
                  ),
                ],
              ),
            Text(
              'عدد الأصناف المباعة: ${report.items.length}',
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryProfitCard extends StatelessWidget {
  const new({required this.categories, required this.showProfit});

  final List<CategoryProfitRow> categories;
  final bool showProfit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Card(
      key: const Key('best_sellers_by_category_card'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(TashilSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: TashilSpacing.sm,
          children: [
            Text('حسب التصنيف', style: text.titleMedium),
            for (final cat in categories)
              Row(
                key: Key(
                  'best_sellers_cat_row_'
                  '${cat.categoryId ?? kUncategorizedKey}',
                ),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(cat.categoryName, style: text.titleSmall),
                        Text(
                          '${cat.productCount} صنف',
                          style: text.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        'مبيعات: ${Money.format(cat.netSalesTotal)}',
                        style: text.bodySmall?.copyWith(
                          color: scheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (showProfit)
                        Text(
                          'ربح: ${Money.format(cat.grossProfit)}',
                          style: text.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _RankedProductRow extends StatelessWidget {
  const new({
    required this.rank,
    required this.item,
    required this.qtyText,
    required this.showProfit,
  });

  final int rank;
  final BestSellerProductRow item;
  final String qtyText;
  final bool showProfit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Container(
      key: Key('best_seller_row_${item.productId}'),
      padding: const EdgeInsets.symmetric(vertical: TashilSpacing.xs),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: TashilSpacing.sm,
        children: [
          Container(
            width: TashilSpacing.xl,
            height: TashilSpacing.xl,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: rank <= 3
                  ? scheme.primaryContainer
                  : scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(TashilRadius.full),
            ),
            child: Text(
              '$rank',
              style: text.labelMedium?.copyWith(
                color: rank <= 3
                    ? scheme.onPrimaryContainer
                    : scheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: TashilSpacing.xs,
              children: [
                Text(
                  item.productName,
                  style: text.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  '${item.categoryName} · $qtyText',
                  style: text.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                Money.format(item.netSalesTotal),
                style: text.titleSmall?.copyWith(color: scheme.primary),
              ),
              if (showProfit)
                Text(
                  'ربح: ${Money.format(item.grossProfit)}',
                  style: text.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
