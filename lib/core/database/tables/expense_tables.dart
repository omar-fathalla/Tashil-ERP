import 'package:drift/drift.dart';
import 'package:tashil_erp/core/database/tables/mixins.dart';

/// Pulled company-wide expense category reference (`expenseCategories/{id}`,
/// `docs/database/tashil-erp.dbml`, `TAS2-40`).
///
/// Reference table: revision wins, soft-deleted via [deletedAt] tombstone.
@TableIndex(name: 'idx_expense_categories_active', columns: {#isActive})
@DataClassName('ExpenseCategoryRow')
class ExpenseCategories extends Table with ReferenceColumns {
  TextColumn get name => text()();

  BoolColumn get isActive => boolean().withDefault(const Constant(true))();

  @override
  String get tableName => 'expense_categories';
}

/// Immutable branch expense document (`expenses/{id}`,
/// `docs/database/tashil-erp.dbml`, `TAS2-40`).
///
/// Never mutated or deleted after commit (`AGENTS.md` Rule #7).
/// - Regular expense: `voidOfId == null` and `amount > 0`.
/// - Immutable void reversal: `voidOfId != null` and `amount < 0`
///   (`amount == -original.amount`).
/// - Drawer expense (`source == 'drawer'`) requires an active open [shiftId]
///   and reduces the shift's expected drawer cash
///   (`ShiftCashSummary.cashExpenses`).
/// - Safe expense (`source == 'safe'`) has `shiftId == null` and does NOT
///   affect the register drawer.
@TableIndex(name: 'idx_expenses_branch_time', columns: {#branchId, #deviceTime})
@TableIndex(name: 'idx_expenses_shift_time', columns: {#shiftId, #deviceTime})
@TableIndex(
  name: 'idx_expenses_category_time',
  columns: {#categoryId, #deviceTime},
)
@TableIndex(name: 'idx_expenses_branch_day', columns: {#branchId, #businessDay})
@DataClassName('ExpenseRow')
class Expenses extends Table with DocumentColumns {
  /// Printed/display sequential expense number (`EXP-{prefix}-{seq}` or
  /// `EXP-V-{prefix}-{seq}` for voids).
  TextColumn get expenseNo => text()();

  /// Expense category ULID (`expenseCategories/{id}`).
  TextColumn get categoryId => text()();

  /// Snapshot of category display name at commit time (`AGENTS.md` Rule #11).
  TextColumn get categoryName => text()();

  /// `'drawer'` (درج الكاش — requires open `shiftId`) or `'safe'` (الخزنة —
  /// `shiftId` is null).
  TextColumn get source => text()();

  /// Linked open shift ULID when `source == 'drawer'`; null when `'safe'`.
  TextColumn get shiftId => text().nullable()();

  /// Signed integer piastres: `> 0` for a regular expense, `< 0` for an
  /// immutable void reversal (`docs/database/tashil-erp.dbml` L819).
  IntColumn get amount => integer()();

  /// Optional note / reason (required on void reversals).
  TextColumn get note => text().nullable()();

  /// Original expense ULID when this document voids a prior expense.
  TextColumn get voidOfId => text().nullable()();

  /// Snapshot of acting member display name (`AGENTS.md` Rule #11).
  TextColumn get cashierName => text()();

  @override
  String get tableName => 'expenses';
}
