import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show StreamProviderFamily;
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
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

/// Branch IDs whose report data (stock, sales, returns, or expenses) is
/// actually synced locally on this device (`TAS2-41`).
///
/// Short-circuits without reading Drift when `activeCompanyBranchesProvider`
/// yields `<= 1` branch so single-branch setups and pure-UI report golden
/// tests remain dependency-free.
final StreamProvider<Set<String>> reportSyncedBranchIdsProvider =
    StreamProvider.autoDispose<Set<String>>((ref) {
      final branches = ref.watch(activeCompanyBranchesProvider).value;
      if (branches == null || branches.length <= 1) {
        return Stream<Set<String>>.value(
          branches == null
              ? const <String>{}
              : branches.map((b) => b.id).toSet(),
        );
      }
      final activeBranchId = ref.watch(
        deviceActivationProvider.select((s) => s.identity?.branchId),
      );
      return ref
          .watch(stockTransferServiceProvider)
          .watchLocallySyncedBranchIds(activeBranchId: activeBranchId);
    });

/// Server-rejected (`poison`/`failed`) stock transfer or transfer receipt
/// outbox entries surfaced to the operator in `StockTransfersScreen`
/// (`TAS2-41`).
final StreamProvider<List<TransferSyncFailure>> transferSyncFailuresProvider =
    StreamProvider.autoDispose<List<TransferSyncFailure>>((ref) {
      return ref
          .watch(stockTransferServiceProvider)
          .watchTransferSyncFailures();
    });

/// Reactive list of incoming and outgoing transfers for one branch.
final StreamProviderFamily<List<StockTransferView>, String>
branchStockTransfersProvider = StreamProvider.autoDispose
    .family<List<StockTransferView>, String>((ref, branchId) {
      return ref
          .watch(stockTransferServiceProvider)
          .watchTransfersForBranch(branchId);
    });
