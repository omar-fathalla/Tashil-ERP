import 'package:drift/drift.dart';
import 'package:tashil_erp/core/database/tables/mixins.dart';

/// Immutable supplier receiving / purchase invoice documents created on this
/// device and pushed via `sync_outbox` (`core-schema §5.1`, `§5.3`, `§7`,
/// `docs/plan/steps/10-receiving.md`, `TAS2-18`).
///
/// Never mutated after commit; cancelling or returning goods creates a new
/// immutable `purchaseVoids` (`TAS2-20`) or `purchaseReturns` (`TAS2-43`)
/// document.
@TableIndex(
  name: 'idx_purchases_branch_time',
  columns: {#branchId, #deviceTime},
)
@TableIndex(
  name: 'idx_purchases_supplier_time',
  columns: {#supplierId, #deviceTime},
)
@DataClassName('PurchaseRow')
class Purchases extends Table with DocumentColumns {
  /// Printed sequential receiving number (e.g. `PUR-D1-00001`).
  TextColumn get purchaseNo => text()();

  /// Optional supplier ULID from `suppliers` (`null` for free-text supplier).
  TextColumn get supplierId => text().nullable()();

  /// Snapshot of the supplier's display name printed on the document.
  TextColumn get supplierName => text()();

  /// Optional paper invoice number issued by the supplier.
  TextColumn get supplierInvoiceNo => text().nullable()();

  /// `'cash'` or `'credit'`.
  TextColumn get paymentMethod => text().withDefault(const Constant('cash'))();

  /// Gross subtotal in integer piastres (`core-schema §1.2`).
  IntColumn get subTotal => integer()();

  /// Total discounts (line + invoice) in integer piastres.
  IntColumn get discount => integer().withDefault(const Constant(0))();

  /// Total VAT in integer piastres.
  IntColumn get tax => integer().withDefault(const Constant(0))();

  /// Grand total in integer piastres (`totals = sum of lines`, `§1.4`).
  IntColumn get total => integer()();

  TextColumn get notes => text().nullable()();

  /// Canonical JSON array of purchase line snapshots including
  /// `unitFactorMilli`, `quantityMilli`, `baseQuantityMilli`,
  /// `purchaseUnitCost`, and base `unitCost`.
  TextColumn get linesJson => text()();

  IntColumn get lineCount => integer()();

  @override
  String get tableName => 'purchases';
}

/// Local-only mutable draft for an in-progress receiving invoice
/// (`AGENTS.md` Rule #7, `docs/plan/steps/10-receiving.md` Task 2).
///
/// Drafts NEVER sync to Firestore and NEVER write stock movements until posted
/// via `PurchaseService.commitPurchase`.
@TableIndex(
  name: 'idx_purchase_drafts_branch_updated',
  columns: {#branchId, #updatedAt},
)
@DataClassName('PurchaseDraftRow')
class PurchaseDrafts extends Table {
  TextColumn get id => text()();
  TextColumn get branchId => text()();
  TextColumn get supplierId => text().nullable()();
  TextColumn get supplierName => text().withDefault(const Constant(''))();
  TextColumn get supplierInvoiceNo => text().nullable()();
  TextColumn get paymentMethod => text().withDefault(const Constant('cash'))();
  IntColumn get invoiceDiscount => integer().withDefault(const Constant(0))();
  TextColumn get notes => text().nullable()();
  TextColumn get createdBy => text()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// JSON array of in-progress receiving lines.
  TextColumn get linesJson => text().withDefault(const Constant('[]'))();

  @override
  String get tableName => 'purchase_drafts';

  @override
  Set<Column> get primaryKey => {id};
}

/// Immutable void documents reversing a committed receiving invoice
/// (`purchaseVoids/{id}`, `AGENTS.md` Rule #7, `docs/plan/steps/10-receiving.md`
/// Task 4, `TAS2-20`).
///
/// Original `purchases` rows are NEVER updated or deleted; voiding inserts one
/// row here (enforcing at most one void per `purchase_id` via `UNIQUE`),
/// reverse `PURCHASE_RETURN` rows in `local_stock_movements`, and one
/// `sync_outbox` row in a single Drift transaction.
@TableIndex(
  name: 'idx_purchase_voids_branch_time',
  columns: {#branchId, #deviceTime},
)
@DataClassName('PurchaseVoidRow')
class PurchaseVoids extends Table with DocumentColumns {
  /// ULID of the voided `purchases` document (`UNIQUE` blocks second void).
  TextColumn get purchaseId => text().unique()();

  /// Printed number snapshot of the voided purchase (e.g. `PUR-D1-00001`).
  TextColumn get purchaseNo => text()();

  /// Optional supplier ULID snapshot from the voided purchase.
  TextColumn get supplierId => text().nullable()();

  /// Supplier display name snapshot from the voided purchase.
  TextColumn get supplierName => text()();

  /// Mandatory audit reason for cancelling the receiving invoice.
  TextColumn get reason => text()();

  /// Grand total snapshot of the voided purchase in integer piastres.
  IntColumn get total => integer()();

  /// Canonical JSON array of reversed line snapshots.
  TextColumn get linesJson => text()();

  IntColumn get lineCount => integer()();

  @override
  String get tableName => 'purchase_voids';
}

/// Immutable supplier return documents partially or fully returning goods from
/// a committed receiving invoice (`purchaseReturns/{id}`, `AGENTS.md` Rule #7,
/// `docs/plan/steps/10-receiving.md`, `TAS2-43`).
///
/// Original `purchases` rows are NEVER updated or deleted; each return inserts
/// one row here, outbound `PURCHASE_RETURN` rows (`-baseQuantityMilli`) in
/// `local_stock_movements` at the original purchase `unitCost`, and one
/// `sync_outbox` row in a single Drift transaction.
@TableIndex(
  name: 'idx_purchase_returns_branch_time',
  columns: {#branchId, #deviceTime},
)
@TableIndex(name: 'idx_purchase_returns_purchase', columns: {#purchaseId})
@DataClassName('PurchaseReturnRow')
class PurchaseReturns extends Table with DocumentColumns {
  /// Printed sequential supplier return number (e.g. `PRN-D1-00001`).
  TextColumn get returnNo => text()();

  /// ULID of the original `purchases` document.
  TextColumn get purchaseId => text()();

  /// Printed number snapshot of the original purchase (e.g. `PUR-D1-00001`).
  TextColumn get purchaseNo => text()();

  /// Optional supplier ULID snapshot from the original purchase.
  TextColumn get supplierId => text().nullable()();

  /// Supplier display name snapshot from the original purchase.
  TextColumn get supplierName => text()();

  /// Payment method snapshot (`'cash'` or `'credit'`) copied from the purchase.
  TextColumn get paymentMethod => text().withDefault(const Constant('cash'))();

  /// VAT mode snapshot copied from the original purchase.
  BoolColumn get pricesIncludeVat =>
      boolean().withDefault(const Constant(false))();

  /// Mandatory audit reason for returning the goods to the supplier.
  TextColumn get reason => text()();

  /// Net return subtotal (sum of returned `lineNet`) in integer piastres.
  IntColumn get subTotal => integer()();

  /// Return VAT total (sum of returned `lineTax`) in integer piastres.
  IntColumn get tax => integer().withDefault(const Constant(0))();

  /// Return grand total (sum of returned `lineTotal`) in integer piastres.
  IntColumn get total => integer()();

  /// Canonical JSON array of returned line snapshots (carrying original
  /// `unitCost`, `unitFactorMilli`, `quantityMilli`, `baseQuantityMilli`).
  TextColumn get linesJson => text()();

  IntColumn get lineCount => integer()();

  @override
  String get tableName => 'purchase_returns';
}
