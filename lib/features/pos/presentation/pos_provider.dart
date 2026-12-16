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
import 'package:tashil_erp/features/pos/data/sales_service.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';

/// Canonical offline-first [SalesService] wired to `AppDatabase`,
/// `DocumentCommitter`, `enabledModulesProvider`, and `PushSyncScheduler`
/// (`TAS2-21`).
final salesServiceProvider = Provider<SalesService>((ref) {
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
  return SalesService(
    db,
    committer: committer,
    stockReader: StockReader(db),
    enabledModules: () => ref.read(enabledModulesProvider),
    now: clock,
  );
});

bool _watchPosPermission(Ref ref, String permission) {
  final enabledModules = ref.watch(enabledModulesProvider);
  if (!enabledModules.contains(AppModule.pos)) return false;
  final session = ref.watch(memberSessionProvider);
  if (!session.isSignedIn) return false;
  final role = ref.watch(activeMemberRoleProvider).value;
  if (role == null) return false;
  return hasPermission(
    roleId: role.id,
    rolePermissions: role.permissions,
    enabledModules: enabledModules,
    permission: permission,
  );
}

/// Whether the active member can sell and issue POS invoices (`pos.sell`).
final canSellPosProvider = Provider<bool>(
  (ref) => _watchPosPermission(ref, AppPermission.posSell),
);

/// Whether the active member can apply discounts (`pos.discount`, never
/// granted to `cashier`).
final canDiscountPosProvider = Provider<bool>(
  (ref) => _watchPosPermission(ref, AppPermission.posDiscount),
);

/// Whether the active member can override unit prices (`pos.price_override`,
/// never granted to `cashier`).
final canOverridePricePosProvider = Provider<bool>(
  (ref) => _watchPosPermission(ref, AppPermission.posPriceOverride),
);

/// Whether the active member can void/cancel completed invoices (`pos.cancel`,
/// never granted to `cashier`).
final canCancelSaleProvider = Provider<bool>(
  (ref) => _watchPosPermission(ref, AppPermission.posCancel),
);

/// Whether the active member can issue sales refunds (`pos.refund`, never
/// granted to `cashier`).
final canRefundSaleProvider = Provider<bool>(
  (ref) => _watchPosPermission(ref, AppPermission.posRefund),
);

/// Live stream of recent committed POS sales for the active branch.
final recentSalesProvider = StreamProvider<List<CommittedSale>>((ref) {
  final branchId = ref.watch(
    deviceActivationProvider.select((s) => s.identity?.branchId),
  );
  if (branchId == null || branchId.isEmpty) {
    return Stream<List<CommittedSale>>.value(const <CommittedSale>[]);
  }
  return ref.watch(salesServiceProvider).watchRecentSales(branchId: branchId);
});

/// Live stream of committed voids/returns for one POS invoice.
final StreamProviderFamily<List<CommittedSaleReturn>, String>
saleReturnsForSaleProvider = StreamProvider.autoDispose
    .family<List<CommittedSaleReturn>, String>((ref, saleId) {
      return ref.watch(salesServiceProvider).watchReturnsForSale(saleId);
    });
