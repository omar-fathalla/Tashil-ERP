import 'dart:async' show unawaited;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/text_fields.dart';
import 'package:tashil_erp/core/sync/master_data_client.dart';
import 'package:tashil_erp/features/expenses/data/expense_category_repository.dart';
import 'package:tashil_erp/features/expenses/domain/expense_models.dart';
import 'package:tashil_erp/features/expenses/presentation/expenses_provider.dart';

/// Online-first expense categories management screen optimized for SUNMI V3
/// (`360×780` dp portrait, RTL, `TAS2-48`).
///
/// Guarantees:
/// - Defense-in-depth RBAC gate on [canViewExpensesProvider] and
///   [canCreateExpensesProvider].
/// - All creates, renames, and enable/disable toggles go online through
///   `upsertMaster('expenseCategories')` via [ExpenseCategoryRepository].
class ExpenseCategoriesScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<ExpenseCategoriesScreen> createState() =>
      _ExpenseCategoriesScreenState();
}

class _ExpenseCategoriesScreenState
    extends ConsumerState<ExpenseCategoriesScreen> {
  bool _saving = false;
  String? _errorAr;
  String? _successAr;

  Future<void> _openEditor({ExpenseCategoryView? existing}) async {
    if (_saving) return;
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _ExpenseCategoryDialog(initialName: existing?.name),
    );
    if (!mounted || name == null) return;

    setState(() {
      _saving = true;
      _errorAr = null;
      _successAr = null;
    });

    try {
      final saved = await ref
          .read(expenseCategoryRepositoryProvider)
          .saveCategory(
            id: existing?.id,
            name: name,
            isActive: existing?.isActive ?? true,
            expectedRevision: existing?.revision,
          );
      if (!mounted) return;
      setState(() {
        _saving = false;
        _successAr = existing == null
            ? 'تمت إضافة نوع المصروف "${saved.name}".'
            : 'تم تحديث نوع المصروف "${saved.name}".';
      });
    } on ExpenseException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorAr = e.messageAr;
      });
    } on UpsertMasterException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorAr = _mapUpsertErrorAr(e);
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorAr = 'تعذّر حفظ نوع المصروف. تحقق من الاتصال وحاول مرة أخرى.';
      });
    }
  }

  Future<void> _toggleActive(
    ExpenseCategoryView category,
    bool nextActive,
  ) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _errorAr = null;
      _successAr = null;
    });

    try {
      final saved = await ref
          .read(expenseCategoryRepositoryProvider)
          .setCategoryActive(category: category, isActive: nextActive);
      if (!mounted) return;
      setState(() {
        _saving = false;
        _successAr = nextActive
            ? 'تم تفعيل "${saved.name}".'
            : 'تم تعطيل "${saved.name}".';
      });
    } on UpsertMasterException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorAr = _mapUpsertErrorAr(e);
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorAr = 'تعذّر تحديث حالة نوع المصروف. تحقق من الاتصال.';
      });
    }
  }

  static String _mapUpsertErrorAr(UpsertMasterException error) {
    return switch (error.kind) {
      UpsertMasterErrorKind.network =>
        'إدارة أنواع المصروفات تتطلب اتصالاً بالإنترنت.',
      UpsertMasterErrorKind.permissionDenied =>
        'لا تملك صلاحية تعديل أنواع المصروفات.',
      UpsertMasterErrorKind.revisionConflict =>
        'تم تعديل هذا النوع من جهاز آخر. جاري التحديث، حاول مرة أخرى.',
      UpsertMasterErrorKind.unauthenticated => 'يرجى إعادة تفعيل الجهاز أولاً.',
      _ =>
        error.messageAr.isNotEmpty
            ? error.messageAr
            : 'تعذّر حفظ التغيير على الخادم. حاول مرة أخرى.',
    };
  }

  @override
  Widget build(BuildContext context) {
    final canView = ref.watch(canViewExpensesProvider);
    final canCreate = ref.watch(canCreateExpensesProvider);
    final scheme = Theme.of(context).colorScheme;
    final sem = TashilSemanticColors.of(context);
    final text = Theme.of(context).textTheme;

    if (!canView) {
      return Scaffold(
        appBar: AppBar(title: const Text('أنواع المصروفات')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(TashilSpacing.lg),
            child: Column(
              key: const Key('expense_categories_forbidden'),
              mainAxisSize: MainAxisSize.min,
              spacing: TashilSpacing.md,
              children: [
                Icon(
                  Icons.lock_outline,
                  size: TashilSizes.posButtonHeight,
                  color: scheme.onSurfaceVariant,
                ),
                Text(
                  'لا تملك صلاحية الوصول إلى أنواع المصروفات.',
                  style: text.titleMedium,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      );
    }

    final categoriesAsync = ref.watch(allExpenseCategoriesProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('أنواع المصروفات')),
      body: ListView(
        padding: const EdgeInsets.all(TashilSpacing.page),
        children: [
          if (canCreate) ...[
            FilledButton.icon(
              key: const Key('add_expense_category_button'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(TashilSizes.posButtonHeight),
              ),
              onPressed: _saving ? null : () => unawaited(_openEditor()),
              icon: const Icon(Icons.add_outlined),
              label: const Text(
                'إضافة نوع',
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(height: TashilSpacing.sm),
          ],
          if (_errorAr != null) ...[
            Container(
              key: const Key('expense_categories_error_banner'),
              padding: const EdgeInsets.all(TashilSpacing.sm),
              decoration: BoxDecoration(
                color: scheme.errorContainer,
                borderRadius: BorderRadius.circular(TashilRadius.medium),
              ),
              child: Text(
                _errorAr!,
                style: text.bodyMedium?.copyWith(
                  color: scheme.onErrorContainer,
                ),
              ),
            ),
            const SizedBox(height: TashilSpacing.sm),
          ],
          if (_successAr != null) ...[
            Container(
              key: const Key('expense_categories_success_banner'),
              padding: const EdgeInsets.all(TashilSpacing.sm),
              decoration: BoxDecoration(
                color: sem.successContainer,
                borderRadius: BorderRadius.circular(TashilRadius.medium),
              ),
              child: Text(
                _successAr!,
                style: text.bodyMedium?.copyWith(color: sem.onSuccessContainer),
              ),
            ),
            const SizedBox(height: TashilSpacing.sm),
          ],
          categoriesAsync.when(
            loading: () => const Center(
              child: Padding(
                padding: EdgeInsets.all(TashilSpacing.lg),
                child: LoadingIndicator(),
              ),
            ),
            error: (_, _) => Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(TashilSpacing.md),
                child: Text(
                  'تعذّر تحميل أنواع المصروفات.',
                  style: text.bodyMedium?.copyWith(color: scheme.error),
                ),
              ),
            ),
            data: (categories) {
              if (categories.isEmpty) {
                return Card(
                  key: const Key('expense_categories_empty'),
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(TashilSpacing.lg),
                    child: Text(
                      'لا توجد أنواع مصروفات بعد. أضف أول نوع مثل الإيجار '
                      'أو الكهرباء.',
                      style: text.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                );
              }

              return Column(
                spacing: TashilSpacing.xs,
                children: [
                  for (final cat in categories)
                    Card(
                      key: Key('expense_category_tile_${cat.id}'),
                      margin: EdgeInsets.zero,
                      child: ListTile(
                        leading: Icon(
                          cat.isActive
                              ? Icons.label_outlined
                              : Icons.label_off_outlined,
                          color: cat.isActive
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                        ),
                        title: Text(
                          cat.name,
                          style: text.titleSmall?.copyWith(
                            color: cat.isActive
                                ? scheme.onSurface
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                        subtitle: Text(
                          cat.isActive ? 'مفعّل' : 'معطّل',
                          style: text.bodySmall?.copyWith(
                            color: cat.isActive
                                ? sem.success
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                        trailing: canCreate
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    key: Key('edit_expense_cat_${cat.id}'),
                                    tooltip: 'تعديل الاسم',
                                    icon: const Icon(Icons.edit_outlined),
                                    onPressed: _saving
                                        ? null
                                        : () => unawaited(
                                            _openEditor(existing: cat),
                                          ),
                                  ),
                                  Switch.adaptive(
                                    key: Key('toggle_expense_cat_${cat.id}'),
                                    value: cat.isActive,
                                    onChanged: _saving
                                        ? null
                                        : (v) =>
                                              unawaited(_toggleActive(cat, v)),
                                  ),
                                ],
                              )
                            : null,
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ExpenseCategoryDialog extends StatefulWidget {
  const new({this.initialName});

  final String? initialName;

  @override
  State<_ExpenseCategoryDialog> createState() => _ExpenseCategoryDialogState();
}

class _ExpenseCategoryDialogState extends State<_ExpenseCategoryDialog> {
  late final TextEditingController _nameController;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName ?? '');
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _confirm() {
    final err = ExpenseCategoryRepository.validateName(_nameController.text);
    if (err != null) {
      setState(() => _errorText = err);
      return;
    }
    Navigator.of(context).pop(_nameController.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.initialName != null;
    return AlertDialog(
      title: Text(isEdit ? 'تعديل نوع المصروف' : 'نوع مصروف جديد'),
      content: TashilTextField(
        key: const Key('expense_category_name_field'),
        label: 'اسم النوع',
        isRequired: true,
        controller: _nameController,
        errorText: _errorText,
        maxLength: kMaxExpenseCategoryNameLength,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(
            'إلغاء',
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        FilledButton(
          key: const Key('save_expense_category_dialog_button'),
          onPressed: _confirm,
          child: const Text(
            'حفظ',
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
