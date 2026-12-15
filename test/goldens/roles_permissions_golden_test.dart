import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/member_repository.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/pin_hasher.dart';
import 'package:tashil_erp/core/auth/role.dart';
import 'package:tashil_erp/core/auth/role_repository.dart';
import 'package:tashil_erp/core/auth/roles_permissions_provider.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/features/auth/presentation/manager_pin_override_dialog.dart';
import 'package:tashil_erp/features/auth/presentation/roles_permissions_screen.dart';

import 'harness.dart';

const String _ownerId = '01J00000000000000000000001';
const String _managerId = '01J00000000000000000000002';
const String _cashierId = '01J00000000000000000000003';

final DateTime _fixedClock = DateTime.utc(2026, 12, 15, 10, 30);

List<Member> _sampleMembers() => <Member>[
  Member(
    id: _ownerId,
    displayName: 'أحمد علي',
    roleId: SystemRoleId.owner,
    pinHash: hashPin('1234', iterations: kMinPinIterations),
    status: MemberStatus.active,
    createdAtMs: _fixedClock.millisecondsSinceEpoch,
    updatedAtMs: _fixedClock.millisecondsSinceEpoch,
  ),
  Member(
    id: _managerId,
    displayName: 'خالد حسن',
    roleId: SystemRoleId.manager,
    pinHash: hashPin('2468', iterations: kMinPinIterations),
    status: MemberStatus.active,
    createdAtMs: _fixedClock.millisecondsSinceEpoch,
    updatedAtMs: _fixedClock.millisecondsSinceEpoch,
  ),
  Member(
    id: _cashierId,
    displayName: 'سارة محمود',
    roleId: SystemRoleId.cashier,
    pinHash: hashPin('5678', iterations: kMinPinIterations),
    status: MemberStatus.active,
    createdAtMs: _fixedClock.millisecondsSinceEpoch,
    updatedAtMs: _fixedClock.millisecondsSinceEpoch,
  ),
];

List<SensitiveAuditEntry> _sampleAuditEntries() => <SensitiveAuditEntry>[
  SensitiveAuditEntry(
    id: '01J00000000000000000000102',
    action: 'sale.cancel',
    permission: AppPermission.posCancel,
    actorMemberId: _cashierId,
    actorName: 'سارة محمود',
    approvedByMemberId: _managerId,
    approvedByName: 'خالد حسن',
    entityType: 'sale',
    entityId: 'D1-20261215-0014',
    occurredAtMs: _fixedClock.millisecondsSinceEpoch,
    businessDay: '20261215',
  ),
  SensitiveAuditEntry(
    id: '01J00000000000000000000101',
    action: 'role.update',
    permission: AppPermission.adminRoles,
    actorMemberId: _ownerId,
    actorName: 'أحمد علي',
    entityType: 'role',
    entityId: SystemRoleId.cashier,
    occurredAtMs: _fixedClock
        .subtract(const Duration(minutes: 15))
        .millisecondsSinceEpoch,
    businessDay: '20261215',
  ),
];

Widget _scopedScenario({required Widget child}) {
  final members = _sampleMembers();
  return ProviderScope(
    overrides: [
      clockProvider.overrideWithValue(() => _fixedClock),
      initialDeviceIdentityProvider.overrideWithValue(null),
      memberRepositoryProvider.overrideWithValue(
        InMemoryMemberRepository(members),
      ),
      pinLockoutStoreProvider.overrideWithValue(InMemoryPinLockoutStore()),
      roleRepositoryProvider.overrideWithValue(
        InMemoryRoleRepository(null, () => _fixedClock),
      ),
      sensitiveAuditRepositoryProvider.overrideWithValue(
        InMemorySensitiveAuditRepository(_sampleAuditEntries()),
      ),
      pinHashIterationsProvider.overrideWithValue(kMinPinIterations),
    ],
    child: child,
  );
}

void main() {
  group('RolesPermissionsScreen & ManagerPinOverrideDialog goldens '
      '(SUNMI V3, TAS2-36)', () {
    tashilBrightnessGoldenTests(
      description: 'Roles, Audit Log & Manager PIN Override RTL at 360dp',
      fileNamePrefix: 'roles_permissions_screen',
      builder: (_) {
        final cashier = _sampleMembers()[2];
        return GoldenTestGroup(
          columns: 3,
          children: [
            tashilScenario(
              name: 'Roles list (RTL, 360dp)',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: _scopedScenario(child: const RolesPermissionsScreen()),
            ),
            tashilScenario(
              name: 'Sensitive audit log (RTL, 360dp)',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: _scopedScenario(
                child: const RolesPermissionsScreen(
                  initialTab: RolesPermissionsTab.audit,
                ),
              ),
            ),
            tashilScenario(
              name: 'Manager PIN Override dialog',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: _scopedScenario(
                child: Scaffold(
                  body: Center(
                    child: ManagerPinOverrideDialog(
                      actor: cashier,
                      permission: AppPermission.posDiscount,
                      action: 'sale.discount',
                      actionLabelAr: 'خصم 25% على الفاتورة',
                      requestedDiscountBp: 2500,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  });
}
