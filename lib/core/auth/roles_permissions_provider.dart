import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tashil_erp/core/auth/authorization_service.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/drift_role_store.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/pin_hasher.dart';
import 'package:tashil_erp/core/auth/role.dart';
import 'package:tashil_erp/core/auth/role_repository.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/providers.dart' show documentCommitterProvider;

/// Persistent local roles repository (`local_roles` SQLite table, `TAS2-36`).
///
/// Seeded with the 5 canonical system roles on first load; overridable in
/// tests with [InMemoryRoleRepository].
final roleRepositoryProvider = Provider<RoleRepository>(
  (ref) => DriftRoleRepository(
    ref.watch(appDatabaseProvider),
    now: ref.watch(clockProvider),
  ),
);

/// Persistent append-only Document audit log repository (`sensitive_audit_logs`
/// + `sync_outbox` in one Drift transaction, `TAS2-36`).
final sensitiveAuditRepositoryProvider = Provider<SensitiveAuditRepository>(
  (ref) => DriftSensitiveAuditRepository(
    ref.watch(appDatabaseProvider),
    branchId: () =>
        ref.read(deviceActivationProvider).identity?.branchId ?? 'local',
    deviceId: () =>
        ref.read(deviceActivationProvider).identity?.deviceId ?? 'local',
    now: ref.watch(clockProvider),
    committer: ref.watch(documentCommitterProvider),
  ),
);

/// Enabled modules for the active company (`core-schema §2.1`).
///
/// Defaults to [AppModule.all] on unactivated/offline devices; populated from
/// company claims (`mods`) once Step 05 sync lands.
final enabledModulesProvider = Provider<Set<String>>((ref) => AppModule.all);

/// Off-UI-thread PIN-to-approval-key deriver (`Isolate.run` in production;
/// overridable in widget tests so fake-async `pumpAndSettle` never stalls on an
/// OS isolate).
final pinApprovalKeyDeriverProvider = Provider<PinApprovalKeyDeriverFn>(
  (ref) => derivePinApprovalKeyAsync,
);

/// Central fine-grained authorization, Manager PIN Override, and sensitive
/// audit logging service (`TAS2-36`).
final authorizationServiceProvider = Provider<AuthorizationService>(
  (ref) => AuthorizationService(
    roleRepository: ref.watch(roleRepositoryProvider),
    auditRepository: ref.watch(sensitiveAuditRepositoryProvider),
    sessionService: ref.watch(memberSessionServiceProvider),
    enabledModules: () => ref.read(enabledModulesProvider),
    now: ref.watch(clockProvider),
    approvalKeyDeriver: ref.watch(pinApprovalKeyDeriverProvider),
  ),
);

/// Revision counter bumped whenever roles or audit logs change so UI screens
/// refresh cleanly.
final rolesAuditRefreshCounterProvider =
    NotifierProvider<_CounterNotifier, int>(_CounterNotifier.new);

class _CounterNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state = state + 1;
}

/// Active (non-deleted) company roles list.
final rolesListProvider = FutureProvider<List<Role>>((ref) {
  ref.watch(rolesAuditRefreshCounterProvider);
  return ref.watch(roleRepositoryProvider).listRoles();
});

/// Recent sensitive operation audit log entries (newest-first).
final sensitiveAuditLogsProvider = FutureProvider<List<SensitiveAuditEntry>>((
  ref,
) {
  ref.watch(rolesAuditRefreshCounterProvider);
  return ref.watch(sensitiveAuditRepositoryProvider).listRecent();
});

/// Active [Role] for the currently signed-in member, or `null` when signed out.
final activeMemberRoleProvider = FutureProvider<Role?>((ref) {
  ref.watch(rolesAuditRefreshCounterProvider);
  final activeMember = ref.watch(memberSessionProvider).activeMember;
  if (activeMember == null) return null;
  return ref.watch(roleRepositoryProvider).findById(activeMember.roleId);
});
