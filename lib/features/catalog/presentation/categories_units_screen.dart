import 'dart:async' show unawaited;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/bidi.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/button_group.dart';
import 'package:tashil_erp/core/design/widgets/dialogs.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/menus.dart';
import 'package:tashil_erp/core/design/widgets/snackbars.dart';
import 'package:tashil_erp/core/design/widgets/text_fields.dart';
import 'package:tashil_erp/core/sync/master_data_client.dart';
import 'package:tashil_erp/features/catalog/domain/catalog_models.dart';
import 'package:tashil_erp/features/catalog/presentation/catalog_provider.dart';

enum _CatalogSection { categories, units }

enum _CategoryFilter { all, activeOnly }

/// Categories and measurement units management screen (`TAS2-9`, Step 06).
///
/// Reads reactively from Drift (`categories`, `units`) and submits all
/// create/edit/disable/tombstone operations online via `upsertMaster`.
class CategoriesUnitsScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<CategoriesUnitsScreen> createState() =>
      _CategoriesUnitsScreenState();
}

class _CategoriesUnitsScreenState extends ConsumerState<CategoriesUnitsScreen> {
  _CatalogSection _section = _CatalogSection.categories;
  _CategoryFilter _categoryFilter = _CategoryFilter.all;
  bool _busy = false;

  Future<void> _openCategoryForm({
    required List<CatalogCategory> allCategories,
    CatalogCategory? editing,
  }) async {
    final saved = await showTashilDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          _CategoryFormDialog(allCategories: allCategories, editing: editing),
    );
    if (saved != null && mounted) {
      showTashilSnackBar(context, saved);
    }
  }

  Future<void> _toggleCategoryActive(CatalogCategory category) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final nextActive = !category.isActive;
      await ref
          .read(catalogRepositoryProvider)
          .setCategoryActive(category: category, isActive: nextActive);
      if (!mounted) return;
      showTashilSnackBar(
        context,
        nextActive
            ? 'تم تفعيل التصنيف "${category.name}".'
            : 'تم تعطيل التصنيف "${category.name}".',
      );
    } on UpsertMasterException catch (error) {
      if (mounted) {
        showTashilSnackBar(context, error.messageAr);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmDeleteCategory(CatalogCategory category) async {
    if (_busy) return;
    final repo = ref.read(catalogRepositoryProvider);
    final dependants = await repo.countCategoryDependants(category.id);
    if (!mounted) return;

    if (dependants.hasAny) {
      final disableBothHint = category.isActive
          ? 'يمكنك تعطيله بدلاً من الحذف حتى لا تتأثر البيانات المرتبطة.'
          : 'انقل الأصناف والتصنيفات الفرعية أولاً.';
      final disableProductsHint = category.isActive
          ? 'يمكنك تعطيله بدلاً من الحذف أو نقل الأصناف أولاً.'
          : 'انقل الأصناف لتصنيف آخر أولاً.';
      final disableChildrenHint = category.isActive
          ? 'يمكنك تعطيله بدلاً من الحذف أو نقل التصنيفات الفرعية أولاً.'
          : 'انقل التصنيفات الفرعية أولاً.';
      final reason =
          dependants.productCount > 0 && dependants.childCategoryCount > 0
          ? 'التصنيف مرتبط بـ ${dependants.productCount} صنف '
                'و${dependants.childCategoryCount} تصنيف فرعي. '
                '$disableBothHint'
          : dependants.productCount > 0
          ? 'التصنيف مستخدم في ${dependants.productCount} صنف. '
                '$disableProductsHint'
          : 'التصنيف يحتوي على ${dependants.childCategoryCount} تصنيف فرعي. '
                '$disableChildrenHint';

      final shouldDisable = await showTashilDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          key: const Key('category_delete_blocked_dialog'),
          title: Text('لا يمكن حذف التصنيف "${category.name}"'),
          content: Text(reason),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(category.isActive ? 'إلغاء' : 'حسناً'),
            ),
            if (category.isActive)
              TextButton(
                key: const Key('category_blocked_disable_button'),
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('تعطيل التصنيف'),
              ),
          ],
        ),
      );
      if (shouldDisable == true && mounted) {
        await _toggleCategoryActive(category);
      }
      return;
    }

    final confirmed = await showTashilDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('حذف التصنيف "${category.name}"؟'),
        content: const Text(
          'سيتم إخفاء التصنيف من القوائم ومزامنة الحذف مع باقي الأجهزة. '
          'لن تتأثر الفواتير السابقة.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('حذف التصنيف'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await repo.deleteCategory(
        id: category.id,
        expectedRevision: category.revision,
      );
      if (!mounted) return;
      showTashilSnackBar(context, 'تم حذف التصنيف "${category.name}".');
    } on CatalogIntegrityException catch (error) {
      if (mounted) {
        showTashilSnackBar(context, error.messageAr);
      }
    } on UpsertMasterException catch (error) {
      if (mounted) {
        showTashilSnackBar(context, error.messageAr);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openUnitForm({CatalogUnit? editing, UnitPreset? preset}) async {
    var dependantProductCount = 0;
    if (editing != null) {
      dependantProductCount = await ref
          .read(catalogRepositoryProvider)
          .countUnitDependants(editing.id);
      if (!mounted) return;
    }
    final minAllowedDecimals = editing != null && dependantProductCount > 0
        ? editing.decimals
        : 0;

    final saved = await showTashilDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _UnitFormDialog(
        editing: editing,
        initialPreset: preset,
        minAllowedDecimals: minAllowedDecimals,
        dependantProductCount: dependantProductCount,
      ),
    );
    if (saved != null && mounted) {
      showTashilSnackBar(context, saved);
    }
  }

  Future<void> _confirmDeleteUnit(CatalogUnit unit) async {
    if (_busy) return;
    final repo = ref.read(catalogRepositoryProvider);
    final dependantProducts = await repo.countUnitDependants(unit.id);
    if (!mounted) return;

    if (dependantProducts > 0) {
      await showTashilDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          key: const Key('unit_delete_blocked_dialog'),
          title: Text('لا يمكن حذف الوحدة "${unit.name}"'),
          content: Text(
            'لا يمكن حذف الوحدة لأنها مستخدمة في $dependantProducts صنف — '
            'عطّل أو انقل الأصناف لوحدة أخرى أولاً.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('حسناً'),
            ),
          ],
        ),
      );
      return;
    }

    final confirmed = await showTashilDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('حذف الوحدة "${unit.name}"؟'),
        content: const Text(
          'سيتم إخفاء الوحدة من القوائم ومزامنة الحذف مع باقي الأجهزة. '
          'لن تتأثر الفواتير السابقة.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('حذف الوحدة'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await repo.deleteUnit(id: unit.id, expectedRevision: unit.revision);
      if (!mounted) return;
      showTashilSnackBar(context, 'تم حذف الوحدة "${unit.name}".');
    } on CatalogIntegrityException catch (error) {
      if (mounted) {
        showTashilSnackBar(context, error.messageAr);
      }
    } on UpsertMasterException catch (error) {
      if (mounted) {
        showTashilSnackBar(context, error.messageAr);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final categoriesAsync = ref.watch(categoriesStreamProvider);
    final unitsAsync = ref.watch(unitsStreamProvider);
    final canEdit = ref.watch(canEditCatalogProvider);
    final allCategories = categoriesAsync.value ?? const <CatalogCategory>[];

    return Scaffold(
      appBar: AppBar(title: const Text('التصنيفات والوحدات')),
      floatingActionButton: canEdit
          ? FloatingActionButton.extended(
              key: Key(
                _section == _CatalogSection.categories
                    ? 'catalog_add_category_fab'
                    : 'catalog_add_unit_fab',
              ),
              onPressed: _busy
                  ? null
                  : () {
                      if (_section == _CatalogSection.categories) {
                        unawaited(
                          _openCategoryForm(allCategories: allCategories),
                        );
                      } else {
                        unawaited(_openUnitForm());
                      }
                    },
              icon: const Icon(Icons.add),
              label: Text(
                _section == _CatalogSection.categories
                    ? 'تصنيف جديد'
                    : 'وحدة جديدة',
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
              ),
            )
          : null,
      body: Column(
        children: [
          if (!canEdit)
            const Padding(
              padding: EdgeInsets.fromLTRB(
                TashilSpacing.page,
                TashilSpacing.md,
                TashilSpacing.page,
                0,
              ),
              child: _ReadOnlyNoticeBanner(),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              TashilSpacing.page,
              TashilSpacing.md,
              TashilSpacing.page,
              TashilSpacing.sm,
            ),
            child: ButtonGroup<_CatalogSection>(
              key: const Key('catalog_section_selector'),
              variant: ButtonGroupVariant.connected,
              expand: true,
              selected: {_section},
              onSelectionChanged: (next) =>
                  setState(() => _section = next.first),
              items: const [
                ButtonGroupItem<_CatalogSection>(
                  value: _CatalogSection.categories,
                  label: 'التصنيفات',
                  icon: Icons.category_outlined,
                ),
                ButtonGroupItem<_CatalogSection>(
                  value: _CatalogSection.units,
                  label: 'الوحدات',
                  icon: Icons.straighten_outlined,
                ),
              ],
            ),
          ),
          if (_busy) const LinearProgressIndicator(),
          Expanded(
            child: _section == _CatalogSection.categories
                ? _buildCategoriesTab(context, categoriesAsync, canEdit)
                : _buildUnitsTab(context, unitsAsync, canEdit),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoriesTab(
    BuildContext context,
    AsyncValue<List<CatalogCategory>> categoriesAsync,
    bool canEdit,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return categoriesAsync.when(
      loading: () => const Center(child: DelayedLoadingIndicator()),
      error: (error, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(TashilSpacing.page),
          child: Text('تعذّر تحميل التصنيفات: $error'),
        ),
      ),
      data: (categories) {
        final byId = <String, CatalogCategory>{
          for (final c in categories) c.id: c,
        };
        final visible = _categoryFilter == _CategoryFilter.activeOnly
            ? categories.where((c) => c.isActive).toList()
            : categories;

        return ListView(
          padding: const EdgeInsets.fromLTRB(
            TashilSpacing.page,
            TashilSpacing.sm,
            TashilSpacing.page,
            TashilSizes.minTouch * 2,
          ),
          children: [
            ButtonGroup<_CategoryFilter>(
              key: const Key('categories_status_filter'),
              variant: ButtonGroupVariant.connected,
              size: ButtonGroupSize.xs,
              expand: true,
              selected: {_categoryFilter},
              onSelectionChanged: (next) =>
                  setState(() => _categoryFilter = next.first),
              items: [
                ButtonGroupItem<_CategoryFilter>(
                  value: _CategoryFilter.all,
                  label: 'الكل (${categories.length})',
                ),
                ButtonGroupItem<_CategoryFilter>(
                  value: _CategoryFilter.activeOnly,
                  label:
                      'النشطة '
                      '(${categories.where((c) => c.isActive).length})',
                ),
              ],
            ),
            const SizedBox(height: TashilSpacing.md),
            if (visible.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(TashilSpacing.xl),
                  child: Column(
                    children: [
                      Icon(
                        Icons.category_outlined,
                        size: 40,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(height: TashilSpacing.md),
                      Text(
                        categories.isEmpty
                            ? 'لا توجد تصنيفات بعد'
                            : 'لا توجد تصنيفات نشطة',
                        style: textTheme.titleMedium,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: TashilSpacing.xs),
                      Text(
                        'أضف تصنيفات لتنظيم الأصناف '
                        'وفلترتها بسرعة في شاشة البيع.',
                        style: textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      if (canEdit) ...[
                        const SizedBox(height: TashilSpacing.lg),
                        FilledButton.tonalIcon(
                          onPressed: () =>
                              _openCategoryForm(allCategories: categories),
                          icon: const Icon(Icons.add),
                          label: const Text('إضافة تصنيف'),
                        ),
                      ],
                    ],
                  ),
                ),
              )
            else
              for (final category in visible) ...[
                _CategoryListCard(
                  category: category,
                  parentName: category.parentId == null
                      ? null
                      : byId[category.parentId]?.name,
                  canEdit: canEdit,
                  busy: _busy,
                  onEdit: () => _openCategoryForm(
                    allCategories: categories,
                    editing: category,
                  ),
                  onToggleActive: () => _toggleCategoryActive(category),
                  onDelete: () => _confirmDeleteCategory(category),
                ),
                const SizedBox(height: TashilSpacing.sm),
              ],
          ],
        );
      },
    );
  }

  Widget _buildUnitsTab(
    BuildContext context,
    AsyncValue<List<CatalogUnit>> unitsAsync,
    bool canEdit,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return unitsAsync.when(
      loading: () => const Center(child: DelayedLoadingIndicator()),
      error: (error, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(TashilSpacing.page),
          child: Text('تعذّر تحميل الوحدات: $error'),
        ),
      ),
      data: (units) {
        return ListView(
          padding: const EdgeInsets.fromLTRB(
            TashilSpacing.page,
            TashilSpacing.sm,
            TashilSpacing.page,
            TashilSizes.minTouch * 2,
          ),
          children: [
            if (units.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(TashilSpacing.xl),
                  child: Column(
                    children: [
                      Icon(
                        Icons.straighten_outlined,
                        size: 40,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(height: TashilSpacing.md),
                      Text(
                        'لا توجد وحدات قياس بعد',
                        style: textTheme.titleMedium,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: TashilSpacing.xs),
                      Text(
                        'ابدأ بوحدة جاهزة أو أضف وحدة جديدة '
                        '(مثل قطعة، كيلو، علبة).',
                        style: textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      if (canEdit) ...[
                        const SizedBox(height: TashilSpacing.md),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: TashilSpacing.sm,
                          runSpacing: TashilSpacing.sm,
                          children: [
                            for (final preset in defaultUnitPresets.take(4))
                              ActionChip(
                                key: Key('unit_empty_preset_${preset.name}'),
                                avatar: Icon(
                                  preset.decimals > 0
                                      ? Icons.scale_outlined
                                      : Icons.inventory_2_outlined,
                                ),
                                label: Text(preset.name),
                                onPressed: () => _openUnitForm(preset: preset),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              )
            else
              for (final unit in units) ...[
                _UnitListCard(
                  unit: unit,
                  canEdit: canEdit,
                  busy: _busy,
                  onEdit: () => _openUnitForm(editing: unit),
                  onDelete: () => _confirmDeleteUnit(unit),
                ),
                const SizedBox(height: TashilSpacing.sm),
              ],
          ],
        );
      },
    );
  }
}

class _CategoryListCard extends StatelessWidget {
  const new({
    required this.category,
    required this.parentName,
    required this.canEdit,
    required this.busy,
    required this.onEdit,
    required this.onToggleActive,
    required this.onDelete,
  });

  final CatalogCategory category;
  final String? parentName;
  final bool canEdit;
  final bool busy;
  final VoidCallback onEdit;
  final VoidCallback onToggleActive;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final subtitleParts = <String>[
      if (parentName != null) 'تابع لـ: $parentName',
      'الترتيب: ${category.sortOrder}',
      if (!category.isActive) 'معطّل',
    ];

    return Card(
      key: Key('category_card_${category.id}'),
      child: ListTile(
        leading: Icon(
          category.isActive ? Icons.folder_outlined : Icons.folder_off_outlined,
          color: category.isActive ? scheme.primary : scheme.onSurfaceVariant,
        ),
        title: Text(
          category.name,
          style: category.isActive
              ? textTheme.titleMedium
              : textTheme.titleMedium?.copyWith(color: scheme.onSurfaceVariant),
        ),
        subtitle: Text(
          subtitleParts.join(' · '),
          style: !category.isActive
              ? textTheme.bodySmall?.copyWith(color: scheme.error)
              : textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
        trailing: canEdit
            ? MenuButton(
                key: Key('category_menu_${category.id}'),
                icon: Icons.more_vert,
                tooltip: 'خيارات ${category.name}',
                style: groupedMenuStyle,
                menuChildren: groupedMenuChildren(context, [
                  [
                    MenuOption(
                      label: 'تعديل',
                      icon: Icons.edit_outlined,
                      onPressed: busy ? null : onEdit,
                    ),
                    MenuOption(
                      label: category.isActive ? 'تعطيل' : 'تفعيل',
                      icon: category.isActive
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      onPressed: busy ? null : onToggleActive,
                    ),
                  ],
                  [
                    MenuOption(
                      label: 'حذف',
                      icon: Icons.delete_outline,
                      onPressed: busy ? null : onDelete,
                    ),
                  ],
                ]),
              )
            : null,
        onTap: !canEdit || busy ? null : onEdit,
      ),
    );
  }
}

class _UnitListCard extends StatelessWidget {
  const new({
    required this.unit,
    required this.canEdit,
    required this.busy,
    required this.onEdit,
    required this.onDelete,
  });

  final CatalogUnit unit;
  final bool canEdit;
  final bool busy;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final decimalSummary = unit.allowsFractionalQuantity
        ? 'يسمح بكمية عشرية (${unit.decimals} منازل)'
        : 'كميات صحيحة فقط (0 منازل)';
    final subtitle = unit.etaUnitCode == null
        ? decimalSummary
        : '$decimalSummary · ETA: ${Bidi.ltr(unit.etaUnitCode!)}';

    return Card(
      key: Key('unit_card_${unit.id}'),
      child: ListTile(
        leading: Icon(
          unit.allowsFractionalQuantity
              ? Icons.scale_outlined
              : Icons.inventory_2_outlined,
          color: unit.allowsFractionalQuantity
              ? scheme.tertiary
              : scheme.primary,
        ),
        title: Text(unit.name, style: textTheme.titleMedium),
        subtitle: Text(
          subtitle,
          style: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
        trailing: canEdit
            ? MenuButton(
                key: Key('unit_menu_${unit.id}'),
                icon: Icons.more_vert,
                tooltip: 'خيارات ${unit.name}',
                style: groupedMenuStyle,
                menuChildren: groupedMenuChildren(context, [
                  [
                    MenuOption(
                      label: 'تعديل',
                      icon: Icons.edit_outlined,
                      onPressed: busy ? null : onEdit,
                    ),
                  ],
                  [
                    MenuOption(
                      label: 'حذف',
                      icon: Icons.delete_outline,
                      onPressed: busy ? null : onDelete,
                    ),
                  ],
                ]),
              )
            : null,
        onTap: !canEdit || busy ? null : onEdit,
      ),
    );
  }
}

class _CategoryFormDialog extends ConsumerStatefulWidget {
  const new({required this.allCategories, this.editing});

  final List<CatalogCategory> allCategories;
  final CatalogCategory? editing;

  @override
  ConsumerState<_CategoryFormDialog> createState() =>
      _CategoryFormDialogState();
}

class _CategoryFormDialogState extends ConsumerState<_CategoryFormDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _sortOrderController;
  String? _parentId;
  bool _isActive = true;
  bool _saving = false;
  bool _dirty = false;
  String? _nameError;
  String? _sortOrderError;
  String? _parentError;
  String? _submitError;

  bool get _isEditing => widget.editing != null;

  List<CatalogCategory> get _eligibleParents {
    final editingId = widget.editing?.id;
    return widget.allCategories
        .where(
          (candidate) =>
              validateCategoryParent(
                categoryId: editingId,
                parentId: candidate.id,
                allCategories: widget.allCategories,
              ) ==
              null,
        )
        .toList();
  }

  @override
  void initState() {
    super.initState();
    final editing = widget.editing;
    _nameController = TextEditingController(text: editing?.name ?? '');
    _sortOrderController = TextEditingController(
      text: editing == null ? '0' : '${editing.sortOrder}',
    );
    _parentId = editing?.parentId;
    _isActive = editing?.isActive ?? true;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _sortOrderController.dispose();
    super.dispose();
  }

  Future<void> _handleSave() async {
    if (_saving) return;
    final nameError = validateCategoryName(_nameController.text);
    final sortError = validateCategorySortOrderText(_sortOrderController.text);
    final parentError = validateCategoryParent(
      categoryId: widget.editing?.id,
      parentId: _parentId,
      allCategories: widget.allCategories,
    );

    if (nameError != null || sortError != null || parentError != null) {
      setState(() {
        _nameError = nameError;
        _sortOrderError = sortError;
        _parentError = parentError;
      });
      return;
    }

    final sortOrder = _sortOrderController.text.trim().isEmpty
        ? 0
        : int.parse(_sortOrderController.text.trim());

    setState(() {
      _saving = true;
      _nameError = null;
      _sortOrderError = null;
      _parentError = null;
      _submitError = null;
    });

    try {
      await ref
          .read(catalogRepositoryProvider)
          .saveCategory(
            id: widget.editing?.id,
            name: _nameController.text.trim(),
            parentId: _parentId,
            sortOrder: sortOrder,
            isActive: _isActive,
            expectedRevision: widget.editing?.revision,
          );
      if (!mounted) return;
      Navigator.pop(
        context,
        _isEditing ? 'تم تحديث التصنيف.' : 'تمت إضافة التصنيف.',
      );
    } on UpsertMasterException catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _submitError = error.messageAr;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _submitError = 'تعذّر حفظ التصنيف. حاول مرة أخرى.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final eligibleParents = _eligibleParents;

    return FormDialog(
      title: _isEditing ? 'تعديل التصنيف' : 'تصنيف جديد',
      saveLabel: _isEditing ? 'حفظ التعديلات' : 'إضافة التصنيف',
      onSave: _handleSave,
      dirty: _dirty && !_saving,
      saving: _saving,
      child: FormColumn(
        children: [
          const RequiredFieldsNote(),
          if (_submitError != null) _FormErrorBanner(message: _submitError!),
          TashilTextField(
            key: const Key('category_name_field'),
            controller: _nameController,
            label: 'اسم التصنيف',
            isRequired: true,
            maxLength: maxCategoryNameLength,
            clearable: true,
            enabled: !_saving,
            errorText: _nameError,
            onChanged: (_) => setState(() {
              _dirty = true;
              _nameError = null;
            }),
          ),
          DropdownMenu<String?>(
            key: const Key('category_parent_dropdown'),
            initialSelection: eligibleParents.any((c) => c.id == _parentId)
                ? _parentId
                : null,
            enabled: !_saving,
            expandedInsets: EdgeInsets.zero,
            label: const Text('التصنيف الأب (اختياري)'),
            errorText: _parentError,
            onSelected: (value) => setState(() {
              _parentId = value;
              _dirty = true;
              _parentError = null;
            }),
            dropdownMenuEntries: [
              const DropdownMenuEntry<String?>(
                value: null,
                label: 'بدون تصنيف أب',
              ),
              for (final cat in eligibleParents)
                DropdownMenuEntry<String?>(value: cat.id, label: cat.name),
            ],
          ),
          TashilTextField(
            key: const Key('category_sort_order_field'),
            controller: _sortOrderController,
            label: 'ترتيب العرض',
            keyboardType: TextInputType.number,
            textDirection: TextDirection.ltr,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            supportingText: 'رقم أصغر يظهر أولاً (الافتراضي 0)',
            enabled: !_saving,
            errorText: _sortOrderError,
            onChanged: (_) => setState(() {
              _dirty = true;
              _sortOrderError = null;
            }),
          ),
          SwitchListTile(
            key: const Key('category_active_switch'),
            contentPadding: EdgeInsets.zero,
            title: const Text('التصنيف نشط'),
            subtitle: const Text('يظهر في فلترة الأصناف بشاشة البيع'),
            value: _isActive,
            onChanged: _saving
                ? null
                : (value) => setState(() {
                    _isActive = value;
                    _dirty = true;
                  }),
          ),
        ],
      ),
    );
  }
}

class _UnitFormDialog extends ConsumerStatefulWidget {
  const new({
    this.editing,
    this.initialPreset,
    this.minAllowedDecimals = 0,
    this.dependantProductCount = 0,
  });

  final CatalogUnit? editing;
  final UnitPreset? initialPreset;
  final int minAllowedDecimals;
  final int dependantProductCount;

  @override
  ConsumerState<_UnitFormDialog> createState() => _UnitFormDialogState();
}

class _UnitFormDialogState extends ConsumerState<_UnitFormDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _etaCodeController;
  late int _decimals;
  bool _saving = false;
  bool _dirty = false;
  String? _nameError;
  String? _etaCodeError;
  String? _submitError;

  bool get _isEditing => widget.editing != null;

  @override
  void initState() {
    super.initState();
    final editing = widget.editing;
    final preset = widget.initialPreset;
    _nameController = TextEditingController(
      text: editing?.name ?? preset?.name ?? '',
    );
    _etaCodeController = TextEditingController(
      text: editing?.etaUnitCode ?? preset?.etaUnitCode ?? '',
    );
    _decimals = editing?.decimals ?? preset?.decimals ?? 0;
    _dirty = preset != null;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _etaCodeController.dispose();
    super.dispose();
  }

  void _applyPreset(UnitPreset preset) {
    setState(() {
      _nameController.text = preset.name;
      _etaCodeController.text = preset.etaUnitCode;
      _decimals = preset.decimals;
      _dirty = true;
      _nameError = null;
      _etaCodeError = null;
    });
  }

  Future<void> _handleSave() async {
    if (_saving) return;
    final nameError = validateUnitName(_nameController.text);
    final codeError = validateEtaUnitCode(_etaCodeController.text);
    if (nameError != null || codeError != null) {
      setState(() {
        _nameError = nameError;
        _etaCodeError = codeError;
      });
      return;
    }

    setState(() {
      _saving = true;
      _nameError = null;
      _etaCodeError = null;
      _submitError = null;
    });

    try {
      await ref
          .read(catalogRepositoryProvider)
          .saveUnit(
            id: widget.editing?.id,
            name: _nameController.text.trim(),
            etaUnitCode: _etaCodeController.text.trim().isEmpty
                ? null
                : _etaCodeController.text.trim(),
            decimals: _decimals,
            expectedRevision: widget.editing?.revision,
          );
      if (!mounted) return;
      Navigator.pop(
        context,
        _isEditing ? 'تم تحديث الوحدة.' : 'تمت إضافة الوحدة.',
      );
    } on CatalogIntegrityException catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _submitError = error.messageAr;
      });
    } on UpsertMasterException catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _submitError = error.messageAr;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _submitError = 'تعذّر حفظ الوحدة. حاول مرة أخرى.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return FormDialog(
      title: _isEditing ? 'تعديل الوحدة' : 'وحدة جديدة',
      saveLabel: _isEditing ? 'حفظ التعديلات' : 'إضافة الوحدة',
      onSave: _handleSave,
      dirty: _dirty && !_saving,
      saving: _saving,
      child: FormColumn(
        children: [
          const RequiredFieldsNote(),
          if (_submitError != null) _FormErrorBanner(message: _submitError!),
          if (!_isEditing)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'قوالب جاهزة',
                  style: textTheme.labelLarge?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: TashilSpacing.sm),
                Wrap(
                  spacing: TashilSpacing.sm,
                  runSpacing: TashilSpacing.xs,
                  children: [
                    for (final preset in defaultUnitPresets)
                      ActionChip(
                        key: Key('unit_form_preset_${preset.name}'),
                        label: Text(preset.name),
                        onPressed: _saving ? null : () => _applyPreset(preset),
                      ),
                  ],
                ),
              ],
            ),
          TashilTextField(
            key: const Key('unit_name_field'),
            controller: _nameController,
            label: 'اسم الوحدة',
            isRequired: true,
            maxLength: maxUnitNameLength,
            clearable: true,
            enabled: !_saving,
            errorText: _nameError,
            onChanged: (_) => setState(() {
              _dirty = true;
              _nameError = null;
            }),
          ),
          TashilTextField(
            key: const Key('unit_eta_code_field'),
            controller: _etaCodeController,
            label: 'كود وحدة ETA',
            textDirection: TextDirection.ltr,
            maxLength: maxEtaUnitCodeLength,
            clearable: true,
            enabled: !_saving,
            supportingText: 'اختياري للفاتورة الإلكترونية (مثل EA، KGM، BX)',
            errorText: _etaCodeError,
            onChanged: (_) => setState(() {
              _dirty = true;
              _etaCodeError = null;
            }),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('المنازل العشرية المسموحة', style: textTheme.titleSmall),
              const SizedBox(height: TashilSpacing.sm),
              ButtonGroup<int>(
                key: const Key('unit_decimals_selector'),
                variant: ButtonGroupVariant.connected,
                expand: true,
                selected: {_decimals},
                onSelectionChanged: _saving
                    ? null
                    : (next) {
                        final candidate = next.first;
                        if (candidate < widget.minAllowedDecimals) return;
                        setState(() {
                          _decimals = candidate;
                          _dirty = true;
                        });
                      },
                items: [
                  for (var d = 0; d <= maxUnitDecimals; d++)
                    ButtonGroupItem<int>(
                      value: d,
                      label: '$d',
                      enabled: d >= widget.minAllowedDecimals,
                    ),
                ],
              ),
              const SizedBox(height: TashilSpacing.xs),
              Text(
                _decimals == 0
                    ? 'كميات صحيحة فقط (مناسب للقطعة والعلبة والكرتونة).'
                    : 'يسمح بكمية عشرية حتى $_decimals منازل '
                          '(مناسب للكيلو واللتر).',
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              if (widget.minAllowedDecimals > 0) ...[
                const SizedBox(height: TashilSpacing.xs),
                Text(
                  'لا يمكن تقليل المنازل العشرية عن '
                  '${widget.minAllowedDecimals} لأن الوحدة مستخدمة في '
                  '${widget.dependantProductCount} صنف.',
                  key: const Key('unit_decimals_locked_note'),
                  style: textTheme.bodySmall?.copyWith(color: scheme.error),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _ReadOnlyNoticeBanner extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Material(
      key: const Key('catalog_readonly_banner'),
      color: scheme.secondaryContainer,
      borderRadius: BorderRadius.circular(TashilRadius.medium),
      child: Padding(
        padding: const EdgeInsets.all(TashilSpacing.md),
        child: Row(
          children: [
            Icon(Icons.lock_outline, color: scheme.onSecondaryContainer),
            const SizedBox(width: TashilSpacing.sm),
            Expanded(
              child: Text(
                'وضع العرض فقط — لا تملك صلاحية تعديل التصنيفات أو الوحدات.',
                style: textTheme.bodyMedium?.copyWith(
                  color: scheme.onSecondaryContainer,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FormErrorBanner extends StatelessWidget {
  const new({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Material(
      key: const Key('catalog_form_error_banner'),
      color: scheme.errorContainer,
      borderRadius: BorderRadius.circular(TashilRadius.medium),
      child: Padding(
        padding: const EdgeInsets.all(TashilSpacing.md),
        child: Row(
          children: [
            Icon(Icons.error_outline, color: scheme.onErrorContainer),
            const SizedBox(width: TashilSpacing.sm),
            Expanded(
              child: Text(
                message,
                style: textTheme.bodyMedium?.copyWith(
                  color: scheme.onErrorContainer,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
