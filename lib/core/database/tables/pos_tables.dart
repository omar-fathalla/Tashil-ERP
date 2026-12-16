import 'package:drift/drift.dart';
import 'package:tashil_erp/core/database/tables/mixins.dart';

/// Immutable POS sales invoice documents created on this device and pushed via
/// `sync_outbox` (`core-schema §1.6`, `§1.7`, `§7`, `sync-strategy §2`,
/// `docs/plan/steps/11-pos-shifts.md`, `TAS2-21`).
///
/// Never mutated or deleted after commit; voiding or partial returning creates
/// a new immutable [SaleReturns] (`saleReturns/{id}`) document.
@TableIndex(name: 'idx_sales_branch_time', columns: {#branchId, #deviceTime})
@TableIndex(name: 'idx_sales_invoice_no', columns: {#invoiceNo})
@TableIndex(name: 'idx_sales_shift_time', columns: {#shiftId, #deviceTime})
@TableIndex(
  name: 'idx_sales_customer_time',
  columns: {#customerId, #deviceTime},
)
@DataClassName('SaleRow')
class Sales extends Table with DocumentColumns {
  /// Printed sequential invoice number (`{prefix}-{yyyyMMdd}-{seq}`, where
  /// `seq` is the monotonic device sequence that never resets per day).
  TextColumn get invoiceNo => text()();

  /// Optional shift ULID (`shifts/{id}`, wired in `TAS2-35`).
  TextColumn get shiftId => text().nullable()();

  /// Customer ULID (`kCashCustomerId` for default cash customer).
  TextColumn get customerId => text().nullable()();

  /// Snapshot of the buyer's display name printed on the receipt.
  TextColumn get customerName => text()();

  /// Optional JSON snapshot of ETA receiver/buyer fields at commit time.
  TextColumn get buyerSnapshotJson => text().nullable()();

  /// Snapshot of VAT mode (`true` = prices include VAT per `core-schema §2.2`).
  BoolColumn get pricesIncludeVat =>
      boolean().withDefault(const Constant(true))();

  /// Gross subtotal (`SUM(lineGross)`) in integer piastres
  /// (`core-schema §1.4`).
  IntColumn get subTotal => integer()();

  /// Total discounts (`SUM(lineDiscount) + invoiceDiscount`) in integer
  /// piastres.
  IntColumn get discount => integer().withDefault(const Constant(0))();

  /// Invoice-level discount before proportional line allocation, in piastres.
  IntColumn get invoiceDiscount => integer().withDefault(const Constant(0))();

  /// Total VAT (`SUM(lineTax)`) in integer piastres.
  IntColumn get tax => integer().withDefault(const Constant(0))();

  /// Grand total (`SUM(lineTotal)`) in integer piastres.
  IntColumn get total => integer()();

  /// Total amount tendered across all payments in integer piastres.
  IntColumn get paidTotal => integer()();

  /// Cash change due (`paidTotal - total >= 0`) in integer piastres.
  IntColumn get changeDue => integer().withDefault(const Constant(0))();

  /// Optional manager member ULID when Manager PIN Override authorized a
  /// discount or price override.
  TextColumn get approvedBy => text().nullable()();

  TextColumn get notes => text().nullable()();

  /// Canonical JSON array of immutable `SaleLineSnapshot` objects.
  TextColumn get itemsJson => text()();

  /// Canonical JSON array of immutable `SalePaymentSnapshot` objects.
  TextColumn get paymentsJson => text()();

  IntColumn get lineCount => integer()();

  @override
  String get tableName => 'sales';
}

/// Immutable POS void (`kind = 'void'`) and partial/full return
/// (`kind = 'return'`) documents reversing committed [Sales]
/// (`saleReturns/{id}`, `core-schema §1.7`, `tashil-erp.dbml`, `TAS2-21`,
/// `TAS2-34`).
///
/// Original [Sales] rows are NEVER modified or deleted. When `restock == true`,
/// committing inserts positive `SALE_RETURN` movements (`+baseQuantityMilli`)
/// into `local_stock_movements` and one `sync_outbox` row inside ONE Drift
/// transaction.
@TableIndex(
  name: 'idx_sale_returns_branch_time',
  columns: {#branchId, #deviceTime},
)
@TableIndex(name: 'idx_sale_returns_sale', columns: {#saleId})
@TableIndex(
  name: 'idx_sale_returns_shift_time',
  columns: {#shiftId, #deviceTime},
)
@DataClassName('SaleReturnRow')
class SaleReturns extends Table with DocumentColumns {
  /// Printed sequential return number (`{prefix}-{yyyyMMdd}-R-{seq}`).
  TextColumn get returnNo => text()();

  /// ULID of the original `sales` document.
  TextColumn get saleId => text()();

  /// Printed invoice number snapshot of the original sale.
  TextColumn get invoiceNo => text()();

  /// Optional shift ULID (`shifts/{id}`).
  TextColumn get shiftId => text().nullable()();

  /// `'void'` (full invoice cancellation) or `'return'` (partial/full return).
  TextColumn get kind => text()();

  /// Whether returned quantities are restocked via `SALE_RETURN` movements.
  BoolColumn get restock => boolean().withDefault(const Constant(true))();

  /// Customer ULID snapshot copied from the original sale.
  TextColumn get customerId => text().nullable()();

  /// Customer display name snapshot copied from the original sale.
  TextColumn get customerName => text()();

  /// VAT mode snapshot copied from the original sale.
  BoolColumn get pricesIncludeVat =>
      boolean().withDefault(const Constant(true))();

  /// Mandatory audit reason for cancelling or returning the sale.
  TextColumn get reason => text()();

  /// Refund tender method summary (`'cash' | 'card' | 'wallet' | 'credit'`).
  TextColumn get refundMethod => text().withDefault(const Constant('cash'))();

  /// Canonical JSON array of `SaleRefundSnapshot` objects (mirrors original
  /// `sales.payments` with cash reduced by `changeDue` for voids).
  TextColumn get refundsJson => text().withDefault(const Constant('[]'))();

  /// Optional manager member ULID when Manager PIN Override authorized the
  /// void or return.
  TextColumn get approvedBy => text().nullable()();

  /// Returned net subtotal (`SUM(lineNet)`) in integer piastres.
  IntColumn get subTotal => integer()();

  /// Returned VAT total (`SUM(lineTax)`) in integer piastres.
  IntColumn get tax => integer().withDefault(const Constant(0))();

  /// Returned grand total (`SUM(lineTotal)`) in integer piastres.
  IntColumn get total => integer()();

  /// Canonical JSON array of `SaleReturnLineSnapshot` objects.
  TextColumn get itemsJson => text()();

  IntColumn get lineCount => integer()();

  @override
  String get tableName => 'sale_returns';
}

/// Scheduled POS promotional offers & quantity discounts (`offers/{id}`,
/// `TAS2-38`, Reference data kind per `AGENTS.md` Rule #6).
///
/// Supports three integer-exact offer kinds:
/// - `'percent'`: percentage off (`discountBp` in `1..10000` basis points).
/// - `'fixed_amount'`: fixed integer piastres off per unit sold
///   (`discountAmountPiastres > 0`).
/// - `'buy_x_get_y'`: quantity offer (`buyQtyMilli > 0`, `freeQtyMilli > 0`,
///   e.g. `2000` + `1000` for "اشتري 2 والتالت ببلاش").
///
/// Targeted at either one product (`targetType = 'product'`) or an entire
/// category (`targetType = 'category'`), optionally scoped to a single
/// `branchId` (`null` = all company branches), active within
/// `[startsAt, endsAt]` (inclusive epoch ms UTC).
@TableIndex(
  name: 'idx_offers_active_window',
  columns: {#isActive, #startsAt, #endsAt},
)
@TableIndex(name: 'idx_offers_target', columns: {#targetType, #targetId})
@DataClassName('OfferRow')
class Offers extends Table with ReferenceColumns {
  TextColumn get name => text()();

  /// `'percent' | 'fixed_amount' | 'buy_x_get_y'`.
  TextColumn get kind => text()();

  /// `'product' | 'category'`.
  TextColumn get targetType => text()();

  /// Product ULID or Category ULID depending on [targetType].
  TextColumn get targetId => text()();

  /// Optional branch ULID (`null` = applies across all branches).
  TextColumn get branchId => text().nullable()();

  /// Percentage discount in basis points (`0..10000`, used when `percent`).
  IntColumn get discountBp => integer().withDefault(const Constant(0))();

  /// Fixed discount in integer piastres per unit (used when `fixed_amount`).
  IntColumn get discountAmountPiastres =>
      integer().withDefault(const Constant(0))();

  /// Required purchased quantity in `*Milli` (used when `buy_x_get_y`).
  IntColumn get buyQtyMilli => integer().withDefault(const Constant(0))();

  /// Free quantity granted per bundle in `*Milli` (used when `buy_x_get_y`).
  IntColumn get freeQtyMilli => integer().withDefault(const Constant(0))();

  /// Inclusive schedule start timestamp (epoch ms UTC).
  IntColumn get startsAt => integer()();

  /// Inclusive schedule end timestamp (epoch ms UTC, strictly `> startsAt`).
  IntColumn get endsAt => integer()();

  BoolColumn get isActive => boolean().withDefault(const Constant(true))();

  @override
  String get tableName => 'offers';
}
