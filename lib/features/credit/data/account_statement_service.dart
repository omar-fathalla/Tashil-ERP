import 'package:cloud_firestore/cloud_firestore.dart' as fs;
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show debugPrint, immutable;
import 'package:tashil_erp/core/auth/role.dart' show cairoBusinessDay;
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/features/credit/data/party_balance_calculator.dart';
import 'package:tashil_erp/features/credit/domain/account_statement_models.dart';
import 'package:tashil_erp/features/credit/domain/credit_models.dart';
import 'package:tashil_erp/features/credit/domain/voucher_models.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';

/// Paginated cloud result from [ServerAccountEntriesFetcher] (`TAS2-47`).
@immutable
class ServerAccountEntriesResult {
  const new({
    required this.entries,
    this.isTruncated = false,
    this.isBranchScoped = false,
  });

  final List<AccountStatementEntry> entries;

  /// `true` when pagination stopped at the safety cap while more documents may
  /// still exist in the requested window.
  final bool isTruncated;

  /// `true` when the returned entries are filtered to a single branch.
  final bool isBranchScoped;
}

/// Optional online fetcher for server-projected `accountEntries` documents so
/// statements merge multi-device cloud history seamlessly while remaining 100%
/// functional offline (`TAS2-47`).
abstract interface class ServerAccountEntriesFetcher {
  Future<ServerAccountEntriesResult?> fetchPartyEntries({
    required String companyId,
    required PartyKind kind,
    required String partyId,
    String? fromBusinessDay,
    String? branchId,
  });
}

/// Firestore implementation reading `companies/{companyId}/accountEntries`
/// paginated via `startAfterDocument` until exhausted or [maxPages] is reached.
///
/// - For company-wide statements (`branchId == null`), bounds the query to
///   `businessDay >= fromBusinessDay` (opening balance is reconciled from
///   `partyBalances`).
/// - For branch-scoped statements (`branchId != null`), omits the lower bound
///   (`fromBusinessDay == null`) so pre-period cloud entries for that branch
///   are included in the branch opening balance.
///
/// Fails gracefully to `null` whenever offline, when `credit` module is
/// disabled, or when Security Rules deny the read so offline statements always
/// render cleanly.
class FirestoreAccountEntriesFetcher implements ServerAccountEntriesFetcher {
  const new({required this.firestore, this.pageSize = 500, this.maxPages = 20});

  final fs.FirebaseFirestore firestore;
  final int pageSize;
  final int maxPages;

  @override
  Future<ServerAccountEntriesResult?> fetchPartyEntries({
    required String companyId,
    required PartyKind kind,
    required String partyId,
    String? fromBusinessDay,
    String? branchId,
  }) async {
    if (companyId.trim().isEmpty || partyId.trim().isEmpty) return null;
    final cleanBranchId = branchId?.trim();
    final scopedToBranch = cleanBranchId != null && cleanBranchId.isNotEmpty;
    final cleanFromDay = fromBusinessDay?.trim();
    try {
      var baseQuery = firestore
          .collection('companies')
          .doc(companyId)
          .collection('accountEntries')
          .where('partyType', isEqualTo: kind.name)
          .where('partyId', isEqualTo: partyId);
      if (scopedToBranch) {
        baseQuery = baseQuery.where('branchId', isEqualTo: cleanBranchId);
      }
      if (cleanFromDay != null && cleanFromDay.isNotEmpty) {
        baseQuery = baseQuery.where(
          'businessDay',
          isGreaterThanOrEqualTo: cleanFromDay,
        );
      }
      baseQuery = baseQuery.orderBy('businessDay').orderBy('occurredAt');

      final out = <AccountStatementEntry>[];
      fs.QueryDocumentSnapshot<Map<String, dynamic>>? lastDoc;
      var isTruncated = false;

      for (var page = 0; page < maxPages; page++) {
        var pageQuery = baseQuery.limit(pageSize);
        if (lastDoc != null) {
          pageQuery = pageQuery.startAfterDocument(lastDoc);
        }
        final snap = await pageQuery.get();
        for (final doc in snap.docs) {
          final parsed = _parseDoc(doc, kind);
          if (parsed != null) out.add(parsed);
        }
        if (snap.docs.length < pageSize) {
          isTruncated = false;
          break;
        }
        lastDoc = snap.docs.last;
        if (page == maxPages - 1) {
          isTruncated = true;
        }
      }

      return ServerAccountEntriesResult(
        entries: List<AccountStatementEntry>.unmodifiable(out),
        isTruncated: isTruncated,
        isBranchScoped: scopedToBranch,
      );
    } on Object catch (e) {
      debugPrint('FirestoreAccountEntriesFetcher.fetchPartyEntries failed: $e');
      return null;
    }
  }

  static AccountStatementEntry? _parseDoc(
    fs.QueryDocumentSnapshot<Map<String, dynamic>> doc,
    PartyKind kind,
  ) {
    final data = doc.data();
    final sourceType = StatementSourceType.fromCode(
      (data['sourceType'] as String?) ?? '',
    );
    final sourceId = (data['sourceId'] as String?) ?? doc.id;
    final debit = _readNonNegInt(data['debit']);
    final credit = _readNonNegInt(data['credit']);
    if (debit == 0 && credit == 0) return null;
    final occurredAt = data['occurredAt'];
    final occurredAtMs = occurredAt is fs.Timestamp
        ? occurredAt.millisecondsSinceEpoch
        : _readNonNegInt(occurredAt);
    final businessDay = (data['businessDay'] as String?)?.trim() ?? '';
    if (businessDay.length != 8) return null;

    final refLabel = sourceId.length > 8
        ? sourceId.substring(sourceId.length - 8)
        : sourceId;
    final desc = _describeCloudEntry(
      sourceType: sourceType,
      kind: kind,
      debit: debit,
      credit: credit,
    );
    return AccountStatementEntry(
      entryId: doc.id,
      sourceType: sourceType,
      sourceId: sourceId,
      referenceNo: refLabel,
      descriptionAr: desc,
      occurredAtMs: occurredAtMs,
      businessDay: businessDay,
      debit: debit,
      credit: credit,
      isFromCloud: true,
    );
  }

  static int _readNonNegInt(Object? raw) {
    if (raw is int && raw >= 0) return raw;
    if (raw is num && raw >= 0) return raw.toInt();
    return 0;
  }

  static String _describeCloudEntry({
    required StatementSourceType sourceType,
    required PartyKind kind,
    required int debit,
    required int credit,
  }) {
    if (sourceType == StatementSourceType.voucher) {
      if (kind == PartyKind.customer) {
        return debit > credit ? 'إلغاء سند تحصيل' : 'سند تحصيل';
      }
      return credit > debit ? 'إلغاء سند سداد' : 'سند سداد';
    }
    return sourceType.defaultLabelAr;
  }
}

/// Offline-first party account statement & debt aging engine (`TAS2-47`,
/// `docs/plan/steps/13-credit.md`).
///
/// Derives chronological ledger entries directly from local Drift document
/// tables (`sales`, `sale_returns`, `purchases`, `purchase_returns`,
/// `purchase_voids`, `vouchers`), optionally merging server-projected
/// `accountEntries` when online (deduplicated by deterministic `entryId`
/// `{SOURCE_TYPE}_{sourceId}`), and reconciles every statement against
/// [PartyBalanceCalculator] so balances match offline and online 1-to-1.
class AccountStatementService {
  const new(this._db, {this.serverFetcher});

  static const List<String> _excludedSyncStatuses = <String>[
    'failed',
    'poison',
  ];

  final AppDatabase _db;
  final ServerAccountEntriesFetcher? serverFetcher;

  /// Loads a [PartyAccountStatement] for one customer or supplier over
  /// `[fromBusinessDay, toBusinessDay]`.
  ///
  /// Pass [branchId] = `null` for company-wide statements (owner or members
  /// with all-branch access), or a specific [branchId] for branch-scoped
  /// statements (consistent local + cloud branch filtering without folding
  /// other branches into the opening balance).
  Future<PartyAccountStatement> loadPartyStatement({
    required PartyKind kind,
    required String partyId,
    required String fromBusinessDay,
    required String toBusinessDay,
    String? companyId,
    String? branchId,
  }) async {
    final startDay = fromBusinessDay.compareTo(toBusinessDay) <= 0
        ? fromBusinessDay
        : toBusinessDay;
    final cleanBranchId = branchId?.trim();
    var isBranchScoped = cleanBranchId != null && cleanBranchId.isNotEmpty;

    final (:partyName, :partyPhone) = await _loadPartyMeta(kind, partyId);
    final effectiveBalance = await PartyBalanceCalculator(_db)
        .getEffectiveBalance(kind, partyId);

    final localEntries = kind == PartyKind.customer
        ? await _loadLocalCustomerEntries(
            partyId,
            branchId: isBranchScoped ? cleanBranchId : null,
          )
        : await _loadLocalSupplierEntries(
            partyId,
            branchId: isBranchScoped ? cleanBranchId : null,
          );

    var includesCloud = false;
    var isHistoryIncomplete = false;
    final mergedById = <String, AccountStatementEntry>{
      for (final e in localEntries) e.entryId: e,
    };

    if (serverFetcher != null &&
        companyId != null &&
        companyId.trim().isNotEmpty) {
      // For company-wide statements, bound cloud query to `>= startDay` since
      // opening balance reconciles against company-wide `effectiveBalance`.
      // For branch-scoped statements, fetch all branch entries (no lower
      // bound, paginated) so pre-period cloud history on this branch is
      // reflected accurately in the branch opening balance.
      final cloudResult = await serverFetcher!.fetchPartyEntries(
        companyId: companyId.trim(),
        kind: kind,
        partyId: partyId,
        fromBusinessDay: isBranchScoped ? null : startDay,
        branchId: isBranchScoped ? cleanBranchId : null,
      );
      if (cloudResult != null) {
        includesCloud = true;
        isHistoryIncomplete = cloudResult.isTruncated;
        if (cloudResult.isBranchScoped) {
          isBranchScoped = true;
        }
        for (final ce in cloudResult.entries) {
          // Prefer local entry metadata (printed invoiceNo / voucherNo / note)
          // when already present locally; otherwise hydrate from cloud.
          mergedById.putIfAbsent(ce.entryId, () => ce);
        }
      }
    }

    return buildPartyAccountStatement(
      partyKind: kind,
      partyId: partyId,
      partyName: partyName,
      partyPhone: partyPhone,
      fromBusinessDay: fromBusinessDay,
      toBusinessDay: toBusinessDay,
      currentEffectiveBalance: effectiveBalance,
      allEntries: mergedById.values.toList(growable: false),
      includesCloudHistory: includesCloud,
      isHistoryIncomplete: isHistoryIncomplete,
      isBranchScoped: isBranchScoped,
    );
  }

  /// Computes the complete [DebtAgingReport] across all active customers and
  /// suppliers as of [asOfBusinessDay] (`yyyyMMdd`, `Africa/Cairo`).
  Future<DebtAgingReport> loadDebtAgingReport({
    required String asOfBusinessDay,
  }) async {
    final calc = PartyBalanceCalculator(_db);
    final customerBalances = await calc.getEffectiveBalanceMap(
      PartyKind.customer,
    );
    final supplierBalances = await calc.getEffectiveBalanceMap(
      PartyKind.supplier,
    );

    final customers =
        await (_db.select(_db.customers)..where(
              (t) => t.deletedAt.isNull() & t.id.isNotValue(kCashCustomerId),
            ))
            .get();
    final suppliers = await (_db.select(
      _db.suppliers,
    )..where((t) => t.deletedAt.isNull())).get();

    final customerEntriesMap = await _loadAllLocalCustomerEntriesByParty();
    final supplierEntriesMap = await _loadAllLocalSupplierEntriesByParty();

    var totalReceivable = 0;
    var customerBucketTotals = AgingBuckets.zero;
    final customerItems = <PartyAgingItem>[];

    for (final c in customers) {
      final bal = customerBalances[c.id] ?? 0;
      if (bal <= 0) continue;
      totalReceivable += bal;
      final fallbackDay = c.createdAt > 0
          ? cairoBusinessDay(
              DateTime.fromMillisecondsSinceEpoch(c.createdAt, isUtc: true),
            )
          : null;
      final aging = computePartyAging(
        kind: PartyKind.customer,
        effectiveBalance: bal,
        entries: customerEntriesMap[c.id] ?? const <AccountStatementEntry>[],
        asOfBusinessDay: asOfBusinessDay,
        fallbackBusinessDay: fallbackDay,
      );
      customerBucketTotals = customerBucketTotals + aging.buckets;
      customerItems.add(
        PartyAgingItem(
          partyKind: PartyKind.customer,
          partyId: c.id,
          partyName: c.name,
          partyPhone: c.phone,
          effectiveBalance: bal,
          outstandingDebt: bal,
          buckets: aging.buckets,
          oldestUnpaidDays: aging.oldestUnpaidDays,
          unclassifiedPiastres: aging.unclassifiedPiastres,
        ),
      );
    }

    var totalPayable = 0;
    var supplierBucketTotals = AgingBuckets.zero;
    final supplierItems = <PartyAgingItem>[];

    for (final s in suppliers) {
      final bal = supplierBalances[s.id] ?? 0;
      if (bal >= 0) continue;
      final payable = -bal;
      totalPayable += payable;
      final fallbackDay = s.createdAt > 0
          ? cairoBusinessDay(
              DateTime.fromMillisecondsSinceEpoch(s.createdAt, isUtc: true),
            )
          : null;
      final aging = computePartyAging(
        kind: PartyKind.supplier,
        effectiveBalance: bal,
        entries: supplierEntriesMap[s.id] ?? const <AccountStatementEntry>[],
        asOfBusinessDay: asOfBusinessDay,
        fallbackBusinessDay: fallbackDay,
      );
      supplierBucketTotals = supplierBucketTotals + aging.buckets;
      supplierItems.add(
        PartyAgingItem(
          partyKind: PartyKind.supplier,
          partyId: s.id,
          partyName: s.name,
          partyPhone: s.phone,
          effectiveBalance: bal,
          outstandingDebt: payable,
          buckets: aging.buckets,
          oldestUnpaidDays: aging.oldestUnpaidDays,
          unclassifiedPiastres: aging.unclassifiedPiastres,
        ),
      );
    }

    customerItems.sort((a, b) {
      final byDebt = b.outstandingDebt.compareTo(a.outstandingDebt);
      if (byDebt != 0) return byDebt;
      return a.partyName.compareTo(b.partyName);
    });
    supplierItems.sort((a, b) {
      final byDebt = b.outstandingDebt.compareTo(a.outstandingDebt);
      if (byDebt != 0) return byDebt;
      return a.partyName.compareTo(b.partyName);
    });

    return DebtAgingReport(
      asOfBusinessDay: asOfBusinessDay,
      totalReceivablePiastres: totalReceivable,
      totalPayablePiastres: totalPayable,
      customerItems: List<PartyAgingItem>.unmodifiable(customerItems),
      supplierItems: List<PartyAgingItem>.unmodifiable(supplierItems),
      customerTotals: customerBucketTotals,
      supplierTotals: supplierBucketTotals,
    );
  }

  /// Reactively watches the [DebtAgingReport] whenever any party or credit
  /// document table updates in Drift.
  Stream<DebtAgingReport> watchDebtAgingReport({
    required String asOfBusinessDay,
  }) async* {
    yield await loadDebtAgingReport(asOfBusinessDay: asOfBusinessDay);
    await for (final _ in _db.tableUpdates(
      TableUpdateQuery.onAllTables(<TableInfo<Table, Object?>>[
        _db.customers,
        _db.suppliers,
        _db.partyBalances,
        _db.sales,
        _db.saleReturns,
        _db.purchases,
        _db.purchaseReturns,
        _db.purchaseVoids,
        _db.vouchers,
      ]),
    )) {
      yield await loadDebtAgingReport(asOfBusinessDay: asOfBusinessDay);
    }
  }

  Future<({String partyName, String partyPhone})> _loadPartyMeta(
    PartyKind kind,
    String partyId,
  ) async {
    if (kind == PartyKind.customer) {
      final row =
          await (_db.select(_db.customers)
                ..where((t) => t.id.equals(partyId))
                ..limit(1))
              .getSingleOrNull();
      return (partyName: row?.name ?? partyId, partyPhone: row?.phone ?? '');
    }
    final row =
        await (_db.select(_db.suppliers)
              ..where((t) => t.id.equals(partyId))
              ..limit(1))
            .getSingleOrNull();
    return (partyName: row?.name ?? partyId, partyPhone: row?.phone ?? '');
  }

  Future<List<AccountStatementEntry>> _loadLocalCustomerEntries(
    String customerId, {
    String? branchId,
  }) async {
    final entries = <AccountStatementEntry>[];

    final saleRows =
        await (_db.select(_db.sales)..where((t) {
              final base =
                  t.customerId.equals(customerId) &
                  t.syncStatus.isNotIn(_excludedSyncStatuses);
              return branchId != null
                  ? base & t.branchId.equals(branchId)
                  : base;
            }))
            .get();
    for (final row in saleRows) {
      final creditPaid = extractCreditAmountFromPaymentsJson(row.paymentsJson);
      if (creditPaid <= 0) continue;
      entries.add(_saleToEntry(row, creditPaid));
    }

    final returnRows =
        await (_db.select(_db.saleReturns)..where((t) {
              final base =
                  t.customerId.equals(customerId) &
                  t.syncStatus.isNotIn(_excludedSyncStatuses);
              return branchId != null
                  ? base & t.branchId.equals(branchId)
                  : base;
            }))
            .get();
    for (final row in returnRows) {
      final creditRefund = extractCreditAmountFromRefundsJson(
        row.refundsJson,
        refundMethod: row.refundMethod,
        total: row.total,
      );
      if (creditRefund <= 0) continue;
      entries.add(_saleReturnToEntry(row, creditRefund));
    }

    final voucherRows =
        await (_db.select(_db.vouchers)..where((t) {
              final base =
                  t.kind.equals('receipt') &
                  t.customerId.equals(customerId) &
                  t.syncStatus.isNotIn(_excludedSyncStatuses);
              return branchId != null
                  ? base & t.branchId.equals(branchId)
                  : base;
            }))
            .get();
    for (final row in voucherRows) {
      if (row.amount <= 0) continue;
      entries.add(_customerVoucherToEntry(row));
    }

    return entries;
  }

  Future<List<AccountStatementEntry>> _loadLocalSupplierEntries(
    String supplierId, {
    String? branchId,
  }) async {
    final entries = <AccountStatementEntry>[];

    final purchaseRows =
        await (_db.select(_db.purchases)..where((t) {
              final base =
                  t.supplierId.equals(supplierId) &
                  t.paymentMethod.equals('credit') &
                  t.syncStatus.isNotIn(_excludedSyncStatuses);
              return branchId != null
                  ? base & t.branchId.equals(branchId)
                  : base;
            }))
            .get();
    for (final row in purchaseRows) {
      if (row.total <= 0) continue;
      entries.add(_purchaseToEntry(row));
    }

    final returnRows =
        await (_db.select(_db.purchaseReturns)..where((t) {
              final base =
                  t.supplierId.equals(supplierId) &
                  t.paymentMethod.equals('credit') &
                  t.syncStatus.isNotIn(_excludedSyncStatuses);
              return branchId != null
                  ? base & t.branchId.equals(branchId)
                  : base;
            }))
            .get();
    for (final row in returnRows) {
      if (row.total <= 0) continue;
      entries.add(_purchaseReturnToEntry(row));
    }

    final voidQuery =
        _db.select(_db.purchaseVoids).join(<Join<HasResultSet, Object?>>[
          innerJoin(
            _db.purchases,
            _db.purchases.id.equalsExp(_db.purchaseVoids.purchaseId),
          ),
        ])..where(
          _db.purchaseVoids.supplierId.equals(supplierId) &
              _db.purchases.paymentMethod.equals('credit') &
              _db.purchaseVoids.syncStatus.isNotIn(_excludedSyncStatuses) &
              (branchId != null
                  ? _db.purchaseVoids.branchId.equals(branchId)
                  : const Constant<bool>(true)),
        );
    for (final joined in await voidQuery.get()) {
      final row = joined.readTable(_db.purchaseVoids);
      if (row.total <= 0) continue;
      final orig = joined.readTable(_db.purchases);
      entries.add(_purchaseVoidToEntry(row, orig.purchaseNo));
    }

    final voucherRows =
        await (_db.select(_db.vouchers)..where((t) {
              final base =
                  t.kind.equals('payment') &
                  t.supplierId.equals(supplierId) &
                  t.syncStatus.isNotIn(_excludedSyncStatuses);
              return branchId != null
                  ? base & t.branchId.equals(branchId)
                  : base;
            }))
            .get();
    for (final row in voucherRows) {
      if (row.amount <= 0) continue;
      entries.add(_supplierVoucherToEntry(row));
    }

    return entries;
  }

  Future<Map<String, List<AccountStatementEntry>>>
  _loadAllLocalCustomerEntriesByParty() async {
    final map = <String, List<AccountStatementEntry>>{};

    final saleRows =
        await (_db.select(_db.sales)..where(
              (t) =>
                  t.customerId.isNotNull() &
                  t.customerId.isNotValue(kCashCustomerId) &
                  t.syncStatus.isNotIn(_excludedSyncStatuses),
            ))
            .get();
    for (final row in saleRows) {
      final cid = row.customerId;
      if (cid == null || cid.isEmpty || cid == kCashCustomerId) continue;
      final creditPaid = extractCreditAmountFromPaymentsJson(row.paymentsJson);
      if (creditPaid <= 0) continue;
      (map[cid] ??= <AccountStatementEntry>[]).add(
        _saleToEntry(row, creditPaid),
      );
    }

    final returnRows =
        await (_db.select(_db.saleReturns)..where(
              (t) =>
                  t.customerId.isNotNull() &
                  t.customerId.isNotValue(kCashCustomerId) &
                  t.syncStatus.isNotIn(_excludedSyncStatuses),
            ))
            .get();
    for (final row in returnRows) {
      final cid = row.customerId;
      if (cid == null || cid.isEmpty || cid == kCashCustomerId) continue;
      final creditRefund = extractCreditAmountFromRefundsJson(
        row.refundsJson,
        refundMethod: row.refundMethod,
        total: row.total,
      );
      if (creditRefund <= 0) continue;
      (map[cid] ??= <AccountStatementEntry>[]).add(
        _saleReturnToEntry(row, creditRefund),
      );
    }

    final voucherRows =
        await (_db.select(_db.vouchers)..where(
              (t) =>
                  t.kind.equals('receipt') &
                  t.customerId.isNotNull() &
                  t.customerId.isNotValue(kCashCustomerId) &
                  t.syncStatus.isNotIn(_excludedSyncStatuses),
            ))
            .get();
    for (final row in voucherRows) {
      final cid = row.customerId;
      if (cid == null || cid.isEmpty || cid == kCashCustomerId) continue;
      if (row.amount <= 0) continue;
      (map[cid] ??= <AccountStatementEntry>[]).add(
        _customerVoucherToEntry(row),
      );
    }

    return map;
  }

  Future<Map<String, List<AccountStatementEntry>>>
  _loadAllLocalSupplierEntriesByParty() async {
    final map = <String, List<AccountStatementEntry>>{};

    final purchaseRows =
        await (_db.select(_db.purchases)..where(
              (t) =>
                  t.supplierId.isNotNull() &
                  t.paymentMethod.equals('credit') &
                  t.syncStatus.isNotIn(_excludedSyncStatuses),
            ))
            .get();
    for (final row in purchaseRows) {
      final sid = row.supplierId;
      if (sid == null || sid.isEmpty || row.total <= 0) continue;
      (map[sid] ??= <AccountStatementEntry>[]).add(_purchaseToEntry(row));
    }

    final returnRows =
        await (_db.select(_db.purchaseReturns)..where(
              (t) =>
                  t.supplierId.isNotNull() &
                  t.paymentMethod.equals('credit') &
                  t.syncStatus.isNotIn(_excludedSyncStatuses),
            ))
            .get();
    for (final row in returnRows) {
      final sid = row.supplierId;
      if (sid == null || sid.isEmpty || row.total <= 0) continue;
      (map[sid] ??= <AccountStatementEntry>[]).add(_purchaseReturnToEntry(row));
    }

    final voidQuery =
        _db.select(_db.purchaseVoids).join(<Join<HasResultSet, Object?>>[
          innerJoin(
            _db.purchases,
            _db.purchases.id.equalsExp(_db.purchaseVoids.purchaseId),
          ),
        ])..where(
          _db.purchaseVoids.supplierId.isNotNull() &
              _db.purchases.paymentMethod.equals('credit') &
              _db.purchaseVoids.syncStatus.isNotIn(_excludedSyncStatuses),
        );
    for (final joined in await voidQuery.get()) {
      final row = joined.readTable(_db.purchaseVoids);
      final sid = row.supplierId;
      if (sid == null || sid.isEmpty || row.total <= 0) continue;
      final orig = joined.readTable(_db.purchases);
      (map[sid] ??= <AccountStatementEntry>[]).add(
        _purchaseVoidToEntry(row, orig.purchaseNo),
      );
    }

    final voucherRows =
        await (_db.select(_db.vouchers)..where(
              (t) =>
                  t.kind.equals('payment') &
                  t.supplierId.isNotNull() &
                  t.syncStatus.isNotIn(_excludedSyncStatuses),
            ))
            .get();
    for (final row in voucherRows) {
      final sid = row.supplierId;
      if (sid == null || sid.isEmpty || row.amount <= 0) continue;
      (map[sid] ??= <AccountStatementEntry>[]).add(
        _supplierVoucherToEntry(row),
      );
    }

    return map;
  }

  static AccountStatementEntry _saleToEntry(SaleRow row, int creditPaid) {
    return AccountStatementEntry(
      entryId: 'SALE_${row.id}',
      sourceType: StatementSourceType.sale,
      sourceId: row.id,
      referenceNo: row.invoiceNo,
      descriptionAr: 'فاتورة بيع آجل',
      occurredAtMs: row.deviceTime,
      businessDay: row.businessDay,
      debit: creditPaid,
      credit: 0,
    );
  }

  static AccountStatementEntry _saleReturnToEntry(
    SaleReturnRow row,
    int creditRefund,
  ) {
    return AccountStatementEntry(
      entryId: 'SALE_RETURN_${row.id}',
      sourceType: StatementSourceType.saleReturn,
      sourceId: row.id,
      referenceNo: row.returnNo,
      descriptionAr: 'مرتجع مبيعات',
      occurredAtMs: row.deviceTime,
      businessDay: row.businessDay,
      debit: 0,
      credit: creditRefund,
    );
  }

  static AccountStatementEntry _customerVoucherToEntry(VoucherRow row) {
    final isVoid = row.voidOfId != null && row.voidOfId!.trim().isNotEmpty;
    final methodLabel = VoucherPaymentMethod.fromCode(row.method).labelAr;
    return AccountStatementEntry(
      entryId: 'VOUCHER_${row.id}',
      sourceType: StatementSourceType.voucher,
      sourceId: row.id,
      referenceNo: row.voucherNo,
      descriptionAr: isVoid
          ? 'إلغاء سند تحصيل ($methodLabel)'
          : 'سند تحصيل ($methodLabel)',
      occurredAtMs: row.deviceTime,
      businessDay: row.businessDay,
      debit: isVoid ? row.amount : 0,
      credit: isVoid ? 0 : row.amount,
    );
  }

  static AccountStatementEntry _purchaseToEntry(PurchaseRow row) {
    return AccountStatementEntry(
      entryId: 'PURCHASE_${row.id}',
      sourceType: StatementSourceType.purchase,
      sourceId: row.id,
      referenceNo: row.purchaseNo,
      descriptionAr: 'فاتورة شراء آجل',
      occurredAtMs: row.deviceTime,
      businessDay: row.businessDay,
      debit: 0,
      credit: row.total,
    );
  }

  static AccountStatementEntry _purchaseReturnToEntry(PurchaseReturnRow row) {
    return AccountStatementEntry(
      entryId: 'PURCHASE_RETURN_${row.id}',
      sourceType: StatementSourceType.purchaseReturn,
      sourceId: row.id,
      referenceNo: row.returnNo,
      descriptionAr: 'مرتجع مشتريات',
      occurredAtMs: row.deviceTime,
      businessDay: row.businessDay,
      debit: row.total,
      credit: 0,
    );
  }

  static AccountStatementEntry _purchaseVoidToEntry(
    PurchaseVoidRow row,
    String origPurchaseNo,
  ) {
    return AccountStatementEntry(
      entryId: 'PURCHASE_VOID_${row.id}',
      sourceType: StatementSourceType.purchaseVoid,
      sourceId: row.id,
      referenceNo: origPurchaseNo,
      descriptionAr: 'إلغاء فاتورة شراء',
      occurredAtMs: row.deviceTime,
      businessDay: row.businessDay,
      debit: row.total,
      credit: 0,
    );
  }

  static AccountStatementEntry _supplierVoucherToEntry(VoucherRow row) {
    final isVoid = row.voidOfId != null && row.voidOfId!.trim().isNotEmpty;
    final methodLabel = VoucherPaymentMethod.fromCode(row.method).labelAr;
    return AccountStatementEntry(
      entryId: 'VOUCHER_${row.id}',
      sourceType: StatementSourceType.voucher,
      sourceId: row.id,
      referenceNo: row.voucherNo,
      descriptionAr: isVoid
          ? 'إلغاء سند سداد ($methodLabel)'
          : 'سند سداد ($methodLabel)',
      occurredAtMs: row.deviceTime,
      businessDay: row.businessDay,
      debit: isVoid ? 0 : row.amount,
      credit: isVoid ? row.amount : 0,
    );
  }
}
