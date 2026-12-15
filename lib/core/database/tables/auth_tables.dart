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

/// Local persistence for company roles and fine-grained permissions
/// (`core-schema §2.4`, `TAS2-36`).
///
/// Seeded with the 5 canonical system roles (`owner`, `manager`, `cashier`,
/// `storekeeper`, `accountant`) on first load and synchronized from Firestore
/// in Step 05 pull (`TAS2-78`).
class LocalRoles extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get nameEn => text().nullable()();
  BoolColumn get isSystem => boolean().withDefault(const Constant(false))();
  TextColumn get permissionsJson => text().withDefault(const Constant('[]'))();

  /// Maximum invoice discount allowed without Manager PIN Override, in basis
  /// points (`0..10000`, e.g. `1000` = 10%).
  IntColumn get maxDiscountBp => integer().withDefault(const Constant(0))();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  IntColumn get createdAtMs => integer()();
  IntColumn get updatedAtMs => integer()();
  IntColumn get deletedAtMs => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Append-only local audit log of sensitive operations and Manager PIN
/// Overrides (`TAS2-36`, `core-schema §7`).
///
/// Records who requested/performed each sensitive operation, who authorized it
/// via Manager PIN Override (if different from the actor), the affected entity,
/// and exact Cairo business day + UTC timestamp.
class SensitiveAuditLogs extends Table {
  TextColumn get id => text()();
  TextColumn get action => text()();
  TextColumn get permission => text()();
  TextColumn get actorMemberId => text()();
  TextColumn get actorName => text()();
  TextColumn get approvedByMemberId => text().nullable()();
  TextColumn get approvedByName => text().nullable()();
  TextColumn get entityType => text().nullable()();
  TextColumn get entityId => text().nullable()();
  TextColumn get detailsJson => text().nullable()();
  IntColumn get occurredAtMs => integer()();
  TextColumn get businessDay => text()();

  @override
  Set<Column> get primaryKey => {id};
}
