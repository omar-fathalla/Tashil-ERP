import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/button_group.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/core/design/widgets/text_fields.dart';
import 'package:tashil_erp/features/inventory/domain/inventory_models.dart';
import 'package:tashil_erp/features/inventory/domain/stock_ledger_models.dart';
import 'package:tashil_erp/features/inventory/presentation/inventory_provider.dart';
import 'package:tashil_erp/features/inventory/presentation/product_movements_screen.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_alerts_provider.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_ledger_provider.dart';

/// Low-stock threshold & server-computed negative-stock alerts screen
/// (`09-inventory.md Task 4`, `TAS2-17`).
///
/// Displays:
/// 1. All active stock-tracked products whose live available balance
///    (`StockReader`, `core-schema §5.4`) is at or below `minStockMilli`,
///    ordered by urgency (out/negative first, then largest shortfall).
/// 2. Unresolved server-computed `stockAlerts` (`oversold` negative stock flags
///    written by the Cloud Functions projector).
///
/// Tapping a low-stock product invokes [onOpenReceiving] (or
/// [receiveStockOpenerProvider] once Step 10 Receiving lands), or presents a
/// restock action sheet with exact shortfall and movement-ledger shortcut.
class StockAlertsScreen extends ConsumerStatefulWidget {
  const new({
    super.key,
    this.branchId,
    this.initialTab = StockAlertsTab.lowStock,
    this.onOpenReceiving,
  });

  /// Optional explicit branch ID override; defaults to
  /// [activeInventoryBranchIdProvider].
  final String? branchId;
  final StockAlertsTab initialTab;
  final ReceiveStockOpener? onOpenReceiving;

  @override
  ConsumerState<StockAlertsScreen> createState() => _StockAlertsScreenState();
}

class _StockAlertsScreenState extends ConsumerState<StockAlertsScreen> {
  final _searchController = TextEditingController();
  late StockAlertsTab _activeTab;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _activeTab = widget.initialTab;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// Sorts low-stock items by urgency: negative/out-of-stock first, then
  /// largest shortfall (`minStockMilli - availableMilli`) descending, then
  /// Arabic name ascending.
  static List<ProductStockItem> _sortByUrgency(List<ProductStockItem> items) {
    final sorted = List<ProductStockItem>.of(items)
      ..sort((a, b) {
        if (a.isOutOrNegative != b.isOutOrNegative) {
          return a.isOutOrNegative ? -1 : 1;
        }
        final shortfallA = a.minStockMilli - a.availableMilli;
        final shortfallB = b.minStockMilli - b.availableMilli;
        final shortfallCmp = shortfallB.compareTo(shortfallA);
        if (shortfallCmp != 0) return shortfallCmp;
        return a.name.compareTo(b.name);
      });
    return sorted;
  }

  static String _shortRef(String id) {
    final trimmed = id.trim();
    if (trimmed.length <= 8) return trimmed;
    return trimmed.substring(trimmed.length - 8);
  }

  static String _formatTimestamp(int epochMs) {
    final dt = DateTime.fromMillisecondsSinceEpoch(
      epochMs,
      isUtc: true,
    ).toLocal();
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final h = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $h:$min';
  }

  void _openMovements(String branchId, ProductStockItem product) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            ProductMovementsScreen(branchId: branchId, product: product),
      ),
    );
  }

  void _handleReceiveTap(String branchId, ProductStockItem item) {
    final opener =
        widget.onOpenReceiving ?? ref.read(receiveStockOpenerProvider);
    if (opener != null) {
      opener(context, item, branchId);
      return;
    }

    final shortfallMilli = item.minStockMilli - item.availableMilli;
    final suggestedRestockMilli = shortfallMilli > 0 ? shortfallMilli : 0;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          key: const Key('stock_alert_receiving_sheet'),
          padding: const EdgeInsets.fromLTRB(
            TashilSpacing.page,
            TashilSpacing.xs,
            TashilSpacing.page,
            TashilSpacing.xl,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      item.name,
                      style: textTheme.titleMedium,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: TashilSpacing.sm),
                  StockBadge(
                    quantityMilli: item.availableMilli,
                    minStockMilli: item.minStockMilli,
                    unit: item.unitName,
                  ),
                ],
              ),
              const SizedBox(height: TashilSpacing.sm),
              Text(
                'الحد الأدنى: ${Money.qty(item.minStockMilli)} '
                '${item.unitName}'
                '${suggestedRestockMilli > 0 ? ' · النقص: '
                          '${Money.qty(suggestedRestockMilli)} '
                          '${item.unitName}' : ''}',
                style: textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: TashilSpacing.md),
              Card(
                color: scheme.secondaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(TashilSpacing.sm),
                  child: Row(
                    children: [
                      Icon(
                        Icons.local_shipping_outlined,
                        color: scheme.onSecondaryContainer,
                      ),
                      const SizedBox(width: TashilSpacing.sm),
                      Expanded(
                        child: Text(
                          'سيتم فتح شاشة استلام البضاعة مباشرة لهذا الصنف فور '
                          'تفعيل وحدة الاستلام (الخطوة 10).',
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSecondaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: TashilSpacing.md),
              FilledButton.icon(
                key: const Key('stock_alert_sheet_movements_button'),
                onPressed: () {
                  Navigator.of(sheetContext).pop();
                  _openMovements(branchId, item);
                },
                icon: const Icon(Icons.history),
                label: const Text('عرض سجل حركات الصنف'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canView = ref.watch(canViewInventoryProvider);
    final defaultBranchId = ref.watch(activeInventoryBranchIdProvider);
    final branchId = widget.branchId ?? defaultBranchId;
    final scheme = Theme.of(context).colorScheme;
    final sem = TashilSemanticColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    if (!canView) {
      return Scaffold(
        appBar: AppBar(title: const Text('تنبيهات المخزون')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(TashilSpacing.page),
            child: Text(
              'لا تملك صلاحية عرض تنبيهات المخزون.',
              key: const Key('stock_alerts_no_permission'),
              style: textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    if (branchId == null || branchId.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('تنبيهات المخزون')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(TashilSpacing.page),
            child: Text(
              'الجهاز غير مربوط بفرع حالياً — يرجى تفعيل الجهاز أولاً لعرض '
              'تنبيهات المخزون.',
              key: const Key('stock_alerts_unactivated_state'),
              style: textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    final summary = ref.watch(stockAlertsSummaryProvider(branchId));
    final lowStockAsync = ref.watch(
      branchProductStockStreamProvider((
        branchId: branchId,
        query: _query,
        filter: StockListFilter.low,
      )),
    );
    final allStockById = <String, ProductStockItem>{
      for (final item
          in ref
                  .watch(
                    branchProductStockStreamProvider((
                      branchId: branchId,
                      query: '',
                      filter: StockListFilter.all,
                    )),
                  )
                  .value
                  ?.items ??
              const <ProductStockItem>[])
        item.productId: item,
    };
    final serverAlertsAsync = ref.watch(
      openStockAlertsStreamProvider(branchId),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('تنبيهات المخزون')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // KPI summary header card.
          Padding(
            padding: const EdgeInsets.fromLTRB(
              TashilSpacing.page,
              TashilSpacing.sm,
              TashilSpacing.page,
              TashilSpacing.xs,
            ),
            child: Card(
              key: const Key('stock_alerts_summary_card'),
              child: Padding(
                padding: const EdgeInsets.all(TashilSpacing.md),
                child: Row(
                  children: [
                    Expanded(
                      child: _AlertStatColumn(
                        label: 'تحت الحد',
                        value: '${summary.lowStockCount}',
                        valueColor: summary.lowStockCount > 0
                            ? sem.warning
                            : sem.success,
                      ),
                    ),
                    Expanded(
                      child: _AlertStatColumn(
                        label: 'نفد / سالب',
                        value: '${summary.outOfStockCount}',
                        valueColor: summary.outOfStockCount > 0
                            ? scheme.error
                            : sem.success,
                      ),
                    ),
                    Expanded(
                      child: _AlertStatColumn(
                        label: 'السحابة',
                        value: '${summary.serverOversoldCount}',
                        valueColor: summary.serverOversoldCount > 0
                            ? scheme.error
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // M3 ButtonGroup tab toggle.
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: TashilSpacing.page,
              vertical: TashilSpacing.xs,
            ),
            child: ButtonGroup<StockAlertsTab>(
              key: const Key('stock_alerts_tab_group'),
              variant: ButtonGroupVariant.connected,
              expand: true,
              selected: {_activeTab},
              onSelectionChanged: (v) => setState(() => _activeTab = v.first),
              items: [
                ButtonGroupItem<StockAlertsTab>(
                  value: StockAlertsTab.lowStock,
                  label:
                      '${StockAlertsTab.lowStock.labelAr} '
                      '(${summary.lowStockCount})',
                ),
                ButtonGroupItem<StockAlertsTab>(
                  value: StockAlertsTab.serverAlerts,
                  label:
                      '${StockAlertsTab.serverAlerts.labelAr} '
                      '(${summary.serverOversoldCount})',
                ),
              ],
            ),
          ),

          if (_activeTab == StockAlertsTab.lowStock) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                TashilSpacing.page,
                TashilSpacing.xs,
                TashilSpacing.page,
                TashilSpacing.xs,
              ),
              child: TashilTextField(
                key: const Key('stock_alerts_search_field'),
                controller: _searchController,
                label: 'ابحث في الأصناف المنخفضة',
                leadingIcon: Icons.search,
                clearable: true,
                onChanged: (value) => setState(() => _query = value),
              ),
            ),
            Expanded(
              child: lowStockAsync.when(
                loading: () => const Center(child: DelayedLoadingIndicator()),
                error: (err, _) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(TashilSpacing.page),
                    child: Text('$err', textAlign: TextAlign.center),
                  ),
                ),
                data: (snapshot) {
                  final items = _sortByUrgency(snapshot.items);
                  if (items.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(TashilSpacing.page),
                        child: Text(
                          _query.trim().isEmpty
                              ? 'جميع الأصناف فوق الحد الأدنى حالياً.'
                              : 'لا توجد أصناف منخفضة مطابقة للبحث.',
                          key: const Key('stock_alerts_low_empty'),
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
                    itemCount: items.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: TashilSpacing.xs),
                    itemBuilder: (context, index) {
                      final item = items[index];
                      final shortfallMilli =
                          item.minStockMilli - item.availableMilli;
                      return Card(
                        key: Key('stock_alert_low_item_${item.productId}'),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(
                            TashilRadius.medium,
                          ),
                          onTap: () => _handleReceiveTap(branchId, item),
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
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            item.name,
                                            style: textTheme.titleSmall,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          if (item.sku != null &&
                                              item.sku!.isNotEmpty)
                                            Text(
                                              Bidi.ltr(item.sku!),
                                              style: textTheme.bodySmall
                                                  ?.copyWith(
                                                    color:
                                                        scheme.onSurfaceVariant,
                                                  ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: TashilSpacing.sm),
                                    StockBadge(
                                      quantityMilli: item.availableMilli,
                                      minStockMilli: item.minStockMilli,
                                      unit: item.unitName,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: TashilSpacing.xs),
                                Wrap(
                                  spacing: TashilSpacing.md,
                                  runSpacing: TashilSpacing.xs,
                                  children: [
                                    Text(
                                      'الحد الأدنى: '
                                      '${Money.qty(item.minStockMilli)} '
                                      '${item.unitName}',
                                      style: textTheme.bodySmall?.copyWith(
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                    if (shortfallMilli > 0)
                                      Text(
                                        'النقص: ${Money.qty(shortfallMilli)} '
                                        '${item.unitName}',
                                        style: textTheme.labelMedium?.copyWith(
                                          color: item.isOutOrNegative
                                              ? scheme.error
                                              : sem.warning,
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: TashilSpacing.sm),
                                Row(
                                  children: [
                                    Expanded(
                                      child: FilledButton.tonalIcon(
                                        key: Key(
                                          'stock_alert_receive_button_'
                                          '${item.productId}',
                                        ),
                                        onPressed: () =>
                                            _handleReceiveTap(branchId, item),
                                        icon: const Icon(
                                          Icons.local_shipping_outlined,
                                        ),
                                        label: const Text('استلام بضاعة'),
                                      ),
                                    ),
                                    const SizedBox(width: TashilSpacing.xs),
                                    IconButton.outlined(
                                      key: Key(
                                        'stock_alert_movements_button_'
                                        '${item.productId}',
                                      ),
                                      tooltip: 'سجل الحركات',
                                      onPressed: () =>
                                          _openMovements(branchId, item),
                                      icon: const Icon(Icons.history),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ] else ...[
            Expanded(
              child: serverAlertsAsync.when(
                loading: () => const Center(child: DelayedLoadingIndicator()),
                error: (err, _) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(TashilSpacing.page),
                    child: Text('$err', textAlign: TextAlign.center),
                  ),
                ),
                data: (alerts) {
                  if (alerts.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(TashilSpacing.page),
                        child: Text(
                          'لا توجد تنبيهات مخزون سالب مفتوحة من السحابة.',
                          key: const Key('stock_alerts_server_empty'),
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
                    itemCount: alerts.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: TashilSpacing.xs),
                    itemBuilder: (context, index) {
                      final alert = alerts[index];
                      return _ServerOversoldAlertCard(
                        alert: alert,
                        formattedTime: _formatTimestamp(alert.updatedAtMs),
                        shortTriggerRef: alert.triggeredByDocId == null
                            ? null
                            : _shortRef(alert.triggeredByDocId!),
                        onTap: () {
                          final stockItem =
                              allStockById[alert.productId] ??
                              ProductStockItem(
                                productId: alert.productId,
                                name: alert.productName.isNotEmpty
                                    ? alert.productName
                                    : alert.productId,
                                unitName: '',
                                availableMilli: alert.quantityMilli,
                                minStockMilli: 0,
                                costPricePiastres: 0,
                                costValuePiastres: 0,
                              );
                          _openMovements(branchId, stockItem);
                        },
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _AlertStatColumn extends StatelessWidget {
  const new({
    required this.label,
    required this.value,
    required this.valueColor,
  });

  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: textTheme.titleLarge?.copyWith(
            color: valueColor,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: TashilSpacing.xs),
        Text(
          label,
          style: textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}

class _ServerOversoldAlertCard extends StatelessWidget {
  const new({
    required this.alert,
    required this.formattedTime,
    required this.onTap,
    this.shortTriggerRef,
  });

  final StockAlertView alert;
  final String formattedTime;
  final String? shortTriggerRef;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final title = alert.productName.isNotEmpty
        ? alert.productName
        : alert.productId;

    return Card(
      key: Key('stock_alert_server_item_${alert.id}'),
      child: InkWell(
        borderRadius: BorderRadius.circular(TashilRadius.medium),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(TashilSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: textTheme.titleSmall,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: TashilSpacing.sm),
                  StockBadge(
                    quantityMilli: alert.quantityMilli,
                    minStockMilli: 0,
                  ),
                ],
              ),
              const SizedBox(height: TashilSpacing.xs),
              Wrap(
                spacing: TashilSpacing.sm,
                runSpacing: TashilSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: TashilSpacing.sm,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.errorContainer,
                      borderRadius: BorderRadius.circular(TashilRadius.small),
                    ),
                    child: Text(
                      'مخزون سالب',
                      style: textTheme.labelSmall?.copyWith(
                        color: scheme.onErrorContainer,
                      ),
                    ),
                  ),
                  if (shortTriggerRef != null && shortTriggerRef!.isNotEmpty)
                    Text(
                      'المرجع: ${Bidi.ltr('#$shortTriggerRef')}',
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  Text(
                    Bidi.ltr(formattedTime),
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
    );
  }
}
