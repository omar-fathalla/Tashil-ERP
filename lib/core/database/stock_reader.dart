import 'package:drift/drift.dart';
import 'package:tashil_erp/core/database/app_database.dart';

/// Computes authoritative device-side available stock per `core-schema §5.4`:
///
/// ```text
/// available(branch, product) = snapshot.quantity_milli
///     + SUM(local_stock_movements.quantity_milli
///           WHERE branch_id = branch
///             AND product_id = product
///             AND device_seq > snapshot.applied_seq
///             AND NOT EXISTS (
///               SELECT 1 FROM sync_outbox o
///               WHERE o.seq = device_seq
///                 AND o.status IN ('failed', 'poison')
///             ))
/// ```
///
/// Permanently rejected outbox documents (`failed` / `poison`) never reach
/// Firestore or the server stock projector, so their immutable local movements
/// are excluded from available stock to prevent double-subtraction on retry.
///
/// All values are signed integer thousandths of the product's base unit
/// (`*Milli`). Never reads a mutable `currentStock` column.
class StockReader {
  const new(this._db);

  static const List<String> _rejectedOutboxStatuses = <String>[
    'failed',
    'poison',
  ];

  final AppDatabase _db;

  /// Returns available stock in `*Milli` for [productId] at [branchId].
  Future<int> available({
    required String branchId,
    required String productId,
  }) async {
    final snap =
        await (_db.select(_db.stockSnapshot)..where(
              (t) =>
                  t.branchId.equals(branchId) & t.productId.equals(productId),
            ))
            .getSingleOrNull();

    final baseQty = snap?.quantityMilli ?? 0;
    final appliedSeq = snap?.appliedSeq ?? 0;

    final localRow = await _db
        .customSelect(
          '''
          SELECT COALESCE(SUM(m.quantity_milli), 0) AS unsynced_delta
          FROM local_stock_movements m
          WHERE m.branch_id = ?
            AND m.product_id = ?
            AND m.device_seq > ?
            AND NOT EXISTS (
              SELECT 1 FROM sync_outbox o
              WHERE o.seq = m.device_seq
                AND o.status IN ('failed', 'poison')
            )
          ''',
          variables: [
            Variable<String>(branchId),
            Variable<String>(productId),
            Variable<int>(appliedSeq),
          ],
          readsFrom: {_db.localStockMovements, _db.syncOutbox},
        )
        .getSingle();

    final unsyncedDelta = localRow.read<int>('unsynced_delta');
    return baseQty + unsyncedDelta;
  }

  /// Batch-reads available stock (`*Milli`) for [productIds] at [branchId]
  /// without N+1 queries. Missing products map to `0`.
  Future<Map<String, int>> availableMany({
    required String branchId,
    required Iterable<String> productIds,
  }) async {
    final ids = productIds.toSet().toList();
    if (ids.isEmpty) return const <String, int>{};

    final snapshots = await (_db.select(
      _db.stockSnapshot,
    )..where((t) => t.branchId.equals(branchId) & t.productId.isIn(ids))).get();
    final snapByProduct = <String, StockSnapshotRow>{
      for (final s in snapshots) s.productId: s,
    };

    final movementRows =
        await (_db.select(_db.localStockMovements).join(
              <Join<HasResultSet, Object?>>[
                leftOuterJoin(
                  _db.syncOutbox,
                  _db.syncOutbox.seq.equalsExp(
                    _db.localStockMovements.deviceSeq,
                  ),
                ),
              ],
            )..where(
              _db.localStockMovements.branchId.equals(branchId) &
                  _db.localStockMovements.productId.isIn(ids) &
                  (_db.syncOutbox.status.isNull() |
                      _db.syncOutbox.status.isNotIn(_rejectedOutboxStatuses)),
            ))
            .get();

    final totals = <String, int>{
      for (final id in ids) id: snapByProduct[id]?.quantityMilli ?? 0,
    };
    for (final row in movementRows) {
      final m = row.readTable(_db.localStockMovements);
      final appliedSeq = snapByProduct[m.productId]?.appliedSeq ?? 0;
      if (m.deviceSeq > appliedSeq) {
        totals[m.productId] = (totals[m.productId] ?? 0) + m.quantityMilli;
      }
    }
    return Map<String, int>.unmodifiable(totals);
  }

  /// Reactively watches available stock (`*Milli`) for [productId] at
  /// [branchId], emitting whenever `stock_snapshot`, `local_stock_movements`,
  /// or `sync_outbox` changes.
  Stream<int> watchAvailable({
    required String branchId,
    required String productId,
  }) {
    return _db
        .customSelect(
          '''
          SELECT
            COALESCE(
              (SELECT quantity_milli FROM stock_snapshot
               WHERE branch_id = ? AND product_id = ?),
              0
            )
            +
            COALESCE(
              (SELECT SUM(m.quantity_milli) FROM local_stock_movements m
               WHERE m.branch_id = ? AND m.product_id = ?
                 AND m.device_seq > COALESCE(
                   (SELECT applied_seq FROM stock_snapshot
                    WHERE branch_id = ? AND product_id = ?),
                   0
                 )
                 AND NOT EXISTS (
                   SELECT 1 FROM sync_outbox o
                   WHERE o.seq = m.device_seq
                     AND o.status IN ('failed', 'poison')
                 )),
              0
            ) AS available_milli
          ''',
          variables: [
            Variable<String>(branchId),
            Variable<String>(productId),
            Variable<String>(branchId),
            Variable<String>(productId),
            Variable<String>(branchId),
            Variable<String>(productId),
          ],
          readsFrom: {
            _db.stockSnapshot,
            _db.localStockMovements,
            _db.syncOutbox,
          },
        )
        .watchSingle()
        .map((row) => row.read<int>('available_milli'));
  }

  /// Reactively watches available stock (`*Milli`) for all products that have
  /// either a `stock_snapshot` row or a `local_stock_movements` row at
  /// [branchId].
  Stream<Map<String, int>> watchBranchStock({required String branchId}) {
    return _db
        .customSelect(
          '''
          WITH branch_products AS (
            SELECT product_id FROM stock_snapshot WHERE branch_id = ?
            UNION
            SELECT product_id FROM local_stock_movements WHERE branch_id = ?
          )
          SELECT
            bp.product_id AS product_id,
            COALESCE(s.quantity_milli, 0) + COALESCE(
              (SELECT SUM(m.quantity_milli)
               FROM local_stock_movements m
               WHERE m.branch_id = ?
                 AND m.product_id = bp.product_id
                 AND m.device_seq > COALESCE(s.applied_seq, 0)
                 AND NOT EXISTS (
                   SELECT 1 FROM sync_outbox o
                   WHERE o.seq = m.device_seq
                     AND o.status IN ('failed', 'poison')
                 )),
              0
            ) AS available_milli
          FROM branch_products bp
          LEFT JOIN stock_snapshot s
            ON s.branch_id = ? AND s.product_id = bp.product_id
          ''',
          variables: [
            Variable<String>(branchId),
            Variable<String>(branchId),
            Variable<String>(branchId),
            Variable<String>(branchId),
          ],
          readsFrom: {
            _db.stockSnapshot,
            _db.localStockMovements,
            _db.syncOutbox,
          },
        )
        .watch()
        .map(
          (rows) => Map<String, int>.unmodifiable(<String, int>{
            for (final r in rows)
              r.read<String>('product_id'): r.read<int>('available_milli'),
          }),
        );
  }
}
