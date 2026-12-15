import 'package:drift/drift.dart';

import 'package:tashil_erp/core/database/converters/enums.dart';
import 'package:tashil_erp/core/database/tables/auth_tables.dart';
import 'package:tashil_erp/core/database/tables/catalog_tables.dart';
import 'package:tashil_erp/core/database/tables/inventory_tables.dart';
import 'package:tashil_erp/core/database/tables/purchase_tables.dart';
import 'package:tashil_erp/core/database/tables/sales_tables.dart';
import 'package:tashil_erp/core/database/tables/sync_outbox_table.dart';

export 'converters/enums.dart';

part 'app_database.g.dart';

@DriftDatabase(
  tables: [
    LocalMembers,
    PinLockouts,
    LocalRoles,
    SensitiveAuditLogs,
    Categories,
    Products,
    StockMovements,
    Sales,
    SaleItems,
    Purchases,
    PurchaseItems,
    SyncOutbox,
  ],
)
class AppDatabase extends _$AppDatabase {
  new(super.e);

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await customStatement(
        'CREATE INDEX idx_movements_product '
        'ON stock_movements (product_id, created_at)',
      );
      await customStatement('CREATE INDEX idx_sales_date ON sales (date)');
      await customStatement(
        'CREATE INDEX idx_outbox_status ON sync_outbox (status, id)',
      );
      await customStatement(
        'CREATE INDEX idx_sensitive_audit_occurred '
        'ON sensitive_audit_logs (occurred_at_ms DESC, id DESC)',
      );
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.createTable(localMembers);
        await m.createTable(pinLockouts);
        await m.addColumn(sales, sales.createdByMemberId);
        await m.addColumn(stockMovements, stockMovements.createdByMemberId);
      }
      if (from < 3) {
        await m.createTable(localRoles);
        await m.createTable(sensitiveAuditLogs);
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_sensitive_audit_occurred '
          'ON sensitive_audit_logs (occurred_at_ms DESC, id DESC)',
        );
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}
