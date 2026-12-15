import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/document_committer.dart';
import 'package:tashil_erp/core/database/stock_reader.dart';
import 'package:tashil_erp/core/ids/ulid_factory.dart';
import 'package:tashil_erp/core/money/money_math.dart';
import 'package:tashil_erp/features/inventory/domain/inventory_models.dart';

/// Core inventory document and stock-count service (`core-schema §5`,
/// `docs/plan/steps/09-inventory.md`, `TAS2-15`).
///
/// Architectural guarantees:
/// - **No direct stock mutation:** every stock-affecting commit flows strictly
///   through [DocumentCommitter.commit], which writes the immutable document,
///   `local_stock_movements`, and `sync_outbox` in ONE Drift transaction.
/// - **Drafts never sync:** local stock-count drafts live in
///   `stock_count_drafts` and never touch `sync_outbox` or
///   `local_stock_movements` until posted via [postStockCount].
/// - **Count variances only:** posting a count emits `COUNT` movements ONLY for
///   stock-tracked lines where `diffMilli != 0` (`Step 09 AC #2`).
/// - **Snapshots:** every line snapshots `productName` and `unitCost` in
///   integer piastres (`AGENTS.md` Rule #11).
class InventoryService {
  new(
    this._db, {
    DocumentCommitter? committer,
    StockReader? stockReader,
    UlidFactory? ulidFactory,
    DateTime Function()? now,
  }) : _committer = committer ?? DocumentCommitter(_db, now: now),
       _stockReader = stockReader ?? StockReader(_db),
       _ulid = ulidFactory ?? UlidFactory(),
       _now = now ?? DateTime.now;

  final AppDatabase _db;
  final DocumentCommitter _committer;
  final StockReader _stockReader;
  final UlidFactory _ulid;
  final DateTime Function() _now;

  // ---------------------------------------------------------------------------
  // 1. Opening Balances (`openingBalances` -> `OPENING` movements)
  // ---------------------------------------------------------------------------

  /// Commits an immutable opening-balance document (`openingBalances`) via
  /// [DocumentCommitter], creating positive `OPENING` local movements for all
  /// stock-tracked lines in one Drift transaction (`Step 09 AC #1`).
  Future<CommittedOpeningBalance> commitOpeningBalance({
    required String branchId,
    required String deviceId,
    required String createdBy,
    required List<OpeningBalanceLineInput> lines,
    String? notes,
  }) async {
    _requireActorAndBranch(
      branchId: branchId,
      deviceId: deviceId,
      createdBy: createdBy,
    );
    if (lines.isEmpty) {
      throw const InventoryException(
        'أضف صنفاً واحداً على الأقل لرصيد أول المدة.',
      );
    }

    final mergedQtyByProduct = <String, ({int qtyMilli, int? unitCost})>{};
    for (final line in lines) {
      if (line.quantityMilli <= 0) {
        throw const InventoryException(
          'كمية رصيد أول المدة يجب أن تكون أكبر من صفر.',
        );
      }
      if (line.unitCost != null && line.unitCost! < 0) {
        throw const InventoryException('تكلفة الوحدة لا يمكن أن تكون سالبة.');
      }
      final prev = mergedQtyByProduct[line.productId];
      mergedQtyByProduct[line.productId] = (
        qtyMilli: (prev?.qtyMilli ?? 0) + line.quantityMilli,
        unitCost: line.unitCost ?? prev?.unitCost,
      );
    }

    final productsById = await _loadActiveProducts(
      mergedQtyByProduct.keys.toList(),
    );
    final snapshots = <OpeningBalanceLineSnapshot>[];
    final movements = <LocalMovementInput>[];
    var lineNo = 0;

    for (final entry in mergedQtyByProduct.entries) {
      final product = productsById[entry.key];
      if (product == null) {
        throw const InventoryException(
          'أحد الأصناف المحددة غير موجود أو محذوف.',
        );
      }
      if (!product.trackStock) {
        // Non-tracked products never produce movements (core-schema §5.1).
        continue;
      }
      lineNo++;
      final resolvedCost = entry.value.unitCost ?? product.costPrice;
      snapshots.add(
        OpeningBalanceLineSnapshot(
          lineNo: lineNo,
          productId: product.id,
          productName: product.name,
          quantityMilli: entry.value.qtyMilli,
          unitCost: resolvedCost,
        ),
      );
      movements.add(
        LocalMovementInput(
          productId: product.id,
          quantityMilli: entry.value.qtyMilli,
          sourceType: StockMovementSourceType.opening.code,
          lineNo: lineNo,
        ),
      );
    }

    if (snapshots.isEmpty) {
      throw const InventoryException(
        'لا توجد أصناف خاضعة لتتبع المخزون في هذا المستند.',
      );
    }

    final cleanNotes = _cleanNotes(notes);
    final linesJsonList = [for (final s in snapshots) s.toJson()];
    final encodedLines = jsonEncode(linesJsonList);

    final committed = await _committer.commit<CommittedOpeningBalance>(
      docType: 'opening_balance',
      collection: 'openingBalances',
      branchId: branchId,
      deviceId: deviceId,
      createdBy: createdBy,
      movements: movements,
      buildPayload: (env) => <String, Object?>{
        'id': env.id,
        'branchId': env.branchId,
        'deviceId': env.deviceId,
        'deviceSeq': env.deviceSeq,
        'deviceTime': env.deviceTimeMs,
        'businessDay': env.businessDay,
        'createdBy': env.createdBy,
        'notes': ?cleanNotes,
        'lines': linesJsonList,
      },
      writeDocument: (meta) async {
        await _db
            .into(_db.openingBalances)
            .insert(
              OpeningBalancesCompanion.insert(
                id: meta.id,
                branchId: meta.branchId,
                deviceId: meta.deviceId,
                deviceSeq: meta.deviceSeq,
                deviceTime: meta.deviceTimeMs,
                businessDay: meta.businessDay,
                createdBy: meta.createdBy,
                payloadHash: meta.payloadHash,
                notes: Value(cleanNotes),
                linesJson: encodedLines,
                lineCount: snapshots.length,
              ),
            );
        return CommittedOpeningBalance(
          id: meta.id,
          branchId: meta.branchId,
          deviceSeq: meta.deviceSeq,
          deviceTimeMs: meta.deviceTimeMs,
          businessDay: meta.businessDay,
          createdBy: meta.createdBy,
          lines: List<OpeningBalanceLineSnapshot>.unmodifiable(snapshots),
          notes: cleanNotes,
        );
      },
    );
    return committed.value;
  }

  // ---------------------------------------------------------------------------
  // 2. Local Stock Count Drafts (NEVER synced — `09-inventory.md Task 2`)
  // ---------------------------------------------------------------------------

  /// Creates a new local-only stock-count draft for [branchId].
  Future<StockCountDraft> createCountDraft({
    required String branchId,
    required String createdBy,
    String? categoryId,
    String? notes,
  }) async {
    if (branchId.trim().isEmpty || createdBy.trim().isEmpty) {
      throw const InventoryException(
        'بيانات الفرع والمستخدم مطلوبة لبدء الجرد.',
      );
    }
    final nowMs = _now().toUtc().millisecondsSinceEpoch;
    final id = _ulid.next(nowMs);
    final cleanNotes = _cleanNotes(notes);
    final cleanCategory = (categoryId != null && categoryId.trim().isNotEmpty)
        ? categoryId.trim()
        : null;

    await _db
        .into(_db.stockCountDrafts)
        .insert(
          StockCountDraftsCompanion.insert(
            id: id,
            branchId: branchId,
            categoryId: Value(cleanCategory),
            notes: Value(cleanNotes),
            createdBy: createdBy,
            createdAt: nowMs,
            updatedAt: nowMs,
          ),
        );

    return StockCountDraft(
      id: id,
      branchId: branchId,
      categoryId: cleanCategory,
      notes: cleanNotes,
      createdBy: createdBy,
      createdAtMs: nowMs,
      updatedAtMs: nowMs,
      items: const <StockCountDraftItem>[],
    );
  }

  /// Loads a single local draft by [draftId], or `null` if not found.
  Future<StockCountDraft?> getCountDraft(String draftId) async {
    final row = await (_db.select(
      _db.stockCountDrafts,
    )..where((t) => t.id.equals(draftId))).getSingleOrNull();
    return row == null ? null : _decodeDraft(row);
  }

  /// Reactively watches local stock-count drafts for [branchId].
  Stream<List<StockCountDraft>> watchCountDrafts(String branchId) {
    return (_db.select(_db.stockCountDrafts)
          ..where((t) => t.branchId.equals(branchId))
          ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
        .watch()
        .map((rows) => [for (final r in rows) _decodeDraft(r)]);
  }

  /// Records a counted quantity for [productId] inside local draft [draftId].
  ///
  /// Supply EITHER [countedMilli] (sets exact quantity `>= 0`) OR
  /// [incrementByMilli] (adds to current counted quantity — used when scanning
  /// barcodes repeatedly during a physical count).
  Future<StockCountDraft> recordDraftCountItem({
    required String draftId,
    required String productId,
    int? countedMilli,
    int? incrementByMilli,
  }) async {
    if ((countedMilli == null) == (incrementByMilli == null)) {
      throw const InventoryException(
        'حدّد الكمية المعدودة أو مقدار الزيادة فقط.',
      );
    }

    final draft = await getCountDraft(draftId);
    if (draft == null) {
      throw const InventoryException('مسودة الجرد غير موجودة.');
    }

    final products = await _loadActiveProducts([productId]);
    final product = products[productId];
    if (product == null) {
      throw const InventoryException('الصنف غير موجود أو محذوف.');
    }
    if (!product.trackStock) {
      throw const InventoryException(
        'هذا الصنف غير خاضع لتتبع المخزون ولا يمكن جرده.',
      );
    }

    final expectedMilli = await _stockReader.available(
      branchId: draft.branchId,
      productId: productId,
    );
    final nowMs = _now().toUtc().millisecondsSinceEpoch;

    final items = List<StockCountDraftItem>.of(draft.items);
    final existingIdx = items.indexWhere((i) => i.productId == productId);
    final nextCounted =
        countedMilli ??
        (existingIdx >= 0 ? items[existingIdx].countedMilli : 0) +
            incrementByMilli!;
    if (nextCounted < 0) {
      throw const InventoryException(
        'الكمية المعدودة لا يمكن أن تكون أقل من صفر.',
      );
    }

    final nextItem = StockCountDraftItem(
      productId: product.id,
      productName: product.name,
      countedMilli: nextCounted,
      expectedMilli: expectedMilli,
      unitCost: product.costPrice,
      updatedAtMs: nowMs,
    );
    if (existingIdx >= 0) {
      items[existingIdx] = nextItem;
    } else {
      items.add(nextItem);
    }

    await (_db.update(
      _db.stockCountDrafts,
    )..where((t) => t.id.equals(draftId))).write(
      StockCountDraftsCompanion(
        updatedAt: Value(nowMs),
        itemsJson: Value(jsonEncode([for (final i in items) i.toJson()])),
      ),
    );

    return StockCountDraft(
      id: draft.id,
      branchId: draft.branchId,
      categoryId: draft.categoryId,
      notes: draft.notes,
      createdBy: draft.createdBy,
      createdAtMs: draft.createdAtMs,
      updatedAtMs: nowMs,
      items: List<StockCountDraftItem>.unmodifiable(items),
    );
  }

  /// Removes a product line from a local stock-count draft.
  Future<StockCountDraft> removeDraftCountItem({
    required String draftId,
    required String productId,
  }) async {
    final draft = await getCountDraft(draftId);
    if (draft == null) {
      throw const InventoryException('مسودة الجرد غير موجودة.');
    }
    final nowMs = _now().toUtc().millisecondsSinceEpoch;
    final items = draft.items.where((i) => i.productId != productId).toList();
    await (_db.update(
      _db.stockCountDrafts,
    )..where((t) => t.id.equals(draftId))).write(
      StockCountDraftsCompanion(
        updatedAt: Value(nowMs),
        itemsJson: Value(jsonEncode([for (final i in items) i.toJson()])),
      ),
    );
    return StockCountDraft(
      id: draft.id,
      branchId: draft.branchId,
      categoryId: draft.categoryId,
      notes: draft.notes,
      createdBy: draft.createdBy,
      createdAtMs: draft.createdAtMs,
      updatedAtMs: nowMs,
      items: List<StockCountDraftItem>.unmodifiable(items),
    );
  }

  /// Discards a local-only stock-count draft without affecting stock or outbox.
  Future<void> deleteCountDraft(String draftId) async {
    await (_db.delete(
      _db.stockCountDrafts,
    )..where((t) => t.id.equals(draftId))).go();
  }

  // ---------------------------------------------------------------------------
  // 3. Post Stock Count (`stockCounts` -> `COUNT` movements ONLY for diffs!)
  // ---------------------------------------------------------------------------

  /// Posts a local stock-count draft ([draftId]), re-reading live
  /// [StockReader.available] at commit time, creating `COUNT` movements ONLY
  /// for lines where `diffMilli != 0` (`Step 09 AC #2`), and deleting the draft
  /// atomically inside the same Drift transaction.
  Future<CommittedStockCount> postStockCount({
    required String draftId,
    required String deviceId,
    required String postedBy,
    String? notes,
  }) async {
    final draft = await getCountDraft(draftId);
    if (draft == null) {
      throw const InventoryException('مسودة الجرد غير موجودة.');
    }
    if (draft.items.isEmpty) {
      throw const InventoryException('لا يمكن اعتماد جرد فارغ بدون أصناف.');
    }

    return await commitStockCount(
      branchId: draft.branchId,
      deviceId: deviceId,
      createdBy: postedBy,
      categoryId: draft.categoryId,
      notes: notes ?? draft.notes,
      deleteDraftId: draft.id,
      lines: [
        for (final item in draft.items)
          StockCountLineInput(
            productId: item.productId,
            countedMilli: item.countedMilli,
          ),
      ],
    );
  }

  /// Commits an immutable stock-count document (`stockCounts`) directly from
  /// [lines], computing exact live variances (`countedMilli - expectedMilli`)
  /// and writing `COUNT` movements ONLY for lines with `diffMilli != 0`
  /// (`Step 09 AC #2`).
  ///
  /// Note on `sourceType`: per `core-schema §5.1` and `09-inventory.md`,
  /// count variances use `sourceType = 'COUNT'` (superseding legacy `ADJUST`).
  Future<CommittedStockCount> commitStockCount({
    required String branchId,
    required String deviceId,
    required String createdBy,
    required List<StockCountLineInput> lines,
    String? categoryId,
    String? notes,
    String? deleteDraftId,
  }) async {
    _requireActorAndBranch(
      branchId: branchId,
      deviceId: deviceId,
      createdBy: createdBy,
    );
    if (lines.isEmpty) {
      throw const InventoryException(
        'أضف صنفاً واحداً على الأقل لاعتماد الجرد.',
      );
    }

    // Deduplicate by productId (last counted value wins).
    final countedByProduct = <String, int>{};
    for (final line in lines) {
      if (line.countedMilli < 0) {
        throw const InventoryException(
          'الكمية المعدودة لا يمكن أن تكون أقل من صفر.',
        );
      }
      countedByProduct[line.productId] = line.countedMilli;
    }

    final productIds = countedByProduct.keys.toList();
    final cleanNotes = _cleanNotes(notes);
    final cleanCategory = (categoryId != null && categoryId.trim().isNotEmpty)
        ? categoryId.trim()
        : null;

    // Wrap product lookup + live `StockReader.availableMany` + committer in
    // ONE Drift transaction so no concurrent local sale/movement on this
    // device can interleave between reading `expectedMilli` and writing `COUNT`
    // variances.
    final committedCount = await _db.transaction<CommittedStockCount>(() async {
      final productsById = await _loadActiveProducts(productIds);
      final availableByProduct = await _stockReader.availableMany(
        branchId: branchId,
        productIds: productIds,
      );

      final snapshots = <StockCountLineSnapshot>[];
      final movements = <LocalMovementInput>[];
      var lineNo = 0;
      var diffLineCount = 0;
      var totalDiffValue = 0;

      for (final entry in countedByProduct.entries) {
        final product = productsById[entry.key];
        if (product == null) {
          throw const InventoryException(
            'أحد الأصناف المحددة غير موجود أو محذوف.',
          );
        }
        if (!product.trackStock) {
          continue;
        }
        lineNo++;
        final expectedMilli = availableByProduct[product.id] ?? 0;
        final countedMilli = entry.value;
        final diffMilli = countedMilli - expectedMilli;
        final lineDiffValue = roundMulDiv(product.costPrice, diffMilli, 1000);

        snapshots.add(
          StockCountLineSnapshot(
            lineNo: lineNo,
            productId: product.id,
            productName: product.name,
            expectedMilli: expectedMilli,
            countedMilli: countedMilli,
            diffMilli: diffMilli,
            unitCost: product.costPrice,
            diffValuePiastres: lineDiffValue,
          ),
        );

        if (diffMilli != 0) {
          diffLineCount++;
          totalDiffValue += lineDiffValue;
          movements.add(
            LocalMovementInput(
              productId: product.id,
              quantityMilli: diffMilli,
              sourceType: StockMovementSourceType.count.code,
              lineNo: lineNo,
            ),
          );
        }
      }

      if (snapshots.isEmpty) {
        throw const InventoryException(
          'لا توجد أصناف خاضعة لتتبع المخزون في هذا الجرد.',
        );
      }

      final linesJsonList = [for (final s in snapshots) s.toJson()];
      final encodedLines = jsonEncode(linesJsonList);

      final committed = await _committer.commit<CommittedStockCount>(
        docType: 'stock_count',
        collection: 'stockCounts',
        branchId: branchId,
        deviceId: deviceId,
        createdBy: createdBy,
        movements: movements,
        buildPayload: (env) => <String, Object?>{
          'id': env.id,
          'branchId': env.branchId,
          'deviceId': env.deviceId,
          'deviceSeq': env.deviceSeq,
          'deviceTime': env.deviceTimeMs,
          'businessDay': env.businessDay,
          'createdBy': env.createdBy,
          'categoryId': ?cleanCategory,
          'notes': ?cleanNotes,
          'diffLineCount': diffLineCount,
          'totalDiffValuePiastres': totalDiffValue,
          'lines': linesJsonList,
        },
        writeDocument: (meta) async {
          await _db
              .into(_db.stockCounts)
              .insert(
                StockCountsCompanion.insert(
                  id: meta.id,
                  branchId: meta.branchId,
                  deviceId: meta.deviceId,
                  deviceSeq: meta.deviceSeq,
                  deviceTime: meta.deviceTimeMs,
                  businessDay: meta.businessDay,
                  createdBy: meta.createdBy,
                  payloadHash: meta.payloadHash,
                  categoryId: Value(cleanCategory),
                  notes: Value(cleanNotes),
                  linesJson: encodedLines,
                  diffLineCount: Value(diffLineCount),
                  totalDiffValuePiastres: Value(totalDiffValue),
                ),
              );
          if (deleteDraftId != null) {
            await (_db.delete(
              _db.stockCountDrafts,
            )..where((t) => t.id.equals(deleteDraftId))).go();
          }
          return CommittedStockCount(
            id: meta.id,
            branchId: meta.branchId,
            categoryId: cleanCategory,
            notes: cleanNotes,
            deviceSeq: meta.deviceSeq,
            deviceTimeMs: meta.deviceTimeMs,
            businessDay: meta.businessDay,
            createdBy: meta.createdBy,
            lines: List<StockCountLineSnapshot>.unmodifiable(snapshots),
            diffLineCount: diffLineCount,
            totalDiffValuePiastres: totalDiffValue,
          );
        },
      );
      return committed.value;
    });
    await _committer.runAfterCommit();
    return committedCount;
  }

  // ---------------------------------------------------------------------------
  // 4. Stock Waste / Shrinkage (`stockWaste` -> negative `WASTE` movements)
  // ---------------------------------------------------------------------------

  /// Commits an immutable stock-waste document (`stockWaste`) via
  /// [DocumentCommitter], creating negative `WASTE` movements in one Drift
  /// transaction (`core-schema §5.1`, `09-inventory.md`).
  Future<CommittedStockWaste> commitStockWaste({
    required String branchId,
    required String deviceId,
    required String createdBy,
    required WasteReason reason,
    required List<StockWasteLineInput> lines,
    String? notes,
  }) async {
    _requireActorAndBranch(
      branchId: branchId,
      deviceId: deviceId,
      createdBy: createdBy,
    );
    if (lines.isEmpty) {
      throw const InventoryException(
        'أضف صنفاً واحداً على الأقل لتسجيل التالف أو الهالك.',
      );
    }

    final merged = <String, ({int qtyMilli, WasteReason reason})>{};
    for (final line in lines) {
      if (line.quantityMilli <= 0) {
        throw const InventoryException('كمية التالف يجب أن تكون أكبر من صفر.');
      }
      final prev = merged[line.productId];
      merged[line.productId] = (
        qtyMilli: (prev?.qtyMilli ?? 0) + line.quantityMilli,
        reason: line.reason ?? prev?.reason ?? reason,
      );
    }

    final productsById = await _loadActiveProducts(merged.keys.toList());
    final snapshots = <StockWasteLineSnapshot>[];
    final movements = <LocalMovementInput>[];
    var lineNo = 0;
    var totalCost = 0;

    for (final entry in merged.entries) {
      final product = productsById[entry.key];
      if (product == null) {
        throw const InventoryException(
          'أحد الأصناف المحددة غير موجود أو محذوف.',
        );
      }
      if (!product.trackStock) {
        continue;
      }
      lineNo++;
      final lineCost = roundMulDiv(
        product.costPrice,
        entry.value.qtyMilli,
        1000,
      );
      totalCost += lineCost;
      snapshots.add(
        StockWasteLineSnapshot(
          lineNo: lineNo,
          productId: product.id,
          productName: product.name,
          quantityMilli: entry.value.qtyMilli,
          unitCost: product.costPrice,
          lineCostPiastres: lineCost,
          reason: entry.value.reason,
        ),
      );
      movements.add(
        LocalMovementInput(
          productId: product.id,
          quantityMilli: -entry.value.qtyMilli,
          sourceType: StockMovementSourceType.waste.code,
          lineNo: lineNo,
        ),
      );
    }

    if (snapshots.isEmpty) {
      throw const InventoryException(
        'لا توجد أصناف خاضعة لتتبع المخزون في مستند التالف.',
      );
    }

    final cleanNotes = _cleanNotes(notes);
    final linesJsonList = [for (final s in snapshots) s.toJson()];
    final encodedLines = jsonEncode(linesJsonList);

    final committed = await _committer.commit<CommittedStockWaste>(
      docType: 'stock_waste',
      collection: 'stockWaste',
      branchId: branchId,
      deviceId: deviceId,
      createdBy: createdBy,
      movements: movements,
      buildPayload: (env) => <String, Object?>{
        'id': env.id,
        'branchId': env.branchId,
        'deviceId': env.deviceId,
        'deviceSeq': env.deviceSeq,
        'deviceTime': env.deviceTimeMs,
        'businessDay': env.businessDay,
        'createdBy': env.createdBy,
        'reason': reason.code,
        'notes': ?cleanNotes,
        'totalCostPiastres': totalCost,
        'lines': linesJsonList,
      },
      writeDocument: (meta) async {
        await _db
            .into(_db.stockWaste)
            .insert(
              StockWasteCompanion.insert(
                id: meta.id,
                branchId: meta.branchId,
                deviceId: meta.deviceId,
                deviceSeq: meta.deviceSeq,
                deviceTime: meta.deviceTimeMs,
                businessDay: meta.businessDay,
                createdBy: meta.createdBy,
                payloadHash: meta.payloadHash,
                reason: reason.code,
                notes: Value(cleanNotes),
                linesJson: encodedLines,
                totalCostPiastres: Value(totalCost),
              ),
            );
        return CommittedStockWaste(
          id: meta.id,
          branchId: meta.branchId,
          deviceSeq: meta.deviceSeq,
          deviceTimeMs: meta.deviceTimeMs,
          businessDay: meta.businessDay,
          createdBy: meta.createdBy,
          reason: reason,
          notes: cleanNotes,
          lines: List<StockWasteLineSnapshot>.unmodifiable(snapshots),
          totalCostPiastres: totalCost,
        );
      },
    );
    return committed.value;
  }

  // ---------------------------------------------------------------------------
  // 5. Read Streams for Committed Inventory Documents & Cached Alerts
  // ---------------------------------------------------------------------------

  /// Watches committed opening-balance documents for [branchId] (newest first).
  Stream<List<CommittedOpeningBalance>> watchOpeningBalances(String branchId) {
    return (_db.select(_db.openingBalances)
          ..where((t) => t.branchId.equals(branchId))
          ..orderBy([(t) => OrderingTerm.desc(t.deviceTime)]))
        .watch()
        .map((rows) => [for (final r in rows) _decodeOpeningBalance(r)]);
  }

  /// Watches committed stock-count documents for [branchId] (newest first).
  Stream<List<CommittedStockCount>> watchStockCounts(String branchId) {
    return (_db.select(_db.stockCounts)
          ..where((t) => t.branchId.equals(branchId))
          ..orderBy([(t) => OrderingTerm.desc(t.deviceTime)]))
        .watch()
        .map((rows) => [for (final r in rows) _decodeStockCount(r)]);
  }

  /// Watches committed stock-waste documents for [branchId] (newest first).
  Stream<List<CommittedStockWaste>> watchStockWaste(String branchId) {
    return (_db.select(_db.stockWaste)
          ..where((t) => t.branchId.equals(branchId))
          ..orderBy([(t) => OrderingTerm.desc(t.deviceTime)]))
        .watch()
        .map((rows) => [for (final r in rows) _decodeStockWaste(r)]);
  }

  /// Watches unresolved server-computed `stock_alerts` for [branchId] joined
  /// with local product names.
  Stream<List<StockAlertView>> watchOpenStockAlerts(String branchId) async* {
    yield await _readOpenStockAlerts(branchId);
    await for (final _ in _db.tableUpdates(
      TableUpdateQuery.onAllTables([_db.stockAlerts, _db.products]),
    )) {
      yield await _readOpenStockAlerts(branchId);
    }
  }

  Future<List<StockAlertView>> _readOpenStockAlerts(String branchId) async {
    final rows =
        await (_db.select(_db.stockAlerts)
              ..where(
                (t) => t.branchId.equals(branchId) & t.resolved.equals(false),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
            .get();
    if (rows.isEmpty) return const <StockAlertView>[];

    final productIds = rows.map((r) => r.productId).toSet().toList();
    final products = await (_db.select(
      _db.products,
    )..where((p) => p.id.isIn(productIds))).get();
    final nameById = <String, String>{for (final p in products) p.id: p.name};

    return [
      for (final r in rows)
        StockAlertView(
          id: r.id,
          branchId: r.branchId,
          productId: r.productId,
          productName: nameById[r.productId] ?? r.productId,
          type: r.type,
          flag: r.flag,
          quantityMilli: r.quantityMilli,
          resolved: r.resolved,
          updatedAtMs: r.updatedAt,
          triggeredByDocId: r.triggeredByDocId,
          resolvedAtMs: r.resolvedAt,
        ),
    ];
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  Future<Map<String, ProductRow>> _loadActiveProducts(List<String> ids) async {
    if (ids.isEmpty) return const <String, ProductRow>{};
    final rows = await (_db.select(
      _db.products,
    )..where((p) => p.id.isIn(ids) & p.deletedAt.isNull())).get();
    return <String, ProductRow>{for (final r in rows) r.id: r};
  }

  static void _requireActorAndBranch({
    required String branchId,
    required String deviceId,
    required String createdBy,
  }) {
    if (branchId.trim().isEmpty ||
        deviceId.trim().isEmpty ||
        createdBy.trim().isEmpty) {
      throw const InventoryException(
        'بيانات الفرع والجهاز والمستخدم مطلوبة لتسجيل حركة المخزون.',
      );
    }
  }

  static String? _cleanNotes(String? notes) {
    if (notes == null) return null;
    final t = notes.trim();
    return t.isEmpty ? null : t;
  }

  static StockCountDraft _decodeDraft(StockCountDraftRow row) {
    final decoded = jsonDecode(row.itemsJson) as List<dynamic>;
    final items = [
      for (final raw in decoded)
        StockCountDraftItem.fromJson(Map<String, Object?>.from(raw as Map)),
    ];
    return StockCountDraft(
      id: row.id,
      branchId: row.branchId,
      categoryId: row.categoryId,
      notes: row.notes,
      createdBy: row.createdBy,
      createdAtMs: row.createdAt,
      updatedAtMs: row.updatedAt,
      items: List<StockCountDraftItem>.unmodifiable(items),
    );
  }

  static CommittedOpeningBalance _decodeOpeningBalance(OpeningBalanceRow row) {
    final decoded = jsonDecode(row.linesJson) as List<dynamic>;
    return CommittedOpeningBalance(
      id: row.id,
      branchId: row.branchId,
      deviceSeq: row.deviceSeq,
      deviceTimeMs: row.deviceTime,
      businessDay: row.businessDay,
      createdBy: row.createdBy,
      notes: row.notes,
      lines: List<OpeningBalanceLineSnapshot>.unmodifiable([
        for (final raw in decoded)
          OpeningBalanceLineSnapshot.fromJson(
            Map<String, Object?>.from(raw as Map),
          ),
      ]),
    );
  }

  static CommittedStockCount _decodeStockCount(StockCountRow row) {
    final decoded = jsonDecode(row.linesJson) as List<dynamic>;
    return CommittedStockCount(
      id: row.id,
      branchId: row.branchId,
      categoryId: row.categoryId,
      notes: row.notes,
      deviceSeq: row.deviceSeq,
      deviceTimeMs: row.deviceTime,
      businessDay: row.businessDay,
      createdBy: row.createdBy,
      diffLineCount: row.diffLineCount,
      totalDiffValuePiastres: row.totalDiffValuePiastres,
      lines: List<StockCountLineSnapshot>.unmodifiable([
        for (final raw in decoded)
          StockCountLineSnapshot.fromJson(
            Map<String, Object?>.from(raw as Map),
          ),
      ]),
    );
  }

  static CommittedStockWaste _decodeStockWaste(StockWasteRow row) {
    final decoded = jsonDecode(row.linesJson) as List<dynamic>;
    return CommittedStockWaste(
      id: row.id,
      branchId: row.branchId,
      deviceSeq: row.deviceSeq,
      deviceTimeMs: row.deviceTime,
      businessDay: row.businessDay,
      createdBy: row.createdBy,
      reason: WasteReason.fromCode(row.reason),
      notes: row.notes,
      totalCostPiastres: row.totalCostPiastres,
      lines: List<StockWasteLineSnapshot>.unmodifiable([
        for (final raw in decoded)
          StockWasteLineSnapshot.fromJson(
            Map<String, Object?>.from(raw as Map),
          ),
      ]),
    );
  }
}
