import 'package:drift/drift.dart';

/// Local persistence for company staff members (`core-schema §2.5`, `TAS2-6`).
///
/// Stores synced members (from Step 05 pull) and the temporary first-run local
/// manager on unactivated devices using ULID ids, `pbkdf2-sha256` PIN hashes,
/// and `ReferenceColumns` sync metadata (`revision`, epoch-ms UTC timestamps,
/// `deleted_at`).
class LocalMembers extends Table {
  TextColumn get id => text()();
  TextColumn get uid => text().nullable()();
  TextColumn get displayName => text()();
  TextColumn get phone => text().nullable()();
  TextColumn get roleId => text()();
  TextColumn get branchIdsJson => text().withDefault(const Constant('[]'))();
  TextColumn get pinHash => text().nullable()();
  TextColumn get status => text().withDefault(const Constant('active'))();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  IntColumn get createdAtMs => integer()();
  IntColumn get updatedAtMs => integer()();
  IntColumn get deletedAtMs => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Persistent per-member PIN failure & 5-minute lockout records
/// (`core-schema §2.5`).
///
/// Survives app restarts and force-stops so restarting the SUNMI V3 cannot
/// bypass the 5-attempt lockout window.
class PinLockouts extends Table {
  TextColumn get memberId => text()();
  IntColumn get failedAttempts => integer().withDefault(const Constant(0))();
  IntColumn get lockedUntilMs => integer().nullable()();

  @override
  Set<Column> get primaryKey => {memberId};
}
