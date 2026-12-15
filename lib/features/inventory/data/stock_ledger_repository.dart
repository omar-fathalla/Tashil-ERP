import 'dart:async' show unawaited;
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:drift/drift.dart' hide Query;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/arabic_fts.dart';
import 'package:tashil_erp/core/database/stock_reader.dart';
import 'package:tashil_erp/core/money/money_math.dart';
import 'package:tashil_erp/core/sync/firestore_pull_source.dart';
import 'package:tashil_erp/core/telemetry/telemetry_service.dart';
import 'package:tashil_erp/features/inventory/domain/inventory_models.dart';
import 'package:tashil_erp/features/inventory/domain/stock_ledger_models.dart';

/// Read-only remote source for server-projected `stockMovements`
/// (`core-schema §5.1`, `09-inventory.md Task 4`, `TAS2-16`).
abstract interface class StockMovementsRemoteSource {
  Future<RemoteMovementsPage> fetchProductMovements({
    required String companyId,
    required String branchId,
    required String productId,
    String? sourceTypeCode,
    int? fromMs,
    int? toMs,
    Object? cursor,
    int limit = 50,
  });
}

/// Production Cloud Firestore reader for `companies/{cid}/stockMovements`.
///
/// Strictly read-only, matching `firestore.rules` (`hasModule('inventory') &&
/// inBranch(cid, resource.data.branchId)`) and backed by the composite indexes
/// in `firestore.indexes.json`
/// (`(branchId, productId, [sourceType], occurredAt DESC)`).
class FirestoreStockMovementsRemoteSource
    implements StockMovementsRemoteSource {
  new({this.firestore});

  final FirebaseFirestore? firestore;

  FirebaseFirestore get _fs => firestore ?? FirebaseFirestore.instance;

  @override
  Future<RemoteMovementsPage> fetchProductMovements({
    required String companyId,
    required String branchId,
    required String productId,
    String? sourceTypeCode,
    int? fromMs,
    int? toMs,
    Object? cursor,
    int limit = 50,
  }) async {
    Query<Map<String, Object?>> q = _fs
        .collection('companies/$companyId/stockMovements')
        .where('branchId', isEqualTo: branchId)
        .where('productId', isEqualTo: productId);

    if (sourceTypeCode != null && sourceTypeCode.isNotEmpty) {
      q = q.where('sourceType', isEqualTo: sourceTypeCode);
    }
    if (fromMs != null) {
      q = q.where(
        'occurredAt',
        isGreaterThanOrEqualTo: Timestamp.fromMillisecondsSinceEpoch(fromMs),
      );
    }
    if (toMs != null) {
      q = q.where(
        'occurredAt',
        isLessThanOrEqualTo: Timestamp.fromMillisecondsSinceEpoch(toMs),
      );
    }

    q = q.orderBy('occurredAt', descending: true);
    if (cursor is DocumentSnapshot<Object?>) {
      q = q.startAfterDocument(cursor);
    }
    q = q.limit(limit + 1);

    final snap = await q.get();
    final hasMore = snap.docs.length > limit;
    final pageDocs = hasMore ? snap.docs.sublist(0, limit) : snap.docs;
    final nextCursor = hasMore ? pageDocs.last : null;

    final entries = <StockMovementEntry>[];
    for (final doc in pageDocs) {
      final d = doc.data();
      final sourceType = (d['sourceType'] as String?) ?? '';
      final sourceId = (d['sourceId'] as String?) ?? '';
      final lineNo = _parseInt(d['lineNo'], fallback: 1);
      final occurredMs =
          FirestoreSyncPullSource.parseEpochMs(d['occurredAt']) ??
          FirestoreSyncPullSource.parseEpochMs(d['createdAt']) ??
          0;
      final createdBy = _parseNonEmptyString(d['createdBy']);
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
          businessDay: _parseNonEmptyString(d['businessDay']),
          createdBy: createdBy,
        ),
      );
    }
    return RemoteMovementsPage(
      entries: List<StockMovementEntry>.unmodifiable(entries),
      hasMore: hasMore,
      nextCursor: nextCursor,
    );
  }

  static int _parseInt(Object? raw, {int fallback = 0}) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return fallback;
  }

  static String? _parseNonEmptyString(Object? raw) {
    if (raw is! String) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}

/// Read-only repository powering the Stock Balance list and Product Movement
/// History screen (`09-inventory.md Task 4`, `TAS2-16`).
///
/// Strictly read-only: computes live available stock via [StockReader]
/// (`core-schema §5.4`) and merges unprojected `local_stock_movements` with
/// pulled server `stockMovements`.
class StockLedgerRepository {
  new(
    this._db, {
    StockReader? stockReader,
    this.remoteSource,
    this.telemetry,
    this.onRemoteError,
  }) : _stockReader = stockReader ?? StockReader(_db);

  final AppDatabase _db;
  final StockReader _stockReader;
  final StockMovementsRemoteSource? remoteSource;
  final TelemetryService? telemetry;
  final void Function(Object error, StackTrace stackTrace)? onRemoteError;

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

  /// Loads branch-level stock balances for all active stock-tracked products.
  Future<BranchStockSnapshot> loadBranchProductStock({
    required String branchId,
    String query = '',
    StockListFilter filter = StockListFilter.all,
  }) async {
    final products =
        await (_db.select(_db.products)
              ..where(
                (p) =>
                    p.deletedAt.isNull() &
                    p.isActive.equals(true) &
                    p.trackStock.equals(true),
              )
              ..orderBy([(p) => OrderingTerm.asc(p.name)]))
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

    final unitRows = await _db.select(_db.units).get();
    final unitNameById = <String, String>{
      for (final u in unitRows) u.id: u.name,
    };

    final trimmedQuery = query.trim();
    final normalizedQuery = normalizeArabicForFts(trimmedQuery);
    final lowerQuery = trimmedQuery.toLowerCase();

    Map<String, List<String>>? barcodesByProduct;
    if (trimmedQuery.isNotEmpty) {
      final barcodeRows = await _db.select(_db.productBarcodes).get();
      barcodesByProduct = <String, List<String>>{};
      for (final b in barcodeRows) {
        barcodesByProduct
            .putIfAbsent(b.productId, () => <String>[])
            .add(b.barcode.toLowerCase());
      }
    }

    final availableMap = await _stockReader.availableMany(
      branchId: branchId,
      productIds: products.map((p) => p.id),
    );

    final allItems = <ProductStockItem>[];
    var lowCount = 0;
    var outCount = 0;
    var totalCostValue = 0;

    for (final p in products) {
      final avail = availableMap[p.id] ?? 0;
      // Exact integer valuation (`core-schema §1.4` half-away-from-zero):
      // valuePiastres = round(availableMilli * costPricePiastres / 1000).
      final costVal = roundMulDiv(p.costPrice, avail, 1000);
      final item = ProductStockItem(
        productId: p.id,
        name: p.name,
        sku: p.sku,
        categoryId: p.categoryId,
        unitName: unitNameById[p.baseUnitId] ?? '',
        availableMilli: avail,
        minStockMilli: p.minStockMilli,
        costPricePiastres: p.costPrice,
        costValuePiastres: costVal,
      );
      allItems.add(item);
      if (item.isOutOrNegative) outCount++;
      if (item.isLowStock) lowCount++;
      totalCostValue += costVal;
    }

    final filtered = allItems.where((item) {
      if (filter == StockListFilter.low && !item.isLowStock) {
        return false;
      }
      if (filter == StockListFilter.outOrNegative && !item.isOutOrNegative) {
        return false;
      }
      if (trimmedQuery.isEmpty) return true;

      if (normalizeArabicForFts(item.name).contains(normalizedQuery)) {
        return true;
      }
      if (item.sku != null && item.sku!.toLowerCase().contains(lowerQuery)) {
        return true;
      }
      final barcodes = barcodesByProduct?[item.productId];
      if (barcodes != null && barcodes.any((b) => b.contains(lowerQuery))) {
        return true;
      }
      return false;
    }).toList();

    return BranchStockSnapshot(
      items: List<ProductStockItem>.unmodifiable(filtered),
      totalTrackedProducts: allItems.length,
      lowStockCount: lowCount,
      outOfStockCount: outCount,
      totalCostValuePiastres: totalCostValue,
    );
  }

  /// Loads merged movement history (local `local_stock_movements` + pulled
  /// server `stockMovements` when online) for one product in [branchId].
  ///
  /// Filters (`sourceTypeCode`, `fromMs`, `toMs`) are pushed into
  /// [StockMovementsRemoteSource.fetchProductMovements] so older date ranges
  /// are never clipped behind a pre-filter cap. Pass [remoteCursor] to fetch
  /// subsequent paginated server pages.
  Future<ProductMovementsResult> loadProductMovements({
    required String branchId,
    required String productId,
    required bool isOnline,
    String? companyId,
    StockMovementFilter filter = const StockMovementFilter(),
    Object? remoteCursor,
    int pageSize = 50,
  }) async {
    final memberNameById = await _loadMemberNames();
    final localMetaByDocId = await _loadLocalDocumentMeta(branchId);
    final productRow = await (_db.select(
      _db.products,
    )..where((p) => p.id.equals(productId))).getSingleOrNull();
    final fallbackCost = productRow?.costPrice ?? 0;

    final byCanonicalId = <String, StockMovementEntry>{};

    // Include local movements + committed local docs on the initial page only;
    // subsequent pagination pages append older server movements.
    if (remoteCursor == null) {
      final localRows =
          await (_db.select(_db.localStockMovements)
                ..where(
                  (m) =>
                      m.branchId.equals(branchId) &
                      m.productId.equals(productId),
                )
                ..orderBy([(m) => OrderingTerm.desc(m.deviceTime)]))
              .get();

      // 1. Insert un-projected local movements first.
      for (final row in localRows) {
        final canonicalId = '${row.sourceType}_${row.sourceId}_${row.lineNo}';
        final docMeta = localMetaByDocId[row.sourceId];
        final createdBy = _firstNonEmpty(row.createdBy, docMeta?.createdBy);
        final actorDisplayName = createdBy != null
            ? memberNameById[createdBy]
            : null;
        final lineCost =
            docMeta?.costByProductId[row.productId] ?? fallbackCost;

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
          createdBy: createdBy,
          actorDisplayName: actorDisplayName,
        );
      }

      // 2. Also hydrate locally committed inventory docs whose movements were
      //    already compacted after sync (so offline users still see recent
      //    local inventory documents even when offline).
      for (final entry in localMetaByDocId.entries) {
        final meta = entry.value;
        final lineDelta = meta.deltaByProductId[productId];
        if (lineDelta == null || lineDelta.quantityMilli == 0) continue;
        final canonicalId =
            '${meta.sourceType}_${meta.docId}_${lineDelta.lineNo}';
        final createdBy = _firstNonEmpty(meta.createdBy, null);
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
            createdBy: createdBy,
            actorDisplayName: createdBy != null
                ? memberNameById[createdBy]
                : null,
          ),
        );
      }
    }

    // 3. When online + activated company, query authoritative server movements
    //    with date/type predicates pushed down to Firestore.
    var loadedRemote = false;
    var remoteLoadFailed = false;
    var hasMoreRemote = false;
    Object? nextRemoteCursor;
    if (isOnline &&
        companyId != null &&
        companyId.isNotEmpty &&
        remoteSource != null) {
      try {
        final page = await remoteSource!.fetchProductMovements(
          companyId: companyId,
          branchId: branchId,
          productId: productId,
          sourceTypeCode: filter.sourceTypeCode,
          fromMs: filter.fromMs,
          toMs: filter.toMs,
          cursor: remoteCursor,
          limit: pageSize,
        );
        loadedRemote = true;
        hasMoreRemote = page.hasMore;
        nextRemoteCursor = page.nextCursor;
        for (final r in page.entries) {
          final canonicalId = '${r.sourceTypeCode}_${r.sourceId}_${r.lineNo}';
          final localDoc = localMetaByDocId[r.sourceId];
          final createdBy = _firstNonEmpty(r.createdBy, localDoc?.createdBy);
          final actorDisplayName = createdBy != null
              ? memberNameById[createdBy]
              : null;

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
            createdBy: createdBy,
            actorDisplayName: actorDisplayName,
          );
        }
      } on Object catch (error, stackTrace) {
        remoteLoadFailed = true;
        debugPrint(
          'StockLedgerRepository.loadProductMovements remote fetch failed: '
          '$error',
        );
        onRemoteError?.call(error, stackTrace);
        final activeTelemetry = telemetry;
        if (activeTelemetry != null) {
          unawaited(
            activeTelemetry.recordError(
              error,
              stackTrace,
              reason: 'stock_movements_remote_fetch',
            ),
          );
        }
      }
    }

    // 4. Filter local rows (and guarantee exact bounds) by sourceType and date
    //    range, then sort newest first.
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
      remoteLoadFailed: remoteLoadFailed,
      hasMoreRemote: hasMoreRemote,
      nextRemoteCursor: nextRemoteCursor,
    );
  }

  static String? _firstNonEmpty(String? primary, String? fallback) {
    final p = primary?.trim();
    if (p != null && p.isNotEmpty) return p;
    final f = fallback?.trim();
    if (f != null && f.isNotEmpty) return f;
    return null;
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
      map[row.id] = _LocalDocMeta(
        docId: row.id,
        sourceType: StockMovementSourceType.waste.code,
        createdBy: row.createdBy,
        businessDay: row.businessDay,
        deviceSeq: row.deviceSeq,
        deviceTimeMs: row.deviceTime,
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
  });

  final String docId;
  final String sourceType;
  final String createdBy;
  final String businessDay;
  final int deviceSeq;
  final int deviceTimeMs;
  final Map<String, int> costByProductId;
  final Map<String, ({int lineNo, int quantityMilli})> deltaByProductId;
}
