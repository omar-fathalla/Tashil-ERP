import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show StreamProviderFamily;
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/roles_permissions_provider.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/features/reports/data/stock_report_service.dart';
import 'package:tashil_erp/features/reports/domain/stock_report_models.dart';

bool _watchReportPerm(Ref ref, String module, String permission) {
  final enabledModules = ref.watch(enabledModulesProvider);
  if (!enabledModules.contains(module)) return false;
  final member = ref.watch(memberSessionProvider).activeMember;
  if (member == null || !member.isActive) return false;
  if (member.roleId == SystemRoleId.owner) {
    return hasPermission(
      roleId: SystemRoleId.owner,
      rolePermissions: const <String>[],
      enabledModules: enabledModules,
      permission: permission,
    );
  }
  final role = ref.watch(activeMemberRoleProvider).value;
  if (role == null) return false;
  return hasPermission(
    roleId: role.id,
    rolePermissions: role.permissions,
    enabledModules: enabledModules,
    permission: permission,
  );
}

/// Whether the active member can view the Stock & Shortages report
/// (`inventory.view` or `reports.view_sales`).
final Provider<bool> canViewStockReportProvider = Provider<bool>(
  (ref) =>
      _watchReportPerm(ref, AppModule.inventory, AppPermission.inventoryView) ||
      _watchReportPerm(ref, AppModule.reports, AppPermission.reportsViewSales),
);

/// Whether the active member can view inventory valuation at cost
/// (`reports.view_profit`, `inventory.adjust`, or `receiving.view`).
final Provider<bool> canViewStockCostProvider = Provider<bool>(
  (ref) =>
      _watchReportPerm(
        ref,
        AppModule.reports,
        AppPermission.reportsViewProfit,
      ) ||
      _watchReportPerm(
        ref,
        AppModule.inventory,
        AppPermission.inventoryAdjust,
      ) ||
      _watchReportPerm(ref, AppModule.receiving, AppPermission.receivingView),
);

/// Offline-first [StockReportService] (`TAS2-27`).
final Provider<StockReportService> stockReportServiceProvider =
    Provider<StockReportService>(
      (ref) => StockReportService(
        ref.watch(appDatabaseProvider),
        now: ref.watch(clockProvider),
      ),
    );

/// Reactive branch Stock & Shortages report (`TAS2-27`).
final StreamProviderFamily<StockReportData, ({String branchId, int? asOfMs})>
stockReportProvider = StreamProvider.autoDispose
    .family<StockReportData, ({String branchId, int? asOfMs})>(
      (ref, args) => ref
          .watch(stockReportServiceProvider)
          .watchReport(branchId: args.branchId, asOfMs: args.asOfMs),
    );

/// Active branch ID helper for the stock report screen.
final Provider<String> activeStockReportBranchIdProvider = Provider<String>(
  (ref) =>
      ref.watch(deviceActivationProvider.select((s) => s.identity?.branchId)) ??
      '',
);
