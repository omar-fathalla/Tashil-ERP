import 'package:drift/drift.dart';
import 'package:tashil_erp/core/database/tables/mixins.dart';

/// Single-row company configuration (`companies/{cid}`, `core-schema §2.2`).
///
/// Reference table without tombstones (`core-schema §2.2`).
@DataClassName('CompanyRow')
class Company extends Table {
  TextColumn get id => text()();
  TextColumn get code => text()();
  TextColumn get legalName => text()();
  TextColumn get tradeName => text()();
  TextColumn get taxRegistrationNo => text().nullable()();
  TextColumn get commercialRegisterNo => text().nullable()();

  /// JSON map `{governorate, regionCity, street, buildingNumber}` for ETA.
  TextColumn get addressJson => text().nullable()();

  /// `active | suspended | closed`.
  TextColumn get status => text().withDefault(const Constant('active'))();
  TextColumn get currency => text().withDefault(const Constant('EGP'))();
  TextColumn get timezone =>
      text().withDefault(const Constant('Africa/Cairo'))();
  BoolColumn get pricesIncludeVat =>
      boolean().withDefault(const Constant(true))();

  /// Default VAT rate in basis points (`1400` = 14%).
  IntColumn get defaultVatRateBp =>
      integer().withDefault(const Constant(1400))();
  IntColumn get maxOfflineHours => integer().withDefault(const Constant(24))();
  TextColumn get databaseId =>
      text().withDefault(const Constant('(default)'))();
  TextColumn get receiptHeader => text().nullable()();
  TextColumn get receiptFooter => text().nullable()();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  String get tableName => 'company';

  @override
  Set<Column> get primaryKey => {id};
}

/// Company stores and warehouses (`branches/{branchId}`, `core-schema §2.3`).
@DataClassName('BranchRow')
class Branches extends Table with ReferenceColumns {
  TextColumn get name => text()();
  TextColumn get code => text()();

  /// `store` (POS enabled) or `warehouse` (storage only).
  TextColumn get kind => text().withDefault(const Constant('store'))();
  TextColumn get addressJson => text().nullable()();
  TextColumn get etaBranchId => text().nullable()();
  TextColumn get phone => text().nullable()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
}

/// Company roles and fine-grained permissions (`roles/{roleId}`,
/// `core-schema §2.4`).
@DataClassName('RoleRow')
class Roles extends Table with ReferenceColumns {
  TextColumn get name => text()();
  TextColumn get nameEn => text().nullable()();
  BoolColumn get isSystem => boolean().withDefault(const Constant(false))();
  TextColumn get permissionsJson => text().withDefault(const Constant('[]'))();

  /// Maximum invoice discount without Manager PIN Override (`0..10000` bp).
  IntColumn get maxDiscountBp => integer().withDefault(const Constant(0))();
}

/// Company staff members (`members/{memberId}`, `core-schema §2.5`).
@DataClassName('MemberRow')
class Members extends Table with ReferenceColumns {
  TextColumn get uid => text().nullable()();
  TextColumn get displayName => text()();
  TextColumn get phone => text().nullable()();
  TextColumn get roleId => text()();

  /// JSON array of branch ULIDs; `[]` grants access to all branches.
  TextColumn get branchIdsJson => text().withDefault(const Constant('[]'))();
  TextColumn get pinHash => text().nullable()();

  /// Public PBKDF2 salt + iteration parameters (`pbkdf2-sha256$<iter>$<salt>`)
  /// used on-device to derive the ephemeral Manager PIN Override signing key
  /// from the typed PIN; contains NO secret (`TAS2-44`).
  TextColumn get pinApprovalParams => text().nullable()();

  /// `invited | active | disabled`.
  TextColumn get status => text().withDefault(const Constant('active'))();
}

/// Device-local per-member PIN failure and 5-minute lockout records
/// (`core-schema §2.5`).
@DataClassName('PinLockoutRow')
class PinLockouts extends Table {
  TextColumn get memberId => text()();
  IntColumn get failedAttempts => integer().withDefault(const Constant(0))();
  IntColumn get lockedUntilMs => integer().nullable()();

  @override
  Set<Column> get primaryKey => {memberId};
}

/// Immutable Document table for device-side sensitive operations and Manager
/// PIN Overrides (`core-schema §1.6(b)`, `§6.1`, Decision #20).
@TableIndex(
  name: 'idx_sensitive_audit_occurred',
  columns: {
    IndexedColumn(#deviceTime, orderBy: OrderingMode.desc),
    IndexedColumn(#id, orderBy: OrderingMode.desc),
  },
)
@DataClassName('SensitiveAuditLogRow')
class SensitiveAuditLogs extends Table with DocumentColumns {
  TextColumn get action => text()();
  TextColumn get permission => text()();
  TextColumn get actorMemberId => text()();
  TextColumn get actorName => text()();
  TextColumn get approvedByMemberId => text().nullable()();
  TextColumn get approvedByName => text().nullable()();
  TextColumn get entityType => text().nullable()();
  TextColumn get entityId => text().nullable()();
  TextColumn get detailsJson => text().nullable()();
}
