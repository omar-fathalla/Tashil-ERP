import 'package:drift/drift.dart';

import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/errors.dart';
import 'package:tashil_erp/features/inventory/data/stock_ledger.dart';

/// Manual stock corrections (stock-take). Records an ADJUST movement for the
/// difference instead of overwriting the balance.
class InventoryService {
  new(this._db, DateTime Function() now) : _ledger = StockLedger(_db, now);
  final AppDatabase _db;
  final StockLedger _ledger;

  /// Sets the stock to [countedQuantity]. Returns null if nothing changed.
  Future<StockMovement?> adjustStock(
    int productId,
    double countedQuantity, {
    required String note,
  }) {
    if (countedQuantity < 0) {
      throw InvalidOperationException('الكمية لا يمكن أن تكون بالسالب');
    }
    return _db.transaction(() {
      return (_db.select(
        _db.products,
      )..where((x) => x.id.equals(productId))).getSingleOrNull().then((p) {
        if (p == null) throw InvalidOperationException('المنتج غير موجود');
        final delta = countedQuantity - p.currentStock;
        if (delta.abs() < 1e-9) return null;
        return _ledger.apply(
          product: p,
          delta: delta,
          type: MovementType.adjust,
          referenceType: ReferenceType.adjust,
          unitCost: p.costPrice,
          note: note,
        );
      });
    });
  }

  Future<List<StockMovement>> movementsOf(int productId) {
    return (_db.select(_db.stockMovements)
          ..where((m) => m.productId.equals(productId))
          ..orderBy([(m) => OrderingTerm.asc(m.id)]))
        .get();
  }
}
