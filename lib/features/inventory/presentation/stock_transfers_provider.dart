import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show StreamProviderFamily;
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/features/inventory/data/stock_transfer_service.dart';
import 'package:tashil_erp/features/inventory/domain/stock_transfer_models.dart';

/// Provides [StockTransferService] backed by the active Drift database
/// (`TAS2-41`).
final Provider<StockTransferService> stockTransferServiceProvider =
    Provider<StockTransferService>((ref) {
      final db = ref.watch(appDatabaseProvider);
      final clock = ref.watch(clockProvider);
      return StockTransferService(db, now: clock);
    });

/// Whether the active member can send or receive inter-branch stock transfers.
final Provider<bool> canManageTransfersProvider = Provider<bool>((ref) {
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
    permission: AppPermission.inventoryTransfer,
  );
});

/// Active company branches stored locally in Drift (`TAS2-41`).
final StreamProvider<List<BranchOption>> activeCompanyBranchesProvider =
    StreamProvider.autoDispose<List<BranchOption>>((ref) {
      return ref.watch(stockTransferServiceProvider).watchActiveBranches();
    });

/// Reactive list of incoming and outgoing transfers for one branch.
final StreamProviderFamily<List<StockTransferView>, String>
branchStockTransfersProvider = StreamProvider.autoDispose
    .family<List<StockTransferView>, String>((ref, branchId) {
      return ref
          .watch(stockTransferServiceProvider)
          .watchTransfersForBranch(branchId);
    });
