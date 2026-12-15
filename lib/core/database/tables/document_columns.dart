import 'package:drift/drift.dart';

/// Immutable document columns shared by every device-originated document table
/// (`core-schema §1.6(b)`, `§6.2`).
///
/// Every document row is created once and enqueued in `sync_outbox` within the
/// same Drift transaction. Documents are never updated after commit.
mixin DocumentColumns on Table {
  /// Monotonic 26-char Crockford ULID minted at commit.
  TextColumn get id => text()();

  TextColumn get branchId => text()();
  TextColumn get deviceId => text()();

  /// Outbox sequence number (`sync_outbox.seq`).
  IntColumn get deviceSeq => integer()();

  /// Business timestamp (epoch ms UTC).
  IntColumn get deviceTime => integer()();

  /// `yyyyMMdd` in company timezone (`Africa/Cairo`).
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
