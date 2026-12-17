import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/core/design/widgets/text_fields.dart';
import 'package:tashil_erp/features/inventory/domain/stock_ledger_models.dart';
import 'package:tashil_erp/features/inventory/presentation/inventory_operations_screen.dart';
import 'package:tashil_erp/features/inventory/presentation/inventory_provider.dart';
import 'package:tashil_erp/features/inventory/presentation/product_movements_screen.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_alerts_provider.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_alerts_screen.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_ledger_provider.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_transfers_screen.dart';

/// Branch stock balance directory screen (`09-inventory.md Task 4`, `TAS2-16`).
///
/// Displays every active stock-tracked product with its live available stock
/// (`core-schema §5.4`), exact integer cost valuation, summary totals, search
/// by Arabic name / SKU / barcode, and quick status filters. Tapping a product
/// opens [ProductMovementsScreen] to inspect its movement ledger.
class StockBalanceScreen extends ConsumerStatefulWidget {
  const new({super.key, this.branchId});

  /// Optional explicit branch ID override; defaults to
  /// [activeInventoryBranchIdProvider].
  final String? branchId;

  @override
  ConsumerState<StockBalanceScreen> createState() => _StockBalanceScreenState();
}

class _StockBalanceScreenState extends ConsumerState<StockBalanceScreen> {
  final _searchController = TextEditingController();
  String _query = '';
  StockListFilter _filter = StockListFilter.all;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canView = ref.watch(canViewInventoryProvider);
    final defaultBranchId = ref.watch(activeInventoryBranchIdProvider);
    final branchId = widget.branchId ?? defaultBranchId;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    if (!canView) {
      return Scaffold(
        appBar: AppBar(title: const Text('أرصدة المخزون')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(TashilSpacing.page),
            child: Text(
              'لا تملك صلاحية عرض أرصدة المخزون.',
              key: const Key('stock_balance_no_permission'),
              style: textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    if (branchId == null || branchId.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('أرصدة المخزون وحركاته')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(TashilSpacing.page),
            child: Text(
              'الجهاز غير مربوط بفرع حالياً — يرجى تفعيل الجهاز أولاً لعرض '
              'أرصدة المخزون.',
              key: const Key('stock_balance_unactivated_state'),
              style: textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    final alertsSummary = ref.watch(stockAlertsSummaryProvider(branchId));
    final snapshotAsync = ref.watch(
      branchProductStockStreamProvider((
        branchId: branchId,
        query: _query,
        filter: _filter,
      )),
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('أرصدة المخزون وحركاته'),
        actions: [
          IconButton(
            key: const Key('stock_balance_transfers_button'),
            tooltip: 'التحويل بين الفروع',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => StockTransfersScreen(branchId: branchId),
              ),
            ),
            icon: const Icon(Icons.swap_horiz),
          ),
          IconButton(
            key: const Key('stock_balance_operations_button'),
            tooltip: 'الجرد والتسويات والتالف',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => InventoryOperationsScreen(branchId: branchId),
              ),
            ),
            icon: const Icon(Icons.fact_check_outlined),
          ),
          IconButton(
            key: const Key('stock_balance_alerts_button'),
            tooltip: 'تنبيهات المخزون',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => StockAlertsScreen(branchId: branchId),
              ),
            ),
            icon: Badge.count(
              count: alertsSummary.totalAttentionCount,
              isLabelVisible: alertsSummary.totalAttentionCount > 0,
              child: const Icon(Icons.notifications_active_outlined),
            ),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          snapshotAsync.when(
            loading: () => const SizedBox.shrink(),
            error: (_, _) => const SizedBox.shrink(),
            data: (snap) => Padding(
              padding: const EdgeInsets.fromLTRB(
                TashilSpacing.page,
                TashilSpacing.sm,
                TashilSpacing.page,
                TashilSpacing.xs,
              ),
              child: Card(
                key: const Key('stock_balance_summary_card'),
                child: Padding(
                  padding: const EdgeInsets.all(TashilSpacing.md),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'إجمالي قيمة المخزون بالتكلفة',
                              style: textTheme.labelMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: TashilSpacing.xs),
                            MoneyText(
                              snap.totalCostValuePiastres,
                              style: textTheme.titleLarge,
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '${snap.totalTrackedProducts} صنف',
                            style: textTheme.titleSmall,
                          ),
                          const SizedBox(height: TashilSpacing.xs),
                          Text(
                            'منخفض: ${snap.lowStockCount} · '
                            'نفد: ${snap.outOfStockCount}',
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: TashilSpacing.page,
              vertical: TashilSpacing.xs,
            ),
            child: TashilTextField(
              key: const Key('stock_balance_search_field'),
              controller: _searchController,
              label: 'ابحث بالاسم أو الكود أو الباركود',
              leadingIcon: Icons.search,
              onChanged: (v) => setState(() => _query = v),
            ),
          ),

          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(
              horizontal: TashilSpacing.page,
              vertical: TashilSpacing.xs,
            ),
            child: Row(
              children: [
                for (final f in StockListFilter.values) ...[
                  FilterChip(
                    key: Key('stock_balance_filter_${f.name}'),
                    selected: _filter == f,
                    label: Text(f.labelAr),
                    onSelected: (_) => setState(() => _filter = f),
                  ),
                  const SizedBox(width: TashilSpacing.xs),
                ],
              ],
            ),
          ),

          Expanded(
            child: snapshotAsync.when(
              loading: () => const Center(child: DelayedLoadingIndicator()),
              error: (err, _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(TashilSpacing.page),
                  child: Text('$err', textAlign: TextAlign.center),
                ),
              ),
              data: (snap) {
                if (snap.items.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(TashilSpacing.page),
                      child: Text(
                        _query.trim().isEmpty && _filter == StockListFilter.all
                            ? 'لا توجد أصناف خاضعة لتتبع المخزون بعد.'
                            : 'لا توجد أصناف مطابقة للبحث أو الفلتر.',
                        key: const Key('stock_balance_empty_state'),
                        style: textTheme.titleMedium,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }

                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(
                    TashilSpacing.page,
                    TashilSpacing.xs,
                    TashilSpacing.page,
                    TashilSpacing.xl,
                  ),
                  itemCount: snap.items.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: TashilSpacing.xs),
                  itemBuilder: (context, index) {
                    final item = snap.items[index];
                    return Card(
                      key: Key('stock_item_card_${item.productId}'),
                      child: ListTile(
                        title: Text(
                          item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(top: TashilSpacing.xs),
                          child: Wrap(
                            spacing: TashilSpacing.sm,
                            runSpacing: TashilSpacing.xs,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              StockBadge(
                                quantityMilli: item.availableMilli,
                                minStockMilli: item.minStockMilli,
                                unit: item.unitName,
                              ),
                              if (item.sku != null && item.sku!.isNotEmpty)
                                Text(
                                  Bidi.ltr(item.sku!),
                                  style: textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            MoneyText(
                              item.costValuePiastres,
                              style: textTheme.titleSmall,
                            ),
                            Text(
                              'التكلفة',
                              style: textTheme.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => ProductMovementsScreen(
                              branchId: branchId,
                              product: item,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
