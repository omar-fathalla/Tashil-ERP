import 'package:drift/drift.dart';

/// Reference data pulled from Firestore (`core-schema §1.6(a)`, `§6.2`).
///
/// Never edited locally (except the `customer_create` exception in §4.1, which
/// is pushed as a document). Pull applies incoming rows only when
/// `incoming.revision > local.revision`; tombstones use `deleted_at`.
mixin ReferenceColumns on Table {
  /// Monotonic 26-char Crockford ULID or natural key (`core-schema §1.1`).
  TextColumn get id => text()();

  /// Monotonically incremented by Cloud Functions (`upsertMaster`, etc.).
  IntColumn get revision => integer().withDefault(const Constant(1))();

  /// Epoch milliseconds UTC.
  IntColumn get createdAt => integer()();

  /// Server timestamp (epoch ms UTC), used as pull cursor.
  IntColumn get updatedAt => integer()();

  /// Tombstone timestamp (epoch ms UTC); null when active.
  IntColumn get deletedAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Immutable documents created on this device and pushed through `sync_outbox`
/// (`core-schema §1.6(b)`, `§6.2`).
///
/// Documents are created once and never updated after commit. Every document
/// row is persisted atomically alongside one `sync_outbox` row in a single
/// Drift transaction.
mixin DocumentColumns on Table {
  /// Monotonic 26-char Crockford ULID minted at commit.
  TextColumn get id => text()();

  TextColumn get branchId => text()();
  TextColumn get deviceId => text()();

  /// Outbox sequence number (`= sync_outbox.seq`).
  IntColumn get deviceSeq => integer()();

  /// Business timestamp (epoch ms UTC).
  IntColumn get deviceTime => integer()();

  /// `yyyyMMdd` business day in company timezone (`Africa/Cairo`).
  TextColumn get businessDay => text()();

  /// Acting member ULID (`core-schema §1.6(b)`).
  TextColumn get createdBy => text()();

  /// SHA-256 hex digest of canonical JSON (`hash_v1`).
  TextColumn get payloadHash => text()();

  /// Local mirror of outbox status: `pending | synced | poison`.
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();

  /// Server ACK timestamp (epoch ms UTC) once synced.
  IntColumn get syncedAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
