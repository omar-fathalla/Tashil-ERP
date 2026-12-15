import 'dart:async' show unawaited;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/core/design/widgets/text_fields.dart';
import 'package:tashil_erp/core/sync/sync_provider.dart';
import 'package:tashil_erp/features/catalog/presentation/category_filter_bar.dart';
import 'package:tashil_erp/features/products/domain/product_form_models.dart';
import 'package:tashil_erp/features/products/domain/product_search_models.dart';
import 'package:tashil_erp/features/products/presentation/barcode_label_sheet.dart';
import 'package:tashil_erp/features/products/presentation/duplicate_barcode_conflict_dialog.dart';
import 'package:tashil_erp/features/products/presentation/product_form_provider.dart';
import 'package:tashil_erp/features/products/presentation/product_form_screen.dart';
import 'package:tashil_erp/features/products/presentation/product_search_provider.dart';
import 'package:tashil_erp/features/scanning/barcode_scanner_listener.dart';
import 'package:tashil_erp/features/scanning/camera_barcode_scanner_screen.dart';

/// Fast offline-first product search screen by Arabic/English name (FTS5) and
/// exact barcode (`TAS2-12`, `docs/plan/steps/07-products.md`).
///
/// Works 100% offline against Drift (`products_fts` + `product_barcodes`).
class ProductSearchScreen extends ConsumerStatefulWidget {
  const new({super.key, this.onProductSelected});

  /// Optional selection callback (e.g. when launched from POS or receiving).
  /// When `null`, tapping a product opens its read-only details sheet.
  final ValueChanged<ProductSearchHit>? onProductSelected;

  @override
  ConsumerState<ProductSearchScreen> createState() =>
      _ProductSearchScreenState();
}

class _ProductSearchScreenState extends ConsumerState<ProductSearchScreen> {
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(
      text: ref.read(productSearchQueryProvider),
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    ref.read(productSearchQueryProvider.notifier).updateQuery(value);
  }

  void _applyScannedCode(String code) {
    _searchController.text = code;
    _onQueryChanged(code);
  }

  Future<void> _scanToSearch() async {
    final event = await CameraBarcodeScannerScreen.scanOnce(
      context,
      title: 'مسح للبحث عن صنف',
    );
    if (!mounted || event == null) return;
    _applyScannedCode(event.lookupBarcode);
  }

  Future<void> _openProductForm({
    String? productId,
    String? resolvingPendingProductId,
  }) async {
    final saved = await Navigator.of(context).push<SavedProductResult>(
      MaterialPageRoute<SavedProductResult>(
        builder: (_) => ProductFormScreen(
          productId: productId,
          resolvingPendingProductId: resolvingPendingProductId,
        ),
      ),
    );
    if (!mounted || saved == null) return;
    ref.invalidate(productSearchResultsProvider);
  }

  Future<void> _openPendingConflictDialog(
    PendingProductConflict pending,
  ) async {
    final action = await showDuplicateBarcodeConflictDialog(
      context,
      conflict: pending.conflict,
      pendingProductName: pending.pendingProductName,
    );
    if (!mounted || action != DuplicateBarcodeConflictAction.editExisting) {
      return;
    }
    await _openProductForm(
      productId: pending.conflict.existingProductId,
      resolvingPendingProductId: pending.pendingProductId,
    );
  }

  Future<void> _openBarcodeLabelSheet(
    ProductDetailsView details, {
    required bool canEdit,
    required bool isOnline,
  }) async {
    final result = await BarcodeLabelPrintSheet.show(
      context,
      sheet: BarcodeLabelPrintSheet.fromProductDetails(
        details,
        canEditProduct: canEdit,
        isOnline: isOnline,
        onOpenEditProduct: () =>
            unawaited(_openProductForm(productId: details.summary.productId)),
      ),
    );
    if (!mounted || result == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.copiesPrinted == 1
              ? 'تمت طباعة ليبل الباركود بنجاح.'
              : 'تمت طباعة ${result.copiesPrinted} ليبل باركود بنجاح.',
        ),
      ),
    );
  }

  Future<void> _openDetailsSheet(ProductSearchHit hit) async {
    final branchId = ref.read(deviceActivationProvider).identity?.branchId;
    final details = await ref
        .read(productSearchRepositoryProvider)
        .getProductDetails(hit.productId, branchId: branchId);
    if (!mounted || details == null) return;
    final canEdit = ref.read(canEditProductsProvider);
    final isOnline = ref.read(isOnlineProvider);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => _ProductDetailsSheet(
        details: details,
        canEdit: canEdit,
        isOnline: isOnline,
        onPrintLabel: () {
          Navigator.of(sheetContext).pop();
          unawaited(
            _openBarcodeLabelSheet(
              details,
              canEdit: canEdit,
              isOnline: isOnline,
            ),
          );
        },
        onEdit: () {
          Navigator.of(sheetContext).pop();
          unawaited(_openProductForm(productId: hit.productId));
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final query = ref.watch(productSearchQueryProvider);
    final selectedCategoryId = ref.watch(productSearchCategoryProvider);
    final resultsAsync = ref.watch(productSearchResultsProvider);
    final canEdit = ref.watch(canEditProductsProvider);
    final isOnline = ref.watch(isOnlineProvider);
    final pendingConflicts =
        ref.watch(pendingProductConflictsProvider).value ??
        const <PendingProductConflict>[];
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return BarcodeScannerListener(
      onScan: (event) => _applyScannedCode(event.lookupBarcode),
      child: Scaffold(
        appBar: AppBar(
          title: const Text('الأصناف والبحث'),
          actions: [
            if (canEdit && widget.onProductSelected == null)
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  end: TashilSpacing.sm,
                ),
                child: FilledButton.tonalIcon(
                  key: const Key('product_search_add_button'),
                  onPressed: _openProductForm,
                  icon: const Icon(Icons.add),
                  label: const Text('إضافة صنف'),
                ),
              ),
          ],
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (canEdit && widget.onProductSelected == null && !isOnline)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  TashilSpacing.page,
                  TashilSpacing.sm,
                  TashilSpacing.page,
                  0,
                ),
                child: Card(
                  key: const Key('product_search_offline_add_banner'),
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
                            'أنت غير متصل — يمكنك إضافة أصناف جديدة وستُزامن '
                            'تلقائياً عند عودة الاتصال، '
                            'والبحث يعمل بدون إنترنت.',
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
            if (canEdit &&
                widget.onProductSelected == null &&
                pendingConflicts.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  TashilSpacing.page,
                  TashilSpacing.sm,
                  TashilSpacing.page,
                  0,
                ),
                child: Card(
                  key: const Key('product_search_conflict_banner'),
                  color: scheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(TashilSpacing.sm),
                    child: Row(
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          color: scheme.onErrorContainer,
                        ),
                        const SizedBox(width: TashilSpacing.sm),
                        Expanded(
                          child: Text(
                            pendingConflicts.length == 1
                                ? 'يوجد تعارض باركود لصنف مضاف بدون إنترنت.'
                                : 'يوجد ${pendingConflicts.length} تعارضات '
                                      'باركود لأصناف مضافة بدون إنترنت.',
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onErrorContainer,
                            ),
                          ),
                        ),
                        const SizedBox(width: TashilSpacing.xs),
                        FilledButton.tonal(
                          key: const Key('product_search_resolve_conflict_btn'),
                          onPressed: () => unawaited(
                            _openPendingConflictDialog(pendingConflicts.first),
                          ),
                          child: const Text(
                            'حل التعارض',
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                TashilSpacing.page,
                TashilSpacing.md,
                TashilSpacing.page,
                TashilSpacing.sm,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TashilTextField(
                      key: const Key('product_search_field'),
                      controller: _searchController,
                      label: 'ابحث بالاسم أو الباركود أو الكود',
                      leadingIcon: Icons.search,
                      clearable: true,
                      onChanged: _onQueryChanged,
                    ),
                  ),
                  const SizedBox(width: TashilSpacing.xs),
                  IconButton.filledTonal(
                    key: const Key('product_search_scan_button'),
                    tooltip: 'مسح الباركود بالكاميرا',
                    onPressed: _scanToSearch,
                    icon: const Icon(Icons.qr_code_scanner),
                  ),
                ],
              ),
            ),
            CategoryFilterBar(
              selectedCategoryId: selectedCategoryId,
              onSelected: (catId) => ref
                  .read(productSearchCategoryProvider.notifier)
                  .select(catId),
            ),
            const SizedBox(height: TashilSpacing.xs),
            Expanded(
              child: resultsAsync.when(
                loading: () => const Center(child: DelayedLoadingIndicator()),
                error: (error, _) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(TashilSpacing.page),
                    child: Text('تعذّر البحث في الأصناف: $error'),
                  ),
                ),
                data: (hits) {
                  if (hits.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(TashilSpacing.xl),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              query.trim().isEmpty
                                  ? Icons.inventory_2_outlined
                                  : Icons.search_off_outlined,
                              size: 40,
                              color: scheme.onSurfaceVariant,
                            ),
                            const SizedBox(height: TashilSpacing.md),
                            Text(
                              query.trim().isEmpty
                                  ? 'لا توجد أصناف مسجلة بعد'
                                  : 'لا توجد نتائج مطابقة للبحث',
                              key: const Key('product_search_empty_state'),
                              style: textTheme.titleMedium,
                              textAlign: TextAlign.center,
                            ),
                            if (query.trim().isNotEmpty) ...[
                              const SizedBox(height: TashilSpacing.xs),
                              Text(
                                'جرّب جزءاً آخر من الاسم أو امسح الباركود.',
                                style: textTheme.bodyMedium?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ],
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
                    itemCount: hits.length + 1,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: TashilSpacing.xs),
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return Padding(
                          padding: const EdgeInsets.only(
                            bottom: TashilSpacing.xs,
                          ),
                          child: Text(
                            query.trim().isEmpty
                                ? 'الأصناف (${hits.length})'
                                : 'نتائج البحث (${hits.length})',
                            key: const Key('product_search_result_count'),
                            style: textTheme.labelLarge?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        );
                      }
                      final hit = hits[index - 1];
                      return _ProductSearchCard(
                        hit: hit,
                        onTap: () {
                          final callback = widget.onProductSelected;
                          if (callback != null) {
                            callback(hit);
                          } else {
                            unawaited(_openDetailsSheet(hit));
                          }
                        },
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProductSearchCard extends StatelessWidget {
  const new({required this.hit, required this.onTap});

  final ProductSearchHit hit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sem = TashilSemanticColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    final stockQty = hit.availableStockMilli == null
        ? null
        : formatQuantityMilli(hit.availableStockMilli!);
    final showAlertBadge = hit.isOutOfStock || hit.isLowStock;
    final subtitleParts = <String>[
      if (hit.matchKind == ProductMatchKind.exactBarcode &&
          hit.matchedBarcode != null)
        'باركود: ${Bidi.ltr(hit.matchedBarcode!)}',
      if (hit.categoryName != null && hit.categoryName!.isNotEmpty)
        hit.categoryName!,
      if (hit.sku != null && hit.sku!.isNotEmpty) 'كود: ${Bidi.ltr(hit.sku!)}',
      if (hit.trackStock && stockQty != null)
        'المتاح: $stockQty ${hit.baseUnitName}',
      if (hit.isWeighed) 'موزون',
    ];

    return Card(
      key: Key('product_search_hit_${hit.productId}'),
      child: ListTile(
        leading: Icon(
          hit.matchKind == ProductMatchKind.exactBarcode
              ? Icons.qr_code_scanner
              : hit.isWeighed
              ? Icons.scale_outlined
              : Icons.inventory_2_outlined,
          color: hit.isOutOfStock
              ? scheme.error
              : hit.isLowStock
              ? sem.warning
              : scheme.primary,
        ),
        title: Text(hit.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (subtitleParts.isNotEmpty)
              Text(
                subtitleParts.join(' · '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            if (hit.isPendingSync) ...[
              const SizedBox(height: TashilSpacing.xs),
              Container(
                key: Key('product_pending_sync_badge_${hit.productId}'),
                padding: const EdgeInsets.symmetric(
                  horizontal: TashilSpacing.sm,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(TashilRadius.small),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.sync_outlined,
                      size: 14,
                      color: scheme.onSecondaryContainer,
                    ),
                    const SizedBox(width: TashilSpacing.xs),
                    Flexible(
                      child: Text(
                        'بانتظار المزامنة',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.labelSmall?.copyWith(
                          color: scheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (showAlertBadge) ...[
              const SizedBox(height: TashilSpacing.xs),
              Container(
                key: Key('product_low_stock_badge_${hit.productId}'),
                padding: const EdgeInsets.symmetric(
                  horizontal: TashilSpacing.sm,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: hit.isOutOfStock
                      ? scheme.errorContainer
                      : sem.warningContainer,
                  borderRadius: BorderRadius.circular(TashilRadius.small),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      hit.isOutOfStock
                          ? Icons.error_outline
                          : Icons.warning_amber_rounded,
                      size: 14,
                      color: hit.isOutOfStock
                          ? scheme.onErrorContainer
                          : sem.onWarningContainer,
                    ),
                    const SizedBox(width: TashilSpacing.xs),
                    Flexible(
                      child: Text(
                        hit.isOutOfStock ? 'نفد المخزون' : 'مخزون منخفض',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.labelSmall?.copyWith(
                          color: hit.isOutOfStock
                              ? scheme.onErrorContainer
                              : sem.onWarningContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            MoneyText(hit.resolvedPrice, style: textTheme.titleSmall),
            if (hit.displayUnitName.isNotEmpty)
              Text(
                '/ ${hit.displayUnitName}',
                style: textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
        onTap: onTap,
      ),
    );
  }
}

class _ProductDetailsSheet extends StatelessWidget {
  const new({
    required this.details,
    required this.canEdit,
    required this.isOnline,
    required this.onPrintLabel,
    required this.onEdit,
  });

  final ProductDetailsView details;
  final bool canEdit;
  final bool isOnline;
  final VoidCallback onPrintLabel;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final summary = details.summary;
    final availQty = summary.availableStockMilli == null
        ? null
        : formatQuantityMilli(summary.availableStockMilli!);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          TashilSpacing.page,
          0,
          TashilSpacing.page,
          TashilSpacing.xl,
        ),
        child: SingleChildScrollView(
          key: const Key('product_details_sheet'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(summary.name, style: textTheme.titleLarge),
              if (summary.nameEn != null && summary.nameEn!.isNotEmpty) ...[
                const SizedBox(height: TashilSpacing.xs),
                Text(
                  Bidi.ltr(summary.nameEn!),
                  style: textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: TashilSpacing.md),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(TashilSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'السعر (${summary.baseUnitName})',
                              style: textTheme.bodyMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          MoneyText(
                            details.branchBasePrice ?? summary.baseSellingPrice,
                            style: textTheme.titleMedium,
                          ),
                        ],
                      ),
                      if (summary.trackStock && availQty != null) ...[
                        const SizedBox(height: TashilSpacing.xs),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'الرصيد المتاح',
                                style: textTheme.bodyMedium?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            Text(
                              '$availQty ${summary.baseUnitName}',
                              style: textTheme.titleSmall?.copyWith(
                                color: summary.isLowStock
                                    ? scheme.error
                                    : scheme.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (details.units.isNotEmpty) ...[
                const SizedBox(height: TashilSpacing.md),
                Text('وحدات العبوة', style: textTheme.titleSmall),
                const SizedBox(height: TashilSpacing.xs),
                for (final unit in details.units)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(unit.name),
                    subtitle: Text(
                      'المعامل: ${formatQuantityMilli(unit.factorMilli)} '
                      '${summary.baseUnitName}',
                    ),
                    trailing: MoneyText(
                      unit.resolvedPrice,
                      style: textTheme.titleSmall,
                    ),
                  ),
              ],
              if (details.barcodes.isNotEmpty) ...[
                const SizedBox(height: TashilSpacing.md),
                Text('أكواد الباركود', style: textTheme.titleSmall),
                const SizedBox(height: TashilSpacing.xs),
                for (final barcode in details.barcodes)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.qr_code_2_outlined),
                    title: Text(Bidi.ltr(barcode.barcode)),
                    subtitle: Text(
                      barcode.productUnitName ?? summary.baseUnitName,
                    ),
                  ),
              ],
              const SizedBox(height: TashilSpacing.md),
              OutlinedButton.icon(
                key: const Key('product_details_print_label_button'),
                onPressed: onPrintLabel,
                icon: const Icon(Icons.print_outlined),
                label: const Text('طباعة باركود'),
              ),
              if (canEdit) ...[
                const SizedBox(height: TashilSpacing.sm),
                FilledButton.tonalIcon(
                  key: const Key('product_details_edit_button'),
                  onPressed: isOnline ? onEdit : null,
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('تعديل الصنف'),
                ),
                if (!isOnline) ...[
                  const SizedBox(height: TashilSpacing.xs),
                  Text(
                    'تعديل الأصناف يتطلب اتصالاً بالإنترنت.',
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}
