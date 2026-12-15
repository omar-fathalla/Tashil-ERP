import 'dart:async' show unawaited;

import 'package:drift/drift.dart' show OrderingTerm;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/button_group.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/core/design/widgets/text_fields.dart';
import 'package:tashil_erp/core/money/money_math.dart';
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/features/inventory/domain/inventory_models.dart';
import 'package:tashil_erp/features/inventory/presentation/inventory_provider.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_count_session_screen.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_ledger_provider.dart';
import 'package:tashil_erp/features/products/domain/product_form_models.dart';
import 'package:tashil_erp/features/products/domain/product_search_models.dart';
import 'package:tashil_erp/features/products/presentation/product_search_screen.dart';

/// Active tab on [InventoryOperationsScreen] (`TAS2-37`).
enum InventoryOpsTab {
  counts('الجرد'),
  waste('التالف'),
  opening('أول المدة'),
  report('التقرير');

  new(this.labelAr);

  final String labelAr;
}

enum _ReportFilter {
  all('الكل'),
  counts('الجرد'),
  waste('التالف'),
  opening('أول المدة');

  new(this.labelAr);

  final String labelAr;
}

/// Inventory count, manual waste/shrinkage, opening balance, and adjustments
/// report screen (`09-inventory.md`, `TAS2-37`).
///
/// Every write flows strictly through `InventoryService` -> [DocumentCommitter]
/// (zero direct stock mutations).
class InventoryOperationsScreen extends ConsumerStatefulWidget {
  const new({
    super.key,
    this.branchId,
    this.deviceId,
    this.actorMemberId,
    this.initialTab = InventoryOpsTab.counts,
  });

  final String? branchId;
  final String? deviceId;
  final String? actorMemberId;
  final InventoryOpsTab initialTab;

  @override
  ConsumerState<InventoryOperationsScreen> createState() =>
      _InventoryOperationsScreenState();
}

class _InventoryOperationsScreenState
    extends ConsumerState<InventoryOperationsScreen> {
  late InventoryOpsTab _activeTab;
  _ReportFilter _reportFilter = _ReportFilter.all;

  // Waste form state.
  WasteReason _wasteReason = WasteReason.damaged;
  final List<_WasteDraftLine> _wasteLines = <_WasteDraftLine>[];
  final _wasteNotesController = TextEditingController();
  bool _submittingWaste = false;
  String? _wasteError;

  // Opening balance form state.
  final List<_OpeningDraftLine> _openingLines = <_OpeningDraftLine>[];
  final _openingNotesController = TextEditingController();
  bool _submittingOpening = false;
  String? _openingError;

  // Cached lookup maps loaded from local Drift tables.
  Map<String, String> _categoryNames = const <String, String>{};
  Map<String, String> _memberNames = const <String, String>{};

  @override
  void initState() {
    super.initState();
    _activeTab = widget.initialTab;
    unawaited(_loadLookups());
  }

  @override
  void dispose() {
    _wasteNotesController.dispose();
    _openingNotesController.dispose();
    super.dispose();
  }

  Future<void> _loadLookups() async {
    final db = ref.read(appDatabaseProvider);
    final categories =
        await (db.select(db.categories)
              ..where((c) => c.deletedAt.isNull())
              ..orderBy([(c) => OrderingTerm.asc(c.name)]))
            .get();
    final members = await db.select(db.members).get();
    if (!mounted) return;
    setState(() {
      _categoryNames = <String, String>{
        for (final c in categories) c.id: c.name,
      };
      _memberNames = <String, String>{
        for (final m in members) m.id: m.displayName,
      };
    });
  }

  String? _resolveDeviceId() {
    final explicit = widget.deviceId?.trim();
    if (explicit != null && explicit.isNotEmpty) return explicit;
    final id = ref.read(deviceActivationProvider).identity?.deviceId;
    return (id != null && id.isNotEmpty) ? id : null;
  }

  String? _resolveActorMemberId() {
    final explicit = widget.actorMemberId?.trim();
    if (explicit != null && explicit.isNotEmpty) return explicit;
    final id = ref.read(memberSessionProvider).activeMember?.id;
    return (id != null && id.isNotEmpty) ? id : null;
  }

  Future<void> _startNewCountDraft(String branchId) async {
    final deviceId = _resolveDeviceId();
    final actorId = _resolveActorMemberId();
    if (deviceId == null || actorId == null) {
      _showSnack('يرجى تسجيل دخول موظف وتفعيل الجهاز لبدء الجرد.');
      return;
    }

    final created = await showDialog<({String? categoryId, String notes})>(
      context: context,
      builder: (_) => _NewCountDraftDialog(categoryNames: _categoryNames),
    );
    if (!mounted || created == null) return;

    final draft = await ref
        .read(inventoryServiceProvider)
        .createCountDraft(
          branchId: branchId,
          createdBy: actorId,
          categoryId: created.categoryId,
          notes: created.notes,
        );
    if (!mounted) return;
    await _openCountSession(
      draft: draft,
      branchId: branchId,
      deviceId: deviceId,
      actorId: actorId,
    );
  }

  Future<void> _openCountSession({
    required StockCountDraft draft,
    required String branchId,
    required String deviceId,
    required String actorId,
  }) async {
    final posted = await Navigator.of(context).push<CommittedStockCount>(
      MaterialPageRoute<CommittedStockCount>(
        builder: (_) => StockCountSessionScreen(
          draftId: draft.id,
          branchId: branchId,
          deviceId: deviceId,
          actorMemberId: actorId,
          categoryName: draft.categoryId == null
              ? null
              : _categoryNames[draft.categoryId!],
        ),
      ),
    );
    if (!mounted || posted == null) return;
    _showSnack('تم اعتماد الجرد (${posted.diffLineCount} أصناف بها فروقات).');
    setState(() => _activeTab = InventoryOpsTab.report);
  }

  Future<void> _pickProductForWaste() async {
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
      setState(
        () => _wasteError = 'الصنف "${hit.name}" غير خاضع لتتبع المخزون.',
      );
      return;
    }

    final qtyMilli = await showDialog<int>(
      context: context,
      builder: (_) =>
          _WasteQtyDialog(productName: hit.name, unitName: hit.baseUnitName),
    );
    if (!mounted || qtyMilli == null) return;

    final db = ref.read(appDatabaseProvider);
    final prodRow = await (db.select(
      db.products,
    )..where((p) => p.id.equals(hit.productId))).getSingleOrNull();
    final unitCost = prodRow?.costPrice ?? 0;
    if (!mounted) return;
    setState(() {
      _wasteError = null;
      final existingIdx = _wasteLines.indexWhere(
        (l) => l.productId == hit.productId,
      );
      final updated = _WasteDraftLine(
        productId: hit.productId,
        productName: hit.name,
        unitName: hit.baseUnitName,
        quantityMilli: existingIdx >= 0
            ? _wasteLines[existingIdx].quantityMilli + qtyMilli
            : qtyMilli,
        unitCostPiastres: unitCost,
      );
      if (existingIdx >= 0) {
        _wasteLines[existingIdx] = updated;
      } else {
        _wasteLines.add(updated);
      }
    });
  }

  Future<void> _submitWaste(String branchId) async {
    if (_submittingWaste) return;
    final deviceId = _resolveDeviceId();
    final actorId = _resolveActorMemberId();
    if (deviceId == null || actorId == null) {
      setState(
        () => _wasteError = 'يرجى تسجيل دخول موظف وتفعيل الجهاز قبل التسجيل.',
      );
      return;
    }
    if (_wasteLines.isEmpty) {
      setState(() => _wasteError = 'أضف صنفاً واحداً على الأقل.');
      return;
    }

    setState(() {
      _submittingWaste = true;
      _wasteError = null;
    });
    try {
      await ref
          .read(inventoryServiceProvider)
          .commitStockWaste(
            branchId: branchId,
            deviceId: deviceId,
            createdBy: actorId,
            reason: _wasteReason,
            notes: _wasteNotesController.text,
            lines: [
              for (final line in _wasteLines)
                StockWasteLineInput(
                  productId: line.productId,
                  quantityMilli: line.quantityMilli,
                ),
            ],
          );
      if (!mounted) return;
      setState(() {
        _wasteLines.clear();
        _wasteNotesController.clear();
        _submittingWaste = false;
        _activeTab = InventoryOpsTab.report;
      });
      _showSnack('تم تسجيل مستند التالف / التسوية بنجاح.');
    } on InventoryException catch (e) {
      if (!mounted) return;
      setState(() {
        _wasteError = e.messageAr;
        _submittingWaste = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _wasteError = 'تعذّر تسجيل التالف: $e';
        _submittingWaste = false;
      });
    }
  }

  Future<void> _pickProductForOpening() async {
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
      setState(
        () => _openingError = 'الصنف "${hit.name}" غير خاضع لتتبع المخزون.',
      );
      return;
    }

    final db = ref.read(appDatabaseProvider);
    final prodRow = await (db.select(
      db.products,
    )..where((p) => p.id.equals(hit.productId))).getSingleOrNull();
    if (!mounted) return;

    final confirmed = await showDialog<({int qtyMilli, int costPiastres})>(
      context: context,
      builder: (_) => _OpeningLineDialog(
        productName: hit.name,
        unitName: hit.baseUnitName,
        initialCostPiastres: prodRow?.costPrice ?? 0,
      ),
    );
    if (!mounted || confirmed == null) return;

    setState(() {
      _openingError = null;
      final existingIdx = _openingLines.indexWhere(
        (l) => l.productId == hit.productId,
      );
      final updated = _OpeningDraftLine(
        productId: hit.productId,
        productName: hit.name,
        unitName: hit.baseUnitName,
        quantityMilli: existingIdx >= 0
            ? _openingLines[existingIdx].quantityMilli + confirmed.qtyMilli
            : confirmed.qtyMilli,
        unitCostPiastres: confirmed.costPiastres,
      );
      if (existingIdx >= 0) {
        _openingLines[existingIdx] = updated;
      } else {
        _openingLines.add(updated);
      }
    });
  }

  Future<void> _submitOpeningBalance(String branchId) async {
    if (_submittingOpening) return;
    final deviceId = _resolveDeviceId();
    final actorId = _resolveActorMemberId();
    if (deviceId == null || actorId == null) {
      setState(
        () =>
            _openingError = 'يرجى تسجيل دخول موظف وتفعيل الجهاز قبل الاعتماد.',
      );
      return;
    }
    if (_openingLines.isEmpty) {
      setState(() => _openingError = 'أضف صنفاً واحداً على الأقل.');
      return;
    }

    setState(() {
      _submittingOpening = true;
      _openingError = null;
    });
    try {
      await ref
          .read(inventoryServiceProvider)
          .commitOpeningBalance(
            branchId: branchId,
            deviceId: deviceId,
            createdBy: actorId,
            notes: _openingNotesController.text,
            lines: [
              for (final line in _openingLines)
                OpeningBalanceLineInput(
                  productId: line.productId,
                  quantityMilli: line.quantityMilli,
                  unitCost: line.unitCostPiastres,
                ),
            ],
          );
      if (!mounted) return;
      setState(() {
        _openingLines.clear();
        _openingNotesController.clear();
        _submittingOpening = false;
        _activeTab = InventoryOpsTab.report;
      });
      _showSnack('تم اعتماد رصيد أول المدة بنجاح.');
    } on InventoryException catch (e) {
      if (!mounted) return;
      setState(() {
        _openingError = e.messageAr;
        _submittingOpening = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _openingError = 'تعذّر اعتماد رصيد أول المدة: $e';
        _submittingOpening = false;
      });
    }
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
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

  static String _shortId(String id) {
    final trimmed = id.trim();
    if (trimmed.length <= 8) return trimmed;
    return trimmed.substring(trimmed.length - 8);
  }

  void _showReportDetailsSheet(_AdjustmentReportRow row) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          key: const Key('adjustment_report_detail_sheet'),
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
              Text(row.title, style: textTheme.titleMedium),
              const SizedBox(height: TashilSpacing.xs),
              Text(
                'المرجع: ${Bidi.ltr('#${_shortId(row.id)}')} · '
                'المستخدم: ${_memberNames[row.createdBy] ?? '—'}',
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              if (row.notes != null && row.notes!.isNotEmpty) ...[
                const SizedBox(height: TashilSpacing.xs),
                Text(row.notes!, style: textTheme.bodySmall),
              ],
              const SizedBox(height: TashilSpacing.md),
              for (final line in row.detailLines) ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        line.label,
                        style: textTheme.bodySmall,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: TashilSpacing.xs),
                    MoneyText(line.valuePiastres, style: textTheme.labelMedium),
                  ],
                ),
                const SizedBox(height: TashilSpacing.xs),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canView = ref.watch(canViewInventoryProvider);
    final canCount = ref.watch(canCountInventoryProvider);
    final canAdjust = ref.watch(canAdjustInventoryProvider);
    final defaultBranchId = ref.watch(activeInventoryBranchIdProvider);
    final branchId = widget.branchId ?? defaultBranchId;
    final textTheme = Theme.of(context).textTheme;

    if (!canView && !canCount && !canAdjust) {
      return Scaffold(
        appBar: AppBar(title: const Text('الجرد والتسويات والتالف')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(TashilSpacing.page),
            child: Text(
              'لا تملك صلاحية إدارة الجرد أو التسويات المخزنية.',
              key: const Key('inventory_ops_no_permission'),
              style: textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    if (branchId == null || branchId.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('الجرد والتسويات والتالف')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(TashilSpacing.page),
            child: Text(
              'الجهاز غير مربوط بفرع حالياً — يرجى تفعيل الجهاز أولاً.',
              key: const Key('inventory_ops_unactivated_state'),
              style: textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('الجرد والتسويات والتالف')),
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
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ButtonGroup<InventoryOpsTab>(
                key: const Key('inventory_ops_tab_group'),
                variant: ButtonGroupVariant.connected,
                size: ButtonGroupSize.xs,
                selected: {_activeTab},
                onSelectionChanged: (v) => setState(() => _activeTab = v.first),
                items: [
                  for (final tab in InventoryOpsTab.values)
                    ButtonGroupItem<InventoryOpsTab>(
                      value: tab,
                      label: tab.labelAr,
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: switch (_activeTab) {
              InventoryOpsTab.counts => _buildCountsTab(
                context,
                branchId: branchId,
                canCount: canCount,
              ),
              InventoryOpsTab.waste => _buildWasteTab(
                context,
                branchId: branchId,
                canAdjust: canAdjust,
              ),
              InventoryOpsTab.opening => _buildOpeningTab(
                context,
                branchId: branchId,
                canAdjust: canAdjust,
              ),
              InventoryOpsTab.report => _buildReportTab(
                context,
                branchId: branchId,
                canView: canView,
              ),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildCountsTab(
    BuildContext context, {
    required String branchId,
    required bool canCount,
  }) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    if (!canCount) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(TashilSpacing.page),
          child: Text(
            'لا تملك صلاحية إجراء الجرد المخزني.',
            key: const Key('inventory_ops_no_count_permission'),
            style: textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    final draftsAsync = ref.watch(countDraftsStreamProvider(branchId));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(TashilSpacing.page),
          child: FilledButton.icon(
            key: const Key('start_new_count_button'),
            onPressed: () => unawaited(_startNewCountDraft(branchId)),
            icon: const Icon(Icons.qr_code_scanner),
            label: const Text('جرد جديد'),
          ),
        ),
        Expanded(
          child: draftsAsync.when(
            loading: () => const Center(child: DelayedLoadingIndicator()),
            error: (err, _) => Center(child: Text('$err')),
            data: (drafts) {
              if (drafts.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(TashilSpacing.page),
                    child: Text(
                      'لا توجد مسودات جرد مفتوحة على هذا الجهاز.',
                      key: const Key('count_drafts_empty_state'),
                      style: textTheme.titleMedium,
                      textAlign: TextAlign.center,
                    ),
                  ),
                );
              }

              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(
                  TashilSpacing.page,
                  0,
                  TashilSpacing.page,
                  TashilSpacing.xl,
                ),
                itemCount: drafts.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(height: TashilSpacing.xs),
                itemBuilder: (context, index) {
                  final draft = drafts[index];
                  final catName = draft.categoryId == null
                      ? null
                      : _categoryNames[draft.categoryId!];
                  final scope = catName == null
                      ? 'جرد كامل للفرع'
                      : 'جرد جزئي: $catName';
                  return Card(
                    key: Key('count_draft_card_${draft.id}'),
                    child: ListTile(
                      leading: const Icon(Icons.fact_check_outlined),
                      title: Text(scope),
                      subtitle: Text(
                        'الأصناف المعدودة: ${draft.items.length} · '
                        '${Bidi.ltr(_formatDateTime(draft.updatedAtMs))}',
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      trailing: IconButton(
                        key: Key('delete_draft_button_${draft.id}'),
                        tooltip: 'حذف المسودة',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => unawaited(
                          ref
                              .read(inventoryServiceProvider)
                              .deleteCountDraft(draft.id),
                        ),
                      ),
                      onTap: () {
                        final deviceId = _resolveDeviceId();
                        final actorId = _resolveActorMemberId();
                        if (deviceId == null || actorId == null) {
                          _showSnack('يرجى تفعيل الجهاز وتسجيل الدخول.');
                          return;
                        }
                        unawaited(
                          _openCountSession(
                            draft: draft,
                            branchId: branchId,
                            deviceId: deviceId,
                            actorId: actorId,
                          ),
                        );
                      },
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildWasteTab(
    BuildContext context, {
    required String branchId,
    required bool canAdjust,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    if (!canAdjust) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(TashilSpacing.page),
          child: Text(
            'لا تملك صلاحية تسجيل التالف أو التسويات اليدوية.',
            key: const Key('inventory_ops_no_adjust_permission'),
            style: textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    var totalCost = 0;
    for (final line in _wasteLines) {
      totalCost += roundMulDiv(line.unitCostPiastres, line.quantityMilli, 1000);
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        TashilSpacing.page,
        TashilSpacing.sm,
        TashilSpacing.page,
        TashilSpacing.xl,
      ),
      children: [
        Text('سبب التسوية / التالف', style: textTheme.labelLarge),
        const SizedBox(height: TashilSpacing.xs),
        Wrap(
          spacing: TashilSpacing.xs,
          runSpacing: TashilSpacing.xs,
          children: [
            for (final reason in WasteReason.values)
              ChoiceChip(
                key: Key('waste_reason_chip_${reason.code}'),
                label: Text(reason.labelAr),
                selected: _wasteReason == reason,
                onSelected: (_) => setState(() => _wasteReason = reason),
              ),
          ],
        ),
        const SizedBox(height: TashilSpacing.md),
        FilledButton.tonalIcon(
          key: const Key('waste_add_product_button'),
          onPressed: () => unawaited(_pickProductForWaste()),
          icon: const Icon(Icons.add),
          label: const Text('إضافة صنف'),
        ),
        const SizedBox(height: TashilSpacing.sm),
        if (_wasteLines.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(TashilSpacing.md),
              child: Text(
                'لم تتم إضافة أصناف بعد.',
                style: textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          )
        else
          for (final line in _wasteLines)
            Card(
              key: Key('waste_draft_line_${line.productId}'),
              child: ListTile(
                title: Text(line.productName),
                subtitle: Text(
                  'الكمية: ${Money.qty(line.quantityMilli)} ${line.unitName}',
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MoneyText(
                      roundMulDiv(
                        line.unitCostPiastres,
                        line.quantityMilli,
                        1000,
                      ),
                      style: textTheme.labelLarge,
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(
                        () => _wasteLines.removeWhere(
                          (l) => l.productId == line.productId,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        const SizedBox(height: TashilSpacing.sm),
        TashilTextField(
          key: const Key('waste_notes_field'),
          controller: _wasteNotesController,
          label: 'ملاحظات (اختياري)',
          maxLines: 2,
        ),
        const SizedBox(height: TashilSpacing.md),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(TashilSpacing.md),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'إجمالي تكلفة التالف',
                    style: textTheme.labelLarge,
                  ),
                ),
                MoneyText(
                  totalCost,
                  style: textTheme.titleMedium?.copyWith(color: scheme.error),
                ),
              ],
            ),
          ),
        ),
        if (_wasteError != null) ...[
          const SizedBox(height: TashilSpacing.xs),
          Text(
            _wasteError!,
            style: textTheme.bodySmall?.copyWith(color: scheme.error),
          ),
        ],
        const SizedBox(height: TashilSpacing.md),
        FilledButton.icon(
          key: const Key('stock_waste_submit_button'),
          onPressed: _submittingWaste
              ? null
              : () => unawaited(_submitWaste(branchId)),
          icon: const Icon(Icons.check),
          label: Text(_submittingWaste ? 'جارٍ التسجيل...' : 'تسجيل التالف'),
        ),
      ],
    );
  }

  Widget _buildOpeningTab(
    BuildContext context, {
    required String branchId,
    required bool canAdjust,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    if (!canAdjust) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(TashilSpacing.page),
          child: Text(
            'لا تملك صلاحية إدخال رصيد أول المدة.',
            key: const Key('inventory_ops_no_opening_permission'),
            style: textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    var totalVal = 0;
    for (final line in _openingLines) {
      totalVal += roundMulDiv(line.unitCostPiastres, line.quantityMilli, 1000);
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        TashilSpacing.page,
        TashilSpacing.sm,
        TashilSpacing.page,
        TashilSpacing.xl,
      ),
      children: [
        FilledButton.tonalIcon(
          key: const Key('opening_add_product_button'),
          onPressed: () => unawaited(_pickProductForOpening()),
          icon: const Icon(Icons.add),
          label: const Text('إضافة صنف'),
        ),
        const SizedBox(height: TashilSpacing.sm),
        if (_openingLines.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(TashilSpacing.md),
              child: Text(
                'لم تتم إضافة أصناف لرصيد أول المدة بعد.',
                style: textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          )
        else
          for (final line in _openingLines)
            Card(
              key: Key('opening_draft_line_${line.productId}'),
              child: ListTile(
                title: Text(line.productName),
                subtitle: Text(
                  '${Money.qty(line.quantityMilli)} ${line.unitName} × '
                  '${Money.format(line.unitCostPiastres)}',
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MoneyText(
                      roundMulDiv(
                        line.unitCostPiastres,
                        line.quantityMilli,
                        1000,
                      ),
                      style: textTheme.labelLarge,
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(
                        () => _openingLines.removeWhere(
                          (l) => l.productId == line.productId,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        const SizedBox(height: TashilSpacing.sm),
        TashilTextField(
          key: const Key('opening_notes_field'),
          controller: _openingNotesController,
          label: 'ملاحظات (اختياري)',
          maxLines: 2,
        ),
        const SizedBox(height: TashilSpacing.md),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(TashilSpacing.md),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'إجمالي قيمة أول المدة',
                    style: textTheme.labelLarge,
                  ),
                ),
                MoneyText(totalVal, style: textTheme.titleMedium),
              ],
            ),
          ),
        ),
        if (_openingError != null) ...[
          const SizedBox(height: TashilSpacing.xs),
          Text(
            _openingError!,
            style: textTheme.bodySmall?.copyWith(color: scheme.error),
          ),
        ],
        const SizedBox(height: TashilSpacing.md),
        FilledButton.icon(
          key: const Key('opening_balance_submit_button'),
          onPressed: _submittingOpening
              ? null
              : () => unawaited(_submitOpeningBalance(branchId)),
          icon: const Icon(Icons.check),
          label: Text(
            _submittingOpening ? 'جارٍ الاعتماد...' : 'اعتماد الرصيد',
          ),
        ),
      ],
    );
  }

  Widget _buildReportTab(
    BuildContext context, {
    required String branchId,
    required bool canView,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final sem = TashilSemanticColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    if (!canView) {
      return const Center(child: Text('لا تملك صلاحية عرض تقرير التسويات.'));
    }

    final counts =
        ref.watch(stockCountsStreamProvider(branchId)).value ??
        const <CommittedStockCount>[];
    final wastes =
        ref.watch(stockWasteStreamProvider(branchId)).value ??
        const <CommittedStockWaste>[];
    final openings =
        ref.watch(openingBalancesStreamProvider(branchId)).value ??
        const <CommittedOpeningBalance>[];

    var totalCountDiff = 0;
    for (final c in counts) {
      totalCountDiff += c.totalDiffValuePiastres;
    }
    var totalWasteCost = 0;
    for (final w in wastes) {
      totalWasteCost += w.totalCostPiastres;
    }
    var totalOpeningVal = 0;
    for (final o in openings) {
      for (final l in o.lines) {
        totalOpeningVal += roundMulDiv(l.unitCost, l.quantityMilli, 1000);
      }
    }

    final rows = <_AdjustmentReportRow>[
      for (final c in counts)
        _AdjustmentReportRow(
          id: c.id,
          kind: _ReportFilter.counts,
          title: c.categoryId == null
              ? 'جرد مخزني شامل (${c.diffLineCount} فروقات)'
              : 'جرد جزئي: ${_categoryNames[c.categoryId!] ?? 'تصنيف'} '
                    '(${c.diffLineCount} فروقات)',
          createdBy: c.createdBy,
          deviceTimeMs: c.deviceTimeMs,
          valuePiastres: c.totalDiffValuePiastres,
          notes: c.notes,
          detailLines: [
            for (final l in c.lines)
              (
                label:
                    '${l.productName} (${Money.qty(l.expectedMilli)} ← '
                    '${Money.qty(l.countedMilli)})',
                valuePiastres: l.diffValuePiastres,
              ),
          ],
        ),
      for (final w in wastes)
        _AdjustmentReportRow(
          id: w.id,
          kind: _ReportFilter.waste,
          title: 'تالف / تسوية: ${w.reason.labelAr} (${w.lines.length} أصناف)',
          createdBy: w.createdBy,
          deviceTimeMs: w.deviceTimeMs,
          valuePiastres: -w.totalCostPiastres,
          notes: w.notes,
          detailLines: [
            for (final l in w.lines)
              (
                label: '${l.productName} (-${Money.qty(l.quantityMilli)})',
                valuePiastres: -l.lineCostPiastres,
              ),
          ],
        ),
      for (final o in openings)
        _AdjustmentReportRow(
          id: o.id,
          kind: _ReportFilter.opening,
          title: 'رصيد أول المدة (${o.lines.length} أصناف)',
          createdBy: o.createdBy,
          deviceTimeMs: o.deviceTimeMs,
          valuePiastres: o.lines.fold<int>(
            0,
            (sum, l) => sum + roundMulDiv(l.unitCost, l.quantityMilli, 1000),
          ),
          notes: o.notes,
          detailLines: [
            for (final l in o.lines)
              (
                label: '${l.productName} (+${Money.qty(l.quantityMilli)})',
                valuePiastres: roundMulDiv(l.unitCost, l.quantityMilli, 1000),
              ),
          ],
        ),
    ]..sort((a, b) => b.deviceTimeMs.compareTo(a.deviceTimeMs));

    final filteredRows = _reportFilter == _ReportFilter.all
        ? rows
        : rows.where((r) => r.kind == _reportFilter).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            TashilSpacing.page,
            TashilSpacing.xs,
            TashilSpacing.page,
            TashilSpacing.xs,
          ),
          child: Card(
            key: const Key('adjustments_report_summary_card'),
            child: Padding(
              padding: const EdgeInsets.all(TashilSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'صافي فروقات الجرد (${counts.length})',
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      MoneyText(
                        totalCountDiff,
                        style: textTheme.titleSmall?.copyWith(
                          color: totalCountDiff < 0
                              ? scheme.error
                              : totalCountDiff > 0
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
                          'إجمالي التالف والهالك (${wastes.length})',
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      MoneyText(
                        totalWasteCost,
                        style: textTheme.titleSmall?.copyWith(
                          color: totalWasteCost > 0
                              ? scheme.error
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
                          'إجمالي رصيد أول المدة (${openings.length})',
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      MoneyText(totalOpeningVal, style: textTheme.titleSmall),
                    ],
                  ),
                ],
              ),
            ),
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
              for (final f in _ReportFilter.values) ...[
                FilterChip(
                  key: Key('report_filter_chip_${f.name}'),
                  selected: _reportFilter == f,
                  label: Text(f.labelAr),
                  onSelected: (_) => setState(() => _reportFilter = f),
                ),
                const SizedBox(width: TashilSpacing.xs),
              ],
            ],
          ),
        ),
        Expanded(
          child: filteredRows.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(TashilSpacing.page),
                    child: Text(
                      'لا توجد مستندات جرد أو تسويات مسجلة بعد.',
                      key: const Key('adjustments_report_empty_state'),
                      style: textTheme.titleMedium,
                      textAlign: TextAlign.center,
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
                  itemCount: filteredRows.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: TashilSpacing.xs),
                  itemBuilder: (context, index) {
                    final row = filteredRows[index];
                    final valColor = row.valuePiastres < 0
                        ? scheme.error
                        : row.valuePiastres > 0
                        ? sem.success
                        : scheme.onSurface;
                    return Card(
                      key: Key('report_doc_card_${row.id}'),
                      child: ListTile(
                        title: Text(
                          row.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${Bidi.ltr(_formatDateTime(row.deviceTimeMs))} · '
                          'المستخدم: ${_memberNames[row.createdBy] ?? '—'}',
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        trailing: MoneyText(
                          row.valuePiastres,
                          style: textTheme.titleSmall?.copyWith(
                            color: valColor,
                          ),
                        ),
                        onTap: () => _showReportDetailsSheet(row),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _WasteDraftLine {
  const new({
    required this.productId,
    required this.productName,
    required this.unitName,
    required this.quantityMilli,
    required this.unitCostPiastres,
  });

  final String productId;
  final String productName;
  final String unitName;
  final int quantityMilli;
  final int unitCostPiastres;
}

class _OpeningDraftLine {
  const new({
    required this.productId,
    required this.productName,
    required this.unitName,
    required this.quantityMilli,
    required this.unitCostPiastres,
  });

  final String productId;
  final String productName;
  final String unitName;
  final int quantityMilli;
  final int unitCostPiastres;
}

class _AdjustmentReportRow {
  const new({
    required this.id,
    required this.kind,
    required this.title,
    required this.createdBy,
    required this.deviceTimeMs,
    required this.valuePiastres,
    required this.detailLines,
    this.notes,
  });

  final String id;
  final _ReportFilter kind;
  final String title;
  final String createdBy;
  final int deviceTimeMs;
  final int valuePiastres;
  final String? notes;
  final List<({String label, int valuePiastres})> detailLines;
}

class _NewCountDraftDialog extends StatefulWidget {
  const new({required this.categoryNames});

  final Map<String, String> categoryNames;

  @override
  State<_NewCountDraftDialog> createState() => _NewCountDraftDialogState();
}

class _NewCountDraftDialogState extends State<_NewCountDraftDialog> {
  final _notesController = TextEditingController();
  String? _selectedCategoryId;

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('بدء جرد جديد'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'اختر نطاق الجرد (كامل للفرع أو جزئي لتصنيف محدد):',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: TashilSpacing.sm),
            Wrap(
              spacing: TashilSpacing.xs,
              runSpacing: TashilSpacing.xs,
              children: [
                ChoiceChip(
                  key: const Key('new_count_scope_full'),
                  label: const Text('جرد كامل'),
                  selected: _selectedCategoryId == null,
                  onSelected: (_) => setState(() => _selectedCategoryId = null),
                ),
                for (final entry in widget.categoryNames.entries)
                  ChoiceChip(
                    key: Key('new_count_scope_cat_${entry.key}'),
                    label: Text(entry.value),
                    selected: _selectedCategoryId == entry.key,
                    onSelected: (_) =>
                        setState(() => _selectedCategoryId = entry.key),
                  ),
              ],
            ),
            const SizedBox(height: TashilSpacing.md),
            TashilTextField(
              key: const Key('new_count_notes_field'),
              controller: _notesController,
              label: 'ملاحظات (اختياري)',
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          key: const Key('new_count_create_button'),
          onPressed: () => Navigator.of(context).pop((
            categoryId: _selectedCategoryId,
            notes: _notesController.text,
          )),
          child: const Text('بدء الجرد'),
        ),
      ],
    );
  }
}

class _WasteQtyDialog extends StatefulWidget {
  const new({required this.productName, required this.unitName});

  final String productName;
  final String unitName;

  @override
  State<_WasteQtyDialog> createState() => _WasteQtyDialogState();
}

class _WasteQtyDialogState extends State<_WasteQtyDialog> {
  final _qtyController = TextEditingController(text: '1');
  String? _error;

  @override
  void dispose() {
    _qtyController.dispose();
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
        key: const Key('waste_line_qty_field'),
        controller: _qtyController,
        label: 'الكمية التالفة / المخصومة (${widget.unitName})',
        errorText: _error,
        textDirection: TextDirection.ltr,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          key: const Key('waste_line_qty_confirm'),
          onPressed: () {
            final parsed = parseQuantityToMilli(_qtyController.text);
            if (parsed == null || parsed <= 0) {
              setState(() => _error = 'أدخل كمية أكبر من صفر.');
              return;
            }
            Navigator.of(context).pop(parsed);
          },
          child: const Text('إضافة'),
        ),
      ],
    );
  }
}

class _OpeningLineDialog extends StatefulWidget {
  const new({
    required this.productName,
    required this.unitName,
    required this.initialCostPiastres,
  });

  final String productName;
  final String unitName;
  final int initialCostPiastres;

  @override
  State<_OpeningLineDialog> createState() => _OpeningLineDialogState();
}

class _OpeningLineDialogState extends State<_OpeningLineDialog> {
  final _qtyController = TextEditingController(text: '1');
  late int _costPiastres;
  String? _error;

  @override
  void initState() {
    super.initState();
    _costPiastres = widget.initialCostPiastres;
  }

  @override
  void dispose() {
    _qtyController.dispose();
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
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TashilTextField(
            key: const Key('opening_line_qty_field'),
            controller: _qtyController,
            label: 'الكمية الافتتاحية (${widget.unitName})',
            errorText: _error,
            textDirection: TextDirection.ltr,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
          ),
          const SizedBox(height: TashilSpacing.sm),
          MoneyField(
            key: const Key('opening_line_cost_field'),
            label: 'تكلفة الوحدة',
            initialPiastres: _costPiastres,
            onChanged: (v) => _costPiastres = v,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          key: const Key('opening_line_confirm'),
          onPressed: () {
            final parsed = parseQuantityToMilli(_qtyController.text);
            if (parsed == null || parsed <= 0) {
              setState(() => _error = 'أدخل كمية أكبر من صفر.');
              return;
            }
            Navigator.of(context)
                .pop((qtyMilli: parsed, costPiastres: _costPiastres));
          },
          child: const Text('إضافة'),
        ),
      ],
    );
  }
}
