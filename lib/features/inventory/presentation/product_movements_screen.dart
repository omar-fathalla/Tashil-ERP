import 'dart:async' show unawaited;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/features/inventory/domain/inventory_models.dart';
import 'package:tashil_erp/features/inventory/domain/stock_ledger_models.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_ledger_provider.dart';

/// Product movement history ledger screen (`09-inventory.md Task 4`,
/// `TAS2-16`).
///
/// Displays live available stock (`StockReader.watchAvailable`), unit cost,
/// exact integer stock value, and the merged local + pulled movement ledger
/// with source-type and date-range filters.
class ProductMovementsScreen extends ConsumerStatefulWidget {
  const new({
    super.key,
    required this.branchId,
    required this.product,
    this.now,
  });

  final String branchId;
  final ProductStockItem product;
  final DateTime Function()? now;

  @override
  ConsumerState<ProductMovementsScreen> createState() =>
      _ProductMovementsScreenState();
}

class _ProductMovementsScreenState
    extends ConsumerState<ProductMovementsScreen> {
  String? _selectedSourceType;
  StockDatePreset _datePreset = StockDatePreset.all;
  DateTimeRange? _customRange;

  DateTime get _nowUtc => (widget.now?.call() ?? DateTime.now()).toUtc();

  StockMovementFilter _buildFilter() {
    final nowLocal = _nowUtc.toLocal();
    final todayStart = DateTime(nowLocal.year, nowLocal.month, nowLocal.day);
    final todayEnd = DateTime(
      nowLocal.year,
      nowLocal.month,
      nowLocal.day,
      23,
      59,
      59,
      999,
    );

    return switch (_datePreset) {
      StockDatePreset.all => StockMovementFilter(
        sourceTypeCode: _selectedSourceType,
      ),
      StockDatePreset.today => StockMovementFilter(
        sourceTypeCode: _selectedSourceType,
        fromMs: todayStart.toUtc().millisecondsSinceEpoch,
        toMs: todayEnd.toUtc().millisecondsSinceEpoch,
      ),
      StockDatePreset.last7Days => StockMovementFilter(
        sourceTypeCode: _selectedSourceType,
        fromMs: todayStart
            .subtract(const Duration(days: 6))
            .toUtc()
            .millisecondsSinceEpoch,
        toMs: todayEnd.toUtc().millisecondsSinceEpoch,
      ),
      StockDatePreset.last30Days => StockMovementFilter(
        sourceTypeCode: _selectedSourceType,
        fromMs: todayStart
            .subtract(const Duration(days: 29))
            .toUtc()
            .millisecondsSinceEpoch,
        toMs: todayEnd.toUtc().millisecondsSinceEpoch,
      ),
      StockDatePreset.custom => StockMovementFilter(
        sourceTypeCode: _selectedSourceType,
        fromMs: _customRange?.start.toUtc().millisecondsSinceEpoch,
        toMs: _customRange == null
            ? null
            : DateTime(
                _customRange!.end.year,
                _customRange!.end.month,
                _customRange!.end.day,
                23,
                59,
                59,
                999,
              ).toUtc().millisecondsSinceEpoch,
      ),
    };
  }

  Future<void> _pickCustomRange() async {
    final nowLocal = _nowUtc.toLocal();
    final initial =
        _customRange ??
        DateTimeRange(
          start: nowLocal.subtract(const Duration(days: 7)),
          end: nowLocal,
        );
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2024),
      lastDate: DateTime(nowLocal.year + 1, 12, 31),
      initialDateRange: initial,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _customRange = picked;
      _datePreset = StockDatePreset.custom;
    });
  }

  static String _formatDateTime(int epochMs) {
    final dt = DateTime.fromMillisecondsSinceEpoch(
      epochMs,
      isUtc: true,
    ).toLocal();
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final h = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '$y/$m/$d $h:$min';
  }

  static String _shortRef(String sourceId) {
    if (sourceId.length <= 8) return sourceId;
    return '#${sourceId.substring(sourceId.length - 8)}';
  }

  @override
  Widget build(BuildContext context) {
    final filter = _buildFilter();
    final req = (
      branchId: widget.branchId,
      productId: widget.product.productId,
      filter: filter,
    );
    final movementsAsync = ref.watch(productMovementsProvider(req));
    final isOnline = ref.watch(isOnlineProvider);
    final scheme = Theme.of(context).colorScheme;
    final sem = TashilSemanticColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.product.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            key: const Key('product_movements_refresh_button'),
            tooltip: 'تحديث السجل',
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(productMovementsProvider(req)),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              TashilSpacing.page,
              TashilSpacing.sm,
              TashilSpacing.page,
              TashilSpacing.xs,
            ),
            child: Card(
              key: const Key('product_movements_header_card'),
              child: Padding(
                padding: const EdgeInsets.all(TashilSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'الرصيد المتاح',
                                style: textTheme.labelMedium?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: TashilSpacing.xs),
                              StockBadge(
                                quantityMilli: widget.product.availableMilli,
                                minStockMilli: widget.product.minStockMilli,
                                unit: widget.product.unitName,
                              ),
                            ],
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              'القيمة بالتكلفة',
                              style: textTheme.labelMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: TashilSpacing.xs),
                            MoneyText(
                              widget.product.costValuePiastres,
                              style: textTheme.titleMedium,
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: TashilSpacing.sm),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'متوسط التكلفة للوحدة',
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: TashilSpacing.xs),
                        MoneyText(
                          widget.product.costPricePiastres,
                          style: textTheme.labelLarge,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),

          if (!isOnline)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: TashilSpacing.page,
                vertical: TashilSpacing.xs,
              ),
              child: Card(
                key: const Key('product_movements_offline_banner'),
                color: scheme.secondaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(TashilSpacing.sm),
                  child: Row(
                    children: [
                      Icon(
                        Icons.cloud_off_outlined,
                        color: scheme.onSecondaryContainer,
                      ),
                      const SizedBox(width: TashilSpacing.sm),
                      Expanded(
                        child: Text(
                          'وضع أوفلاين — يتم عرض الحركات المحلية على هذا '
                          'الجهاز فقط.',
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSecondaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          // Date preset filter bar.
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(
              horizontal: TashilSpacing.page,
              vertical: TashilSpacing.xs,
            ),
            child: Row(
              children: [
                for (final preset in StockDatePreset.values) ...[
                  FilterChip(
                    key: Key('movements_date_chip_${preset.name}'),
                    selected: _datePreset == preset,
                    label: Text(preset.labelAr),
                    onSelected: (_) {
                      if (preset == StockDatePreset.custom) {
                        unawaited(_pickCustomRange());
                      } else {
                        setState(() => _datePreset = preset);
                      }
                    },
                  ),
                  const SizedBox(width: TashilSpacing.xs),
                ],
              ],
            ),
          ),

          // Source type filter bar.
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(
              horizontal: TashilSpacing.page,
              vertical: TashilSpacing.xs,
            ),
            child: Row(
              children: [
                FilterChip(
                  key: const Key('movements_type_chip_all'),
                  selected: _selectedSourceType == null,
                  label: const Text('كل الحركات'),
                  onSelected: (_) => setState(() => _selectedSourceType = null),
                ),
                const SizedBox(width: TashilSpacing.xs),
                for (final type in const <StockMovementSourceType>[
                  StockMovementSourceType.sale,
                  StockMovementSourceType.saleReturn,
                  StockMovementSourceType.purchase,
                  StockMovementSourceType.purchaseReturn,
                  StockMovementSourceType.opening,
                  StockMovementSourceType.count,
                  StockMovementSourceType.waste,
                  StockMovementSourceType.transferOut,
                  StockMovementSourceType.transferIn,
                ]) ...[
                  FilterChip(
                    key: Key('movements_type_chip_${type.code}'),
                    selected: _selectedSourceType == type.code,
                    label: Text(type.labelAr),
                    onSelected: (_) => setState(
                      () => _selectedSourceType =
                          _selectedSourceType == type.code ? null : type.code,
                    ),
                  ),
                  const SizedBox(width: TashilSpacing.xs),
                ],
              ],
            ),
          ),

          Expanded(
            child: movementsAsync.when(
              loading: () => const Center(child: DelayedLoadingIndicator()),
              error: (err, _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(TashilSpacing.page),
                  child: Text('$err', textAlign: TextAlign.center),
                ),
              ),
              data: (result) {
                if (result.movements.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(TashilSpacing.page),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (result.remoteErrorMessage != null) ...[
                            Text(
                              result.remoteErrorMessage!,
                              style: textTheme.bodySmall?.copyWith(
                                color: scheme.error,
                              ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: TashilSpacing.sm),
                          ],
                          Text(
                            'لا توجد حركات مطابقة للفلاتر المحددة.',
                            key: const Key('product_movements_empty_state'),
                            style: textTheme.titleMedium,
                            textAlign: TextAlign.center,
                          ),
                        ],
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
                  itemCount:
                      result.movements.length +
                      (result.remoteErrorMessage != null ? 1 : 0),
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: TashilSpacing.xs),
                  itemBuilder: (context, index) {
                    if (result.remoteErrorMessage != null && index == 0) {
                      return Card(
                        color: scheme.errorContainer,
                        child: Padding(
                          padding: const EdgeInsets.all(TashilSpacing.sm),
                          child: Text(
                            result.remoteErrorMessage!,
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onErrorContainer,
                            ),
                          ),
                        ),
                      );
                    }
                    final entry =
                        result.movements[index -
                            (result.remoteErrorMessage != null ? 1 : 0)];
                    final isPositive = entry.quantityMilli > 0;
                    final qtyText =
                        '${isPositive ? '+' : ''}'
                        '${Money.qty(entry.quantityMilli)}';
                    final qtyColor = isPositive ? sem.success : scheme.error;

                    return Card(
                      key: Key('movement_card_${entry.id}'),
                      child: Padding(
                        padding: const EdgeInsets.all(TashilSpacing.md),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    entry.sourceTypeLabelAr,
                                    style: textTheme.titleSmall,
                                  ),
                                ),
                                Text(
                                  Bidi.ltr(qtyText),
                                  style: textTheme.titleMedium?.copyWith(
                                    color: qtyColor,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: TashilSpacing.xs),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    Bidi.ltr(
                                      _formatDateTime(entry.occurredAtMs),
                                    ),
                                    style: textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: TashilSpacing.xs),
                                MoneyText(
                                  entry.unitCostPiastres,
                                  style: textTheme.labelMedium,
                                ),
                              ],
                            ),
                            const SizedBox(height: TashilSpacing.xs),
                            Wrap(
                              spacing: TashilSpacing.sm,
                              runSpacing: TashilSpacing.xs,
                              children: [
                                Text(
                                  'المرجع: '
                                  '${Bidi.ltr(_shortRef(entry.sourceId))}',
                                  style: textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                                if (entry.actorName != null &&
                                    entry.actorName!.isNotEmpty)
                                  Text(
                                    'بواسطة: ${entry.actorName}',
                                    style: textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                if (entry.isLocalPending)
                                  Text(
                                    'قيد المزامنة',
                                    style: textTheme.labelSmall?.copyWith(
                                      color: sem.warning,
                                    ),
                                  ),
                              ],
                            ),
                            if (entry.referenceNote != null &&
                                entry.referenceNote!.isNotEmpty) ...[
                              const SizedBox(height: TashilSpacing.xs),
                              Text(
                                entry.referenceNote!,
                                style: textTheme.bodySmall,
                              ),
                            ],
                          ],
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
