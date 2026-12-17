import 'package:drift/drift.dart';

/// Server-computed stock projection cache for the device's branch
/// (`stockLevels/{branchId}_{productId}`, `core-schema §5.2`, `§5.4`).
@DataClassName('StockSnapshotRow')
class StockSnapshot extends Table {
  TextColumn get branchId => text()();
  TextColumn get productId => text()();

  /// Signed quantity in thousandths of the base unit (`*Milli`).
  IntColumn get quantityMilli => integer().withDefault(const Constant(0))();

  /// Highest `device_seq` from this device already folded into [quantityMilli].
  IntColumn get appliedSeq => integer().withDefault(const Constant(0))();

  /// Branch-wide last sale timestamp (`stockLevels.lastSaleAt`, epoch ms UTC),
  /// used by the offline Stock & Shortages report (`TAS2-27`) to detect
  /// stagnant items across all devices in the branch.
  IntColumn get lastSaleAtMs => integer().nullable()();
  IntColumn get revision => integer().withDefault(const Constant(0))();
  IntColumn get updatedAt => integer()();

  @override
  String get tableName => 'stock_snapshot';

  @override
  Set<Column> get primaryKey => {branchId, productId};
}

/// Device-local stock movements written atomically in the same transaction as
/// each committed document (`core-schema §5.4`).
///
/// Compacted once `stock_snapshot.applied_seq` advances past `device_seq`.
@TableIndex(
  name: 'idx_local_movements_product_seq',
  columns: {#branchId, #productId, #deviceSeq},
)
@DataClassName('LocalStockMovementRow')
class LocalStockMovements extends Table {
  TextColumn get id => text()();
  TextColumn get branchId => text()();
  TextColumn get productId => text()();

  /// Signed delta in thousandths of the base unit (`+` in, `-` out).
  IntColumn get quantityMilli => integer()();

  /// `OPENING | PURCHASE | PURCHASE_RETURN | SALE | SALE_RETURN | TRANSFER_OUT
  /// | TRANSFER_IN | COUNT | WASTE`.
  TextColumn get sourceType => text()();
  TextColumn get sourceId => text()();
  IntColumn get lineNo => integer()();
  IntColumn get deviceSeq => integer()();
  IntColumn get deviceTime => integer()();

  /// Actor `memberId` from the originating document (`core-schema §5.4`,
  /// `docs/decisions.md` #22). Nullable for rows migrated from schema v2.
  TextColumn get createdBy => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Final immutable document outbox (`core-schema §6.3`).
///
/// Intentionally has NO `operation` column: every row represents the creation
/// of one immutable document; follow-up steps are separate documents (§1.7).
@TableIndex(name: 'idx_outbox_status_seq', columns: {#status, #seq})
@DataClassName('OutboxRow')
class SyncOutbox extends Table {
  /// Monotonic device sequence from `sync_state.next_seq` (never reused).
  IntColumn get seq => integer()();

  /// Document kind: `sale`, `sale_return`, `shift`, `shift_close`,
  /// `customer_create`, `audit_log`, etc.
  TextColumn get docType => text()();

  /// Target Firestore collection under `companies/{cid}/`.
  TextColumn get collection => text()();

  /// ULID or deterministic document ID.
  TextColumn get docId => text()();

  /// Canonical JSON (`hash_v1`).
  TextColumn get payloadJson => text()();

  /// SHA-256 hex digest of [payloadJson].
  TextColumn get payloadHash => text()();

  /// Hash chain linking to the previous outbox row (`''` for seq 1).
  TextColumn get prevHash => text()();

  /// `pending | in_flight | synced | poison | failed`.
  TextColumn get status => text().withDefault(const Constant('pending'))();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  IntColumn get nextAttemptAt => integer().nullable()();
  TextColumn get lastError => text().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get ackedAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {seq};

  @override
  List<Set<Column>> get uniqueKeys => [
    {collection, docId},
  ];
}

/// Per-collection pull cursors (`core-schema §6.3`).
@DataClassName('SyncCursorRow')
class SyncCursors extends Table {
  TextColumn get collection => text()();
  IntColumn get updatedAt => integer().withDefault(const Constant(0))();
  TextColumn get docId => text().withDefault(const Constant(''))();

  @override
  Set<Column> get primaryKey => {collection};
}

/// Device sync metadata key/value store (`core-schema §6.3`).
///
/// Keys: `device_id`, `branch_id`, `invoice_prefix`, `next_seq`, `last_hash`,
/// `ulid_last_ms`, `last_pull_at`, `member_session`.
@DataClassName('SyncStateRow')
class SyncState extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  IntColumn get updatedAt => integer()();

  @override
  String get tableName => 'sync_state';

  @override
  Set<Column> get primaryKey => {key};
}

/// Device-local settings key/value store (`core-schema §6.1`).
///
/// Stores printer config, paper size, sound-on-scan, etc. Never synced.
@DataClassName('LocalSettingRow')
class LocalSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {key};
}

/// Server-computed ETA e-Receipt status projection cache (`companies/{cid}/etaDocuments/{internalId}`,
/// `docs/eta.md` §4.2, `TAS2-42`).
///
/// Pulled read-only by `PullWorker` when the `eta` module is enabled so POS
/// receipts and reprints display official ETA QR codes and status badges.
@TableIndex(
  name: 'idx_eta_receipt_status_branch_updated',
  columns: {#branchId, #updatedAt},
)
@DataClassName('EtaReceiptStatusRow')
class EtaReceiptStatus extends Table {
  /// Sanitised receipt/return internal ID (matches Firestore `etaDocuments/{internalId}`).
  TextColumn get internalId => text()();
  TextColumn get branchId => text()();
  TextColumn get saleId => text().nullable()();
  TextColumn get saleReturnId => text().nullable()();

  /// `receipt | return_receipt`.
  TextColumn get docType => text().withDefault(const Constant('receipt'))();

  /// Exact ETA SDK v1.2 casing: `s | r | RWR`.
  TextColumn get etaReceiptType => text().withDefault(const Constant('s'))();

  /// `queued | submitting | submitted | valid | invalid`.
  TextColumn get status => text().withDefault(const Constant('queued'))();

  /// 64-character lowercase SHA-256 hex UUID computed by ETA worker.
  TextColumn get etaUuid => text().nullable()();

  /// Full ETA QR verification string including
  /// `#Total:{Total},IssuerRIN:{RIN}`.
  TextColumn get qrUrl => text().nullable()();

  /// First human-readable error summary when [status] is `invalid`.
  TextColumn get errorSummary => text().nullable()();

  IntColumn get updatedAt => integer()();

  @override
  String get tableName => 'eta_receipt_status';

  @override
  Set<Column> get primaryKey => {internalId};
}
