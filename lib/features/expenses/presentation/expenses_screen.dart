import 'dart:async' show unawaited;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/role.dart' show formatCairoTimestamp;
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/button_group.dart';
import 'package:tashil_erp/core/design/widgets/loading_indicator.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/core/design/widgets/text_fields.dart';
import 'package:tashil_erp/features/expenses/domain/expense_models.dart';
import 'package:tashil_erp/features/expenses/presentation/expense_categories_screen.dart';
import 'package:tashil_erp/features/expenses/presentation/expenses_provider.dart';
import 'package:tashil_erp/features/expenses/presentation/expenses_report_screen.dart';
import 'package:tashil_erp/features/shifts/presentation/shift_provider.dart';
import 'package:tashil_erp/features/shifts/presentation/shift_screen.dart';

/// Immutable branch expenses recording & history screen optimized for SUNMI V3
/// (`360×780` dp portrait, RTL, `TAS2-40`).
///
/// Guarantees:
/// - Defense-in-depth RBAC gate on [canViewExpensesProvider] and
///   [canCreateExpensesProvider].
/// - Supports drawer (`درج الكاش`, attached to the active open shift and
///   deducted from expected cash) and safe (`الخزنة`, outside shift cash).
/// - Never edits or deletes committed expenses (`AGENTS.md` Rule #7); voiding
///   writes a new immutable negative-amount reversal document.
class ExpensesScreen extends ConsumerStatefulWidget {
  const new({super.key, this.initialSource = ExpenseSource.drawer});

  final ExpenseSource initialSource;

  @override
  ConsumerState<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends ConsumerState<ExpensesScreen> {
  late ExpenseSource _source;
  String? _selectedCategoryId;
  final _amountController = TextEditingController();
  final _noteController = TextEditingController();

  bool _saving = false;
  String? _errorAr;
  String? _successAr;

  @override
  void initState() {
    super.initState();
    _source = widget.initialSource;
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _selectSource(ExpenseSource next) {
    if (next == _source || _saving) return;
    setState(() {
      _source = next;
      _errorAr = null;
      _successAr = null;
    });
  }

  Future<void> _submitExpense(List<ExpenseCategoryView> categories) async {
    if (_saving) return;
    final identity = ref.read(deviceActivationProvider).identity;
    final actor = ref.read(memberSessionProvider).activeMember;
    if (identity == null || actor == null) {
      setState(() {
        _errorAr = 'يجب تفعيل الجهاز وتسجيل الدخول أولاً.';
        _successAr = null;
      });
      return;
    }

    final resolvedCategoryId =
        _selectedCategoryId ??
        (categories.isNotEmpty ? categories.first.id : null);
    if (resolvedCategoryId == null || resolvedCategoryId.isEmpty) {
      setState(() {
        _errorAr = 'اختر نوع المصروف أولاً.';
        _successAr = null;
      });
      return;
    }

    final amountPiastres = Money.parsePiastres(_amountController.text.trim());
    if (amountPiastres == null || amountPiastres <= 0) {
      setState(() {
        _errorAr = 'أدخل مبلغاً صحيحاً أكبر من صفر.';
        _successAr = null;
      });
      return;
    }

    setState(() {
      _saving = true;
      _errorAr = null;
      _successAr = null;
    });

    try {
      final committed = await ref
          .read(expenseServiceProvider)
          .commitExpense(
            branchId: identity.branchId,
            deviceId: identity.deviceId,
            createdBy: actor.id,
            categoryId: resolvedCategoryId,
            amount: amountPiastres,
            source: _source,
            note: _noteController.text,
          );
      if (!mounted) return;
      unawaited(HapticFeedback.mediumImpact());
      setState(() {
        _saving = false;
        _amountController.clear();
        _noteController.clear();
        _successAr =
            'تم تسجيل المصروف ${committed.expenseNo} '
            '(${committed.categoryName}) من ${committed.source.labelAr}.';
      });
    } on ExpenseException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorAr = e.messageAr;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorAr = 'تعذّر حفظ المصروف. حاول مرة أخرى.';
      });
    }
  }

  Future<void> _openExpenseDetails(
    CommittedExpense expense, {
    required bool alreadyVoided,
    required bool canCreate,
  }) async {
    final canVoid = canCreate && !expense.isVoid && !alreadyVoided;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(TashilSpacing.page),
          child: Column(
            key: const Key('expense_details_sheet'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: TashilSpacing.md,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(expense.categoryName, style: text.titleLarge),
                        Text(
                          '${expense.expenseNo} · ${expense.source.labelAr}',
                          style: text.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  MoneyText(
                    expense.amount,
                    style: text.titleLarge?.copyWith(
                      color: expense.isVoid ? scheme.primary : scheme.error,
                    ),
                  ),
                ],
              ),
              const Divider(height: TashilSpacing.xs),
              _DetailRow(label: 'المسجّل', value: expense.cashierName),
              _DetailRow(label: 'مصدر الصرف', value: expense.source.labelAr),
              _DetailRow(
                label: 'التوقيت',
                value: formatCairoTimestamp(expense.deviceTimeMs),
              ),
              if (expense.note != null && expense.note!.isNotEmpty)
                _DetailRow(label: 'ملاحظات', value: expense.note!),
              if (alreadyVoided)
                Text(
                  'تم إلغاء هذا المصروف بقيد عكسي سابق.',
                  style: text.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              if (canVoid)
                OutlinedButton.icon(
                  key: const Key('void_expense_action_button'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: scheme.error,
                    minimumSize: const Size.fromHeight(
                      TashilSizes.posButtonHeight,
                    ),
                  ),
                  onPressed: () {
                    Navigator.of(sheetCtx).pop();
                    unawaited(_voidExpense(expense));
                  },
                  icon: const Icon(Icons.undo_outlined),
                  label: const Text(
                    'إلغاء المصروف',
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _voidExpense(CommittedExpense expense) async {
    final identity = ref.read(deviceActivationProvider).identity;
    final actor = ref.read(memberSessionProvider).activeMember;
    if (identity == null || actor == null) return;

    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _VoidExpenseDialog(expenseNo: expense.expenseNo),
    );
    if (!mounted || reason == null || reason.isEmpty) return;

    setState(() {
      _saving = true;
      _errorAr = null;
      _successAr = null;
    });

    try {
      final reversal = await ref
          .read(expenseServiceProvider)
          .voidExpense(
            expenseId: expense.id,
            branchId: identity.branchId,
            deviceId: identity.deviceId,
            createdBy: actor.id,
            reason: reason,
          );
      if (!mounted) return;
      unawaited(HapticFeedback.mediumImpact());
      setState(() {
        _saving = false;
        _successAr =
            'تم إلغاء المصروف ${expense.expenseNo} بقيد ${reversal.expenseNo}.';
      });
    } on ExpenseException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorAr = e.messageAr;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorAr = 'تعذّر إلغاء المصروف. حاول مرة أخرى.';
      });
    }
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
        appBar: AppBar(title: const Text('المصروفات')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(TashilSpacing.lg),
            child: Column(
              key: const Key('expenses_forbidden_message'),
              mainAxisSize: MainAxisSize.min,
              spacing: TashilSpacing.md,
              children: [
                Icon(
                  Icons.lock_outline,
                  size: TashilSizes.posButtonHeight,
                  color: scheme.onSurfaceVariant,
                ),
                Text(
                  'لا تملك صلاحية الوصول إلى المصروفات.',
                  style: text.titleMedium,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      );
    }

    final categoriesAsync = ref.watch(activeExpenseCategoriesProvider);
    final categories = categoriesAsync.value ?? const <ExpenseCategoryView>[];
    final expensesAsync = ref.watch(recentExpensesProvider);
    final voidedIds =
        ref.watch(voidedExpenseIdsProvider).value ?? const <String>{};
    final activeShift = ref.watch(activeShiftProvider).value;

    final effectiveSelectedCategoryId =
        categories.any((c) => c.id == _selectedCategoryId)
        ? _selectedCategoryId
        : (categories.isNotEmpty ? categories.first.id : null);

    return Scaffold(
      appBar: AppBar(
        title: const Text('المصروفات'),
        actions: [
          IconButton(
            key: const Key('expenses_open_report_button'),
            tooltip: 'تقرير المصروفات',
            icon: const Icon(Icons.assessment_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const ExpensesReportScreen(),
              ),
            ),
          ),
          IconButton(
            key: const Key('expenses_open_categories_button'),
            tooltip: 'أنواع المصروفات',
            icon: const Icon(Icons.category_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const ExpenseCategoriesScreen(),
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(TashilSpacing.page),
        children: [
          if (canCreate) ...[
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(TashilSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: TashilSpacing.md,
                  children: [
                    Text('تسجيل مصروف جديد', style: text.titleMedium),
                    ButtonGroup<ExpenseSource>(
                      key: const Key('expense_source_group'),
                      variant: ButtonGroupVariant.connected,
                      expand: true,
                      selected: <ExpenseSource>{_source},
                      onSelectionChanged: (next) {
                        if (next.isNotEmpty) {
                          _selectSource(next.first);
                        }
                      },
                      items: const <ButtonGroupItem<ExpenseSource>>[
                        ButtonGroupItem<ExpenseSource>(
                          value: ExpenseSource.drawer,
                          label: 'درج الكاش',
                          icon: Icons.point_of_sale_outlined,
                        ),
                        ButtonGroupItem<ExpenseSource>(
                          value: ExpenseSource.safe,
                          label: 'الخزنة',
                          icon: Icons.savings_outlined,
                        ),
                      ],
                    ),
                    if (_source == ExpenseSource.drawer)
                      _DrawerShiftBanner(
                        activeShiftCashier: activeShift?.cashierName,
                        onOpenShift: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const ShiftScreen(),
                          ),
                        ),
                      ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: TashilSpacing.xs,
                      children: [
                        Text('نوع المصروف', style: text.labelLarge),
                        if (categoriesAsync.isLoading && categories.isEmpty)
                          const Center(child: LoadingIndicator())
                        else if (categories.isEmpty)
                          Container(
                            key: const Key('expense_no_categories_banner'),
                            padding: const EdgeInsets.all(TashilSpacing.sm),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerHigh,
                              borderRadius: BorderRadius.circular(
                                TashilRadius.medium,
                              ),
                            ),
                            child: Text(
                              'لا توجد أنواع مصروفات مفعّلة. '
                              'أضف نوعاً أو زامن البيانات أولاً.',
                              style: text.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          )
                        else
                          Wrap(
                            key: const Key('expense_category_chips'),
                            spacing: TashilSpacing.xs,
                            runSpacing: TashilSpacing.xs,
                            children: [
                              for (final cat in categories)
                                ChoiceChip(
                                  key: Key('expense_cat_${cat.id}'),
                                  label: Text(
                                    cat.name,
                                    maxLines: 1,
                                    softWrap: false,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  selected:
                                      effectiveSelectedCategoryId == cat.id,
                                  onSelected: _saving
                                      ? null
                                      : (_) => setState(() {
                                          _selectedCategoryId = cat.id;
                                          _errorAr = null;
                                        }),
                                ),
                            ],
                          ),
                      ],
                    ),
                    TashilTextField(
                      key: const Key('expense_amount_field'),
                      label: 'المبلغ',
                      isRequired: true,
                      controller: _amountController,
                      suffixText: 'ج.م',
                      textDirection: TextDirection.ltr,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      enabled: !_saving,
                    ),
                    TashilTextField(
                      key: const Key('expense_note_field'),
                      label: 'ملاحظات (اختياري)',
                      controller: _noteController,
                      lines: TextFieldLines.multi,
                      maxLines: 3,
                      enabled: !_saving,
                    ),
                    if (_errorAr != null)
                      Container(
                        key: const Key('expense_error_banner'),
                        padding: const EdgeInsets.all(TashilSpacing.sm),
                        decoration: BoxDecoration(
                          color: scheme.errorContainer,
                          borderRadius: BorderRadius.circular(
                            TashilRadius.medium,
                          ),
                        ),
                        child: Text(
                          _errorAr!,
                          style: text.bodyMedium?.copyWith(
                            color: scheme.onErrorContainer,
                          ),
                        ),
                      ),
                    if (_successAr != null)
                      Container(
                        key: const Key('expense_success_banner'),
                        padding: const EdgeInsets.all(TashilSpacing.sm),
                        decoration: BoxDecoration(
                          color: sem.successContainer,
                          borderRadius: BorderRadius.circular(
                            TashilRadius.medium,
                          ),
                        ),
                        child: Text(
                          _successAr!,
                          style: text.bodyMedium?.copyWith(
                            color: sem.onSuccessContainer,
                          ),
                        ),
                      ),
                    FilledButton.icon(
                      key: const Key('save_expense_button'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(
                          TashilSizes.posButtonHeight,
                        ),
                      ),
                      onPressed:
                          _saving ||
                              categories.isEmpty ||
                              (_source == ExpenseSource.drawer &&
                                  activeShift == null)
                          ? null
                          : () => unawaited(_submitExpense(categories)),
                      icon: _saving
                          ? const SizedBox.square(
                              dimension: TashilSpacing.lg,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.check_outlined),
                      label: const Text(
                        'حفظ المصروف',
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: TashilSpacing.lg),
          ],
          Text('آخر المصروفات', style: text.titleMedium),
          const SizedBox(height: TashilSpacing.sm),
          expensesAsync.when(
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
                  'تعذّر تحميل سجل المصروفات.',
                  style: text.bodyMedium?.copyWith(color: scheme.error),
                ),
              ),
            ),
            data: (items) {
              if (items.isEmpty) {
                return Card(
                  key: const Key('expenses_empty_state'),
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(TashilSpacing.lg),
                    child: Text(
                      'لم تُسجّل مصروفات بعد على هذا الفرع.',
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
                  for (final item in items)
                    _ExpenseListCard(
                      expense: item,
                      isVoided: voidedIds.contains(item.id),
                      onTap: () => unawaited(
                        _openExpenseDetails(
                          item,
                          alreadyVoided: voidedIds.contains(item.id),
                          canCreate: canCreate,
                        ),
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

class _DrawerShiftBanner extends StatelessWidget {
  const new({required this.activeShiftCashier, required this.onOpenShift});

  final String? activeShiftCashier;
  final VoidCallback onOpenShift;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sem = TashilSemanticColors.of(context);
    final text = Theme.of(context).textTheme;

    if (activeShiftCashier != null) {
      return Container(
        key: const Key('expense_drawer_shift_open_banner'),
        padding: const EdgeInsets.all(TashilSpacing.sm),
        decoration: BoxDecoration(
          color: sem.successContainer,
          borderRadius: BorderRadius.circular(TashilRadius.medium),
        ),
        child: Row(
          spacing: TashilSpacing.sm,
          children: [
            Icon(Icons.check_circle_outline, color: sem.onSuccessContainer),
            Expanded(
              child: Text(
                'سيُخصم من درج الوردية المفتوحة ($activeShiftCashier).',
                style: text.bodySmall?.copyWith(color: sem.onSuccessContainer),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      key: const Key('expense_drawer_no_shift_banner'),
      padding: const EdgeInsets.all(TashilSpacing.sm),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(TashilRadius.medium),
      ),
      child: Row(
        spacing: TashilSpacing.sm,
        children: [
          Icon(Icons.warning_amber_outlined, color: scheme.onErrorContainer),
          Expanded(
            child: Text(
              'لا توجد وردية مفتوحة للخصم من الدرج. افتح وردية أو اختر الخزنة.',
              style: text.bodySmall?.copyWith(color: scheme.onErrorContainer),
            ),
          ),
          TextButton(
            key: const Key('expense_open_shift_shortcut'),
            onPressed: onOpenShift,
            child: const Text(
              'فتح وردية',
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _ExpenseListCard extends StatelessWidget {
  const new({
    required this.expense,
    required this.isVoided,
    required this.onTap,
  });

  final CommittedExpense expense;
  final bool isVoided;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Card(
      key: Key('expense_row_${expense.id}'),
      margin: EdgeInsets.zero,
      child: ListTile(
        onTap: onTap,
        leading: Icon(
          expense.isVoid
              ? Icons.undo_outlined
              : expense.source == ExpenseSource.drawer
              ? Icons.point_of_sale_outlined
              : Icons.savings_outlined,
          color: expense.isVoid
              ? scheme.primary
              : isVoided
              ? scheme.onSurfaceVariant
              : scheme.error,
        ),
        title: Row(
          spacing: TashilSpacing.xs,
          children: [
            Expanded(
              child: Text(
                expense.isVoid
                    ? 'إلغاء: ${expense.categoryName}'
                    : expense.categoryName,
                style: text.titleSmall?.copyWith(
                  decoration: isVoided ? TextDecoration.lineThrough : null,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (isVoided)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: TashilSpacing.sm,
                  vertical: TashilSpacing.xs,
                ),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(TashilRadius.full),
                ),
                child: Text(
                  'ملغي',
                  style: text.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
        subtitle: Text(
          <String>[
            expense.source.labelAr,
            expense.cashierName,
            if (expense.note != null && expense.note!.isNotEmpty) expense.note!,
          ].join(' · '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
        trailing: MoneyText(
          expense.amount,
          style: text.titleSmall?.copyWith(
            color: expense.isVoid
                ? scheme.primary
                : isVoided
                ? scheme.onSurfaceVariant
                : scheme.error,
          ),
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const new({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            label,
            style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
        const SizedBox(width: TashilSpacing.sm),
        Flexible(
          child: Text(value, style: text.bodyMedium, textAlign: TextAlign.end),
        ),
      ],
    );
  }
}

/// Dedicated [StatefulWidget] dialog that owns and disposes its
/// [TextEditingController] cleanly after the pop animation completes.
class _VoidExpenseDialog extends StatefulWidget {
  const new({required this.expenseNo});

  final String expenseNo;

  @override
  State<_VoidExpenseDialog> createState() => _VoidExpenseDialogState();
}

class _VoidExpenseDialogState extends State<_VoidExpenseDialog> {
  final _reasonController = TextEditingController();
  String? _errorText;

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  void _confirm() {
    final reason = _reasonController.text.trim();
    if (reason.isEmpty) {
      setState(() => _errorText = 'سبب الإلغاء مطلوب.');
      return;
    }
    Navigator.of(context).pop(reason);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('إلغاء المصروف'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: TashilSpacing.sm,
        children: [
          Text(
            'سيتم إنشاء قيد عكسي لإلغاء المصروف ${widget.expenseNo} '
            'دون تعديل السجل الأصلي.',
          ),
          TashilTextField(
            key: const Key('void_expense_reason_field'),
            label: 'سبب الإلغاء',
            isRequired: true,
            controller: _reasonController,
            errorText: _errorText,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(
            'تراجع',
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        FilledButton(
          key: const Key('confirm_void_expense_button'),
          style: FilledButton.styleFrom(
            backgroundColor: scheme.error,
            foregroundColor: scheme.onError,
          ),
          onPressed: _confirm,
          child: const Text(
            'تأكيد الإلغاء',
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
