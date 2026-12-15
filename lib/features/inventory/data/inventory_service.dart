import 'package:drift/drift.dart';

import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/errors.dart';
import 'package:tashil_erp/features/inventory/data/stock_ledger.dart';

/// Manual stock corrections (stock-take). Records an ADJUST movement for the
/// difference instead of overwriting the balance.
class InventoryService {
  new(this._db, DateTime Function() now, {this.currentMemberId})
    : _ledger = StockLedger(_db, now);
  final AppDatabase _db;
  final StockLedger _ledger;
  final String? Function()? currentMemberId;

  /// Sets the stock to [countedQuantity]. Returns null if nothing changed.
  Future<StockMovement?> adjustStock(
    int productId,
    double countedQuantity, {
    required String note,
    String? createdByMemberId,
  }) {
    if (countedQuantity < 0) {
      throw InvalidOperationException('الكمية لا يمكن أن تكون بالسالب');
    }
    final actorMemberId = createdByMemberId ?? currentMemberId?.call();
    if (actorMemberId == null || actorMemberId.trim().isEmpty) {
      throw InvalidOperationException('سجّل دخول بالـ PIN أولاً');
    }
    return _db.transaction(() async {
      final p = await (_db.select(
        _db.products,
      )..where((x) => x.id.equals(productId))).getSingleOrNull();
      if (p == null) throw InvalidOperationException('المنتج غير موجود');
      final delta = countedQuantity - p.currentStock;
      if (delta.abs() < 1e-9) return null;
      return await _ledger.apply(
        product: p,
        delta: delta,
        type: MovementType.adjust,
        referenceType: ReferenceType.adjust,
        unitCost: p.costPrice,
        note: note,
        createdByMemberId: actorMemberId,
      );
    });
  }

  Future<List<StockMovement>> movementsOf(int productId) {
    return (_db.select(_db.stockMovements)
          ..where((m) => m.productId.equals(productId))
          ..orderBy([(m) => OrderingTerm.asc(m.id)]))
        .get();
  }
}
