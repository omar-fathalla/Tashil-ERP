import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/database/arabic_fts.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/database/document_committer.dart';
import 'package:tashil_erp/core/database/outbox_backup.dart';
import 'package:tashil_erp/core/database/outbox_writer.dart';
import 'package:tashil_erp/core/database/stock_reader.dart';
import 'package:tashil_erp/core/sync/sync_provider.dart';
import 'package:tashil_erp/core/telemetry/telemetry_provider.dart';

export 'auth/member_session_provider.dart';
export 'auth/roles_permissions_provider.dart';
export 'config/remote_config_provider.dart';
export 'database/arabic_fts.dart';
export 'database/database_provider.dart';
export 'database/document_committer.dart';
export 'database/outbox_backup.dart';
export 'database/outbox_writer.dart';
export 'database/stock_reader.dart';
export 'database/sync_state_keys.dart';
export 'sync/connectivity_monitor.dart';
export 'sync/firebase_sync_push_transport.dart';
export 'sync/firestore_pull_source.dart';
export 'sync/master_data_client.dart';
export 'sync/pull_models.dart';
export 'sync/pull_worker.dart';
export 'sync/push_worker.dart';
export 'sync/sync_models.dart';
export 'sync/sync_provider.dart';
export 'telemetry/telemetry_provider.dart';

/// Canonical [OutboxWriter] bound to the active company database.
final outboxWriterProvider = Provider<OutboxWriter>((ref) {
  return OutboxWriter(
    ref.watch(appDatabaseProvider),
    now: ref.watch(clockProvider),
  );
});

/// Resolves the secondary unsynced-outbox backup SQLite path for the active
/// company (`tashil_{companyId}_outbox_backup.sqlite`, `sync-strategy §8.6`).
///
/// Overridable in tests with a temp-directory path (or `() async => null` to
/// disable disk backup).
final outboxBackupPathProvider = Provider<Future<String?> Function()>((ref) {
  final companyId = ref.watch(
    deviceActivationProvider.select((s) => s.identity?.companyId),
  );
  final fileName = outboxBackupFileNameForCompany(companyId);
  return () async {
    final dir = await getApplicationDocumentsDirectory();
    return p.join(dir.path, fileName);
  };
});

/// Canonical [DocumentCommitter] bound to the active company database.
///
/// Mirrors unsynced outbox rows into the secondary backup SQLite file via
/// `onAfterCommit` (`sync-strategy §8.6`), failing open and recording a
/// non-fatal telemetry error if the backup write fails so a committed document
/// is never rolled back or lost.
final documentCommitterProvider = Provider<DocumentCommitter>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final backupService = ref.watch(outboxBackupServiceProvider);
  final resolveBackupPath = ref.watch(outboxBackupPathProvider);
  final telemetry = ref.watch(telemetryServiceProvider);

  return DocumentCommitter(
    db,
    outboxWriter: ref.watch(outboxWriterProvider),
    now: ref.watch(clockProvider),
    onAfterCommit: () async {
      try {
        final backupPath = await resolveBackupPath();
        if (backupPath != null && backupPath.isNotEmpty) {
          await backupService.backupUnsynced(
            sourceDb: db,
            backupPath: backupPath,
          );
        }
      } on Object catch (error, stackTrace) {
        await telemetry.recordError(
          error,
          stackTrace,
          reason: 'outbox_backup_after_commit',
        );
      }

      final identity = ref.read(deviceActivationProvider).identity;
      if (identity != null && !identity.isRevoked) {
        Zone.root.run(
          () => unawaited(ref.read(pushSyncSchedulerProvider).notifyCommit()),
        );
      }
    },
  );
});

/// Canonical [StockReader] (`core-schema §5.4`) bound to the active company DB.
final stockReaderProvider = Provider<StockReader>((ref) {
  return StockReader(ref.watch(appDatabaseProvider));
});

/// Canonical FTS5 product index (`products_fts`) with Arabic normalization.
final productsFtsIndexProvider = Provider<ProductsFtsIndex>((ref) {
  return ProductsFtsIndex(ref.watch(appDatabaseProvider));
});

/// Secondary SQLite unsynced-outbox backup service (`sync-strategy §8.6`).
final outboxBackupServiceProvider = Provider<OutboxBackupService>(
  (ref) => const OutboxBackupService(),
);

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

/// Streams active tracked products whose computed available stock
/// (`stock_snapshot + unsynced local_stock_movements`, `core-schema §5.4`) is
/// at or below `min_stock_milli`.
///
/// Scoped to the active device's `branchId` when activated so multi-branch
/// rows in `stock_snapshot` / `local_stock_movements` never duplicate products.
final lowStockProvider = StreamProvider<List<LowStockItem>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final branchId = ref.watch(
    deviceActivationProvider.select((s) => s.identity?.branchId),
  );
  final hasBranch = branchId != null && branchId.isNotEmpty;

  final sql = hasBranch
      ? '''
        SELECT
          p.id AS product_id,
          p.name AS product_name,
          p.min_stock_milli AS min_stock_milli,
          COALESCE(u.name, '') AS unit_name,
          COALESCE(s.quantity_milli, 0) + COALESCE(
            (SELECT SUM(m.quantity_milli)
             FROM local_stock_movements m
             WHERE m.branch_id = ?
               AND m.product_id = p.id
               AND m.device_seq > COALESCE(s.applied_seq, 0)),
            0
          ) AS available_milli
        FROM products p
        LEFT JOIN stock_snapshot s
          ON s.product_id = p.id AND s.branch_id = ?
        LEFT JOIN units u
          ON u.id = p.base_unit_id
        WHERE p.deleted_at IS NULL
          AND p.is_active = 1
          AND p.track_stock = 1
          AND p.min_stock_milli > 0
        ORDER BY p.name ASC
      '''
      : '''
        SELECT
          p.id AS product_id,
          p.name AS product_name,
          p.min_stock_milli AS min_stock_milli,
          COALESCE(u.name, '') AS unit_name,
          COALESCE(
            (SELECT SUM(s.quantity_milli)
             FROM stock_snapshot s
             WHERE s.product_id = p.id),
            0
          ) + COALESCE(
            (SELECT SUM(m.quantity_milli)
             FROM local_stock_movements m
             WHERE m.product_id = p.id
               AND m.device_seq > COALESCE(
                 (SELECT s2.applied_seq FROM stock_snapshot s2
                  WHERE s2.branch_id = m.branch_id
                    AND s2.product_id = m.product_id),
                 0
               )),
            0
          ) AS available_milli
        FROM products p
        LEFT JOIN units u
          ON u.id = p.base_unit_id
        WHERE p.deleted_at IS NULL
          AND p.is_active = 1
          AND p.track_stock = 1
          AND p.min_stock_milli > 0
        ORDER BY p.name ASC
      ''';

  final query = db.customSelect(
    sql,
    variables: hasBranch
        ? [Variable<String>(branchId), Variable<String>(branchId)]
        : const <Variable<Object>>[],
    readsFrom: {
      db.products,
      db.stockSnapshot,
      db.localStockMovements,
      db.units,
    },
  );

  return query.watch().map((rows) {
    final items = <LowStockItem>[];
    for (final row in rows) {
      final minStockMilli = row.read<int>('min_stock_milli');
      final availableMilli = row.read<int>('available_milli');
      if (availableMilli <= minStockMilli) {
        items.add(
          LowStockItem(
            productId: row.read<String>('product_id'),
            name: row.read<String>('product_name'),
            minStockMilli: minStockMilli,
            availableMilli: availableMilli,
            unitName: row.read<String>('unit_name'),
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
