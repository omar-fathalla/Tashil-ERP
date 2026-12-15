import 'package:drift/drift.dart';
import 'package:tashil_erp/core/database/tables/mixins.dart';

/// Immutable opening-balance documents created on this device and pushed via
/// `sync_outbox` (`core-schema §5.1`, `§7`, `09-inventory.md`, `TAS2-15`).
@TableIndex(
  name: 'idx_opening_balances_branch_time',
  columns: {#branchId, #deviceTime},
)
@DataClassName('OpeningBalanceRow')
class OpeningBalances extends Table with DocumentColumns {
  TextColumn get notes => text().nullable()();

  /// Canonical JSON array of opening-balance line snapshots:
  /// `[{lineNo, productId, productName, quantityMilli, unitCost}]`.
  TextColumn get linesJson => text()();
  IntColumn get lineCount => integer()();

  @override
  String get tableName => 'opening_balances';
}

/// Immutable posted stock-count documents created on this device and pushed
/// via `sync_outbox` (`core-schema §5.1`, `§7`, `09-inventory.md`, `TAS2-15`).
///
/// Only differences (`diffMilli != 0`) generate `COUNT` stock movements; zero-
/// difference lines are still preserved in [linesJson] for audit completeness.
@TableIndex(
  name: 'idx_stock_counts_branch_time',
  columns: {#branchId, #deviceTime},
)
@DataClassName('StockCountRow')
class StockCounts extends Table with DocumentColumns {
  /// Optional category ULID for partial category counts (`null` = full count).
  TextColumn get categoryId => text().nullable()();
  TextColumn get notes => text().nullable()();

  /// Canonical JSON array of counted line snapshots:
  /// `[{lineNo, productId, productName, expectedMilli, countedMilli,
  /// diffMilli, unitCost}]`.
  TextColumn get linesJson => text()();

  /// Number of counted lines with `diffMilli != 0`.
  IntColumn get diffLineCount => integer().withDefault(const Constant(0))();

  /// Signed valuation of count variances in integer piastres.
  IntColumn get totalDiffValuePiastres =>
      integer().withDefault(const Constant(0))();

  @override
  String get tableName => 'stock_counts';
}

/// Immutable stock-waste / damage / expiry / shrinkage documents created on
/// this device and pushed via `sync_outbox` (`core-schema §5.1`, `§7`,
/// `09-inventory.md`, `TAS2-15`).
@TableIndex(
  name: 'idx_stock_waste_branch_time',
  columns: {#branchId, #deviceTime},
)
@DataClassName('StockWasteRow')
class StockWaste extends Table with DocumentColumns {
  /// `damaged | expired | spoilage | theft | other`.
  TextColumn get reason => text()();
  TextColumn get notes => text().nullable()();

  /// Canonical JSON array of waste line snapshots:
  /// `[{lineNo, productId, productName, quantityMilli, unitCost, reason}]`.
  TextColumn get linesJson => text()();

  /// Total cost value of wasted items in integer piastres (`>= 0`).
  IntColumn get totalCostPiastres => integer().withDefault(const Constant(0))();

  @override
  String get tableName => 'stock_waste';
}

/// Local-only mutable draft for in-progress stock counts (`AGENTS.md` Rule #7,
/// `09-inventory.md Task 2`). Drafts NEVER sync; posting converts a draft into
/// an immutable [StockCounts] document + `COUNT` movements + outbox row and
/// deletes the draft in one Drift transaction.
@TableIndex(
  name: 'idx_stock_count_drafts_branch_updated',
  columns: {#branchId, #updatedAt},
)
@DataClassName('StockCountDraftRow')
class StockCountDrafts extends Table {
  TextColumn get id => text()();
  TextColumn get branchId => text()();
  TextColumn get categoryId => text().nullable()();
  TextColumn get notes => text().nullable()();
  TextColumn get createdBy => text()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// JSON array of in-progress counted items:
  /// `[{productId, countedMilli, expectedMilli, unitCost, updatedAt}]`.
  TextColumn get itemsJson => text().withDefault(const Constant('[]'))();

  @override
  String get tableName => 'stock_count_drafts';

  @override
  Set<Column> get primaryKey => {id};
}

/// Server-computed stock alerts projection cache pulled from
/// `companies/{cid}/stockAlerts` (`core-schema §7`, `09-inventory.md Task 4`).
///
/// Read-only on the device — written exclusively by the Cloud Functions
/// projector (e.g., `negative_stock` / `oversold` alerts).
@TableIndex(
  name: 'idx_stock_alerts_branch_resolved',
  columns: {#branchId, #resolved},
)
@DataClassName('StockAlertRow')
class StockAlerts extends Table {
  /// Deterministic ID from projector: `{branchId}_{productId}_negative`.
  TextColumn get id => text()();
  TextColumn get branchId => text()();
  TextColumn get productId => text()();
  TextColumn get type => text()();
  TextColumn get flag => text()();

  /// Signed stock quantity in base-unit thousandths when alert updated.
  IntColumn get quantityMilli => integer()();
  TextColumn get triggeredByDocId => text().nullable()();
  TextColumn get triggeredByDeviceId => text().nullable()();
  IntColumn get triggeredByDeviceSeq => integer().nullable()();
  BoolColumn get resolved => boolean().withDefault(const Constant(false))();
  IntColumn get resolvedAt => integer().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  String get tableName => 'stock_alerts';

  @override
  Set<Column> get primaryKey => {id};
}
