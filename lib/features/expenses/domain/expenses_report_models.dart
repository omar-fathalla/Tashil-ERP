import 'package:flutter/foundation.dart' show immutable;
import 'package:tashil_erp/features/expenses/domain/expense_models.dart';

/// Per-category expense aggregation in exact integer piastres (`TAS2-48`).
@immutable
class ExpenseCategoryBreakdown {
  const new({
    required this.categoryId,
    required this.categoryName,
    required this.netAmount,
    required this.drawerAmount,
    required this.safeAmount,
    required this.activeCount,
    required this.voidsCount,
    required this.shareBp,
  });

  final String categoryId;
  final String categoryName;

  /// Net category expenses (regular minus voids) in integer piastres.
  final int netAmount;

  /// Net portion paid from shift cash drawers in integer piastres.
  final int drawerAmount;

  /// Net portion paid from the branch safe in integer piastres.
  final int safeAmount;

  /// Count of regular (non-void) expense entries in this category.
  final int activeCount;

  /// Count of void reversal entries in this category.
  final int voidsCount;

  /// Share of total positive expenses in basis points (`0..10000`, where
  /// `10000` = `100.00%`). Computed via integer `roundMulDiv` (zero `double`).
  final int shareBp;
}

/// Offline-first branch expenses report across an inclusive Cairo business-day
/// period `[fromBusinessDay, toBusinessDay]` and optional category filter
/// (`TAS2-48`).
@immutable
class ExpensesReportData {
  const new({
    required this.branchId,
    required this.fromBusinessDay,
    required this.toBusinessDay,
    required this.totalExpenses,
    required this.drawerExpenses,
    required this.safeExpenses,
    required this.activeCount,
    required this.voidsCount,
    required this.byCategory,
    required this.items,
    this.categoryIdFilter,
  });

  factory empty({
    required String branchId,
    required String fromBusinessDay,
    required String toBusinessDay,
    String? categoryIdFilter,
  }) => ExpensesReportData(
    branchId: branchId,
    fromBusinessDay: fromBusinessDay,
    toBusinessDay: toBusinessDay,
    categoryIdFilter: categoryIdFilter,
    totalExpenses: 0,
    drawerExpenses: 0,
    safeExpenses: 0,
    activeCount: 0,
    voidsCount: 0,
    byCategory: const <ExpenseCategoryBreakdown>[],
    items: const <CommittedExpense>[],
  );

  final String branchId;
  final String fromBusinessDay;
  final String toBusinessDay;
  final String? categoryIdFilter;
  final int totalExpenses;
  final int drawerExpenses;
  final int safeExpenses;
  final int activeCount;
  final int voidsCount;
  final List<ExpenseCategoryBreakdown> byCategory;
  final List<CommittedExpense> items;

  bool get isEmpty => items.isEmpty;
  bool get isSingleDay => fromBusinessDay == toBusinessDay;
}
