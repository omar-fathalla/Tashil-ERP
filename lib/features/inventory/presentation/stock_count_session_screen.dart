import 'dart:async' show unawaited;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/core/design/widgets/text_fields.dart';
import 'package:tashil_erp/core/money/money_math.dart';
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/features/inventory/domain/inventory_models.dart';
import 'package:tashil_erp/features/inventory/presentation/inventory_provider.dart';
import 'package:tashil_erp/features/products/domain/product_form_models.dart';
import 'package:tashil_erp/features/products/domain/product_search_models.dart';
import 'package:tashil_erp/features/products/presentation/product_search_provider.dart';
import 'package:tashil_erp/features/products/presentation/product_search_screen.dart';
import 'package:tashil_erp/features/scanning/barcode_scanner_listener.dart';
import 'package:tashil_erp/features/scanning/camera_barcode_scanner_screen.dart';

/// Live stock-count draft counting screen (`09-inventory.md Task 2`,
/// `TAS2-37`).
///
/// Works 100% offline: supports camera barcode scanning, Bluetooth/USB
/// keyboard-wedge scanners (`BarcodeScannerListener`), manual barcode entry,
/// and product picking. Draft edits never touch `sync_outbox` or
/// `local_stock_movements` until posted through [StockCountReviewScreen].
class StockCountSessionScreen extends ConsumerStatefulWidget {
  const new({
    super.key,
    required this.draftId,
    required this.branchId,
    required this.deviceId,
    required this.actorMemberId,
    this.categoryName,
  });

  final String draftId;
  final String branchId;
  final String deviceId;
  final String actorMemberId;
  final String? categoryName;

  @override
  ConsumerState<StockCountSessionScreen> createState() =>
      _StockCountSessionScreenState();
}

class _StockCountSessionScreenState
    extends ConsumerState<StockCountSessionScreen> {
  final _barcodeController = TextEditingController();
  bool _busy = false;
  String? _statusBanner;
  bool _statusIsError = false;

  @override
  void dispose() {
    _barcodeController.dispose();
    super.dispose();
  }

  Future<void> _handleBarcodeScan(
    String rawBarcode,
    StockCountDraft draft,
  ) async {
    final normalized = normalizeBarcodeInput(rawBarcode);
    if (normalized.isEmpty || _busy) return;

    setState(() {
      _busy = true;
      _statusBanner = null;
      _statusIsError = false;
    });
    try {
      final repo = ref.read(productSearchRepositoryProvider);
      final hit = await repo.lookupByBarcode(
        normalized,
        branchId: widget.branchId,
      );
      if (!mounted) return;
      if (hit == null) {
        setState(() {
          _statusBanner = 'الباركود $normalized غير مسجل في الأصناف.';
          _statusIsError = true;
        });
        return;
      }
      if (!hit.trackStock) {
        setState(() {
          _statusBanner = 'الصنف "${hit.name}" غير خاضع لتتبع المخزون.';
          _statusIsError = true;
        });
        return;
      }
      if (draft.categoryId != null &&
          draft.categoryId!.isNotEmpty &&
          hit.categoryId != draft.categoryId) {
        setState(() {
          _statusBanner =
              'الصنف "${hit.name}" لا ينتمي إلى التصنيف المحدد في هذا الجرد '
              'الجزئي.';
          _statusIsError = true;
        });
        return;
      }

      final incrementMilli = hit.matchedFactorMilli > 0
          ? hit.matchedFactorMilli
          : 1000;
      await ref
          .read(inventoryServiceProvider)
          .recordDraftCountItem(
            draftId: draft.id,
            productId: hit.productId,
            incrementByMilli: incrementMilli,
          );
      if (!mounted) return;
      _barcodeController.clear();
      setState(() {
        _statusBanner =
            'تم عدّ +${Money.qty(incrementMilli)} ${hit.baseUnitName} من '
            '"${hit.name}".';
        _statusIsError = false;
      });
    } on InventoryException catch (e) {
      if (!mounted) return;
      setState(() {
        _statusBanner = e.messageAr;
        _statusIsError = true;
      });
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _scanWithCamera(StockCountDraft draft) async {
    final event = await CameraBarcodeScannerScreen.scanOnce(
      context,
      title: 'مسح باركود للجرد',
    );
    if (!mounted || event == null) return;
    await _handleBarcodeScan(event.lookupBarcode, draft);
  }

  Future<void> _pickProductToAdd(StockCountDraft draft) async {
    ProductSearchHit? picked;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (routeContext) => ProductSearchScreen(
          onProductSelected: (hit) {
            picked = hit;
            Navigator.of(routeContext).pop();
          },
        ),
      ),
    );
    if (!mounted || picked == null) return;
    final hit = picked!;
    if (!hit.trackStock) {
      setState(() {
        _statusBanner = 'الصنف "${hit.name}" غير خاضع لتتبع المخزون.';
        _statusIsError = true;
      });
      return;
    }
    if (draft.categoryId != null &&
        draft.categoryId!.isNotEmpty &&
        hit.categoryId != draft.categoryId) {
      setState(() {
        _statusBanner =
            'الصنف "${hit.name}" خارج التصنيف المحدد لهذا الجرد الجزئي.';
        _statusIsError = true;
      });
      return;
    }
    await _promptExactCountDialog(
      draft: draft,
      productId: hit.productId,
      productName: hit.name,
      currentCountedMilli: draft.items
          .where((i) => i.productId == hit.productId)
          .firstOrNull
          ?.countedMilli,
    );
  }

  Future<void> _promptExactCountDialog({
    required StockCountDraft draft,
    required String productId,
    required String productName,
    int? currentCountedMilli,
  }) async {
    final confirmedMilli = await showDialog<int>(
      context: context,
      builder: (_) => _ExactCountDialog(
        productName: productName,
        initialCountedMilli: currentCountedMilli,
      ),
    );
    if (!mounted || confirmedMilli == null) return;
    await ref
        .read(inventoryServiceProvider)
        .recordDraftCountItem(
          draftId: draft.id,
          productId: productId,
          countedMilli: confirmedMilli,
        );
  }

  Future<void> _decrementItem(
    StockCountDraft draft,
    StockCountDraftItem item,
  ) async {
    final next = item.countedMilli >= 1000 ? item.countedMilli - 1000 : 0;
    await ref
        .read(inventoryServiceProvider)
        .recordDraftCountItem(
          draftId: draft.id,
          productId: item.productId,
          countedMilli: next,
        );
  }

  Future<void> _openVarianceReview(StockCountDraft draft) async {
    final posted = await Navigator.of(context).push<CommittedStockCount>(
      MaterialPageRoute<CommittedStockCount>(
        builder: (_) => StockCountReviewScreen(
          draft: draft,
          branchId: widget.branchId,
          deviceId: widget.deviceId,
          actorMemberId: widget.actorMemberId,
          categoryName: widget.categoryName,
        ),
      ),
    );
    if (!mounted || posted == null) return;
    Navigator.of(context).pop(posted);
  }

  @override
  Widget build(BuildContext context) {
    final draftsAsync = ref.watch(countDraftsStreamProvider(widget.branchId));
    final scheme = Theme.of(context).colorScheme;
    final sem = TashilSemanticColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return draftsAsync.when(
      loading: () =>
          const Scaffold(body: Center(child: DelayedLoadingIndicator())),
      error: (err, _) => Scaffold(
        appBar: AppBar(title: const Text('مسودة الجرد')),
        body: Center(child: Text('$err')),
      ),
      data: (drafts) {
        final draft = drafts.where((d) => d.id == widget.draftId).firstOrNull;
        if (draft == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('مسودة الجرد')),
            body: const Center(child: Text('تم اعتماد أو حذف مسودة الجرد.')),
          );
        }

        final scopeLabel =
            (widget.categoryName != null && widget.categoryName!.isNotEmpty)
            ? 'جرد جزئي: ${widget.categoryName}'
            : 'جرد كامل للفرع';

        return BarcodeScannerListener(
          onScan: (event) =>
              unawaited(_handleBarcodeScan(event.lookupBarcode, draft)),
          child: Scaffold(
            appBar: AppBar(
              title: Text(
                scopeLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              actions: [
                IconButton(
                  key: const Key('stock_count_pick_product_button'),
                  tooltip: 'اختيار صنف يدوياً',
                  icon: const Icon(Icons.playlist_add),
                  onPressed: () => unawaited(_pickProductToAdd(draft)),
                ),
              ],
            ),
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Barcode input + camera scan bar.
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    TashilSpacing.page,
                    TashilSpacing.sm,
                    TashilSpacing.page,
                    TashilSpacing.xs,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TashilTextField(
                          key: const Key('stock_count_barcode_field'),
                          controller: _barcodeController,
                          label: 'امسح أو اكتب الباركود',
                          leadingIcon: Icons.qr_code_2,
                          textDirection: TextDirection.ltr,
                        ),
                      ),
                      const SizedBox(width: TashilSpacing.xs),
                      IconButton.filledTonal(
                        key: const Key('stock_count_barcode_submit_button'),
                        tooltip: 'إضافة بالباركود',
                        onPressed: _busy
                            ? null
                            : () => unawaited(
                                _handleBarcodeScan(
                                  _barcodeController.text,
                                  draft,
                                ),
                              ),
                        icon: const Icon(Icons.add),
                      ),
                      const SizedBox(width: TashilSpacing.xs),
                      IconButton.filledTonal(
                        key: const Key('stock_count_camera_scan_button'),
                        tooltip: 'مسح بالكاميرا',
                        onPressed: _busy
                            ? null
                            : () => unawaited(_scanWithCamera(draft)),
                        icon: const Icon(Icons.qr_code_scanner),
                      ),
                    ],
                  ),
                ),

                if (_statusBanner != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: TashilSpacing.page,
                      vertical: TashilSpacing.xs,
                    ),
                    child: Card(
                      key: const Key('stock_count_status_banner'),
                      color: _statusIsError
                          ? scheme.errorContainer
                          : sem.successContainer,
                      child: Padding(
                        padding: const EdgeInsets.all(TashilSpacing.sm),
                        child: Text(
                          _statusBanner!,
                          style: textTheme.bodySmall?.copyWith(
                            color: _statusIsError
                                ? scheme.onErrorContainer
                                : sem.onSuccessContainer,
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
                  child: Text(
                    'الأصناف المعدودة (${draft.items.length}) · '
                    'مسودة محلية لا تتزامن قبل الاعتماد',
                    style: textTheme.labelMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),

                Expanded(
                  child: draft.items.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(TashilSpacing.page),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'امسح باركود الصنف أو أضف صنفاً لبدء العد.',
                                  key: const Key('stock_count_empty_items'),
                                  style: textTheme.titleMedium,
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: TashilSpacing.md),
                                FilledButton.tonalIcon(
                                  onPressed: () =>
                                      unawaited(_pickProductToAdd(draft)),
                                  icon: const Icon(Icons.add),
                                  label: const Text('اختيار صنف'),
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(
                            TashilSpacing.page,
                            TashilSpacing.xs,
                            TashilSpacing.page,
                            TashilSpacing.xl,
                          ),
                          itemCount: draft.items.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: TashilSpacing.xs),
                          itemBuilder: (context, index) {
                            final item = draft.items[index];
                            final diff = item.diffMilli;
                            final diffSign = diff > 0 ? '+' : '';
                            final diffColor = diff == 0
                                ? sem.success
                                : diff > 0
                                ? sem.warning
                                : scheme.error;

                            return Card(
                              key: Key('draft_count_item_${item.productId}'),
                              child: Padding(
                                padding: const EdgeInsets.all(TashilSpacing.md),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            item.productName,
                                            style: textTheme.titleSmall,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        IconButton(
                                          key: Key(
                                            'draft_item_remove_'
                                            '${item.productId}',
                                          ),
                                          tooltip: 'حذف من الجرد',
                                          icon: const Icon(
                                            Icons.delete_outline,
                                          ),
                                          onPressed: () => unawaited(
                                            ref
                                                .read(inventoryServiceProvider)
                                                .removeDraftCountItem(
                                                  draftId: draft.id,
                                                  productId: item.productId,
                                                ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            'المتوقع: '
                                            '${Money.qty(item.expectedMilli)}'
                                            ' · الفرق: '
                                            '$diffSign${Money.qty(diff)}',
                                            style: textTheme.bodySmall
                                                ?.copyWith(color: diffColor),
                                          ),
                                        ),
                                        IconButton.outlined(
                                          key: Key(
                                            'draft_item_dec_${item.productId}',
                                          ),
                                          icon: const Icon(Icons.remove),
                                          onPressed: item.countedMilli <= 0
                                              ? null
                                              : () => unawaited(
                                                  _decrementItem(draft, item),
                                                ),
                                        ),
                                        TextButton(
                                          key: Key(
                                            'draft_item_qty_${item.productId}',
                                          ),
                                          onPressed: () => unawaited(
                                            _promptExactCountDialog(
                                              draft: draft,
                                              productId: item.productId,
                                              productName: item.productName,
                                              currentCountedMilli:
                                                  item.countedMilli,
                                            ),
                                          ),
                                          child: Text(
                                            Bidi.ltr(
                                              Money.qty(item.countedMilli),
                                            ),
                                            style: textTheme.titleMedium,
                                          ),
                                        ),
                                        IconButton.outlined(
                                          key: Key(
                                            'draft_item_inc_${item.productId}',
                                          ),
                                          icon: const Icon(Icons.add),
                                          onPressed: () => unawaited(
                                            ref
                                                .read(inventoryServiceProvider)
                                                .recordDraftCountItem(
                                                  draftId: draft.id,
                                                  productId: item.productId,
                                                  incrementByMilli: 1000,
                                                ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),

                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.all(TashilSpacing.page),
                    child: FilledButton.icon(
                      key: const Key('stock_count_review_button'),
                      onPressed: draft.items.isEmpty
                          ? null
                          : () => unawaited(_openVarianceReview(draft)),
                      icon: const Icon(Icons.fact_check_outlined),
                      label: const Text('مراجعة الفروقات والاعتماد'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Live variance review & final confirmation screen (`TAS2-37` AC #2).
///
/// Re-reads current live `StockReader.availableMany` before displaying exact
/// integer variances (`diffMilli`, `diffValuePiastres`), surplus/shortage
/// totals, and posting via `InventoryService.postStockCount`.
class StockCountReviewScreen extends ConsumerStatefulWidget {
  const new({
    super.key,
    required this.draft,
    required this.branchId,
    required this.deviceId,
    required this.actorMemberId,
    this.categoryName,
  });

  final StockCountDraft draft;
  final String branchId;
  final String deviceId;
  final String actorMemberId;
  final String? categoryName;

  @override
  ConsumerState<StockCountReviewScreen> createState() =>
      _StockCountReviewScreenState();
}

class _StockCountReviewScreenState
    extends ConsumerState<StockCountReviewScreen> {
  late final TextEditingController _notesController;
  Map<String, int>? _liveExpectedByProduct;
  bool _posting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _notesController = TextEditingController(text: widget.draft.notes ?? '');
    unawaited(_loadLiveExpected());
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _loadLiveExpected() async {
    final map = await ref
        .read(stockReaderProvider)
        .availableMany(
          branchId: widget.branchId,
          productIds: widget.draft.items.map((i) => i.productId),
        );
    if (!mounted) return;
    setState(() => _liveExpectedByProduct = map);
  }

  Future<void> _confirmPost() async {
    if (_posting) return;
    setState(() {
      _posting = true;
      _error = null;
    });
    try {
      final committed = await ref
          .read(inventoryServiceProvider)
          .postStockCount(
            draftId: widget.draft.id,
            deviceId: widget.deviceId,
            postedBy: widget.actorMemberId,
            notes: _notesController.text,
          );
      if (!mounted) return;
      Navigator.of(context).pop(committed);
    } on InventoryException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.messageAr;
        _posting = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'تعذّر اعتماد الجرد: $e';
        _posting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sem = TashilSemanticColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    final expectedMap = _liveExpectedByProduct;

    if (expectedMap == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('مراجعة فروقات الجرد')),
        body: const Center(child: DelayedLoadingIndicator()),
      );
    }

    var diffLineCount = 0;
    var surplusPiastres = 0;
    var shortagePiastres = 0;
    final previewRows =
        <
          ({
            StockCountDraftItem item,
            int expectedMilli,
            int diffMilli,
            int diffValuePiastres,
          })
        >[];

    for (final item in widget.draft.items) {
      final expected = expectedMap[item.productId] ?? item.expectedMilli;
      final diff = item.countedMilli - expected;
      final diffVal = roundMulDiv(item.unitCost, diff, 1000);
      if (diff != 0) diffLineCount++;
      if (diffVal > 0) surplusPiastres += diffVal;
      if (diffVal < 0) shortagePiastres += diffVal;
      previewRows.add((
        item: item,
        expectedMilli: expected,
        diffMilli: diff,
        diffValuePiastres: diffVal,
      ));
    }
    final netDiffPiastres = surplusPiastres + shortagePiastres;

    return Scaffold(
      appBar: AppBar(title: const Text('مراجعة فروقات الجرد')),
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
              key: const Key('stock_count_review_summary'),
              child: Padding(
                padding: const EdgeInsets.all(TashilSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'إجمالي الأصناف: ${previewRows.length} · '
                            'بفروقات: $diffLineCount',
                            style: textTheme.labelLarge,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: TashilSpacing.xs),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'صافي قيمة الفروقات',
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        MoneyText(
                          netDiffPiastres,
                          style: textTheme.titleMedium?.copyWith(
                            color: netDiffPiastres < 0
                                ? scheme.error
                                : netDiffPiastres > 0
                                ? sem.success
                                : scheme.onSurface,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: TashilSpacing.xs),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'الزيادة: ${Money.format(surplusPiastres)}',
                            style: textTheme.bodySmall?.copyWith(
                              color: sem.success,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: TashilSpacing.xs),
                        Expanded(
                          child: Text(
                            'العجز: ${Money.format(shortagePiastres)}',
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.error,
                            ),
                            textAlign: TextAlign.end,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ],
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
              key: const Key('stock_count_review_notes_field'),
              controller: _notesController,
              label: 'ملاحظات الجرد (اختياري)',
              maxLines: 2,
            ),
          ),

          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: TashilSpacing.page,
                vertical: TashilSpacing.xs,
              ),
              child: Text(
                _error!,
                style: textTheme.bodySmall?.copyWith(color: scheme.error),
              ),
            ),

          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(
                TashilSpacing.page,
                TashilSpacing.xs,
                TashilSpacing.page,
                TashilSpacing.xl,
              ),
              itemCount: previewRows.length,
              separatorBuilder: (_, _) =>
                  const SizedBox(height: TashilSpacing.xs),
              itemBuilder: (context, index) {
                final row = previewRows[index];
                final hasDiff = row.diffMilli != 0;
                final diffSign = row.diffMilli > 0 ? '+' : '';
                return Card(
                  key: Key('review_line_${row.item.productId}'),
                  child: Padding(
                    padding: const EdgeInsets.all(TashilSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                row.item.productName,
                                style: textTheme.titleSmall,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: TashilSpacing.xs),
                            MoneyText(
                              row.diffValuePiastres,
                              style: textTheme.titleSmall?.copyWith(
                                color: row.diffMilli < 0
                                    ? scheme.error
                                    : row.diffMilli > 0
                                    ? sem.success
                                    : scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: TashilSpacing.xs),
                        Text(
                          'المتوقع: ${Money.qty(row.expectedMilli)} · '
                          'المعدود: ${Money.qty(row.item.countedMilli)} · '
                          'الفرق: $diffSign${Money.qty(row.diffMilli)}',
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: TashilSpacing.xs),
                        Text(
                          hasDiff
                              ? 'سيتم تسجيل حركة تسوية جرد (COUNT) بالفرق فقط.'
                              : 'مطابق — لن يتم تسجيل حركة مخزون لهذا الصنف.',
                          style: textTheme.labelSmall?.copyWith(
                            color: hasDiff ? sem.warning : sem.success,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(TashilSpacing.page),
              child: FilledButton.icon(
                key: const Key('stock_count_confirm_post_button'),
                onPressed: _posting ? null : () => unawaited(_confirmPost()),
                icon: const Icon(Icons.check_circle_outline),
                label: Text(
                  _posting ? 'جارٍ الاعتماد...' : 'اعتماد الجرد نهائياً',
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ExactCountDialog extends StatefulWidget {
  const new({required this.productName, this.initialCountedMilli});

  final String productName;
  final int? initialCountedMilli;

  @override
  State<_ExactCountDialog> createState() => _ExactCountDialogState();
}

class _ExactCountDialogState extends State<_ExactCountDialog> {
  late final TextEditingController _controller;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.initialCountedMilli == null
          ? ''
          : Money.qty(widget.initialCountedMilli!),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.productName,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      content: TashilTextField(
        key: const Key('stock_count_exact_qty_field'),
        controller: _controller,
        label: 'الكمية المعدودة فعلياً',
        errorText: _errorText,
        textDirection: TextDirection.ltr,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          key: const Key('stock_count_exact_qty_save'),
          onPressed: () {
            final parsed = parseQuantityToMilli(_controller.text);
            if (parsed == null || parsed < 0) {
              setState(() => _errorText = 'أدخل كمية صحيحة (0 أو أكبر).');
              return;
            }
            Navigator.of(context).pop(parsed);
          },
          child: const Text('حفظ'),
        ),
      ],
    );
  }
}
