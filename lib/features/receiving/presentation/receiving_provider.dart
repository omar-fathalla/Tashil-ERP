import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show StreamProviderFamily;
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/roles_permissions_provider.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/database/document_committer.dart';
import 'package:tashil_erp/core/database/stock_reader.dart';
import 'package:tashil_erp/core/sync/sync_provider.dart';
import 'package:tashil_erp/features/receiving/data/purchase_service.dart';
import 'package:tashil_erp/features/receiving/domain/purchase_models.dart';

/// Canonical offline-first [PurchaseService] wired to `AppDatabase`,
/// `DocumentCommitter`, and `PushSyncScheduler` (`TAS2-18`).
final purchaseServiceProvider = Provider<PurchaseService>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final clock = ref.watch(clockProvider);
  final committer = DocumentCommitter(
    db,
    now: clock,
    onAfterCommit: () async {
      final controller = ref.read(syncLifecycleProvider);
      if (controller.isActive && controller.scheduler != null) {
        unawaited(controller.scheduler!.triggerIfPending());
      }
    },
  );
  return PurchaseService(
    db,
    committer: committer,
    stockReader: StockReader(db),
    now: clock,
  );
});

/// Whether the active member can create receiving invoices
/// (`receiving.create`).
final canCreateReceivingProvider = Provider<bool>((ref) {
  final enabledModules = ref.watch(enabledModulesProvider);
  if (!enabledModules.contains(AppModule.receiving)) return false;
  final session = ref.watch(memberSessionProvider);
  if (!session.isSignedIn) return false;
  final role = ref.watch(activeMemberRoleProvider).value;
  if (role == null) return false;
  return hasPermission(
    roleId: role.id,
    rolePermissions: role.permissions,
    enabledModules: enabledModules,
    permission: AppPermission.receivingCreate,
  );
});

/// Whether the active member can view receiving invoices (`receiving.view`).
final canViewReceivingProvider = Provider<bool>((ref) {
  final enabledModules = ref.watch(enabledModulesProvider);
  if (!enabledModules.contains(AppModule.receiving)) return false;
  final session = ref.watch(memberSessionProvider);
  if (!session.isSignedIn) return false;
  final role = ref.watch(activeMemberRoleProvider).value;
  if (role == null) return false;
  return hasPermission(
    roleId: role.id,
    rolePermissions: role.permissions,
    enabledModules: enabledModules,
    permission: AppPermission.receivingView,
  );
});

/// Whether the active member can void receiving invoices (`receiving.void`).
final canVoidReceivingProvider = Provider<bool>((ref) {
  final enabledModules = ref.watch(enabledModulesProvider);
  if (!enabledModules.contains(AppModule.receiving)) return false;
  final session = ref.watch(memberSessionProvider);
  if (!session.isSignedIn) return false;
  final role = ref.watch(activeMemberRoleProvider).value;
  if (role == null) return false;
  return hasPermission(
    roleId: role.id,
    rolePermissions: role.permissions,
    enabledModules: enabledModules,
    permission: AppPermission.receivingVoid,
  );
});

/// Whether the active member can create supplier purchase returns
/// (`receiving.void`, matching `functions/src/core/receiving.ts`).
final canReturnReceivingProvider = Provider<bool>(
  (ref) => ref.watch(canVoidReceivingProvider),
);

/// Live stream of recent committed receiving invoices for the active branch.
final recentPurchasesProvider = StreamProvider<List<CommittedPurchase>>((ref) {
  final branchId = ref.watch(
    deviceActivationProvider.select((s) => s.identity?.branchId),
  );
  if (branchId == null || branchId.isEmpty) {
    return Stream<List<CommittedPurchase>>.value(const <CommittedPurchase>[]);
  }
  return ref
      .watch(purchaseServiceProvider)
      .watchRecentPurchases(branchId: branchId);
});

/// Live stream of committed supplier returns for one purchase invoice.
final StreamProviderFamily<List<CommittedPurchaseReturn>, String>
purchaseReturnsForPurchaseProvider = StreamProvider.autoDispose
    .family<List<CommittedPurchaseReturn>, String>((ref, purchaseId) {
      return ref
          .watch(purchaseServiceProvider)
          .watchReturnsForPurchase(purchaseId);
    });
