import 'dart:async';

import 'package:drift/drift.dart' show BooleanExpressionOperators, OrderingTerm;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/role.dart' show formatCairoTimestamp;
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/button_group.dart';
import 'package:tashil_erp/core/design/widgets/dialogs.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/core/design/widgets/snackbars.dart';
import 'package:tashil_erp/core/design/widgets/text_fields.dart';
import 'package:tashil_erp/core/sync/master_data_client.dart';
import 'package:tashil_erp/features/pos/data/offer_repository.dart';
import 'package:tashil_erp/features/pos/domain/cart_models.dart';
import 'package:tashil_erp/features/pos/domain/offer_models.dart';
import 'package:tashil_erp/features/pos/presentation/pos_provider.dart';
import 'package:tashil_erp/features/products/domain/product_form_models.dart';
import 'package:tashil_erp/features/products/domain/product_search_models.dart';
import 'package:tashil_erp/features/products/presentation/product_search_provider.dart';

/// Filter chip values on [OffersScreen] (`TAS2-38`).
enum _OfferFilter {
  all('الكل'),
  active('نشط'),
  scheduled('مجدول'),
  expired('منتهي');

  new(this.labelAr);

  final String labelAr;
}

/// Management screen for scheduled promotional offers & quantity discounts
/// (`TAS2-38`).
///
/// Supports:
/// - Percentage (`%`) or fixed-amount (`ج.م / وحدة`) offers on a product or
///   category with start/end schedule.
/// - Quantity offers (Buy X Get Y free, e.g. "اشتري 2 والتالت ببلاش").
/// - Gated creation/editing/deletion behind `products.price_change`
///   ([canManageOffersProvider], never granted to `cashier`).
class OffersScreen extends ConsumerStatefulWidget {
  const new({super.key, this.initialOffers});

  /// Optional pre-loaded offers list (used in golden tests).
  final List<ScheduledOffer>? initialOffers;

  @override
  ConsumerState<OffersScreen> createState() => _OffersScreenState();
}

class _OffersScreenState extends ConsumerState<OffersScreen> {
  _OfferFilter _filter = _OfferFilter.all;

  Future<void> _openForm({ScheduledOffer? existing}) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => OfferFormSheet(existing: existing),
    );
    if (!mounted || saved != true) return;
    showTashilSnackBar(
      context,
      existing == null ? 'تم حفظ العرض الجديد بنجاح.' : 'تم تحديث العرض بنجاح.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final canManage = ref.watch(canManageOffersProvider);
    final nowMs = ref.watch(clockProvider)().toUtc().millisecondsSinceEpoch;
    final offersAsync = widget.initialOffers != null
        ? AsyncValue<List<ScheduledOffer>>.data(widget.initialOffers!)
        : ref.watch(offersListProvider);

    return Scaffold(
      key: const Key('offers_screen'),
      appBar: AppBar(title: const Text('العروض والخصومات')),
      floatingActionButton: canManage
          ? FloatingActionButton.extended(
              key: const Key('offers_add_fab'),
              onPressed: () => unawaited(_openForm()),
              icon: const Icon(Icons.add),
              label: const Text(
                'عرض جديد',
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
              ),
            )
          : null,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsetsDirectional.fromSTEB(
              TashilSpacing.page,
              TashilSpacing.sm,
              TashilSpacing.page,
              TashilSpacing.xs,
            ),
            child: Row(
              spacing: TashilSpacing.xs,
              children: [
                for (final f in _OfferFilter.values)
                  FilterChip(
                    key: Key('offers_filter_${f.name}'),
                    selected: _filter == f,
                    label: Text(
                      f.labelAr,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onSelected: (_) => setState(() => _filter = f),
                  ),
              ],
            ),
          ),
          Expanded(
            child: offersAsync.when(
              loading: () => const Center(child: LoadingIndicator(size: 32)),
              error: (_, _) => const Center(
                child: EmptyState(
                  icon: Icons.error_outline,
                  title: 'تعذّر تحميل العروض',
                  message: 'حاول إعادة فتح الشاشة.',
                ),
              ),
              data: (offers) {
                final filtered = [
                  for (final offer in offers)
                    if (_matchesFilter(offer, nowMs)) offer,
                ];
                if (filtered.isEmpty) {
                  return Center(
                    child: EmptyState(
                      icon: Icons.local_offer_outlined,
                      title: 'لا توجد عروض',
                      message: canManage
                          ? 'أضف عرضاً جديداً بنسبة أو مبلغ أو كمية مجانية '
                                'ليُطبّق تلقائياً في نقطة البيع.'
                          : 'لا توجد عروض مجدولة متاحة حالياً.',
                      action: canManage
                          ? FilledButton.tonal(
                              key: const Key('offers_empty_add_button'),
                              onPressed: () => unawaited(_openForm()),
                              child: const Text(
                                'عرض جديد',
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                              ),
                            )
                          : null,
                    ),
                  );
                }
                return ListView.separated(
                  key: const Key('offers_list'),
                  padding: const EdgeInsetsDirectional.fromSTEB(
                    TashilSpacing.page,
                    TashilSpacing.sm,
                    TashilSpacing.page,
                    88,
                  ),
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: TashilSpacing.sm),
                  itemBuilder: (context, index) {
                    final offer = filtered[index];
                    return _OfferCard(
                      offer: offer,
                      nowMs: nowMs,
                      canManage: canManage,
                      onTap: canManage
                          ? () => unawaited(_openForm(existing: offer))
                          : null,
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

  bool _matchesFilter(ScheduledOffer offer, int nowMs) {
    final state = offer.scheduleStateAt(nowMs);
    return switch (_filter) {
      _OfferFilter.all => true,
      _OfferFilter.active => state == OfferScheduleState.active,
      _OfferFilter.scheduled => state == OfferScheduleState.scheduled,
      _OfferFilter.expired =>
        state == OfferScheduleState.expired ||
            state == OfferScheduleState.inactive,
    };
  }
}

class _OfferCard extends StatelessWidget {
  const new({
    required this.offer,
    required this.nowMs,
    required this.canManage,
    this.onTap,
  });

  final ScheduledOffer offer;
  final int nowMs;
  final bool canManage;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sem = TashilSemanticColors.of(context);
    final text = Theme.of(context).textTheme;
    final state = offer.scheduleStateAt(nowMs);

    final (Color badgeBg, Color badgeFg) = switch (state) {
      OfferScheduleState.active => (
        sem.successContainer,
        sem.onSuccessContainer,
      ),
      OfferScheduleState.scheduled => (
        scheme.secondaryContainer,
        scheme.onSecondaryContainer,
      ),
      OfferScheduleState.expired || OfferScheduleState.inactive => (
        scheme.surfaceContainerHighest,
        scheme.onSurfaceVariant,
      ),
    };

    final targetDisplay =
        offer.targetName != null && offer.targetName!.trim().isNotEmpty
        ? '${offer.targetType.labelAr}: ${offer.targetName!.trim()}'
        : offer.targetType.labelAr;

    return Card(
      key: Key('offer_card_${offer.id}'),
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(TashilSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: TashilSpacing.xs,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      offer.name,
                      style: text.titleMedium,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: TashilSpacing.xs),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: TashilSpacing.sm,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: BorderRadius.circular(TashilRadius.full),
                    ),
                    child: Text(
                      state.labelAr,
                      style: text.labelSmall?.copyWith(color: badgeFg),
                    ),
                  ),
                ],
              ),
              Row(
                spacing: TashilSpacing.xs,
                children: [
                  Icon(
                    Icons.local_offer_outlined,
                    size: 16,
                    color: scheme.primary,
                  ),
                  Expanded(
                    child: Text(
                      offer.benefitSummaryAr,
                      style: text.titleSmall?.copyWith(color: scheme.primary),
                    ),
                  ),
                ],
              ),
              Text(
                targetDisplay,
                style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                'من ${formatCairoTimestamp(offer.startsAtMs)} إلى '
                '${formatCairoTimestamp(offer.endsAtMs)}',
                style: text.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (canManage)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Text(
                    'اضغط للتعديل',
                    style: text.labelSmall?.copyWith(color: scheme.primary),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// M3 RTL bottom sheet for creating, editing, or deleting a scheduled offer
/// (`TAS2-38`).
class OfferFormSheet extends ConsumerStatefulWidget {
  const new({super.key, this.existing});

  final ScheduledOffer? existing;

  @override
  ConsumerState<OfferFormSheet> createState() => _OfferFormSheetState();
}

class _OfferFormSheetState extends ConsumerState<OfferFormSheet> {
  late final TextEditingController _nameController;
  late final TextEditingController _percentController;
  late final TextEditingController _amountController;
  late final TextEditingController _buyQtyController;
  late final TextEditingController _freeQtyController;

  late OfferKind _kind;
  late OfferTargetType _targetType;
  String? _targetId;
  String? _targetName;
  late int _startsAtMs;
  late int _endsAtMs;
  late bool _isActive;
  bool _isSaving = false;
  String? _errorAr;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    final nowUtc = ref.read(clockProvider)().toUtc();
    final nowMs = nowUtc.millisecondsSinceEpoch;
    _kind = e?.kind ?? OfferKind.percent;
    _targetType = e?.targetType ?? OfferTargetType.product;
    _targetId = e?.targetId;
    _targetName = e?.targetName;
    _startsAtMs = e?.startsAtMs ?? nowMs;
    _endsAtMs = e?.endsAtMs ?? (nowMs + const Duration(days: 7).inMilliseconds);
    _isActive = e?.isActive ?? true;

    _nameController = TextEditingController(text: e?.name ?? '');
    _percentController = TextEditingController(
      text: e != null && e.discountBp > 0 ? _formatBpInput(e.discountBp) : '10',
    );
    _amountController = TextEditingController(
      text: e != null && e.discountAmountPiastres > 0
          ? formatPiastresForInput(e.discountAmountPiastres)
          : '5',
    );
    _buyQtyController = TextEditingController(
      text: e != null && e.buyQtyMilli > 0 ? Money.qty(e.buyQtyMilli) : '2',
    );
    _freeQtyController = TextEditingController(
      text: e != null && e.freeQtyMilli > 0 ? Money.qty(e.freeQtyMilli) : '1',
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _percentController.dispose();
    _amountController.dispose();
    _buyQtyController.dispose();
    _freeQtyController.dispose();
    super.dispose();
  }

  void _applyDurationDays(int days) {
    final nowMs = ref.read(clockProvider)().toUtc().millisecondsSinceEpoch;
    setState(() {
      _startsAtMs = nowMs;
      _endsAtMs = nowMs + Duration(days: days).inMilliseconds;
      _errorAr = null;
    });
  }

  Future<void> _pickDate({required bool isStart}) async {
    final initial = DateTime.fromMillisecondsSinceEpoch(
      isStart ? _startsAtMs : _endsAtMs,
      isUtc: true,
    ).toLocal();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2024),
      lastDate: DateTime(2035),
    );
    if (!mounted || picked == null) return;
    final utcDt = isStart
        ? DateTime.utc(picked.year, picked.month, picked.day)
        : DateTime.utc(picked.year, picked.month, picked.day, 23, 59, 59, 999);
    setState(() {
      if (isStart) {
        _startsAtMs = utcDt.millisecondsSinceEpoch;
      } else {
        _endsAtMs = utcDt.millisecondsSinceEpoch;
      }
      _errorAr = null;
    });
  }

  Future<void> _pickTarget() async {
    if (_targetType == OfferTargetType.product) {
      final branchId = ref.read(deviceActivationProvider).identity?.branchId;
      final products = await ref
          .read(productSearchRepositoryProvider)
          .searchProducts('', branchId: branchId, limit: 100);
      if (!mounted) return;
      final picked = await showModalBottomSheet<ProductSearchHit>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => _TargetPickerSheet<ProductSearchHit>(
          title: 'اختر الصنف',
          items: products,
          labelOf: (p) => p.name,
          subtitleOf: (p) => Money.format(p.resolvedPrice),
          keyPrefix: 'offer_pick_product_',
          idOf: (p) => p.productId,
        ),
      );
      if (!mounted || picked == null) return;
      setState(() {
        _targetId = picked.productId;
        _targetName = picked.name;
        _errorAr = null;
      });
    } else {
      final db = ref.read(appDatabaseProvider);
      final categories =
          await (db.select(db.categories)
                ..where((t) => t.deletedAt.isNull() & t.isActive.equals(true))
                ..orderBy([
                  (t) => OrderingTerm(expression: t.sortOrder),
                  (t) => OrderingTerm(expression: t.name),
                ]))
              .get();
      if (!mounted) return;
      final picked = await showModalBottomSheet<CategoryRow>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => _TargetPickerSheet<CategoryRow>(
          title: 'اختر التصنيف',
          items: categories,
          labelOf: (c) => c.name,
          subtitleOf: (_) => null,
          keyPrefix: 'offer_pick_category_',
          idOf: (c) => c.id,
        ),
      );
      if (!mounted || picked == null) return;
      setState(() {
        _targetId = picked.id;
        _targetName = picked.name;
        _errorAr = null;
      });
    }
  }

  Future<void> _submit() async {
    if (_isSaving) return;
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _errorAr = 'أدخل اسم العرض.');
      return;
    }
    if (_targetId == null || _targetId!.isEmpty) {
      setState(() => _errorAr = 'اختر الصنف أو التصنيف المستهدف.');
      return;
    }
    if (_endsAtMs <= _startsAtMs) {
      setState(() => _errorAr = 'تاريخ النهاية يجب أن يكون بعد تاريخ البداية.');
      return;
    }

    var discountBp = 0;
    var discountAmount = 0;
    var buyQty = 0;
    var freeQty = 0;

    switch (_kind) {
      case OfferKind.percent:
        final bp = parsePercentToBp(_percentController.text);
        if (bp == null || bp < 1 || bp > 10000) {
          setState(() => _errorAr = 'أدخل نسبة خصم صحيحة بين 0.01% و 100%.');
          return;
        }
        discountBp = bp;
      case OfferKind.fixedAmount:
        final piastres = Money.parsePiastres(_amountController.text);
        if (piastres == null || piastres < 1) {
          setState(() => _errorAr = 'أدخل مبلغ خصم أكبر من صفر.');
          return;
        }
        discountAmount = piastres;
      case OfferKind.buyXGetY:
        final b = parseQuantityToMilli(_buyQtyController.text);
        final f = parseQuantityToMilli(_freeQtyController.text);
        if (b == null || b < 1 || f == null || f < 1) {
          setState(() => _errorAr = 'أدخل كمية شراء وكمية مجانية صحيحة.');
          return;
        }
        buyQty = b;
        freeQty = f;
    }

    final member = ref.read(memberSessionProvider).activeMember;
    final branchId = ref.read(deviceActivationProvider).identity?.branchId;
    // Branch-scoped managers automatically scope their offers to their active
    // branch; company-wide owners/managers create company-wide offers by
    // default (or preserve existing scope on edit).
    final effectiveBranchId = widget.existing != null
        ? widget.existing!.branchId
        : (member != null && member.branchIds.isNotEmpty ? branchId : null);

    setState(() {
      _isSaving = true;
      _errorAr = null;
    });

    try {
      final repo = ref.read(offerRepositoryProvider);
      final draft = OfferDraftInput(
        name: name,
        kind: _kind,
        targetType: _targetType,
        targetId: _targetId!,
        branchId: effectiveBranchId,
        discountBp: discountBp,
        discountAmountPiastres: discountAmount,
        buyQtyMilli: buyQty,
        freeQtyMilli: freeQty,
        startsAtMs: _startsAtMs,
        endsAtMs: _endsAtMs,
        isActive: _isActive,
      );
      if (widget.existing == null) {
        await repo.createOffer(draft);
      } else {
        await repo.updateOffer(existing: widget.existing!, input: draft);
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on UpsertMasterException catch (error) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorAr = error.messageAr;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorAr = 'تعذّر حفظ العرض. تأكد من الاتصال بالإنترنت وحاول مجدداً.';
      });
    }
  }

  Future<void> _confirmDelete() async {
    final existing = widget.existing;
    if (existing == null || _isSaving) return;
    final confirmed = await showTashilDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('حذف العرض'),
        content: Text('سيتم إيقاف وحذف العرض "${existing.name}".'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text(
              'إلغاء',
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              'حذف',
              style: TextStyle(
                color: Theme.of(dialogContext).colorScheme.error,
              ),
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() {
      _isSaving = true;
      _errorAr = null;
    });
    try {
      await ref.read(offerRepositoryProvider).deleteOffer(existing);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on UpsertMasterException catch (error) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorAr = error.messageAr;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorAr = 'تعذّر حذف العرض.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return SafeArea(
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(
          TashilSpacing.page,
          0,
          TashilSpacing.page,
          TashilSpacing.page + bottomInset,
        ),
        child: SingleChildScrollView(
          key: const Key('offer_form_sheet'),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: TashilSpacing.md,
            children: [
              Text(
                widget.existing == null ? 'عرض جديد' : 'تعديل العرض',
                style: text.titleLarge,
              ),
              TashilTextField(
                key: const Key('offer_name_field'),
                controller: _nameController,
                label: 'اسم العرض',
                enabled: !_isSaving,
                onChanged: (_) => setState(() => _errorAr = null),
              ),
              ButtonGroup<OfferKind>(
                key: const Key('offer_kind_group'),
                variant: ButtonGroupVariant.connected,
                selected: {_kind},
                onSelectionChanged: (sel) {
                  if (sel.isEmpty || _isSaving) return;
                  setState(() {
                    _kind = sel.first;
                    _errorAr = null;
                  });
                },
                items: const [
                  ButtonGroupItem(value: OfferKind.percent, label: 'نسبة %'),
                  ButtonGroupItem(value: OfferKind.fixedAmount, label: 'مبلغ'),
                  ButtonGroupItem(value: OfferKind.buyXGetY, label: 'كمية'),
                ],
              ),
              if (_kind == OfferKind.percent)
                TashilTextField(
                  key: const Key('offer_percent_field'),
                  controller: _percentController,
                  label: 'نسبة الخصم',
                  suffixText: '%',
                  textDirection: TextDirection.ltr,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  enabled: !_isSaving,
                  onChanged: (_) => setState(() => _errorAr = null),
                )
              else if (_kind == OfferKind.fixedAmount)
                TashilTextField(
                  key: const Key('offer_amount_field'),
                  controller: _amountController,
                  label: 'مبلغ الخصم لكل وحدة',
                  suffixText: Money.currency,
                  textDirection: TextDirection.ltr,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  enabled: !_isSaving,
                  onChanged: (_) => setState(() => _errorAr = null),
                )
              else ...[
                Row(
                  spacing: TashilSpacing.sm,
                  children: [
                    Expanded(
                      child: TashilTextField(
                        key: const Key('offer_buy_qty_field'),
                        controller: _buyQtyController,
                        label: 'اشترِ (كمية)',
                        textDirection: TextDirection.ltr,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        enabled: !_isSaving,
                        onChanged: (_) => setState(() => _errorAr = null),
                      ),
                    ),
                    Expanded(
                      child: TashilTextField(
                        key: const Key('offer_free_qty_field'),
                        controller: _freeQtyController,
                        label: 'مجاناً (كمية)',
                        textDirection: TextDirection.ltr,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        enabled: !_isSaving,
                        onChanged: (_) => setState(() => _errorAr = null),
                      ),
                    ),
                  ],
                ),
                Builder(
                  builder: (_) {
                    final buyPreview = _buyQtyController.text.isEmpty
                        ? '2'
                        : _buyQtyController.text;
                    final freePreview = _freeQtyController.text.isEmpty
                        ? '1'
                        : _freeQtyController.text;
                    return Text(
                      'مثال: اشتري $buyPreview واحصل على $freePreview مجاناً',
                      style: text.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    );
                  },
                ),
              ],
              ButtonGroup<OfferTargetType>(
                key: const Key('offer_target_type_group'),
                variant: ButtonGroupVariant.connected,
                selected: {_targetType},
                onSelectionChanged: (sel) {
                  if (sel.isEmpty || _isSaving) return;
                  if (sel.first == _targetType) return;
                  setState(() {
                    _targetType = sel.first;
                    _targetId = null;
                    _targetName = null;
                    _errorAr = null;
                  });
                },
                items: const [
                  ButtonGroupItem(value: OfferTargetType.product, label: 'صنف'),
                  ButtonGroupItem(
                    value: OfferTargetType.category,
                    label: 'تصنيف',
                  ),
                ],
              ),
              Row(
                spacing: TashilSpacing.sm,
                children: [
                  Expanded(
                    child: Container(
                      key: const Key('offer_selected_target_box'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: TashilSpacing.sm,
                        vertical: TashilSpacing.sm,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(
                          TashilRadius.medium,
                        ),
                      ),
                      child: Text(
                        _targetName != null && _targetName!.trim().isNotEmpty
                            ? _targetName!.trim()
                            : (_targetType == OfferTargetType.product
                                  ? 'لم يتم اختيار صنف'
                                  : 'لم يتم اختيار تصنيف'),
                        key: const Key('offer_selected_target_name'),
                        style: text.bodyMedium?.copyWith(
                          color:
                              _targetName != null &&
                                  _targetName!.trim().isNotEmpty
                              ? scheme.onSurface
                              : scheme.onSurfaceVariant,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    key: const Key('offer_pick_target_button'),
                    onPressed: _isSaving
                        ? null
                        : () => unawaited(_pickTarget()),
                    icon: Icon(
                      _targetType == OfferTargetType.product
                          ? Icons.inventory_2_outlined
                          : Icons.category_outlined,
                    ),
                    label: Text(
                      _targetType == OfferTargetType.product
                          ? 'اختر صنفاً'
                          : 'اختر تصنيفاً',
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: TashilSpacing.xs,
                runSpacing: TashilSpacing.xs,
                children: [
                  ActionChip(
                    key: const Key('offer_duration_1d'),
                    label: const Text('اليوم'),
                    onPressed: _isSaving ? null : () => _applyDurationDays(1),
                  ),
                  ActionChip(
                    key: const Key('offer_duration_7d'),
                    label: const Text('أسبوع'),
                    onPressed: _isSaving ? null : () => _applyDurationDays(7),
                  ),
                  ActionChip(
                    key: const Key('offer_duration_30d'),
                    label: const Text('شهر'),
                    onPressed: _isSaving ? null : () => _applyDurationDays(30),
                  ),
                ],
              ),
              Row(
                spacing: TashilSpacing.sm,
                children: [
                  Expanded(
                    child: OutlinedButton(
                      key: const Key('offer_start_date_button'),
                      onPressed: _isSaving
                          ? null
                          : () => unawaited(_pickDate(isStart: true)),
                      child: const Text(
                        'البداية',
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  Expanded(
                    child: OutlinedButton(
                      key: const Key('offer_end_date_button'),
                      onPressed: _isSaving
                          ? null
                          : () => unawaited(_pickDate(isStart: false)),
                      child: const Text(
                        'النهاية',
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
              Text(
                'من ${formatCairoTimestamp(_startsAtMs)} إلى '
                '${formatCairoTimestamp(_endsAtMs)}',
                style: text.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              SwitchListTile(
                key: const Key('offer_active_switch'),
                contentPadding: EdgeInsets.zero,
                title: const Text('تفعيل العرض'),
                value: _isActive,
                onChanged: _isSaving
                    ? null
                    : (v) => setState(() => _isActive = v),
              ),
              if (_errorAr != null)
                Container(
                  key: const Key('offer_form_error'),
                  padding: const EdgeInsets.all(TashilSpacing.sm),
                  decoration: BoxDecoration(
                    color: scheme.errorContainer,
                    borderRadius: BorderRadius.circular(TashilRadius.medium),
                  ),
                  child: Text(
                    _errorAr!,
                    style: text.bodySmall?.copyWith(
                      color: scheme.onErrorContainer,
                    ),
                  ),
                ),
              Row(
                spacing: TashilSpacing.xs,
                children: [
                  if (widget.existing != null)
                    TextButton(
                      key: const Key('offer_delete_button'),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: TashilSpacing.xs,
                        ),
                        minimumSize: Size.zero,
                        visualDensity: VisualDensity.compact,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: _isSaving
                          ? null
                          : () => unawaited(_confirmDelete()),
                      child: Text(
                        'حذف',
                        style: TextStyle(color: scheme.error),
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  const Spacer(),
                  TextButton(
                    key: const Key('offer_cancel_button'),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: TashilSpacing.xs,
                      ),
                      minimumSize: Size.zero,
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: _isSaving
                        ? null
                        : () => Navigator.of(context).pop(false),
                    child: const Text(
                      'إلغاء',
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  FilledButton(
                    key: const Key('offer_save_button'),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: TashilSpacing.md,
                      ),
                    ),
                    onPressed: _isSaving ? null : () => unawaited(_submit()),
                    child: _isSaving
                        ? const LoadingIndicator(size: 24)
                        : const Text(
                            'حفظ العرض',
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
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

class _TargetPickerSheet<T> extends StatelessWidget {
  const new({
    required this.title,
    required this.items,
    required this.labelOf,
    required this.subtitleOf,
    required this.keyPrefix,
    required this.idOf,
  });

  final String title;
  final List<T> items;
  final String Function(T) labelOf;
  final String? Function(T) subtitleOf;
  final String keyPrefix;
  final String Function(T) idOf;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SafeArea(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: TashilSpacing.page,
                vertical: TashilSpacing.xs,
              ),
              child: Text(title, style: text.titleMedium),
            ),
            if (items.isEmpty)
              const Padding(
                padding: EdgeInsets.all(TashilSpacing.lg),
                child: EmptyState(
                  icon: Icons.inbox_outlined,
                  title: 'لا توجد عناصر',
                  message: 'أضف أصنافاً أو تصنيفات أولاً.',
                ),
              )
            else
              Expanded(
                child: ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final item = items[index];
                    final sub = subtitleOf(item);
                    return ListTile(
                      key: Key('$keyPrefix${idOf(item)}'),
                      title: Text(labelOf(item)),
                      subtitle: sub != null ? Text(sub) : null,
                      onTap: () => Navigator.of(context).pop(item),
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

String _formatBpInput(int bp) {
  final whole = bp ~/ 100;
  final frac = bp % 100;
  if (frac == 0) return '$whole';
  final fracStr = frac
      .toString()
      .padLeft(2, '0')
      .replaceAll(RegExp(r'0+$'), '');
  return '$whole.$fracStr';
}
