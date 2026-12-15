import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/telemetry/telemetry_provider.dart';
import 'package:tashil_erp/features/inventory/data/inventory_service.dart';
import 'package:tashil_erp/features/products/data/products_repository.dart';
import 'package:tashil_erp/features/purchases/data/purchase_service.dart';
import 'package:tashil_erp/features/sales/data/sales_service.dart';
import 'package:tashil_erp/features/sync/data/sync_outbox_dao.dart';

export 'auth/member_session_provider.dart';
export 'auth/roles_permissions_provider.dart';
export 'config/remote_config_provider.dart';
export 'database/database_provider.dart';
export 'telemetry/telemetry_provider.dart';

final productsRepositoryProvider = Provider<ProductsRepository>(
  (ref) => ProductsRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(clockProvider),
  ),
);

final salesServiceProvider = Provider<SalesService>(
  (ref) => SalesService(
    ref.watch(appDatabaseProvider),
    ref.watch(clockProvider),
    telemetry: ref.watch(telemetryServiceProvider),
    currentMemberId: () => ref.read(activeMemberIdProvider),
  ),
);

final purchaseServiceProvider = Provider<PurchaseService>(
  (ref) =>
      PurchaseService(ref.watch(appDatabaseProvider), ref.watch(clockProvider)),
);

final inventoryServiceProvider = Provider<InventoryService>(
  (ref) => InventoryService(
    ref.watch(appDatabaseProvider),
    ref.watch(clockProvider),
    currentMemberId: () => ref.read(activeMemberIdProvider),
  ),
);

final syncOutboxDaoProvider = Provider<SyncOutboxDao>(
  (ref) =>
      SyncOutboxDao(ref.watch(appDatabaseProvider), ref.watch(clockProvider)),
);

final lowStockProvider = StreamProvider<List<Product>>(
  (ref) => ref.watch(productsRepositoryProvider).watchLowStock(),
);

final pendingSyncCountProvider = StreamProvider<int>(
  (ref) => ref.watch(syncOutboxDaoProvider).watchPendingCount(),
);
