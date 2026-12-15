import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/database/database_provider.dart';

export 'auth/member_session_provider.dart';
export 'auth/roles_permissions_provider.dart';
export 'config/remote_config_provider.dart';
export 'database/database_provider.dart';
export 'telemetry/telemetry_provider.dart';

/// Read-only summary of a product at or below its `minStockMilli` threshold
/// (`core-schema §3.3`, `§5.4`).
class LowStockItem {
  const new({
    required this.productId,
    required this.name,
    required this.minStockMilli,
    required this.availableMilli,
    required this.unitName,
  });

  final String productId;
  final String name;
  final int minStockMilli;
  final int availableMilli;
  final String unitName;
}

/// Streams active tracked products whose branch snapshot stock is at or below
/// `min_stock_milli`.
///
/// Scoped to the active device's `branchId` when activated so multi-branch
/// rows in `stock_snapshot` never duplicate products. Combining with unsynced
/// `local_stock_movements` via `StockReader` (`core-schema §5.4`) lands in
/// `TAS2-108` (Step 04 PR B).
final lowStockProvider = StreamProvider<List<LowStockItem>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final branchId = ref.watch(
    deviceActivationProvider.select((s) => s.identity?.branchId),
  );
  final snapshotPredicate = branchId != null && branchId.isNotEmpty
      ? db.stockSnapshot.productId.equalsExp(db.products.id) &
            db.stockSnapshot.branchId.equals(branchId)
      : db.stockSnapshot.productId.equalsExp(db.products.id);
  final query =
      db.select(db.products).join([
          leftOuterJoin(db.stockSnapshot, snapshotPredicate),
          leftOuterJoin(
            db.units,
            db.units.id.equalsExp(db.products.baseUnitId),
          ),
        ])
        ..where(
          db.products.deletedAt.isNull() &
              db.products.isActive.equals(true) &
              db.products.trackStock.equals(true) &
              db.products.minStockMilli.isBiggerThanValue(0),
        )
        ..orderBy([OrderingTerm.asc(db.products.name)]);

  return query.watch().map((rows) {
    final seenProductIds = <String>{};
    final items = <LowStockItem>[];
    for (final row in rows) {
      final product = row.readTable(db.products);
      if (!seenProductIds.add(product.id)) continue;
      final snap = row.readTableOrNull(db.stockSnapshot);
      final unit = row.readTableOrNull(db.units);
      final available = snap?.quantityMilli ?? 0;
      if (available <= product.minStockMilli) {
        items.add(
          LowStockItem(
            productId: product.id,
            name: product.name,
            minStockMilli: product.minStockMilli,
            availableMilli: available,
            unitName: unit?.name ?? '',
          ),
        );
      }
    }
    return List<LowStockItem>.unmodifiable(items);
  });
});

/// Streams the count of `sync_outbox` rows awaiting upload
/// (`status = 'pending'`).
final pendingSyncCountProvider = StreamProvider<int>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final countExp = db.syncOutbox.seq.count();
  final query = db.selectOnly(db.syncOutbox)
    ..addColumns([countExp])
    ..where(db.syncOutbox.status.equals('pending'));
  return query.watchSingle().map((row) => row.read(countExp) ?? 0);
});
