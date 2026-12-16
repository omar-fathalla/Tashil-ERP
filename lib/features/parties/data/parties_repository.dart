import 'package:drift/drift.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/arabic_fts.dart';
import 'package:tashil_erp/core/database/outbox_writer.dart';
import 'package:tashil_erp/core/ids/ulid_factory.dart';
import 'package:tashil_erp/core/sync/master_data_client.dart';
import 'package:tashil_erp/features/credit/data/party_balance_calculator.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';

/// Repository for Customers (`customers`) and Suppliers (`suppliers`) plus
/// read-only cached balances (`party_balances`) (`core-schema §4`,
/// `docs/plan/steps/08-customers-suppliers.md`, `TAS2-29`).
///
/// Write rules (`core-schema §4.1 & §4.2`):
/// - New Customer **online**: written via `upsertMaster('customers')` and
///   mirrored into Drift with server revision.
/// - New Customer **offline**: written locally (`revision = 0`) + enqueued as
///   an immutable `customer_create` document in `sync_outbox` inside **one
///   Drift transaction**; `syncPush` converts it to reference `revision = 1`
///   preserving the exact ULID.
/// - Editing an existing Customer, and creating/editing Suppliers: **online
///   only** via `upsertMaster`.
/// - Cash Customer (`عميل نقدي`, [kCashCustomerId]) can never be deleted,
///   deactivated, or assigned a credit limit.
/// - `party_balances` is strictly read-only cache populated by `PullWorker`.
class PartiesRepository {
  new(
    this._db, {
    this.masterClient,
    OutboxWriter? outboxWriter,
    UlidFactory? ulidFactory,
    DateTime Function()? now,
  }) : _outbox = outboxWriter ?? OutboxWriter(_db, now: now),
       _ulid =
           ulidFactory ??
           UlidFactory(
             nowMs: now == null
                 ? null
                 : () => now().toUtc().millisecondsSinceEpoch,
           ),
       _now = now ?? DateTime.now;

  final AppDatabase _db;
  final MasterDataClient? masterClient;
  final OutboxWriter _outbox;
  final UlidFactory _ulid;
  final DateTime Function() _now;

  /// Reactive search over Drift `customers` joined with cached
  /// `party_balances`.
  ///
  /// Matches normalized Arabic name (`أ/إ/آ→ا`, `ة→ه`, `ى/ئ→ي`, `ؤ→و`,
  /// tashkeel stripped) AND partial normalized phone digits (`Step 08 AC #3`).
  /// Cash Customer (`عميل نقدي`) is always pinned first when matching.
  Stream<List<CustomerView>> watchCustomers({
    String query = '',
    bool includeInactive = false,
  }) async* {
    yield await searchCustomers(query: query, includeInactive: includeInactive);
    await for (final _ in _db.tableUpdates(
      TableUpdateQuery.onAllTables([
        _db.customers,
        _db.partyBalances,
        _db.sales,
        _db.saleReturns,
        _db.vouchers,
      ]),
    )) {
      yield await searchCustomers(
        query: query,
        includeInactive: includeInactive,
      );
    }
  }

  /// One-shot normalized search over Drift `customers` + `party_balances`.
  ///
  /// Bounded to [limit] rows (default `200`, Cash Customer always pinned first)
  /// to keep UI rendering fast on Android Go (SUNMI V3).
  Future<List<CustomerView>> searchCustomers({
    String query = '',
    bool includeInactive = false,
    int limit = 200,
  }) async {
    final rows = await (_db.select(
      _db.customers,
    )..where((c) => c.deletedAt.isNull())).get();
    final balances = await _readBalanceMap('customer');

    final trimmed = query.trim();
    final normNameQuery = normalizeArabicForFts(trimmed);
    final phoneDigitsQuery = extractSearchPhoneDigits(trimmed);

    final matched = <CustomerView>[];
    for (final row in rows) {
      if (!includeInactive && !row.isActive) continue;
      if (trimmed.isNotEmpty &&
          !_matchesPartyQuery(
            name: row.name,
            phone: row.phone,
            normNameQuery: normNameQuery,
            phoneDigitsQuery: phoneDigitsQuery,
          )) {
        continue;
      }
      matched.add(_mapCustomer(row, balances[row.id] ?? 0));
    }

    matched.sort((a, b) {
      if (a.isCashCustomer != b.isCashCustomer) {
        return a.isCashCustomer ? -1 : 1;
      }
      return a.name.compareTo(b.name);
    });
    if (limit > 0 && matched.length > limit) {
      return matched.sublist(0, limit);
    }
    return matched;
  }

  /// Loads a single customer by [id], returning `null` if missing or deleted.
  Future<CustomerView?> getCustomerById(String id) async {
    final row =
        await (_db.select(_db.customers)
              ..where((c) => c.id.equals(id) & c.deletedAt.isNull())
              ..limit(1))
            .getSingleOrNull();
    if (row == null) return null;
    final bal = await getPartyBalance(PartyKind.customer, id);
    return _mapCustomer(row, bal);
  }

  /// Reactive search over Drift `suppliers` joined with cached
  /// `party_balances`.
  Stream<List<SupplierView>> watchSuppliers({
    String query = '',
    bool includeInactive = false,
  }) async* {
    yield await searchSuppliers(query: query, includeInactive: includeInactive);
    await for (final _ in _db.tableUpdates(
      TableUpdateQuery.onAllTables([
        _db.suppliers,
        _db.partyBalances,
        _db.purchases,
        _db.purchaseReturns,
        _db.purchaseVoids,
        _db.vouchers,
      ]),
    )) {
      yield await searchSuppliers(
        query: query,
        includeInactive: includeInactive,
      );
    }
  }

  /// One-shot normalized search over Drift `suppliers` + `party_balances`.
  ///
  /// Bounded to [limit] rows (default `200`) to keep UI rendering fast on
  /// Android Go (SUNMI V3).
  Future<List<SupplierView>> searchSuppliers({
    String query = '',
    bool includeInactive = false,
    int limit = 200,
  }) async {
    final rows = await (_db.select(
      _db.suppliers,
    )..where((s) => s.deletedAt.isNull())).get();
    final balances = await _readBalanceMap('supplier');

    final trimmed = query.trim();
    final normNameQuery = normalizeArabicForFts(trimmed);
    final phoneDigitsQuery = extractSearchPhoneDigits(trimmed);

    final matched = <SupplierView>[];
    for (final row in rows) {
      if (!includeInactive && !row.isActive) continue;
      if (trimmed.isNotEmpty &&
          !_matchesPartyQuery(
            name: row.name,
            phone: row.phone,
            normNameQuery: normNameQuery,
            phoneDigitsQuery: phoneDigitsQuery,
          )) {
        continue;
      }
      matched.add(_mapSupplier(row, balances[row.id] ?? 0));
    }

    matched.sort((a, b) => a.name.compareTo(b.name));
    if (limit > 0 && matched.length > limit) {
      return matched.sublist(0, limit);
    }
    return matched;
  }

  /// Loads a single supplier by [id], returning `null` if missing or deleted.
  Future<SupplierView?> getSupplierById(String id) async {
    final row =
        await (_db.select(_db.suppliers)
              ..where((s) => s.id.equals(id) & s.deletedAt.isNull())
              ..limit(1))
            .getSingleOrNull();
    if (row == null) return null;
    final bal = await getPartyBalance(PartyKind.supplier, id);
    return _mapSupplier(row, bal);
  }

  /// Returns the effective ledger-derived balance in integer piastres
  /// (`cached party_balances + unprojected local credit documents`, `TAS2-39`).
  Future<int> getPartyBalance(PartyKind kind, String partyId) {
    return PartyBalanceCalculator(_db).getEffectiveBalance(kind, partyId);
  }

  /// Creates a new Customer — online via `upsertMaster` when [isOnline] and a
  /// [MasterDataClient] are available, or offline via an atomic Drift
  /// transaction inserting into `customers` (`revision = 0`) + `sync_outbox`
  /// (`docType: 'customer_create'`, `collection: 'customers'`)
  /// (`core-schema §4.1`, `Step 08 Task 3 & AC #1`).
  Future<SavedCustomerResult> createCustomer({
    required String name,
    required bool isOnline,
    String phone = '',
    EtaBuyerType buyerType = EtaBuyerType.person,
    String? taxId,
    String? nationalId,
    PartyAddress? address,
    int creditLimit = 0,
    String? deviceId,
    String? createdBy,
  }) async {
    final cleanName = _validateRequiredName(name, 'اسم العميل');
    final normPhone = _validateAndNormalizePhone(phone);
    final normTaxId = _validateOptionalTaxId(taxId);
    final normNationalId = _validateOptionalNationalId(nationalId);
    if (creditLimit < 0) {
      throw const PartyIntegrityException('حد الآجل لا يمكن أن يكون سالباً.');
    }

    final cleanAddress = (address != null && !address.isEmpty) ? address : null;
    final customerId = _ulid.next();
    final nowMs = _now().toUtc().millisecondsSinceEpoch;

    final client = masterClient;
    if (isOnline && client != null) {
      final ack = await client.upsert(
        collection: 'customers',
        id: customerId,
        expectedRevision: 0,
        data: <String, Object?>{
          'name': cleanName,
          'phone': normPhone,
          'buyerType': buyerType.code,
          'taxId': ?normTaxId,
          'nationalId': ?normNationalId,
          if (cleanAddress != null) 'address': cleanAddress.toJson(),
          'creditLimit': creditLimit,
          'isActive': true,
        },
      );

      await _db
          .into(_db.customers)
          .insertOnConflictUpdate(
            CustomersCompanion.insert(
              id: customerId,
              name: cleanName,
              phone: normPhone,
              buyerType: Value(buyerType.code),
              taxId: Value(normTaxId),
              nationalId: Value(normNationalId),
              addressJson: Value(cleanAddress?.encodeJson()),
              creditLimit: Value(creditLimit),
              isActive: const Value(true),
              revision: ack.revision,
              createdAt: nowMs,
              updatedAt: nowMs,
              deletedAt: const Value(null),
            ),
          );

      return SavedCustomerResult(
        customerId: customerId,
        revision: ack.revision,
        queuedOffline: false,
      );
    }

    // Offline `customer_create` path (`core-schema §4.1`, `Step 08 Task 3`).
    late OutboxWriteResult outboxResult;
    await _db.transaction(() async {
      await _db
          .into(_db.customers)
          .insert(
            CustomersCompanion.insert(
              id: customerId,
              name: cleanName,
              phone: normPhone,
              buyerType: Value(buyerType.code),
              taxId: Value(normTaxId),
              nationalId: Value(normNationalId),
              addressJson: Value(cleanAddress?.encodeJson()),
              creditLimit: Value(creditLimit),
              isActive: const Value(true),
              revision: 0,
              createdAt: nowMs,
              updatedAt: nowMs,
              deletedAt: const Value(null),
            ),
          );

      outboxResult = await _outbox.writeInTransaction(
        docType: 'customer_create',
        collection: 'customers',
        docId: customerId,
        createdAtMs: nowMs,
        buildPayload: (seq) => <String, Object?>{
          'id': customerId,
          'name': cleanName,
          'phone': normPhone,
          'buyerType': buyerType.code,
          'taxId': ?normTaxId,
          'nationalId': ?normNationalId,
          if (cleanAddress != null) 'address': cleanAddress.toJson(),
          'creditLimit': creditLimit,
          'isActive': true,
          if (deviceId != null && deviceId.isNotEmpty) 'deviceId': deviceId,
          'deviceSeq': seq,
          'deviceTime': nowMs,
          if (createdBy != null && createdBy.isNotEmpty) 'createdBy': createdBy,
        },
      );
    });

    return SavedCustomerResult(
      customerId: customerId,
      revision: 0,
      queuedOffline: true,
      outboxSeq: outboxResult.seq,
    );
  }

  /// Updates an existing Customer online via `upsertMaster` (`Step 08 Task 4`).
  Future<SavedCustomerResult> updateCustomer({
    required String customerId,
    required int expectedRevision,
    required String name,
    required bool isOnline,
    String phone = '',
    EtaBuyerType buyerType = EtaBuyerType.person,
    String? taxId,
    String? nationalId,
    PartyAddress? address,
    int creditLimit = 0,
    bool isActive = true,
  }) async {
    final client = masterClient;
    if (!isOnline || client == null) {
      throw const PartyIntegrityException(
        'تعديل بيانات العميل متاح عند الاتصال بالإنترنت فقط.',
      );
    }
    if (expectedRevision <= 0) {
      throw const PartyIntegrityException(
        'انتظر مزامنة هذا العميل أولاً قبل تعديل بياناته.',
      );
    }
    if (customerId == kCashCustomerId) {
      if (!isActive) {
        throw const PartyIntegrityException(
          'لا يمكن تعطيل أو حذف العميل النقدي الافتراضي.',
        );
      }
      if (creditLimit > 0) {
        throw const PartyIntegrityException(
          'لا يمكن تحديد حد آجل للعميل النقدي الافتراضي.',
        );
      }
    }

    final cleanName = _validateRequiredName(name, 'اسم العميل');
    final normPhone = _validateAndNormalizePhone(phone);
    final normTaxId = _validateOptionalTaxId(taxId);
    final normNationalId = _validateOptionalNationalId(nationalId);
    if (creditLimit < 0) {
      throw const PartyIntegrityException('حد الآجل لا يمكن أن يكون سالباً.');
    }

    final cleanAddress = (address != null && !address.isEmpty) ? address : null;
    final ack = await client.upsert(
      collection: 'customers',
      id: customerId,
      expectedRevision: expectedRevision,
      data: <String, Object?>{
        'name': cleanName,
        'phone': normPhone,
        'buyerType': buyerType.code,
        'taxId': normTaxId,
        'nationalId': normNationalId,
        'address': cleanAddress?.toJson(),
        'creditLimit': creditLimit,
        'isActive': isActive,
      },
    );

    final nowMs = _now().toUtc().millisecondsSinceEpoch;
    final existing = await (_db.select(
      _db.customers,
    )..where((c) => c.id.equals(customerId))).getSingleOrNull();

    await _db
        .into(_db.customers)
        .insertOnConflictUpdate(
          CustomersCompanion.insert(
            id: customerId,
            name: cleanName,
            phone: normPhone,
            buyerType: Value(buyerType.code),
            taxId: Value(normTaxId),
            nationalId: Value(normNationalId),
            addressJson: Value(cleanAddress?.encodeJson()),
            creditLimit: Value(creditLimit),
            isActive: Value(isActive),
            revision: ack.revision,
            createdAt: existing?.createdAt ?? nowMs,
            updatedAt: nowMs,
            deletedAt: const Value(null),
          ),
        );

    return SavedCustomerResult(
      customerId: customerId,
      revision: ack.revision,
      queuedOffline: false,
    );
  }

  /// Creates or updates a Supplier online via `upsertMaster`
  /// (`core-schema §4.2`).
  Future<SavedSupplierResult> saveSupplier({
    required String name,
    required bool isOnline,
    String? supplierId,
    int? expectedRevision,
    String phone = '',
    String? taxId,
    PartyAddress? address,
    bool isActive = true,
  }) async {
    final client = masterClient;
    if (!isOnline || client == null) {
      throw const PartyIntegrityException(
        'إضافة أو تعديل الموردين متاح عند الاتصال بالإنترنت فقط.',
      );
    }

    final cleanName = _validateRequiredName(name, 'اسم المورد');
    final normPhone = _validateAndNormalizePhone(phone);
    final normTaxId = _validateOptionalTaxId(taxId);
    final cleanAddress = (address != null && !address.isEmpty) ? address : null;

    final isEdit = supplierId != null && supplierId.isNotEmpty;
    final id = isEdit ? supplierId : _ulid.next();

    final ack = await client.upsert(
      collection: 'suppliers',
      id: id,
      expectedRevision: isEdit ? expectedRevision : 0,
      data: <String, Object?>{
        'name': cleanName,
        'phone': normPhone,
        'taxId': normTaxId,
        'address': cleanAddress?.toJson(),
        'isActive': isActive,
      },
    );

    final nowMs = _now().toUtc().millisecondsSinceEpoch;
    final existing = isEdit
        ? await (_db.select(
            _db.suppliers,
          )..where((s) => s.id.equals(id))).getSingleOrNull()
        : null;

    await _db
        .into(_db.suppliers)
        .insertOnConflictUpdate(
          SuppliersCompanion.insert(
            id: id,
            name: cleanName,
            phone: normPhone,
            taxId: Value(normTaxId),
            addressJson: Value(cleanAddress?.encodeJson()),
            isActive: Value(isActive),
            revision: ack.revision,
            createdAt: existing?.createdAt ?? nowMs,
            updatedAt: nowMs,
            deletedAt: const Value(null),
          ),
        );

    return SavedSupplierResult(supplierId: id, revision: ack.revision);
  }

  Future<Map<String, int>> _readBalanceMap(String partyType) {
    final kind = partyType == 'supplier'
        ? PartyKind.supplier
        : PartyKind.customer;
    return PartyBalanceCalculator(_db).getEffectiveBalanceMap(kind);
  }

  static bool _matchesPartyQuery({
    required String name,
    required String phone,
    required String normNameQuery,
    required String phoneDigitsQuery,
  }) {
    if (normNameQuery.isNotEmpty) {
      final normName = normalizeArabicForFts(name);
      if (normName.contains(normNameQuery)) return true;
    }
    if (phoneDigitsQuery.isNotEmpty) {
      final normPhone = normalizeEgyptianPhone(phone);
      if (normPhone.contains(phoneDigitsQuery)) return true;
    }
    return false;
  }

  static CustomerView _mapCustomer(CustomerRow row, int balancePiastres) {
    return CustomerView(
      id: row.id,
      name: row.name,
      phone: row.phone,
      buyerType: EtaBuyerType.fromCode(row.buyerType),
      taxId: row.taxId,
      nationalId: row.nationalId,
      address: PartyAddress.decodeJson(row.addressJson),
      creditLimit: row.creditLimit,
      balancePiastres: balancePiastres,
      isActive: row.isActive,
      revision: row.revision,
    );
  }

  static SupplierView _mapSupplier(SupplierRow row, int balancePiastres) {
    return SupplierView(
      id: row.id,
      name: row.name,
      phone: row.phone,
      taxId: row.taxId,
      address: PartyAddress.decodeJson(row.addressJson),
      balancePiastres: balancePiastres,
      isActive: row.isActive,
      revision: row.revision,
    );
  }

  static String _validateRequiredName(String raw, String fieldLabel) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw PartyIntegrityException('$fieldLabel مطلوب.');
    }
    if (trimmed.length > 200) {
      throw PartyIntegrityException('$fieldLabel أطول من الحد المسموح.');
    }
    return trimmed;
  }

  static String _validateAndNormalizePhone(String raw) {
    final err = validatePartyPhone(raw);
    if (err != null) throw PartyIntegrityException(err);
    return normalizeEgyptianPhone(raw);
  }

  static String? _validateOptionalTaxId(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final err = validateEtaTaxId(raw);
    if (err != null) throw PartyIntegrityException(err);
    return normalizeOptionalDigitsId(raw);
  }

  static String? _validateOptionalNationalId(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final err = validateEtaNationalId(raw);
    if (err != null) throw PartyIntegrityException(err);
    return normalizeOptionalDigitsId(raw);
  }
}
