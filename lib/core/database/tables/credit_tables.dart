import 'package:drift/drift.dart';
import 'package:tashil_erp/core/database/tables/mixins.dart';

/// Immutable customer receipt (`receipt`) and supplier payment (`payment`)
/// vouchers (`vouchers/{id}`, `docs/database/tashil-erp.dbml`, `TAS2-46`).
///
/// Never mutated or deleted after commit. Voiding a voucher creates a new
/// immutable voucher with [voidOfId] referencing the original voucher ULID.
/// When [method] is `'cash'` and [shiftId] is set, the voucher affects the
/// open shift's expected drawer cash (`+` for receipt, `-` for payment).
@TableIndex(name: 'idx_vouchers_branch_time', columns: {#branchId, #deviceTime})
@TableIndex(
  name: 'idx_vouchers_customer_time',
  columns: {#customerId, #deviceTime},
)
@TableIndex(
  name: 'idx_vouchers_supplier_time',
  columns: {#supplierId, #deviceTime},
)
@TableIndex(name: 'idx_vouchers_shift_time', columns: {#shiftId, #deviceTime})
@DataClassName('VoucherRow')
class Vouchers extends Table with DocumentColumns {
  /// Printed sequential voucher number (`RCV-{prefix}-{seq}` or
  /// `PAY-{prefix}-{seq}`).
  TextColumn get voucherNo => text()();

  /// `'receipt'` (تحصيل من عميل) or `'payment'` (سداد لمورد).
  TextColumn get kind => text()();

  /// Customer ULID when `kind == 'receipt'`; null for supplier payments.
  TextColumn get customerId => text().nullable()();

  /// Supplier ULID when `kind == 'payment'`; null for customer receipts.
  TextColumn get supplierId => text().nullable()();

  /// Printed snapshot of customer/supplier display name (`AGENTS.md` Rule #11).
  TextColumn get partyName => text()();

  /// Positive voucher amount in integer piastres (`core-schema §1.2`).
  IntColumn get amount => integer()();

  /// `'cash' | 'card' | 'wallet' | 'bank'`.
  TextColumn get method => text()();

  /// Linked open shift ULID when cash moves through the register drawer.
  TextColumn get shiftId => text().nullable()();

  /// Original voucher ULID when this document voids a prior voucher.
  TextColumn get voidOfId => text().nullable()();

  /// Optional payment reference (wallet transaction / bank transfer ref).
  TextColumn get reference => text().nullable()();

  /// Optional note printed on the receipt.
  TextColumn get note => text().nullable()();

  /// Snapshot of acting cashier/member display name.
  TextColumn get cashierName => text()();

  /// Snapshot of party effective ledger balance BEFORE this voucher (piastres).
  IntColumn get balanceBefore => integer().withDefault(const Constant(0))();

  /// Snapshot of party effective ledger balance AFTER this voucher (piastres).
  IntColumn get balanceAfter => integer().withDefault(const Constant(0))();

  @override
  String get tableName => 'vouchers';
}
