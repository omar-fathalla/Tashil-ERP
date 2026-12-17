import 'package:drift/drift.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/features/credit/domain/credit_models.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';

/// Computes real-time, offline-accurate customer and supplier ledger balances
/// without ever mutating a balance column (`TAS2-39`,
/// `docs/plan/steps/13-credit.md`, `core-schema §4.1–§4.2`).
///
/// Formula (mirrors `StockReader.available()` using `appliedSeq`):
/// ```text
/// effectiveBalance =
///   cachedPartyBalance.balance
///   + Σ(local unprojected credit document deltas with deviceSeq > appliedSeq
///       and syncStatus NOT IN ('failed', 'poison'))
/// ```
///
/// Sign convention (`docs/database/tashil-erp.dbml`):
/// - `+` means they owe us (customer receivable / supplier debit).
/// - `-` means we owe them (supplier payable / customer advance).
///
/// Local unprojected document contributions:
/// - Customer:
///   - `sales` (`customerId == id`): `+creditPaid`
///   - `sale_returns` (`customerId == id`): `-creditRefund`
/// - Supplier:
///   - `purchases` (`supplierId == id`, `paymentMethod == 'credit'`): `-total`
///   - `purchase_returns` (`supplierId == id`, `credit`): `+total`
///   - `purchase_voids` (voiding a credit `purchases` row): `+total`
class PartyBalanceCalculator {
  const new(this._db);

  static const List<String> _excludedSyncStatuses = <String>[
    'failed',
    'poison',
  ];

  final AppDatabase _db;

  /// Returns the effective ledger balance in integer piastres for one party.
  Future<int> getEffectiveBalance(PartyKind kind, String partyId) async {
    if (kind == PartyKind.customer && partyId == kCashCustomerId) {
      return 0;
    }
    final key = '${kind.name}_$partyId';
    final cached =
        await (_db.select(_db.partyBalances)
              ..where((t) => t.id.equals(key))
              ..limit(1))
            .getSingleOrNull();
    final baseBalance = cached?.balance ?? 0;
    final appliedSeq = cached?.appliedSeq ?? 0;

    if (kind == PartyKind.customer) {
      final delta = await _sumUnprojectedCustomerDelta(
        customerId: partyId,
        appliedSeq: appliedSeq,
      );
      return baseBalance + delta;
    }

    final delta = await _sumUnprojectedSupplierDelta(
      supplierId: partyId,
      appliedSeq: appliedSeq,
    );
    return baseBalance + delta;
  }

  /// Returns a map `partyId -> effectiveBalancePiastres` for customers or
  /// suppliers that have either a cached `party_balances` row or unprojected
  /// local credit documents.
  ///
  /// When [partyIds] is provided, queries are strictly scoped to those IDs
  /// (chunked to stay well under SQLite's bind-parameter limit), avoiding
  /// full-table balance scans during keystroke search (`TAS2-113`).
  Future<Map<String, int>> getEffectiveBalanceMap(
    PartyKind kind, {
    Set<String>? partyIds,
  }) async {
    if (partyIds != null) {
      final scoped = kind == PartyKind.customer
          ? partyIds
                .where((id) => id != kCashCustomerId)
                .toList(growable: false)
          : partyIds.toList(growable: false);
      if (scoped.isEmpty) return const <String, int>{};
      return await _getEffectiveBalanceMapForIds(kind, scoped);
    }

    final cachedRows = await (_db.select(
      _db.partyBalances,
    )..where((t) => t.partyType.equals(kind.name))).get();

    final balances = <String, int>{};
    final appliedSeqByParty = <String, int>{};
    for (final row in cachedRows) {
      balances[row.partyId] = row.balance;
      appliedSeqByParty[row.partyId] = row.appliedSeq;
    }

    if (kind == PartyKind.customer) {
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
        final cutoff = appliedSeqByParty[cid] ?? 0;
        if (row.deviceSeq <= cutoff) continue;
        final creditPaid = extractCreditAmountFromPaymentsJson(
          row.paymentsJson,
        );
        if (creditPaid > 0) {
          balances[cid] = (balances[cid] ?? 0) + creditPaid;
        }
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
        final cutoff = appliedSeqByParty[cid] ?? 0;
        if (row.deviceSeq <= cutoff) continue;
        final creditRefund = extractCreditAmountFromRefundsJson(
          row.refundsJson,
          refundMethod: row.refundMethod,
          total: row.total,
        );
        if (creditRefund > 0) {
          balances[cid] = (balances[cid] ?? 0) - creditRefund;
        }
      }

      final customerVoucherRows =
          await (_db.select(_db.vouchers)..where(
                (t) =>
                    t.kind.equals('receipt') &
                    t.customerId.isNotNull() &
                    t.customerId.isNotValue(kCashCustomerId) &
                    t.syncStatus.isNotIn(_excludedSyncStatuses),
              ))
              .get();
      for (final row in customerVoucherRows) {
        final cid = row.customerId;
        if (cid == null || cid.isEmpty || cid == kCashCustomerId) continue;
        final cutoff = appliedSeqByParty[cid] ?? 0;
        if (row.deviceSeq <= cutoff || row.amount <= 0) continue;
        final isVoid = row.voidOfId != null && row.voidOfId!.trim().isNotEmpty;
        balances[cid] =
            (balances[cid] ?? 0) + (isVoid ? row.amount : -row.amount);
      }

      balances.remove(kCashCustomerId);
      return balances;
    }

    // Supplier credit purchases, returns, and voids.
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
      if (sid == null || sid.isEmpty) continue;
      final cutoff = appliedSeqByParty[sid] ?? 0;
      if (row.deviceSeq <= cutoff) continue;
      if (row.total > 0) {
        balances[sid] = (balances[sid] ?? 0) - row.total;
      }
    }

    final purchaseReturnRows =
        await (_db.select(_db.purchaseReturns)..where(
              (t) =>
                  t.supplierId.isNotNull() &
                  t.paymentMethod.equals('credit') &
                  t.syncStatus.isNotIn(_excludedSyncStatuses),
            ))
            .get();
    for (final row in purchaseReturnRows) {
      final sid = row.supplierId;
      if (sid == null || sid.isEmpty) continue;
      final cutoff = appliedSeqByParty[sid] ?? 0;
      if (row.deviceSeq <= cutoff) continue;
      if (row.total > 0) {
        balances[sid] = (balances[sid] ?? 0) + row.total;
      }
    }

    final purchaseVoidQuery =
        _db.select(_db.purchaseVoids).join([
          innerJoin(
            _db.purchases,
            _db.purchases.id.equalsExp(_db.purchaseVoids.purchaseId),
          ),
        ])..where(
          _db.purchaseVoids.supplierId.isNotNull() &
              _db.purchases.paymentMethod.equals('credit') &
              _db.purchaseVoids.syncStatus.isNotIn(_excludedSyncStatuses),
        );
    for (final joined in await purchaseVoidQuery.get()) {
      final row = joined.readTable(_db.purchaseVoids);
      final sid = row.supplierId;
      if (sid == null || sid.isEmpty) continue;
      final cutoff = appliedSeqByParty[sid] ?? 0;
      if (row.deviceSeq <= cutoff) continue;
      if (row.total > 0) {
        balances[sid] = (balances[sid] ?? 0) + row.total;
      }
    }

    final supplierVoucherRows =
        await (_db.select(_db.vouchers)..where(
              (t) =>
                  t.kind.equals('payment') &
                  t.supplierId.isNotNull() &
                  t.syncStatus.isNotIn(_excludedSyncStatuses),
            ))
            .get();
    for (final row in supplierVoucherRows) {
      final sid = row.supplierId;
      if (sid == null || sid.isEmpty) continue;
      final cutoff = appliedSeqByParty[sid] ?? 0;
      if (row.deviceSeq <= cutoff || row.amount <= 0) continue;
      final isVoid = row.voidOfId != null && row.voidOfId!.trim().isNotEmpty;
      balances[sid] =
          (balances[sid] ?? 0) + (isVoid ? -row.amount : row.amount);
    }

    return balances;
  }

  Future<Map<String, int>> _getEffectiveBalanceMapForIds(
    PartyKind kind,
    List<String> partyIds,
  ) async {
    const chunkSize = 400;
    final balances = <String, int>{};
    final appliedSeqByParty = <String, int>{};

    for (var start = 0; start < partyIds.length; start += chunkSize) {
      final end = (start + chunkSize).clamp(0, partyIds.length);
      final chunk = partyIds.sublist(start, end);

      final cachedRows =
          await (_db.select(_db.partyBalances)..where(
                (t) => t.partyType.equals(kind.name) & t.partyId.isIn(chunk),
              ))
              .get();
      for (final row in cachedRows) {
        balances[row.partyId] = row.balance;
        appliedSeqByParty[row.partyId] = row.appliedSeq;
      }

      if (kind == PartyKind.customer) {
        final saleRows =
            await (_db.select(_db.sales)..where(
                  (t) =>
                      t.customerId.isIn(chunk) &
                      t.syncStatus.isNotIn(_excludedSyncStatuses),
                ))
                .get();
        for (final row in saleRows) {
          final cid = row.customerId;
          if (cid == null || cid.isEmpty || cid == kCashCustomerId) continue;
          final cutoff = appliedSeqByParty[cid] ?? 0;
          if (row.deviceSeq <= cutoff) continue;
          final creditPaid = extractCreditAmountFromPaymentsJson(
            row.paymentsJson,
          );
          if (creditPaid > 0) {
            balances[cid] = (balances[cid] ?? 0) + creditPaid;
          }
        }

        final returnRows =
            await (_db.select(_db.saleReturns)..where(
                  (t) =>
                      t.customerId.isIn(chunk) &
                      t.syncStatus.isNotIn(_excludedSyncStatuses),
                ))
                .get();
        for (final row in returnRows) {
          final cid = row.customerId;
          if (cid == null || cid.isEmpty || cid == kCashCustomerId) continue;
          final cutoff = appliedSeqByParty[cid] ?? 0;
          if (row.deviceSeq <= cutoff) continue;
          final creditRefund = extractCreditAmountFromRefundsJson(
            row.refundsJson,
            refundMethod: row.refundMethod,
            total: row.total,
          );
          if (creditRefund > 0) {
            balances[cid] = (balances[cid] ?? 0) - creditRefund;
          }
        }

        final voucherRows =
            await (_db.select(_db.vouchers)..where(
                  (t) =>
                      t.kind.equals('receipt') &
                      t.customerId.isIn(chunk) &
                      t.syncStatus.isNotIn(_excludedSyncStatuses),
                ))
                .get();
        for (final row in voucherRows) {
          final cid = row.customerId;
          if (cid == null || cid.isEmpty || cid == kCashCustomerId) continue;
          final cutoff = appliedSeqByParty[cid] ?? 0;
          if (row.deviceSeq <= cutoff || row.amount <= 0) continue;
          final isVoid =
              row.voidOfId != null && row.voidOfId!.trim().isNotEmpty;
          balances[cid] =
              (balances[cid] ?? 0) + (isVoid ? row.amount : -row.amount);
        }
        continue;
      }

      final purchaseRows =
          await (_db.select(_db.purchases)..where(
                (t) =>
                    t.supplierId.isIn(chunk) &
                    t.paymentMethod.equals('credit') &
                    t.syncStatus.isNotIn(_excludedSyncStatuses),
              ))
              .get();
      for (final row in purchaseRows) {
        final sid = row.supplierId;
        if (sid == null || sid.isEmpty) continue;
        final cutoff = appliedSeqByParty[sid] ?? 0;
        if (row.deviceSeq <= cutoff) continue;
        if (row.total > 0) {
          balances[sid] = (balances[sid] ?? 0) - row.total;
        }
      }

      final returnRows =
          await (_db.select(_db.purchaseReturns)..where(
                (t) =>
                    t.supplierId.isIn(chunk) &
                    t.paymentMethod.equals('credit') &
                    t.syncStatus.isNotIn(_excludedSyncStatuses),
              ))
              .get();
      for (final row in returnRows) {
        final sid = row.supplierId;
        if (sid == null || sid.isEmpty) continue;
        final cutoff = appliedSeqByParty[sid] ?? 0;
        if (row.deviceSeq <= cutoff) continue;
        if (row.total > 0) {
          balances[sid] = (balances[sid] ?? 0) + row.total;
        }
      }

      final voidQuery =
          _db.select(_db.purchaseVoids).join([
            innerJoin(
              _db.purchases,
              _db.purchases.id.equalsExp(_db.purchaseVoids.purchaseId),
            ),
          ])..where(
            _db.purchaseVoids.supplierId.isIn(chunk) &
                _db.purchases.paymentMethod.equals('credit') &
                _db.purchaseVoids.syncStatus.isNotIn(_excludedSyncStatuses),
          );
      for (final joined in await voidQuery.get()) {
        final row = joined.readTable(_db.purchaseVoids);
        final sid = row.supplierId;
        if (sid == null || sid.isEmpty) continue;
        final cutoff = appliedSeqByParty[sid] ?? 0;
        if (row.deviceSeq <= cutoff) continue;
        if (row.total > 0) {
          balances[sid] = (balances[sid] ?? 0) + row.total;
        }
      }

      final voucherRows =
          await (_db.select(_db.vouchers)..where(
                (t) =>
                    t.kind.equals('payment') &
                    t.supplierId.isIn(chunk) &
                    t.syncStatus.isNotIn(_excludedSyncStatuses),
              ))
              .get();
      for (final row in voucherRows) {
        final sid = row.supplierId;
        if (sid == null || sid.isEmpty) continue;
        final cutoff = appliedSeqByParty[sid] ?? 0;
        if (row.deviceSeq <= cutoff || row.amount <= 0) continue;
        final isVoid = row.voidOfId != null && row.voidOfId!.trim().isNotEmpty;
        balances[sid] =
            (balances[sid] ?? 0) + (isVoid ? -row.amount : row.amount);
      }
    }

    if (kind == PartyKind.customer) {
      balances.remove(kCashCustomerId);
    }
    return balances;
  }

  /// Reactively watches the effective ledger balance for one party.
  Stream<int> watchEffectiveBalance(PartyKind kind, String partyId) async* {
    yield await getEffectiveBalance(kind, partyId);
    final watchedTables = kind == PartyKind.customer
        ? <TableInfo<Table, Object?>>[
            _db.partyBalances,
            _db.sales,
            _db.saleReturns,
            _db.vouchers,
          ]
        : <TableInfo<Table, Object?>>[
            _db.partyBalances,
            _db.purchases,
            _db.purchaseReturns,
            _db.purchaseVoids,
            _db.vouchers,
          ];
    await for (final _ in _db.tableUpdates(
      TableUpdateQuery.onAllTables(watchedTables),
    )) {
      yield await getEffectiveBalance(kind, partyId);
    }
  }

  Future<int> _sumUnprojectedCustomerDelta({
    required String customerId,
    required int appliedSeq,
  }) async {
    var delta = 0;

    final saleRows =
        await (_db.select(_db.sales)..where(
              (t) =>
                  t.customerId.equals(customerId) &
                  t.deviceSeq.isBiggerThanValue(appliedSeq) &
                  t.syncStatus.isNotIn(_excludedSyncStatuses),
            ))
            .get();
    for (final row in saleRows) {
      delta += extractCreditAmountFromPaymentsJson(row.paymentsJson);
    }

    final returnRows =
        await (_db.select(_db.saleReturns)..where(
              (t) =>
                  t.customerId.equals(customerId) &
                  t.deviceSeq.isBiggerThanValue(appliedSeq) &
                  t.syncStatus.isNotIn(_excludedSyncStatuses),
            ))
            .get();
    for (final row in returnRows) {
      delta -= extractCreditAmountFromRefundsJson(
        row.refundsJson,
        refundMethod: row.refundMethod,
        total: row.total,
      );
    }

    final voucherRows =
        await (_db.select(_db.vouchers)..where(
              (t) =>
                  t.kind.equals('receipt') &
                  t.customerId.equals(customerId) &
                  t.deviceSeq.isBiggerThanValue(appliedSeq) &
                  t.syncStatus.isNotIn(_excludedSyncStatuses),
            ))
            .get();
    for (final row in voucherRows) {
      if (row.amount <= 0) continue;
      final isVoid = row.voidOfId != null && row.voidOfId!.trim().isNotEmpty;
      delta += isVoid ? row.amount : -row.amount;
    }

    return delta;
  }

  Future<int> _sumUnprojectedSupplierDelta({
    required String supplierId,
    required int appliedSeq,
  }) async {
    var delta = 0;

    final purchaseRows =
        await (_db.select(_db.purchases)..where(
              (t) =>
                  t.supplierId.equals(supplierId) &
                  t.paymentMethod.equals('credit') &
                  t.deviceSeq.isBiggerThanValue(appliedSeq) &
                  t.syncStatus.isNotIn(_excludedSyncStatuses),
            ))
            .get();
    for (final row in purchaseRows) {
      if (row.total > 0) delta -= row.total;
    }

    final returnRows =
        await (_db.select(_db.purchaseReturns)..where(
              (t) =>
                  t.supplierId.equals(supplierId) &
                  t.paymentMethod.equals('credit') &
                  t.deviceSeq.isBiggerThanValue(appliedSeq) &
                  t.syncStatus.isNotIn(_excludedSyncStatuses),
            ))
            .get();
    for (final row in returnRows) {
      if (row.total > 0) delta += row.total;
    }

    final voidQuery =
        _db.select(_db.purchaseVoids).join([
          innerJoin(
            _db.purchases,
            _db.purchases.id.equalsExp(_db.purchaseVoids.purchaseId),
          ),
        ])..where(
          _db.purchaseVoids.supplierId.equals(supplierId) &
              _db.purchases.paymentMethod.equals('credit') &
              _db.purchaseVoids.deviceSeq.isBiggerThanValue(appliedSeq) &
              _db.purchaseVoids.syncStatus.isNotIn(_excludedSyncStatuses),
        );
    for (final joined in await voidQuery.get()) {
      final row = joined.readTable(_db.purchaseVoids);
      if (row.total > 0) delta += row.total;
    }

    final voucherRows =
        await (_db.select(_db.vouchers)..where(
              (t) =>
                  t.kind.equals('payment') &
                  t.supplierId.equals(supplierId) &
                  t.deviceSeq.isBiggerThanValue(appliedSeq) &
                  t.syncStatus.isNotIn(_excludedSyncStatuses),
            ))
            .get();
    for (final row in voucherRows) {
      if (row.amount <= 0) continue;
      final isVoid = row.voidOfId != null && row.voidOfId!.trim().isNotEmpty;
      delta += isVoid ? -row.amount : row.amount;
    }

    return delta;
  }
}
