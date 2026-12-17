import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show StreamProviderFamily;
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/roles_permissions_provider.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/features/reports/data/best_sellers_report_service.dart';
import 'package:tashil_erp/features/reports/domain/best_sellers_models.dart';

/// Query key for [bestSellersReportProvider].
typedef BestSellersReportQuery = ({
  String branchId,
  String fromBusinessDay,
  String toBusinessDay,
});

bool _watchBestSellersPerm(Ref ref, String permission) {
  final enabledModules = ref.watch(enabledModulesProvider);
  if (!enabledModules.contains(AppModule.reports)) return false;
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

/// Whether the signed-in member may view the Best Sellers report (`TAS2-28`).
final Provider<bool> canViewBestSellersProvider = Provider<bool>(
  (ref) => _watchBestSellersPerm(ref, AppPermission.reportsViewSales),
);

/// Whether the signed-in member may see profit figures and rank by profit.
final Provider<bool> canViewBestSellersProfitProvider = Provider<bool>(
  (ref) => _watchBestSellersPerm(ref, AppPermission.reportsViewProfit),
);

/// Active branch id for the Best Sellers report.
final Provider<String> activeBestSellersBranchIdProvider = Provider<String>(
  (ref) =>
      ref.watch(deviceActivationProvider.select((s) => s.identity?.branchId)) ??
      '',
);

final Provider<BestSellersReportService> bestSellersReportServiceProvider =
    Provider<BestSellersReportService>(
      (ref) => BestSellersReportService(ref.watch(appDatabaseProvider)),
    );

final StreamProviderFamily<BestSellersReportData, BestSellersReportQuery>
bestSellersReportProvider = StreamProvider.autoDispose
    .family<BestSellersReportData, BestSellersReportQuery>((ref, query) {
      if (query.branchId.trim().isEmpty) {
        return Stream.value(
          BestSellersReportData.empty(
            branchId: '',
            fromBusinessDay: query.fromBusinessDay,
            toBusinessDay: query.toBusinessDay,
          ),
        );
      }
      final service = ref.watch(bestSellersReportServiceProvider);
      return service.watchReport(
        branchId: query.branchId,
        fromBusinessDay: query.fromBusinessDay,
        toBusinessDay: query.toBusinessDay,
      );
    });
