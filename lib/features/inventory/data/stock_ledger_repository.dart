import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:drift/drift.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/arabic_fts.dart';
import 'package:tashil_erp/core/database/stock_reader.dart';
import 'package:tashil_erp/core/money/money_math.dart';
import 'package:tashil_erp/core/sync/firestore_pull_source.dart';
import 'package:tashil_erp/features/inventory/domain/inventory_models.dart';
import 'package:tashil_erp/features/inventory/domain/stock_ledger_models.dart';

/// Read-only remote source for server-projected `stockMovements`
/// (`core-schema §5.1`, `09-inventory.md Task 4`, `TAS2-16`).
abstract interface class StockMovementsRemoteSource {
  Future<List<StockMovementEntry>> fetchProductMovements({
    required String companyId,
    required String branchId,
    required String productId,
    int limit = 200,
  });
}

/// Production Cloud Firestore reader for `companies/{cid}/stockMovements`.
///
/// Strictly read-only, matching `firestore.rules` (`hasModule('inventory') &&
/// inBranch(cid, resource.data.branchId)`).
class FirestoreStockMovementsRemoteSource
    implements StockMovementsRemoteSource {
  new({this.firestore});

  final FirebaseFirestore? firestore;

  FirebaseFirestore get _fs => firestore ?? FirebaseFirestore.instance;

  @override
  Future<List<StockMovementEntry>> fetchProductMovements({
    required String companyId,
    required String branchId,
    required String productId,
    int limit = 200,
  }) async {
    final snap = await _fs
        .collection('companies/$companyId/stockMovements')
        .where('branchId', isEqualTo: branchId)
        .where('productId', isEqualTo: productId)
        .orderBy('occurredAt', descending: true)
        .limit(limit)
        .get();

    final entries = <StockMovementEntry>[];
    for (final doc in snap.docs) {
      final d = doc.data();
      final sourceType = (d['sourceType'] as String?) ?? '';
      final sourceId = (d['sourceId'] as String?) ?? '';
      final lineNo = _parseInt(d['lineNo'], fallback: 1);
      final occurredMs =
          FirestoreSyncPullSource.parseEpochMs(d['occurredAt']) ??
          FirestoreSyncPullSource.parseEpochMs(d['createdAt']) ??
          0;
      entries.add(
        StockMovementEntry(
          id: doc.id,
          branchId: (d['branchId'] as String?) ?? branchId,
          productId: (d['productId'] as String?) ?? productId,
          quantityMilli: _parseInt(d['quantityMilli']),
          unitCostPiastres: _parseInt(d['unitCost']),
          sourceTypeCode: sourceType,
          sourceId: sourceId,
          lineNo: lineNo,
          deviceSeq: _parseInt(d['deviceSeq']),
          occurredAtMs: occurredMs,
          isLocalPending: false,
          businessDay: d['businessDay'] as String?,
          actorName: d['actorName'] as String?,
          referenceNote: d['notes'] as String?,
        ),
      );
    }
    return entries;
  }

  static int _parseInt(Object? raw, {int fallback = 0}) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return fallback;
  }
}

/// Read-only repository powering the Stock Balance list and Product Movement
/// History screen (`09-inventory.md Task 4`, `TAS2-16`).
///
/// Strictly read-only: computes live available stock via [StockReader]
/// (`core-schema §5.4`) and merges unprojected `local_stock_movements` with
/// pulled server `stockMovements`.
class StockLedgerRepository {
  new(this._db, {StockReader? stockReader, this.remoteSource})
    : _stockReader = stockReader ?? StockReader(_db);

  final AppDatabase _db;
  final StockReader _stockReader;
  final StockMovementsRemoteSource? remoteSource;

  /// Reactively watches branch-level stock balances and exact integer cost
  /// valuation across all active stock-tracked products.
  Stream<BranchStockSnapshot> watchBranchProductStock({
    required String branchId,
    String query = '',
    StockListFilter filter = StockListFilter.all,
  }) async* {
    yield await loadBranchProductStock(
      branchId: branchId,
      query: query,
      filter: filter,
    );
    await for (final _ in _db.tableUpdates(
      TableUpdateQuery.onAllTables([
        _db.products,
        _db.units,
        _db.productBarcodes,
        _db.stockSnapshot,
        _db.localStockMovements,
      ]),
    )) {
      yield await loadBranchProductStock(
        branchId: branchId,
        query: query,
        filter: filter,
      );
    }
  }

  /// One-shot branch stock balance computation using
  /// [StockReader.availableMany].
  Future<BranchStockSnapshot> loadBranchProductStock({
    required String branchId,
    String query = '',
    StockListFilter filter = StockListFilter.all,
  }) async {
    final products =
        await (_db.select(_db.products)..where(
              (p) =>
                  p.deletedAt.isNull() &
                  p.isActive.equals(true) &
                  p.trackStock.equals(true),
            ))
            .get();
    if (products.isEmpty) {
      return const BranchStockSnapshot(
        items: <ProductStockItem>[],
        totalTrackedProducts: 0,
        lowStockCount: 0,
        outOfStockCount: 0,
        totalCostValuePiastres: 0,
      );
    }

    final units = await _db.select(_db.units).get();
    final unitNameById = <String, String>{for (final u in units) u.id: u.name};

    final availableByProduct = await _stockReader.availableMany(
      branchId: branchId,
      productIds: products.map((p) => p.id),
    );

    final trimmedQuery = query.trim();
    final normQuery = normalizeArabicForFts(trimmedQuery);
    Set<String>? barcodeMatchProductIds;
    if (trimmedQuery.isNotEmpty) {
      final barcodeRows = await (_db.select(
        _db.productBarcodes,
      )..where((b) => b.barcode.contains(trimmedQuery))).get();
      barcodeMatchProductIds = barcodeRows.map((b) => b.productId).toSet();
    }

    var lowStockCount = 0;
    var outOfStockCount = 0;
    var totalCostValue = 0;
    final filteredItems = <ProductStockItem>[];

    for (final p in products) {
      final avail = availableByProduct[p.id] ?? 0;
      final valuePiastres = roundMulDiv(p.costPrice, avail, 1000);
      totalCostValue += valuePiastres;

      final item = ProductStockItem(
        productId: p.id,
        name: p.name,
        sku: p.sku,
        categoryId: p.categoryId,
        unitName: unitNameById[p.baseUnitId] ?? '',
        availableMilli: avail,
        minStockMilli: p.minStockMilli,
        costPricePiastres: p.costPrice,
        costValuePiastres: valuePiastres,
      );
      if (item.isOutOrNegative) outOfStockCount++;
      if (item.isLowStock) lowStockCount++;

      final matchesFilter = switch (filter) {
        StockListFilter.all => true,
        StockListFilter.low => item.isLowStock,
        StockListFilter.outOrNegative => item.isOutOrNegative,
      };
      if (!matchesFilter) continue;

      if (trimmedQuery.isNotEmpty) {
        final matchesName = normalizeArabicForFts(p.name).contains(normQuery);
        final matchesNameEn =
            p.nameEn != null &&
            p.nameEn!.toLowerCase().contains(trimmedQuery.toLowerCase());
        final matchesSku =
            p.sku != null &&
            p.sku!.toLowerCase().contains(trimmedQuery.toLowerCase());
        final matchesBarcode =
            barcodeMatchProductIds != null &&
            barcodeMatchProductIds.contains(p.id);
        if (!matchesName && !matchesNameEn && !matchesSku && !matchesBarcode) {
          continue;
        }
      }

      filteredItems.add(item);
    }

    filteredItems.sort((a, b) => a.name.compareTo(b.name));

    return BranchStockSnapshot(
      items: List<ProductStockItem>.unmodifiable(filteredItems),
      totalTrackedProducts: products.length,
      lowStockCount: lowStockCount,
      outOfStockCount: outOfStockCount,
      totalCostValuePiastres: totalCostValue,
    );
  }

  /// Loads merged movement history (local `local_stock_movements` + pulled
  /// server `stockMovements`), deduplicated by
  /// `{sourceType}_{sourceId}_{lineNo}`, enriched with actor names & document
  /// references, and filtered by [filter] (`TAS2-16`).
  Future<ProductMovementsResult> loadProductMovements({
    required String branchId,
    required String productId,
    required bool isOnline,
    String? companyId,
    StockMovementFilter filter = const StockMovementFilter(),
  }) async {
    final localMetaByDocId = await _loadLocalDocumentMeta(branchId);
    final memberNameById = await _loadMemberNames();
    final productRow = await (_db.select(
      _db.products,
    )..where((p) => p.id.equals(productId))).getSingleOrNull();
    final fallbackCost = productRow?.costPrice ?? 0;

    final localRows =
        await (_db.select(_db.localStockMovements)
              ..where(
                (m) =>
                    m.branchId.equals(branchId) & m.productId.equals(productId),
              )
              ..orderBy([(m) => OrderingTerm.desc(m.deviceTime)]))
            .get();

    final byCanonicalId = <String, StockMovementEntry>{};

    // 1. Insert local movements first.
    for (final row in localRows) {
      final canonicalId = '${row.sourceType}_${row.sourceId}_${row.lineNo}';
      final docMeta = localMetaByDocId[row.sourceId];
      final actorName = docMeta != null
          ? (memberNameById[docMeta.createdBy] ?? docMeta.createdBy)
          : null;
      final lineCost = docMeta?.costByProductId[row.productId] ?? fallbackCost;

      byCanonicalId[canonicalId] = StockMovementEntry(
        id: canonicalId,
        branchId: row.branchId,
        productId: row.productId,
        quantityMilli: row.quantityMilli,
        unitCostPiastres: lineCost,
        sourceTypeCode: row.sourceType,
        sourceId: row.sourceId,
        lineNo: row.lineNo,
        deviceSeq: row.deviceSeq,
        occurredAtMs: row.deviceTime,
        isLocalPending: true,
        businessDay: docMeta?.businessDay,
        actorName: actorName,
        referenceNote: docMeta?.referenceNote,
      );
    }

    // 2. Also hydrate locally committed inventory docs whose movements were
    //    already compacted after sync (so offline users still see recent
    //    local inventory documents even when offline!).
    for (final entry in localMetaByDocId.entries) {
      final meta = entry.value;
      final lineDelta = meta.deltaByProductId[productId];
      if (lineDelta == null || lineDelta.quantityMilli == 0) continue;
      final canonicalId =
          '${meta.sourceType}_${meta.docId}_${lineDelta.lineNo}';
      byCanonicalId.putIfAbsent(
        canonicalId,
        () => StockMovementEntry(
          id: canonicalId,
          branchId: branchId,
          productId: productId,
          quantityMilli: lineDelta.quantityMilli,
          unitCostPiastres: meta.costByProductId[productId] ?? fallbackCost,
          sourceTypeCode: meta.sourceType,
          sourceId: meta.docId,
          lineNo: lineDelta.lineNo,
          deviceSeq: meta.deviceSeq,
          occurredAtMs: meta.deviceTimeMs,
          isLocalPending: false,
          businessDay: meta.businessDay,
          actorName: memberNameById[meta.createdBy] ?? meta.createdBy,
          referenceNote: meta.referenceNote,
        ),
      );
    }

    // 3. When online + activated company, merge authoritative server movements.
    var loadedRemote = false;
    String? remoteError;
    if (isOnline &&
        companyId != null &&
        companyId.isNotEmpty &&
        remoteSource != null) {
      try {
        final remoteEntries = await remoteSource!.fetchProductMovements(
          companyId: companyId,
          branchId: branchId,
          productId: productId,
        );
        loadedRemote = true;
        for (final r in remoteEntries) {
          final canonicalId = '${r.sourceTypeCode}_${r.sourceId}_${r.lineNo}';
          final localDoc = localMetaByDocId[r.sourceId];
          final resolvedActor =
              r.actorName ??
              (localDoc != null
                  ? (memberNameById[localDoc.createdBy] ?? localDoc.createdBy)
                  : null);
          final resolvedNote = r.referenceNote ?? localDoc?.referenceNote;

          byCanonicalId[canonicalId] = StockMovementEntry(
            id: canonicalId,
            branchId: r.branchId,
            productId: r.productId,
            quantityMilli: r.quantityMilli,
            unitCostPiastres: r.unitCostPiastres,
            sourceTypeCode: r.sourceTypeCode,
            sourceId: r.sourceId,
            lineNo: r.lineNo,
            deviceSeq: r.deviceSeq,
            occurredAtMs: r.occurredAtMs,
            isLocalPending: false,
            businessDay: r.businessDay ?? localDoc?.businessDay,
            actorName: resolvedActor,
            referenceNote: resolvedNote,
          );
        }
      } on Object {
        remoteError =
            'تعذّر تحميل سجل الحركات من السحابة — يتم عرض الحركات المحلية فقط.';
      }
    }

    // 4. Filter by sourceType and date range, then sort newest first.
    final filtered =
        byCanonicalId.values.where((m) {
          if (filter.sourceTypeCode != null &&
              filter.sourceTypeCode!.isNotEmpty &&
              m.sourceTypeCode != filter.sourceTypeCode) {
            return false;
          }
          if (filter.fromMs != null && m.occurredAtMs < filter.fromMs!) {
            return false;
          }
          if (filter.toMs != null && m.occurredAtMs > filter.toMs!) {
            return false;
          }
          return true;
        }).toList()..sort((a, b) {
          final tCmp = b.occurredAtMs.compareTo(a.occurredAtMs);
          if (tCmp != 0) return tCmp;
          return b.deviceSeq.compareTo(a.deviceSeq);
        });

    return ProductMovementsResult(
      movements: List<StockMovementEntry>.unmodifiable(filtered),
      loadedRemote: loadedRemote,
      remoteErrorMessage: remoteError,
    );
  }

  Future<Map<String, String>> _loadMemberNames() async {
    final rows = await _db.select(_db.members).get();
    return <String, String>{for (final r in rows) r.id: r.displayName};
  }

  Future<Map<String, _LocalDocMeta>> _loadLocalDocumentMeta(
    String branchId,
  ) async {
    final map = <String, _LocalDocMeta>{};

    final openings = await (_db.select(
      _db.openingBalances,
    )..where((t) => t.branchId.equals(branchId))).get();
    for (final row in openings) {
      final decoded = jsonDecode(row.linesJson) as List<dynamic>;
      final costMap = <String, int>{};
      final deltaMap = <String, ({int lineNo, int quantityMilli})>{};
      for (final raw in decoded) {
        final line = OpeningBalanceLineSnapshot.fromJson(
          Map<String, Object?>.from(raw as Map),
        );
        costMap[line.productId] = line.unitCost;
        deltaMap[line.productId] = (
          lineNo: line.lineNo,
          quantityMilli: line.quantityMilli,
        );
      }
      map[row.id] = _LocalDocMeta(
        docId: row.id,
        sourceType: StockMovementSourceType.opening.code,
        createdBy: row.createdBy,
        businessDay: row.businessDay,
        deviceSeq: row.deviceSeq,
        deviceTimeMs: row.deviceTime,
        referenceNote: row.notes,
        costByProductId: costMap,
        deltaByProductId: deltaMap,
      );
    }

    final counts = await (_db.select(
      _db.stockCounts,
    )..where((t) => t.branchId.equals(branchId))).get();
    for (final row in counts) {
      final decoded = jsonDecode(row.linesJson) as List<dynamic>;
      final costMap = <String, int>{};
      final deltaMap = <String, ({int lineNo, int quantityMilli})>{};
      for (final raw in decoded) {
        final line = StockCountLineSnapshot.fromJson(
          Map<String, Object?>.from(raw as Map),
        );
        costMap[line.productId] = line.unitCost;
        if (line.diffMilli != 0) {
          deltaMap[line.productId] = (
            lineNo: line.lineNo,
            quantityMilli: line.diffMilli,
          );
        }
      }
      map[row.id] = _LocalDocMeta(
        docId: row.id,
        sourceType: StockMovementSourceType.count.code,
        createdBy: row.createdBy,
        businessDay: row.businessDay,
        deviceSeq: row.deviceSeq,
        deviceTimeMs: row.deviceTime,
        referenceNote: row.notes,
        costByProductId: costMap,
        deltaByProductId: deltaMap,
      );
    }

    final wastes = await (_db.select(
      _db.stockWaste,
    )..where((t) => t.branchId.equals(branchId))).get();
    for (final row in wastes) {
      final decoded = jsonDecode(row.linesJson) as List<dynamic>;
      final costMap = <String, int>{};
      final deltaMap = <String, ({int lineNo, int quantityMilli})>{};
      for (final raw in decoded) {
        final line = StockWasteLineSnapshot.fromJson(
          Map<String, Object?>.from(raw as Map),
        );
        costMap[line.productId] = line.unitCost;
        deltaMap[line.productId] = (
          lineNo: line.lineNo,
          quantityMilli: -line.quantityMilli,
        );
      }
      final reasonLabel = WasteReason.fromCode(row.reason).labelAr;
      final note = row.notes == null || row.notes!.isEmpty
          ? reasonLabel
          : '$reasonLabel — ${row.notes}';
      map[row.id] = _LocalDocMeta(
        docId: row.id,
        sourceType: StockMovementSourceType.waste.code,
        createdBy: row.createdBy,
        businessDay: row.businessDay,
        deviceSeq: row.deviceSeq,
        deviceTimeMs: row.deviceTime,
        referenceNote: note,
        costByProductId: costMap,
        deltaByProductId: deltaMap,
      );
    }

    return map;
  }
}

class _LocalDocMeta {
  const new({
    required this.docId,
    required this.sourceType,
    required this.createdBy,
    required this.businessDay,
    required this.deviceSeq,
    required this.deviceTimeMs,
    required this.costByProductId,
    required this.deltaByProductId,
    this.referenceNote,
  });

  final String docId;
  final String sourceType;
  final String createdBy;
  final String businessDay;
  final int deviceSeq;
  final int deviceTimeMs;
  final String? referenceNote;
  final Map<String, int> costByProductId;
  final Map<String, ({int lineNo, int quantityMilli})> deltaByProductId;
}
