import 'package:drift/drift.dart';
import 'package:tashil_erp/core/database/tables/mixins.dart';

/// Immutable shift-open documents (`shifts/{shiftId}`, `core-schema §1.7`,
/// `tashil-erp.dbml`, `docs/plan/steps/11-pos-shifts.md`, `TAS2-35`).
///
/// Opening a shift writes one row here + one `sync_outbox` row atomically.
/// Closing the shift NEVER mutates this row — it creates a separate immutable
/// [ShiftCloses] (`shiftCloses/{shiftId}`) document with the same ULID.
@TableIndex(name: 'idx_shifts_branch_time', columns: {#branchId, #deviceTime})
@TableIndex(name: 'idx_shifts_device_time', columns: {#deviceId, #deviceTime})
@DataClassName('ShiftRow')
class Shifts extends Table with DocumentColumns {
  /// Snapshot of the opening cashier/member display name for offline UI and
  /// Z-report printing.
  TextColumn get cashierName => text()();

  /// Opening float in integer piastres (`>= 0`).
  IntColumn get openingCash => integer()();

  TextColumn get notes => text().nullable()();

  @override
  String get tableName => 'shifts';
}

/// Immutable shift-close & drawer-count documents (`shiftCloses/{shiftId}`,
/// `core-schema §1.7`, `tashil-erp.dbml`, `docs/plan/steps/11-pos-shifts.md`,
/// `TAS2-35`).
///
/// Primary key [id] equals [shiftId] so a shift can be closed at most once,
/// both offline and online (`sync_status = 'pending'` when closed offline).
@TableIndex(
  name: 'idx_shift_closes_branch_time',
  columns: {#branchId, #deviceTime},
)
@TableIndex(name: 'idx_shift_closes_shift', columns: {#shiftId})
@DataClassName('ShiftCloseRow')
class ShiftCloses extends Table with DocumentColumns {
  /// ULID of the matching [Shifts] row (identical to [id]).
  TextColumn get shiftId => text()();

  /// Opening float snapshot copied from [Shifts.openingCash] (piastres).
  IntColumn get openingCash => integer()();

  /// Net cash sales collected during this shift (`cash payments - changeDue`,
  /// piastres).
  IntColumn get cashSalesNet => integer().withDefault(const Constant(0))();

  /// Cash refunds paid out of the drawer during this shift (piastres).
  IntColumn get cashRefunds => integer().withDefault(const Constant(0))();

  /// Manual cash deposits (`cash_movements` `cash_in`, `TAS2-44`, piastres).
  IntColumn get cashIn => integer().withDefault(const Constant(0))();

  /// Manual cash withdrawals (`cash_movements` `cash_out`, `TAS2-44`),
  /// piastres.
  IntColumn get cashOut => integer().withDefault(const Constant(0))();

  /// Cash expenses paid from the drawer (`expenses`, Step 14, piastres).
  IntColumn get cashExpenses => integer().withDefault(const Constant(0))();

  /// Expected drawer cash in piastres:
  /// `openingCash + cashSalesNet - cashRefunds + cashIn - cashOut`
  /// `- cashExpenses`.
  IntColumn get expectedCash => integer()();

  /// Actual cash counted by the cashier in integer piastres (`>= 0`).
  IntColumn get countedCash => integer()();

  /// Variance in integer piastres (`countedCash - expectedCash`): negative =
  /// shortage (عجز), positive = overage (زيادة), zero = balanced.
  IntColumn get difference => integer()();

  /// Optional JSON map of Egyptian banknote denomination (piastres string key)
  /// to note count, e.g. `{"20000":2,"10000":5}`.
  TextColumn get denominationsJson => text().nullable()();

  TextColumn get notes => text().nullable()();

  @override
  String get tableName => 'shift_closes';
}

/// Append-only manual cash drawer deposits (`cash_in`) and withdrawals
/// (`cash_out`) during an open shift (`cashMovements/{id}`, `tashil-erp.dbml`,
/// `docs/plan/steps/11-pos-shifts.md`, `TAS2-44`).
///
/// Only manual drawer moves belong here; sales, refunds, vouchers, and
/// expenses are read from their own tables.
@TableIndex(
  name: 'idx_cash_movements_shift_time',
  columns: {#shiftId, #deviceTime},
)
@TableIndex(
  name: 'idx_cash_movements_branch_time',
  columns: {#branchId, #deviceTime},
)
@DataClassName('CashMovementRow')
class CashMovements extends Table with DocumentColumns {
  /// ULID of the open [Shifts] row this drawer movement belongs to.
  TextColumn get shiftId => text()();

  /// `'cash_in'` (deposit / float top-up) or `'cash_out'` (withdrawal / drop).
  TextColumn get type => text()();

  /// Positive movement amount in integer piastres (`> 0`).
  IntColumn get amount => integer()();

  /// Mandatory audit reason (e.g. 'فكة للدرج', 'توريد للمالك').
  TextColumn get reason => text()();

  /// Optional manager member ULID when Manager PIN Override authorized a
  /// withdrawal (`shifts.cash_out`).
  TextColumn get approvedBy => text().nullable()();

  @override
  String get tableName => 'cash_movements';
}
