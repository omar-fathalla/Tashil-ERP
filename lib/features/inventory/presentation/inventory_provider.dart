import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show StreamProviderFamily;
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/features/inventory/data/inventory_service.dart';
import 'package:tashil_erp/features/inventory/domain/inventory_models.dart';

/// Core inventory document & count service provider (`TAS2-15`).
final inventoryServiceProvider = Provider<InventoryService>((ref) {
  return InventoryService(
    ref.watch(appDatabaseProvider),
    committer: ref.watch(documentCommitterProvider),
    stockReader: ref.watch(stockReaderProvider),
  );
});

bool _checkInventoryPermission(Ref ref, String permission) {
  final enabledModules = ref.watch(enabledModulesProvider);
  if (!enabledModules.contains(AppModule.inventory)) return false;
  final session = ref.watch(memberSessionProvider);
  if (!session.isSignedIn) return true;
  final role = ref.watch(activeMemberRoleProvider).value;
  if (role == null) return false;
  return hasPermission(
    roleId: role.id,
    rolePermissions: role.permissions,
    enabledModules: enabledModules,
    permission: permission,
  );
}

/// Whether the active member can view inventory balances and movements.
final canViewInventoryProvider = Provider<bool>(
  (ref) => _checkInventoryPermission(ref, AppPermission.inventoryView),
);

/// Whether the active member can post opening balances and waste adjustments.
final canAdjustInventoryProvider = Provider<bool>(
  (ref) => _checkInventoryPermission(ref, AppPermission.inventoryAdjust),
);

/// Whether the active member can create and post stock counts.
final canCountInventoryProvider = Provider<bool>(
  (ref) => _checkInventoryPermission(ref, AppPermission.inventoryCount),
);

/// Live stream of local-only in-progress stock-count drafts for a branch.
final StreamProviderFamily<List<StockCountDraft>, String>
countDraftsStreamProvider = StreamProvider.autoDispose
    .family<List<StockCountDraft>, String>((ref, branchId) {
      return ref.watch(inventoryServiceProvider).watchCountDrafts(branchId);
    });

/// Live stream of committed stock-count documents for a branch (newest first).
final StreamProviderFamily<List<CommittedStockCount>, String>
stockCountsStreamProvider = StreamProvider.autoDispose
    .family<List<CommittedStockCount>, String>((ref, branchId) {
      return ref.watch(inventoryServiceProvider).watchStockCounts(branchId);
    });

/// Live stream of committed stock-waste documents for a branch (newest first).
final StreamProviderFamily<List<CommittedStockWaste>, String>
stockWasteStreamProvider = StreamProvider.autoDispose
    .family<List<CommittedStockWaste>, String>((ref, branchId) {
      return ref.watch(inventoryServiceProvider).watchStockWaste(branchId);
    });

/// Live stream of committed opening-balance documents for a branch.
final StreamProviderFamily<List<CommittedOpeningBalance>, String>
openingBalancesStreamProvider = StreamProvider.autoDispose
    .family<List<CommittedOpeningBalance>, String>((ref, branchId) {
      return ref.watch(inventoryServiceProvider).watchOpeningBalances(branchId);
    });

/// Live stream of unresolved server-computed stock alerts for a branch.
final StreamProviderFamily<List<StockAlertView>, String>
openStockAlertsStreamProvider = StreamProvider.autoDispose
    .family<List<StockAlertView>, String>((ref, branchId) {
      return ref.watch(inventoryServiceProvider).watchOpenStockAlerts(branchId);
    });
