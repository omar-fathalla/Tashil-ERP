import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart'
    show FutureProviderFamily, StreamProviderFamily;
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/roles_permissions_provider.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/database/document_committer.dart';
import 'package:tashil_erp/core/printing/printing_provider.dart';
import 'package:tashil_erp/core/sync/sync_provider.dart';
import 'package:tashil_erp/core/telemetry/telemetry_provider.dart';
import 'package:tashil_erp/features/settings/presentation/settings_provider.dart';
import 'package:tashil_erp/features/shifts/data/shift_service.dart';
import 'package:tashil_erp/features/shifts/data/shift_z_report_printer_service.dart';
import 'package:tashil_erp/features/shifts/domain/shift_models.dart';

/// Offline-first [ShiftService] wired with `AppDatabase`, [clockProvider],
/// [enabledModulesProvider], and background sync trigger (`TAS2-35`).
final Provider<ShiftService> shiftServiceProvider = Provider<ShiftService>((
  ref,
) {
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
  return ShiftService(
    db,
    committer: committer,
    now: clock,
    enabledModules: () => ref.read(enabledModulesProvider),
  );
});

bool _watchShiftPermission(Ref ref, String permission) {
  final enabledModules = ref.watch(enabledModulesProvider);
  if (!enabledModules.contains(AppModule.cashShifts)) return false;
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

/// Whether the active member can open and close cash-drawer shifts
/// (`shifts.open_close`).
final Provider<bool> canOpenCloseShiftProvider = Provider<bool>(
  (ref) => _watchShiftPermission(ref, AppPermission.shiftsOpenClose),
);

/// Whether the active member can deposit cash into the drawer
/// (`shifts.cash_in`, `TAS2-44`).
final Provider<bool> canCashInShiftProvider = Provider<bool>(
  (ref) => _watchShiftPermission(ref, AppPermission.shiftsCashIn),
);

/// Whether the active member can withdraw cash from the drawer without
/// Manager PIN Override (`shifts.cash_out`, never granted to `cashier`,
/// `TAS2-44`).
final Provider<bool> canCashOutShiftProvider = Provider<bool>(
  (ref) => _watchShiftPermission(ref, AppPermission.shiftsCashOut),
);

/// Whether the active member can view the branch-wide past shifts archive
/// across all cashiers (`TAS2-45` AC #3: manager/owner/accountant with
/// `reports.view_sales` or `shifts.cash_out`; never granted to `cashier`).
final Provider<bool> canViewAllShiftsHistoryProvider = Provider<bool>((ref) {
  final enabledModules = ref.watch(enabledModulesProvider);
  if (!enabledModules.contains(AppModule.cashShifts)) return false;
  final member = ref.watch(memberSessionProvider).activeMember;
  if (member == null || !member.isActive) return false;
  if (member.roleId == SystemRoleId.owner) return true;
  final role = ref.watch(activeMemberRoleProvider).value;
  if (role == null) return false;
  return hasPermission(
        roleId: role.id,
        rolePermissions: role.permissions,
        enabledModules: enabledModules,
        permission: AppPermission.shiftsCashOut,
      ) ||
      hasPermission(
        roleId: role.id,
        rolePermissions: role.permissions,
        enabledModules: enabledModules,
        permission: AppPermission.reportsViewSales,
      );
});

/// Dedicated 58mm Z-Report builder & thermal printer service (`TAS2-45`).
final Provider<ShiftZReportPrinterService> shiftZReportPrinterServiceProvider =
    Provider<ShiftZReportPrinterService>((ref) {
      return ShiftZReportPrinterService(
        db: ref.watch(appDatabaseProvider),
        shiftService: ref.watch(shiftServiceProvider),
        settingsRepository: ref.watch(localSettingsRepositoryProvider),
        renderer: ref.watch(receiptRendererProvider),
        printer: ref.watch(receiptPrinterProvider),
        telemetry: ref.watch(telemetryServiceProvider),
      );
    });

/// Loads complete immutable [ShiftZReportData] for one shift (`TAS2-45`).
final FutureProviderFamily<
  ShiftZReportData,
  ({String shiftId, String branchId})
>
shiftZReportDataProvider = FutureProvider.autoDispose
    .family<ShiftZReportData, ({String shiftId, String branchId})>(
      (ref, args) => ref
          .watch(shiftZReportPrinterServiceProvider)
          .buildReportForShiftId(args.shiftId, branchId: args.branchId),
    );

/// Live stream of the currently open shift for this activated device/branch,
/// or `null` when no shift is open (`TAS2-35`).
final StreamProvider<ShiftView?> activeShiftProvider =
    StreamProvider.autoDispose<ShiftView?>((ref) {
      final identity = ref.watch(
        deviceActivationProvider.select((s) => s.identity),
      );
      if (identity == null ||
          identity.branchId.isEmpty ||
          identity.deviceId.isEmpty) {
        return Stream<ShiftView?>.value(null);
      }
      return ref
          .watch(shiftServiceProvider)
          .watchActiveShift(
            branchId: identity.branchId,
            deviceId: identity.deviceId,
          );
    });

/// Live stream of recent shifts (open and closed) for the active branch.
final StreamProvider<List<ShiftView>> shiftsHistoryProvider =
    StreamProvider.autoDispose<List<ShiftView>>((ref) {
      final branchId = ref.watch(
        deviceActivationProvider.select((s) => s.identity?.branchId),
      );
      if (branchId == null || branchId.isEmpty) {
        return Stream<List<ShiftView>>.value(const <ShiftView>[]);
      }
      return ref.watch(shiftServiceProvider).watchShifts(branchId: branchId);
    });

/// Live cash-drawer summary for a specific `shiftId` (`TAS2-35`, `TAS2-44`).
final StreamProviderFamily<ShiftCashSummary, String> shiftCashSummaryProvider =
    StreamProvider.autoDispose.family<ShiftCashSummary, String>(
      (ref, shiftId) =>
          ref.watch(shiftServiceProvider).watchShiftCashSummary(shiftId),
    );

/// Live stream of manual drawer deposits & withdrawals (`cash_movements`) for
/// a specific `shiftId`, newest first (`TAS2-44`).
final StreamProviderFamily<List<CashMovementView>, String>
cashMovementsForShiftProvider = StreamProvider.autoDispose
    .family<List<CashMovementView>, String>(
      (ref, shiftId) =>
          ref.watch(shiftServiceProvider).watchCashMovementsForShift(shiftId),
    );
