import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/printing/printing_provider.dart';
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/features/reports/data/daily_sales_report_printer_service.dart';
import 'package:tashil_erp/features/reports/data/daily_sales_report_service.dart';
import 'package:tashil_erp/features/reports/domain/daily_sales_report_models.dart';
import 'package:tashil_erp/features/settings/presentation/settings_provider.dart';

bool _memberHasPerm(
  Ref ref, {
  required String permission,
  required Set<String> enabledModules,
}) {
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
    roleId: member.roleId,
    rolePermissions: role.permissions,
    enabledModules: enabledModules,
    permission: permission,
  );
}

/// Whether the signed-in operator may open the Daily Sales Report screen.
final canViewSalesReportsProvider = Provider<bool>((ref) {
  final enabledModules = ref.watch(enabledModulesProvider);
  if (_memberHasPerm(
    ref,
    permission: AppPermission.reportsViewSales,
    enabledModules: enabledModules,
  )) {
    return true;
  }
  // Allow POS managers/owners to inspect local device sales even when the
  // optional cloud `reports` module is not yet enabled; the cloud server-row
  // remains gated on `AppModule.reports`.
  return enabledModules.contains(AppModule.pos) &&
      _memberHasPerm(
        ref,
        permission: AppPermission.posCancel,
        enabledModules: enabledModules,
      );
});

/// Whether the signed-in operator may view snapshot COGS & estimated profit.
final canViewProfitReportsProvider = Provider<bool>((ref) {
  final enabledModules = ref.watch(enabledModulesProvider);
  return _memberHasPerm(
    ref,
    permission: AppPermission.reportsViewProfit,
    enabledModules: enabledModules,
  );
});

/// Local Drift [DailySalesReportService].
final dailySalesReportServiceProvider = Provider<DailySalesReportService>(
  (ref) => DailySalesReportService(ref.watch(appDatabaseProvider)),
);

/// Optional online server summary fetcher (`companies/{cid}/dailySummaries`).
/// Overridable in tests to inject deterministic server figures.
final serverDailySummaryFetcherProvider = Provider<ServerDailySummaryFetcher>(
  (ref) => FirestoreDailySummaryFetcher(firestore: FirebaseFirestore.instance),
);

/// 58mm thermal printer service for the Daily Sales Report.
final dailySalesReportPrinterServiceProvider =
    Provider<DailySalesReportPrinterService>(
      (ref) => DailySalesReportPrinterService(
        settingsRepository: ref.watch(localSettingsRepositoryProvider),
        renderer: ref.watch(receiptRendererProvider),
        printer: ref.watch(receiptPrinterProvider),
      ),
    );

/// Query key for [dailySalesReportProvider] and [serverDailySummaryProvider].
typedef DailySalesRangeKey = ({
  String branchId,
  String fromBusinessDay,
  String toBusinessDay,
});

/// Reactive local Drift report for [DailySalesRangeKey].
final StreamProviderFamily<DailySalesReportData, DailySalesRangeKey>
dailySalesReportProvider = StreamProvider.autoDispose
    .family<DailySalesReportData, DailySalesRangeKey>((ref, key) {
      return ref
          .watch(dailySalesReportServiceProvider)
          .watchReport(
            branchId: key.branchId,
            fromBusinessDay: key.fromBusinessDay,
            toBusinessDay: key.toBusinessDay,
          );
    });

/// Optional online server summary for [DailySalesRangeKey].
/// Returns [ServerDailySummarySnapshot.unavailable] silently when offline,
/// when `reports` module is disabled, or when Firestore rules deny the read.
final FutureProviderFamily<ServerDailySummarySnapshot, DailySalesRangeKey>
serverDailySummaryProvider = FutureProvider.autoDispose
    .family<ServerDailySummarySnapshot, DailySalesRangeKey>((ref, key) async {
      final enabledModules = ref.watch(enabledModulesProvider);
      if (!enabledModules.contains(AppModule.reports)) {
        return const ServerDailySummarySnapshot.unavailable();
      }
      final companyId =
          ref.watch(deviceActivationProvider).identity?.companyId ?? '';
      if (companyId.trim().isEmpty || key.branchId.trim().isEmpty) {
        return const ServerDailySummarySnapshot.unavailable();
      }
      return await ref
          .watch(serverDailySummaryFetcherProvider)
          .fetchRange(
            companyId: companyId,
            branchId: key.branchId,
            fromBusinessDay: key.fromBusinessDay,
            toBusinessDay: key.toBusinessDay,
          );
    });
