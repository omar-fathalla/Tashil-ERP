import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/features/reports/domain/stock_report_models.dart';
import 'package:tashil_erp/features/reports/presentation/stock_report_provider.dart';
import 'package:tashil_erp/features/reports/presentation/widgets/report_branch_filter_bar.dart';

/// Offline-first Stock Valuation, Shortages & Stagnant Stock report screen
/// optimized for SUNMI V3 (`360×780` dp portrait, RTL, `TAS2-27`).
class StockReportScreen extends ConsumerStatefulWidget {
  const new({super.key, this.asOfMsOverride});

  /// Optional deterministic timestamp override for widget & golden tests.
  final int? asOfMsOverride;

  @override
  ConsumerState<StockReportScreen> createState() => _StockReportScreenState();
}

class _StockReportScreenState extends ConsumerState<StockReportScreen> {
  StockReportFilter _filter = StockReportFilter.all;
  String? _selectedCategoryId;
  String? _selectedBranchId;

  static String _formatItemQty(StockReportItem item) =>
      '${_formatQtyMilli(item.quantityMilli, item.unitDecimals)} '
      '${item.unitName}';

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

  @override
  Widget build(BuildContext context) {
    final canView = ref.watch(canViewStockReportProvider);
    final canViewCost = ref.watch(canViewStockCostProvider);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    if (!canView) {
      return Scaffold(
        appBar: AppBar(title: const Text('تقرير المخزون والنواقص')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(TashilSpacing.lg),
            child: Column(
              key: const Key('stock_report_forbidden'),
              mainAxisSize: MainAxisSize.min,
              spacing: TashilSpacing.md,
              children: [
                Icon(
                  Icons.lock_outline,
                  size: TashilSizes.posButtonHeight,
                  color: scheme.onSurfaceVariant,
                ),
                Text(
                  'لا تملك صلاحية عرض تقرير المخزون والنواقص.',
                  style: text.titleMedium,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      );
    }

    final defaultBranchId = ref.watch(activeStockReportBranchIdProvider);
    final branchId = _selectedBranchId ?? defaultBranchId;
    final reportAsync = ref.watch(
      stockReportProvider((branchId: branchId, asOfMs: widget.asOfMsOverride)),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('تقرير المخزون والنواقص')),
      body: reportAsync.when(
        loading: () => const Center(child: LoadingIndicator()),
        error: (_, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(TashilSpacing.lg),
            child: Text(
              'تعذّر تحميل تقرير المخزون.',
              style: text.bodyMedium?.copyWith(color: scheme.error),
            ),
          ),
        ),
        data: (report) {
          final visibleItems = report.filterItems(
            filter: _filter,
            categoryId: _selectedCategoryId,
          );

          return ListView(
            key: const Key('stock_report_list'),
            padding: const EdgeInsets.all(TashilSpacing.page),
            children: [
              ReportBranchFilterBar(
                selectedBranchId: branchId,
                onBranchSelected: (bid) =>
                    setState(() => _selectedBranchId = bid),
              ),
              _ValuationHeroCard(report: report, showCost: canViewCost),
              const SizedBox(height: TashilSpacing.sm),
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(TashilSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: TashilSpacing.sm,
                    children: [
                      Text('حالة الصنف', style: text.labelLarge),
                      Wrap(
                        key: const Key('stock_report_status_chips'),
                        spacing: TashilSpacing.xs,
                        runSpacing: TashilSpacing.xs,
                        children: [
                          ChoiceChip(
                            key: const Key('stock_filter_all'),
                            label: Text('الكل (${report.totalProducts})'),
                            selected: _filter == StockReportFilter.all,
                            onSelected: (_) =>
                                setState(() => _filter = StockReportFilter.all),
                          ),
                          ChoiceChip(
                            key: const Key('stock_filter_low'),
                            label: Text('تحت الحد (${report.lowStockCount})'),
                            selected: _filter == StockReportFilter.lowStock,
                            onSelected: (_) => setState(
                              () => _filter = StockReportFilter.lowStock,
                            ),
                          ),
                          ChoiceChip(
                            key: const Key('stock_filter_out'),
                            label: Text('خلصانة (${report.outOfStockCount})'),
                            selected: _filter == StockReportFilter.outOfStock,
                            onSelected: (_) => setState(
                              () => _filter = StockReportFilter.outOfStock,
                            ),
                          ),
                          ChoiceChip(
                            key: const Key('stock_filter_stagnant'),
                            label: Text('راكدة (${report.stagnantCount})'),
                            selected: _filter == StockReportFilter.stagnant,
                            onSelected: (_) => setState(
                              () => _filter = StockReportFilter.stagnant,
                            ),
                          ),
                        ],
                      ),
                      if (report.byCategory.isNotEmpty) ...[
                        Text('التصنيف', style: text.labelLarge),
                        Wrap(
                          key: const Key('stock_report_category_chips'),
                          spacing: TashilSpacing.xs,
                          runSpacing: TashilSpacing.xs,
                          children: [
                            ChoiceChip(
                              key: const Key('stock_cat_all'),
                              label: const Text('كل التصنيفات'),
                              selected: _selectedCategoryId == null,
                              onSelected: (_) =>
                                  setState(() => _selectedCategoryId = null),
                            ),
                            for (final cat in report.byCategory)
                              ChoiceChip(
                                key: Key(
                                  'stock_cat_'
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
                  _filter == StockReportFilter.all &&
                  _selectedCategoryId == null) ...[
                const SizedBox(height: TashilSpacing.sm),
                _CategoryValuationCard(
                  categories: report.byCategory,
                  showCost: canViewCost,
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
                        'الأصناف (${visibleItems.length})',
                        style: text.titleMedium,
                      ),
                      if (visibleItems.isEmpty)
                        Text(
                          'لا توجد أصناف مطابقة للفلتر المحدد.',
                          key: const Key('stock_report_empty'),
                          style: text.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        )
                      else
                        for (final item in visibleItems)
                          _StockItemRow(
                            item: item,
                            asOfMs: report.asOfMs,
                            showCost: canViewCost,
                            qtyText: _formatItemQty(item),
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

class _ValuationHeroCard extends StatelessWidget {
  const new({required this.report, required this.showCost});

  final StockReportData report;
  final bool showCost;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Card(
      key: const Key('stock_report_valuation_card'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(TashilSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: TashilSpacing.xs,
          children: [
            Text('قيمة المخزون الحالي', style: text.titleMedium),
            if (showCost)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'بالتكلفة',
                      style: text.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  MoneyText(
                    report.totalCostValue,
                    key: const Key('stock_report_total_cost'),
                    style: text.titleLarge?.copyWith(color: scheme.primary),
                  ),
                ],
              ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'بسعر البيع',
                    style: text.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                MoneyText(
                  report.totalSellingValue,
                  key: const Key('stock_report_total_selling'),
                  style: showCost
                      ? text.titleMedium
                      : text.titleLarge?.copyWith(color: scheme.primary),
                ),
              ],
            ),
            const Divider(height: TashilSpacing.md),
            Row(
              spacing: TashilSpacing.sm,
              children: [
                Expanded(
                  child: _CountTile(
                    label: 'تحت الحد',
                    count: report.lowStockCount,
                    valueKey: const Key('stock_report_low_count'),
                  ),
                ),
                Expanded(
                  child: _CountTile(
                    label: 'خلصانة',
                    count: report.outOfStockCount,
                    valueKey: const Key('stock_report_out_count'),
                    isAlert: report.outOfStockCount > 0,
                  ),
                ),
                Expanded(
                  child: _CountTile(
                    label: 'راكدة (+30)',
                    count: report.stagnantCount,
                    valueKey: const Key('stock_report_stagnant_count'),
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

class _CountTile extends StatelessWidget {
  const new({
    required this.label,
    required this.count,
    this.valueKey,
    this.isAlert = false,
  });

  final String label;
  final int count;
  final Key? valueKey;
  final bool isAlert;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(TashilSpacing.sm),
      decoration: BoxDecoration(
        color: isAlert ? scheme.errorContainer : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(TashilRadius.small),
      ),
      child: Column(
        children: [
          Text(
            '$count',
            key: valueKey,
            style: text.titleMedium?.copyWith(
              color: isAlert ? scheme.onErrorContainer : scheme.onSurface,
            ),
          ),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.labelSmall?.copyWith(
              color: isAlert
                  ? scheme.onErrorContainer
                  : scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryValuationCard extends StatelessWidget {
  const new({required this.categories, required this.showCost});

  final List<StockCategoryValuation> categories;
  final bool showCost;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Card(
      key: const Key('stock_report_by_category_card'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(TashilSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: TashilSpacing.sm,
          children: [
            Text('التقييم حسب التصنيف', style: text.titleMedium),
            for (final cat in categories)
              Row(
                key: Key(
                  'stock_cat_valuation_${cat.categoryId ?? kUncategorizedKey}',
                ),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(cat.categoryName, style: text.titleSmall),
                        Text(
                          '${cat.productCount} صنف · نواقص: '
                          '${cat.lowStockCount + cat.outOfStockCount}',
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
                      if (showCost)
                        Text(
                          'تكلفة: ${Money.format(cat.costValue)}',
                          style: text.bodySmall?.copyWith(
                            color: scheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      Text(
                        'بيع: ${Money.format(cat.sellingValue)}',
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

class _StockItemRow extends StatelessWidget {
  const new({
    required this.item,
    required this.asOfMs,
    required this.showCost,
    required this.qtyText,
  });

  final StockReportItem item;
  final int asOfMs;
  final bool showCost;
  final String qtyText;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sem = TashilSemanticColors.of(context);
    final text = Theme.of(context).textTheme;

    final String statusLabel;
    final Color badgeBg;
    final Color badgeFg;
    if (item.isOutOfStock) {
      statusLabel = 'خلصان';
      badgeBg = scheme.errorContainer;
      badgeFg = scheme.onErrorContainer;
    } else if (item.isLowStock) {
      statusLabel = 'تحت الحد';
      badgeBg = sem.warningContainer;
      badgeFg = sem.onWarningContainer;
    } else if (item.isStagnant) {
      statusLabel = 'راكد (${item.daysSinceLastSale(asOfMs)} يوم)';
      badgeBg = scheme.tertiaryContainer;
      badgeFg = scheme.onTertiaryContainer;
    } else {
      statusLabel = 'متوفر';
      badgeBg = sem.successContainer;
      badgeFg = sem.onSuccessContainer;
    }

    return Container(
      key: Key('stock_item_row_${item.productId}'),
      padding: const EdgeInsets.symmetric(vertical: TashilSpacing.xs),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: TashilSpacing.sm,
        children: [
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
                  '${item.categoryName} · الرصيد: $qtyText',
                  style: text.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: TashilSpacing.sm,
                    vertical: TashilSpacing.xs,
                  ),
                  decoration: BoxDecoration(
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(TashilRadius.full),
                  ),
                  child: Text(
                    statusLabel,
                    style: text.labelSmall?.copyWith(color: badgeFg),
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (showCost)
                Text(
                  'تكلفة: ${Money.format(item.costValue)}',
                  style: text.bodySmall?.copyWith(color: scheme.primary),
                ),
              Text(
                'بيع: ${Money.format(item.sellingValue)}',
                style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
