import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/member_repository.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/member_session_service.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/pin_hasher.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/features/auth/presentation/pin_login_screen.dart';

import 'harness.dart';

const String _ownerId = '01J00000000000000000000001';
const String _cashierId = '01J00000000000000000000002';

final DateTime _fixedClock = DateTime.utc(2026, 12, 15, 10);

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
    id: _cashierId,
    displayName: 'سارة محمود',
    roleId: SystemRoleId.cashier,
    pinHash: hashPin('5678', iterations: kMinPinIterations),
    status: MemberStatus.active,
    createdAtMs: _fixedClock.millisecondsSinceEpoch,
    updatedAtMs: _fixedClock.millisecondsSinceEpoch,
  ),
];

Widget _pinScenario({
  required List<Member> members,
  PinLockoutStore? lockoutStore,
  String initialPin = '',
}) {
  return ProviderScope(
    overrides: [
      clockProvider.overrideWithValue(() => _fixedClock),
      memberRepositoryProvider.overrideWithValue(
        InMemoryMemberRepository(members),
      ),
      pinLockoutStoreProvider.overrideWithValue(
        lockoutStore ?? InMemoryPinLockoutStore(),
      ),
      pinHashIterationsProvider.overrideWithValue(kMinPinIterations),
    ],
    child: PinLoginScreen(initialPin: initialPin),
  );
}

void main() {
  group('PinLoginScreen goldens (SUNMI V3, TAS2-6)', () {
    tashilBrightnessGoldenTests(
      description: 'PinLoginScreen RTL at 360dp (login, lockout, first-run)',
      fileNamePrefix: 'pin_login_screen',
      builder: (_) {
        final members = _sampleMembers();
        final lockedStore = InMemoryPinLockoutStore()
          ..write(
            _ownerId,
            PinLockoutRecord(
              failedAttempts: kMaxFailedPinAttempts,
              lockedUntilMs: _fixedClock
                  .add(kPinLockoutDuration)
                  .millisecondsSinceEpoch,
            ),
          );

        return GoldenTestGroup(
          columns: 3,
          children: [
            tashilScenario(
              name: 'PIN login ready (RTL, 360dp)',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: _pinScenario(members: members, initialPin: '1234'),
            ),
            tashilScenario(
              name: 'PIN lockout after 5 wrong tries',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: _pinScenario(members: members, lockoutStore: lockedStore),
            ),
            tashilScenario(
              name: 'First-run manager setup',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: _pinScenario(members: const <Member>[]),
            ),
          ],
        );
      },
    );
  });
}
