import 'package:drift/drift.dart';
import 'package:tashil_erp/core/database/tables/mixins.dart';

/// Customers directory (`customers/{id}`, `core-schema §4.1`).
///
/// Balance is stored separately in [PartyBalances] (projection cache).
@TableIndex(name: 'idx_customers_phone', columns: {#phone})
@TableIndex(name: 'idx_customers_name_norm', columns: {#nameNorm})
@DataClassName('CustomerRow')
class Customers extends Table with ReferenceColumns {
  TextColumn get name => text()();

  /// Normalized Arabic/Latin name (`normalizeArabicForFts(name)`) for fast
  /// SQL prefiltering on Android Go (`TAS2-113`).
  TextColumn get nameNorm => text().withDefault(const Constant(''))();

  /// Normalized `01xxxxxxxxx` phone string for fast search.
  TextColumn get phone => text()();

  /// ETA buyer type: `P` person, `B` business, `F` foreign.
  TextColumn get buyerType => text().withDefault(const Constant('P'))();
  TextColumn get taxId => text().nullable()();
  TextColumn get nationalId => text().nullable()();
  TextColumn get addressJson => text().nullable()();

  /// Maximum credit limit in piastres (`0` = cash only).
  IntColumn get creditLimit => integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
}

/// Suppliers directory (`suppliers/{id}`, `core-schema §4.2`).
@TableIndex(name: 'idx_suppliers_phone', columns: {#phone})
@TableIndex(name: 'idx_suppliers_name_norm', columns: {#nameNorm})
@DataClassName('SupplierRow')
class Suppliers extends Table with ReferenceColumns {
  TextColumn get name => text()();

  /// Normalized Arabic/Latin name (`normalizeArabicForFts(name)`) for fast
  /// SQL prefiltering on Android Go (`TAS2-113`).
  TextColumn get nameNorm => text().withDefault(const Constant(''))();
  TextColumn get phone => text()();
  TextColumn get taxId => text().nullable()();
  TextColumn get addressJson => text().nullable()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
}

/// Projection cache of customer/supplier balances (`partyBalances/{id}`,
/// `core-schema §4.1`, `§6.1`). Read-only to device business logic.
@DataClassName('PartyBalanceRow')
class PartyBalances extends Table {
  /// Composite key: `customer_{id}` or `supplier_{id}`.
  TextColumn get id => text()();

  /// `customer` or `supplier`.
  TextColumn get partyType => text()();
  TextColumn get partyId => text()();

  /// Signed balance in piastres.
  IntColumn get balance => integer().withDefault(const Constant(0))();

  /// Highest `device_seq` from THIS device already folded into [balance] by
  /// the cloud projector (`partyBalances.lastSeqByDevice[deviceId]`). Used by
  /// `PartyBalanceCalculator` so unsynced local credit documents with
  /// `deviceSeq > appliedSeq` are added without double-counting (`TAS2-39`).
  IntColumn get appliedSeq => integer().withDefault(const Constant(0))();

  IntColumn get revision => integer().withDefault(const Constant(0))();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}
