import 'dart:async' show unawaited;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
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
/// with server-pushed source-type & date-range filters and pagination.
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
  static const String _remoteLoadFailedText =
      'تعذّر تحميل سجل الحركات من السحابة — يتم عرض الحركات المحلية فقط.';
  static const String _unknownActorPlaceholder = '—';

  String? _selectedSourceType;
  StockDatePreset _datePreset = StockDatePreset.all;
  DateTimeRange? _customRange;

  // Extra paginated remote rows beyond page 1 for the active filter.
  final List<StockMovementEntry> _extraPages = <StockMovementEntry>[];
  bool _loadingMore = false;
  bool? _hasMoreOverride;
  Object? _cursorOverride;
  bool _loadMoreFailed = false;

  DateTime get _nowUtc => (widget.now?.call() ?? DateTime.now()).toUtc();

  void _resetPagination() {
    _extraPages.clear();
    _loadingMore = false;
    _hasMoreOverride = null;
    _cursorOverride = null;
    _loadMoreFailed = false;
  }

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
      _resetPagination();
    });
  }

  Future<void> _loadMore(StockMovementFilter filter, Object? cursor) async {
    if (_loadingMore || cursor == null) return;
    setState(() {
      _loadingMore = true;
      _loadMoreFailed = false;
    });
    final repo = ref.read(stockLedgerRepositoryProvider);
    final isOnline = ref.read(isOnlineProvider);
    final companyId = ref.read(deviceActivationProvider).identity?.companyId;

    final nextPage = await repo.loadProductMovements(
      branchId: widget.branchId,
      productId: widget.product.productId,
      isOnline: isOnline,
      companyId: companyId,
      filter: filter,
      remoteCursor: cursor,
    );
    if (!mounted) return;
    setState(() {
      _loadingMore = false;
      if (nextPage.remoteLoadFailed) {
        _loadMoreFailed = true;
      } else {
        _extraPages.addAll(nextPage.movements);
        _hasMoreOverride = nextPage.hasMoreRemote;
        _cursorOverride = nextPage.nextRemoteCursor;
      }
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
    return '$y-$m-$d $h:$min';
  }

  List<StockMovementEntry> _mergePages(List<StockMovementEntry> firstPage) {
    if (_extraPages.isEmpty) return firstPage;
    final byId = <String, StockMovementEntry>{
      for (final m in firstPage) m.id: m,
    };
    for (final m in _extraPages) {
      byId.putIfAbsent(m.id, () => m);
    }
    final list = byId.values.toList()
      ..sort((a, b) {
        final tCmp = b.occurredAtMs.compareTo(a.occurredAtMs);
        if (tCmp != 0) return tCmp;
        return b.deviceSeq.compareTo(a.deviceSeq);
      });
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sem = TashilSemanticColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    final isOnline = ref.watch(isOnlineProvider);

    final filter = _buildFilter();
    final request = (
      branchId: widget.branchId,
      productId: widget.product.productId,
      filter: filter,
    );
    final movementsAsync = ref.watch(productMovementsProvider(request));

    final liveStockAsync = ref.watch(
      branchProductStockStreamProvider((
        branchId: widget.branchId,
        query: '',
        filter: StockListFilter.all,
      )),
    );
    final currentItem =
        liveStockAsync.value?.items
            .where((i) => i.productId == widget.product.productId)
            .firstOrNull ??
        widget.product;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          currentItem.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            key: const Key('product_movements_refresh_button'),
            tooltip: 'تحديث الحركات',
            icon: const Icon(Icons.refresh),
            onPressed: () {
              setState(_resetPagination);
              ref.invalidate(productMovementsProvider(request));
            },
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Live balance & cost header card.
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
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'الرصيد الحالي',
                          style: textTheme.labelMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        StockBadge(
                          quantityMilli: currentItem.availableMilli,
                          minStockMilli: currentItem.minStockMilli,
                          unit: currentItem.unitName,
                        ),
                      ],
                    ),
                    const SizedBox(height: TashilSpacing.sm),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'تكلفة الوحدة',
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: TashilSpacing.xs),
                        MoneyText(
                          currentItem.costPricePiastres,
                          style: textTheme.bodyMedium,
                        ),
                      ],
                    ),
                    const SizedBox(height: TashilSpacing.xs),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'قيمة الرصيد بالتكلفة',
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: TashilSpacing.xs),
                        MoneyText(
                          currentItem.costValuePiastres,
                          style: textTheme.titleMedium,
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
                        setState(() {
                          _datePreset = preset;
                          _resetPagination();
                        });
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
                  onSelected: (_) => setState(() {
                    _selectedSourceType = null;
                    _resetPagination();
                  }),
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
                    onSelected: (_) => setState(() {
                      _selectedSourceType = _selectedSourceType == type.code
                          ? null
                          : type.code;
                      _resetPagination();
                    }),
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
                final movements = _mergePages(result.movements);
                final showRemoteError =
                    result.remoteLoadFailed || _loadMoreFailed;
                final hasMore = _hasMoreOverride ?? result.hasMoreRemote;
                final nextCursor = _hasMoreOverride != null
                    ? _cursorOverride
                    : result.nextRemoteCursor;

                if (movements.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(TashilSpacing.page),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (showRemoteError) ...[
                            Text(
                              _remoteLoadFailedText,
                              key: const Key('product_movements_remote_error'),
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

                final extraHeader = showRemoteError ? 1 : 0;
                final extraFooter = hasMore ? 1 : 0;
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(
                    TashilSpacing.page,
                    TashilSpacing.xs,
                    TashilSpacing.page,
                    TashilSpacing.xl,
                  ),
                  itemCount: movements.length + extraHeader + extraFooter,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: TashilSpacing.xs),
                  itemBuilder: (context, index) {
                    if (showRemoteError && index == 0) {
                      return Card(
                        key: const Key('product_movements_remote_error'),
                        color: scheme.errorContainer,
                        child: Padding(
                          padding: const EdgeInsets.all(TashilSpacing.sm),
                          child: Text(
                            _remoteLoadFailedText,
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onErrorContainer,
                            ),
                          ),
                        ),
                      );
                    }

                    final entryIndex = index - extraHeader;
                    if (hasMore && entryIndex == movements.length) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: TashilSpacing.sm,
                        ),
                        child: OutlinedButton(
                          key: const Key('movements_load_more_button'),
                          onPressed: _loadingMore
                              ? null
                              : () => unawaited(_loadMore(filter, nextCursor)),
                          child: _loadingMore
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text('تحميل المزيد'),
                        ),
                      );
                    }

                    final entry = movements[entryIndex];
                    final isPositive = entry.quantityMilli > 0;
                    final qtyText =
                        '${isPositive ? '+' : ''}'
                        '${Money.qty(entry.quantityMilli)}';
                    final qtyColor = isPositive ? sem.success : scheme.error;
                    final actorText =
                        (entry.actorDisplayName != null &&
                            entry.actorDisplayName!.isNotEmpty)
                        ? entry.actorDisplayName!
                        : _unknownActorPlaceholder;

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
                                  'المرجع: ${entry.referenceLabel}',
                                  style: textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                                Text(
                                  'المستخدم: $actorText',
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
