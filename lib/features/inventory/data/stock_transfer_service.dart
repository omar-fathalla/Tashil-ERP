import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/document_committer.dart';
import 'package:tashil_erp/core/money/money_math.dart';
import 'package:tashil_erp/features/inventory/domain/inventory_models.dart';
import 'package:tashil_erp/features/inventory/domain/stock_transfer_models.dart';

/// Offline-first inter-branch stock transfer service (`core-schema §1.7`,
/// `§5.1`, `tashil-erp.dbml`, `TAS2-41`).
///
/// Architectural guarantees:
/// - **Two immutable documents:** sending commits `stockTransfers/{id}` +
///   negative `TRANSFER_OUT` movements in `fromBranchId`; receiving commits
///   `transferReceipts/{id}` + positive `TRANSFER_IN` movements in `toBranchId`.
///   Neither document is ever mutated after commit.
/// - **Atomic Drift transactions:** every send and receive flows strictly
///   through [DocumentCommitter.commit] (document + `local_stock_movements` +
///   `sync_outbox` in ONE Drift transaction).
/// - **Short-receipt transparency:** receiving less than sent (`0 <= recv <=
///   sent`) records `discrepancyMilli = sent - recv` on the receipt document
///   and only adds the actually received quantity to destination stock.
class StockTransferService {
  new(this._db, {DocumentCommitter? committer, DateTime Function()? now})
    : _committer = committer ?? DocumentCommitter(_db, now: now),
      _now = now ?? DateTime.now;

  final AppDatabase _db;
  final DocumentCommitter _committer;
  final DateTime Function() _now;

  /// Lists all active, non-deleted company branches in local Drift.
  Future<List<BranchOption>> listActiveBranches() async {
    final rows =
        await (_db.select(_db.branches)
              ..where((b) => b.deletedAt.isNull() & b.isActive.equals(true))
              ..orderBy([(b) => OrderingTerm.asc(b.name)]))
            .get();
    return List<BranchOption>.unmodifiable(
      rows.map(
        (b) => BranchOption(id: b.id, name: b.name, code: b.code, kind: b.kind),
      ),
    );
  }

  /// Reactively watches active, non-deleted company branches in local Drift.
  Stream<List<BranchOption>> watchActiveBranches() {
    return (_db.select(_db.branches)
          ..where((b) => b.deletedAt.isNull() & b.isActive.equals(true))
          ..orderBy([(b) => OrderingTerm.asc(b.name)]))
        .watch()
        .map(
          (rows) => List<BranchOption>.unmodifiable(
            rows.map(
              (b) => BranchOption(
                id: b.id,
                name: b.name,
                code: b.code,
                kind: b.kind,
              ),
            ),
          ),
        );
  }

  /// Lists active destination branches excluding [currentBranchId].
  Future<List<BranchOption>> listTransferDestinations(
    String currentBranchId,
  ) async {
    final all = await listActiveBranches();
    return List<BranchOption>.unmodifiable(
      all.where((b) => b.id != currentBranchId),
    );
  }

  /// Sends an outbound inter-branch transfer from [fromBranchId] to
  /// [toBranchId], emitting negative `TRANSFER_OUT` movements in [fromBranchId]
  /// and enqueueing `stockTransfers/{id}` in `sync_outbox` atomically.
  Future<CommittedStockTransfer> sendTransfer({
    required String fromBranchId,
    required String toBranchId,
    required String deviceId,
    required String createdBy,
    required List<StockTransferLineInput> lines,
    String invoicePrefix = 'TR',
    String? notes,
  }) async {
    if (fromBranchId.trim().isEmpty || toBranchId.trim().isEmpty) {
      throw const StockTransferException('اختر الفرع المرسل والفرع المستلم.');
    }
    if (fromBranchId == toBranchId) {
      throw const StockTransferException(
        'لا يمكن التحويل إلى نفس الفرع الحالي.',
      );
    }
    if (deviceId.trim().isEmpty || createdBy.trim().isEmpty) {
      throw const StockTransferException('بيانات الجهاز أو الموظف غير مكتملة.');
    }
    if (lines.isEmpty) {
      throw const StockTransferException('أضف صنفاً واحداً على الأقل للتحويل.');
    }

    final destBranch =
        await (_db.select(_db.branches)..where(
              (b) =>
                  b.id.equals(toBranchId) &
                  b.deletedAt.isNull() &
                  b.isActive.equals(true),
            ))
            .getSingleOrNull();
    if (destBranch == null) {
      throw const StockTransferException('الفرع المستلم غير موجود أو غير نشط.');
    }

    final mergedQtyByProduct = <String, int>{};
    for (final line in lines) {
      if (line.quantityMilli <= 0) {
        throw const StockTransferException(
          'كمية التحويل يجب أن تكون أكبر من صفر.',
        );
      }
      mergedQtyByProduct[line.productId] =
          (mergedQtyByProduct[line.productId] ?? 0) + line.quantityMilli;
    }

    final productRows =
        await (_db.select(_db.products)..where(
              (p) =>
                  p.id.isIn(mergedQtyByProduct.keys.toList()) &
                  p.deletedAt.isNull(),
            ))
            .get();
    final productsById = <String, ProductRow>{
      for (final p in productRows) p.id: p,
    };

    final snapshots = <StockTransferLineSnapshot>[];
    final movements = <LocalMovementInput>[];
    var lineNo = 0;
    var totalSentMilli = 0;
    var totalCostPiastres = 0;

    for (final entry in mergedQtyByProduct.entries) {
      final product = productsById[entry.key];
      if (product == null) {
        throw const StockTransferException(
          'أحد الأصناف المحددة غير موجود أو محذوف.',
        );
      }
      if (!product.trackStock) {
        throw StockTransferException(
          'لا يمكن تحويل الصنف «${product.name}» لأنه غير متتبع بالمخزون.',
        );
      }
      lineNo++;
      final qtyMilli = entry.value;
      final unitCost = product.costPrice;
      totalSentMilli += qtyMilli;
      totalCostPiastres += roundMulDiv(qtyMilli, unitCost, 1000);

      snapshots.add(
        StockTransferLineSnapshot(
          lineNo: lineNo,
          productId: product.id,
          productName: product.name,
          quantityMilli: qtyMilli,
          unitCost: unitCost,
        ),
      );
      movements.add(
        LocalMovementInput(
          productId: product.id,
          quantityMilli: -qtyMilli,
          sourceType: StockMovementSourceType.transferOut.code,
          lineNo: lineNo,
        ),
      );
    }

    if (snapshots.isEmpty) {
      throw const StockTransferException('لا توجد أصناف مخزنية صالحة للتحويل.');
    }

    final cleanNotes = notes?.trim();
    final effectiveNotes = (cleanNotes == null || cleanNotes.isEmpty)
        ? null
        : cleanNotes;
    final rawPrefix = invoicePrefix.trim().toUpperCase();
    final linesPayload = snapshots.map((l) => l.toJson()).toList();
    final linesJson = jsonEncode(linesPayload);
    late String transferNo;

    final committed = await _committer.commit<CommittedStockTransfer>(
      docType: 'stock_transfer',
      collection: 'stockTransfers',
      branchId: fromBranchId,
      deviceId: deviceId,
      createdBy: createdBy,
      movements: movements,
      buildPayload: (env) {
        final seqStr = env.deviceSeq.toString().padLeft(6, '0');
        transferNo = rawPrefix.isEmpty || rawPrefix == 'TR'
            ? 'TR-$seqStr'
            : 'TR-$rawPrefix-$seqStr';
        return <String, Object?>{
          'id': env.id,
          'transferNo': transferNo,
          'branchId': fromBranchId,
          'fromBranchId': fromBranchId,
          'toBranchId': toBranchId,
          'deviceId': env.deviceId,
          'deviceSeq': env.deviceSeq,
          'deviceTime': env.deviceTimeMs,
          'businessDay': env.businessDay,
          'createdBy': env.createdBy,
          'notes': ?effectiveNotes,
          'lines': linesPayload,
          'lineCount': snapshots.length,
          'totalSentMilli': totalSentMilli,
          'totalCostPiastres': totalCostPiastres,
        };
      },
      writeDocument: (meta) async {
        await _db
            .into(_db.stockTransfers)
            .insert(
              StockTransfersCompanion.insert(
                id: meta.id,
                branchId: fromBranchId,
                deviceId: meta.deviceId,
                deviceSeq: meta.deviceSeq,
                deviceTime: meta.deviceTimeMs,
                businessDay: meta.businessDay,
                createdBy: meta.createdBy,
                payloadHash: meta.payloadHash,
                transferNo: transferNo,
                fromBranchId: fromBranchId,
                toBranchId: toBranchId,
                notes: Value(effectiveNotes),
                linesJson: linesJson,
                lineCount: snapshots.length,
                totalSentMilli: totalSentMilli,
                totalCostPiastres: Value(totalCostPiastres),
              ),
            );
        return CommittedStockTransfer(
          transferId: meta.id,
          transferNo: transferNo,
          fromBranchId: fromBranchId,
          toBranchId: toBranchId,
          deviceSeq: meta.deviceSeq,
          payloadHash: meta.payloadHash,
          businessDay: meta.businessDay,
          lines: List<StockTransferLineSnapshot>.unmodifiable(snapshots),
          totalSentMilli: totalSentMilli,
          totalCostPiastres: totalCostPiastres,
        );
      },
    );

    return committed.value;
  }

  /// Confirms receipt of an incoming transfer at [receivingBranchId], emitting
  /// positive `TRANSFER_IN` movements for actually received quantities and
  /// enqueueing `transferReceipts/{id}` in `sync_outbox` atomically.
  ///
  /// [receivedByProductId] maps `productId -> receivedQuantityMilli`
  /// (`0 <= received <= sent`). If omitted for a product, defaults to the full
  /// sent quantity.
  Future<CommittedTransferReceipt> receiveTransfer({
    required String transferId,
    required String receivingBranchId,
    required String deviceId,
    required String createdBy,
    Map<String, int>? receivedByProductId,
    String? notes,
  }) async {
    if (transferId.trim().isEmpty || receivingBranchId.trim().isEmpty) {
      throw const StockTransferException('بيانات التحويل غير مكتملة.');
    }
    if (deviceId.trim().isEmpty || createdBy.trim().isEmpty) {
      throw const StockTransferException('بيانات الجهاز أو الموظف غير مكتملة.');
    }

    final transfer = await (_db.select(
      _db.stockTransfers,
    )..where((t) => t.id.equals(transferId))).getSingleOrNull();
    if (transfer == null) {
      throw const StockTransferException('مستند التحويل غير موجود.');
    }
    if (transfer.toBranchId != receivingBranchId) {
      throw const StockTransferException('هذا التحويل غير موجه للفرع الحالي.');
    }

    final existingReceipts =
        await (_db.select(_db.transferReceipts)
              ..where((r) => r.transferId.equals(transferId))
              ..limit(1))
            .get();
    if (existingReceipts.isNotEmpty) {
      throw const StockTransferException('تم استلام هذا التحويل مسبقاً.');
    }

    final sourceLines = StockTransferLineSnapshot.decodeList(
      transfer.linesJson,
    );
    if (sourceLines.isEmpty) {
      throw const StockTransferException('مستند التحويل لا يحتوي على أصناف.');
    }

    final receiptLines = <TransferReceiptLineSnapshot>[];
    final movements = <LocalMovementInput>[];
    var totalSentMilli = 0;
    var totalReceivedMilli = 0;
    var totalDiscrepancyMilli = 0;

    for (final line in sourceLines) {
      final receivedMilli =
          receivedByProductId?[line.productId] ?? line.quantityMilli;
      if (receivedMilli < 0) {
        throw const StockTransferException(
          'الكمية المستلمة لا يمكن أن تكون سالبة.',
        );
      }
      if (receivedMilli > line.quantityMilli) {
        throw const StockTransferException(
          'الكمية المستلمة لا يمكن أن تتجاوز الكمية المرسلة.',
        );
      }
      final discrepancyMilli = line.quantityMilli - receivedMilli;
      totalSentMilli += line.quantityMilli;
      totalReceivedMilli += receivedMilli;
      totalDiscrepancyMilli += discrepancyMilli;

      receiptLines.add(
        TransferReceiptLineSnapshot(
          lineNo: line.lineNo,
          productId: line.productId,
          productName: line.productName,
          sentQuantityMilli: line.quantityMilli,
          quantityMilli: receivedMilli,
          discrepancyMilli: discrepancyMilli,
          unitCost: line.unitCost,
        ),
      );
      if (receivedMilli > 0) {
        movements.add(
          LocalMovementInput(
            productId: line.productId,
            quantityMilli: receivedMilli,
            sourceType: StockMovementSourceType.transferIn.code,
            lineNo: line.lineNo,
          ),
        );
      }
    }

    final cleanNotes = notes?.trim();
    final effectiveNotes = (cleanNotes == null || cleanNotes.isEmpty)
        ? null
        : cleanNotes;
    final linesPayload = receiptLines.map((l) => l.toJson()).toList();
    final linesJson = jsonEncode(linesPayload);

    try {
      final committed = await _committer.commit<CommittedTransferReceipt>(
        docType: 'transfer_receipt',
        collection: 'transferReceipts',
        branchId: receivingBranchId,
        deviceId: deviceId,
        createdBy: createdBy,
        movements: movements,
        buildPayload: (env) => <String, Object?>{
          'id': env.id,
          'transferId': transferId,
          'branchId': receivingBranchId,
          'fromBranchId': transfer.fromBranchId,
          'toBranchId': transfer.toBranchId,
          'deviceId': env.deviceId,
          'deviceSeq': env.deviceSeq,
          'deviceTime': env.deviceTimeMs,
          'businessDay': env.businessDay,
          'createdBy': env.createdBy,
          'notes': ?effectiveNotes,
          'lines': linesPayload,
          'lineCount': receiptLines.length,
          'totalSentMilli': totalSentMilli,
          'totalReceivedMilli': totalReceivedMilli,
          'totalDiscrepancyMilli': totalDiscrepancyMilli,
        },
        writeDocument: (meta) async {
          // Enforce single-receipt invariant atomically inside the Drift
          // transaction so concurrent taps or races roll back outbox +
          // TRANSFER_IN movements cleanly (backed by UNIQUE INDEX
          // `idx_transfer_receipts_transfer`).
          final alreadyReceived =
              await (_db.select(_db.transferReceipts)
                    ..where((r) => r.transferId.equals(transferId))
                    ..limit(1))
                  .get();
          if (alreadyReceived.isNotEmpty) {
            throw const StockTransferException('تم استلام هذا التحويل مسبقاً.');
          }
          await _db
              .into(_db.transferReceipts)
              .insert(
                TransferReceiptsCompanion.insert(
                  id: meta.id,
                  branchId: receivingBranchId,
                  deviceId: meta.deviceId,
                  deviceSeq: meta.deviceSeq,
                  deviceTime: meta.deviceTimeMs,
                  businessDay: meta.businessDay,
                  createdBy: meta.createdBy,
                  payloadHash: meta.payloadHash,
                  transferId: transferId,
                  fromBranchId: transfer.fromBranchId,
                  toBranchId: transfer.toBranchId,
                  notes: Value(effectiveNotes),
                  linesJson: linesJson,
                  lineCount: receiptLines.length,
                  totalSentMilli: totalSentMilli,
                  totalReceivedMilli: totalReceivedMilli,
                  totalDiscrepancyMilli: Value(totalDiscrepancyMilli),
                ),
              );
          return CommittedTransferReceipt(
            receiptId: meta.id,
            transferId: transferId,
            fromBranchId: transfer.fromBranchId,
            toBranchId: transfer.toBranchId,
            deviceSeq: meta.deviceSeq,
            payloadHash: meta.payloadHash,
            businessDay: meta.businessDay,
            lines: List<TransferReceiptLineSnapshot>.unmodifiable(receiptLines),
            totalSentMilli: totalSentMilli,
            totalReceivedMilli: totalReceivedMilli,
            totalDiscrepancyMilli: totalDiscrepancyMilli,
          );
        },
      );

      return committed.value;
    } on StockTransferException {
      rethrow;
    } on Object catch (error) {
      if (error.toString().toUpperCase().contains('UNIQUE')) {
        throw const StockTransferException('تم استلام هذا التحويل مسبقاً.');
      }
      rethrow;
    }
  }

  /// Lists all incoming and outgoing transfers involving [branchId], newest
  /// first, enriched with receipt status and branch names.
  Future<List<StockTransferView>> listTransfersForBranch(
    String branchId,
  ) async {
    if (branchId.trim().isEmpty) return const <StockTransferView>[];

    final transfers =
        await (_db.select(_db.stockTransfers)
              ..where(
                (t) =>
                    t.fromBranchId.equals(branchId) |
                    t.toBranchId.equals(branchId),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.deviceTime)]))
            .get();
    if (transfers.isEmpty) return const <StockTransferView>[];

    final transferIds = transfers.map((t) => t.id).toList(growable: false);
    final receipts = await (_db.select(
      _db.transferReceipts,
    )..where((r) => r.transferId.isIn(transferIds))).get();
    final receiptByTransferId = <String, TransferReceiptRow>{
      for (final r in receipts) r.transferId: r,
    };

    final branches = await _db.select(_db.branches).get();
    final branchNames = <String, String>{
      for (final b in branches) b.id: b.name,
    };

    final failedOutboxRows =
        await (_db.select(_db.syncOutbox)..where(
              (o) =>
                  o.collection.isIn(const <String>[
                    'stockTransfers',
                    'transferReceipts',
                  ]) &
                  o.status.isIn(const <String>['poison', 'failed']),
            ))
            .get();
    final outboxErrorByDocId = <String, String>{
      for (final o in failedOutboxRows)
        if (o.lastError != null && o.lastError!.isNotEmpty)
          o.docId: o.lastError!,
    };

    return List<StockTransferView>.unmodifiable(
      transfers.map((t) {
        final r = receiptByTransferId[t.id];
        return StockTransferView(
          id: t.id,
          transferNo: t.transferNo,
          fromBranchId: t.fromBranchId,
          fromBranchName: branchNames[t.fromBranchId] ?? t.fromBranchId,
          toBranchId: t.toBranchId,
          toBranchName: branchNames[t.toBranchId] ?? t.toBranchId,
          deviceTimeMs: t.deviceTime,
          businessDay: t.businessDay,
          createdBy: t.createdBy,
          notes: t.notes,
          lines: StockTransferLineSnapshot.decodeList(t.linesJson),
          totalSentMilli: t.totalSentMilli,
          totalCostPiastres: t.totalCostPiastres,
          syncStatus: t.syncStatus,
          receiptId: r?.id,
          receivedAtMs: r?.deviceTime,
          receivedBy: r?.createdBy,
          receiptNotes: r?.notes,
          receiptLines: r == null
              ? const <TransferReceiptLineSnapshot>[]
              : TransferReceiptLineSnapshot.decodeList(r.linesJson),
          totalReceivedMilli: r?.totalReceivedMilli,
          totalDiscrepancyMilli: r?.totalDiscrepancyMilli,
          receiptSyncStatus: r?.syncStatus,
          receiptSyncError: r == null
              ? outboxErrorByDocId[t.id]
              : (outboxErrorByDocId[r.id] ?? outboxErrorByDocId[t.id]),
        );
      }),
    );
  }

  /// Reactively watches all incoming and outgoing transfers involving
  /// [branchId].
  Stream<List<StockTransferView>> watchTransfersForBranch(String branchId) {
    return _db
        .customSelect(
          'SELECT COUNT(*) AS c FROM stock_transfers',
          readsFrom: <TableInfo<Table, Object?>>{
            _db.stockTransfers,
            _db.transferReceipts,
            _db.branches,
            _db.syncOutbox,
          },
        )
        .watch()
        .asyncMap((_) => listTransfersForBranch(branchId));
  }

  /// Lists server-rejected (`poison` / `failed`) outbox entries for stock
  /// transfers or transfer receipts so duplicate-receipt rejections are
  /// surfaced clearly to the operator (`TAS2-41`).
  Future<List<TransferSyncFailure>> listTransferSyncFailures() async {
    final rows =
        await (_db.select(_db.syncOutbox)
              ..where(
                (o) =>
                    o.collection.isIn(const <String>[
                      'stockTransfers',
                      'transferReceipts',
                    ]) &
                    o.status.isIn(const <String>['poison', 'failed']),
              )
              ..orderBy([(o) => OrderingTerm.desc(o.createdAt)]))
            .get();
    return List<TransferSyncFailure>.unmodifiable(
      rows.map(
        (o) => TransferSyncFailure(
          outboxSeq: o.seq,
          collection: o.collection,
          docId: o.docId,
          status: o.status,
          reason: o.lastError ?? o.status,
          createdAtMs: o.createdAt,
        ),
      ),
    );
  }

  /// Reactively watches server-rejected transfer/receipt outbox failures.
  Stream<List<TransferSyncFailure>> watchTransferSyncFailures() {
    return (_db.select(_db.syncOutbox)
          ..where(
            (o) =>
                o.collection.isIn(const <String>[
                  'stockTransfers',
                  'transferReceipts',
                ]) &
                o.status.isIn(const <String>['poison', 'failed']),
          )
          ..orderBy([(o) => OrderingTerm.desc(o.createdAt)]))
        .watch()
        .map(
          (rows) => List<TransferSyncFailure>.unmodifiable(
            rows.map(
              (o) => TransferSyncFailure(
                outboxSeq: o.seq,
                collection: o.collection,
                docId: o.docId,
                status: o.status,
                reason: o.lastError ?? o.status,
                createdAtMs: o.createdAt,
              ),
            ),
          ),
        );
  }

  /// Returns the set of branch IDs that have locally synced report data on
  /// this device (stock projections/movements, sales, returns, or expenses)
  /// plus the device's active [activeBranchId] (`TAS2-41`).
  Future<Set<String>> listLocallySyncedBranchIds({
    String? activeBranchId,
  }) async {
    final rows = await _db.customSelect('''
      SELECT DISTINCT branch_id FROM stock_snapshot
      UNION
      SELECT DISTINCT branch_id FROM local_stock_movements
      UNION
      SELECT DISTINCT branch_id FROM sales
      UNION
      SELECT DISTINCT branch_id FROM sale_returns
      UNION
      SELECT DISTINCT branch_id FROM expenses
      ''').get();
    final ids = <String>{
      if (activeBranchId != null && activeBranchId.trim().isNotEmpty)
        activeBranchId.trim(),
      for (final r in rows)
        if ((r.readNullable<String>('branch_id') ?? '').isNotEmpty)
          r.read<String>('branch_id'),
    };
    return Set<String>.unmodifiable(ids);
  }

  /// Reactively watches branch IDs that have locally synced report data on
  /// this device (`TAS2-41`).
  Stream<Set<String>> watchLocallySyncedBranchIds({String? activeBranchId}) {
    return _db
        .customSelect(
          '''
          SELECT DISTINCT branch_id FROM stock_snapshot
          UNION
          SELECT DISTINCT branch_id FROM local_stock_movements
          UNION
          SELECT DISTINCT branch_id FROM sales
          UNION
          SELECT DISTINCT branch_id FROM sale_returns
          UNION
          SELECT DISTINCT branch_id FROM expenses
          ''',
          readsFrom: <TableInfo<Table, Object?>>{
            _db.stockSnapshot,
            _db.localStockMovements,
            _db.sales,
            _db.saleReturns,
            _db.expenses,
          },
        )
        .watch()
        .map((rows) {
          final ids = <String>{
            if (activeBranchId != null && activeBranchId.trim().isNotEmpty)
              activeBranchId.trim(),
            for (final r in rows)
              if ((r.readNullable<String>('branch_id') ?? '').isNotEmpty)
                r.read<String>('branch_id'),
          };
          return Set<String>.unmodifiable(ids);
        });
  }

  /// Current UTC timestamp from the injected clock (exposed for deterministic
  /// tests).
  DateTime currentTime() => _now();
}
