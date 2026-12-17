import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/roles_permissions_provider.dart';
import 'package:tashil_erp/features/expenses/domain/expense_models.dart';
import 'package:tashil_erp/features/expenses/presentation/expenses_provider.dart';
import 'package:tashil_erp/features/expenses/presentation/expenses_screen.dart';
import 'package:tashil_erp/features/shifts/domain/shift_models.dart';
import 'package:tashil_erp/features/shifts/presentation/shift_provider.dart';

import 'harness.dart';

const String _companyId = '01J0000000C0MPANY000000001';
const String _branchId = '01J0000000BRANCH0000000001';
const String _deviceId = '01J0000000DEV1CE0000000001';
const String _memberId = '01J0000000MEMBER0000000001';
const String _shiftId = '01J0000000SH1FT00000000001';
const int _nowMs = 1797415200000;

class _StaticActivation extends DeviceActivationNotifier {
  new(this._state);
  final DeviceActivationState _state;

  @override
  DeviceActivationState build() => _state;
}

class _StaticSession extends MemberSessionNotifier {
  new(this._state);
  final MemberSessionState _state;

  @override
  MemberSessionState build() => _state;
}

void main() {
  group('ExpensesScreen goldens (SUNMI V3, TAS2-40)', () {
    tashilBrightnessGoldenTests(
      description: 'ExpensesScreen RTL 360dp',
      fileNamePrefix: 'expenses_screen',
      builder: (_) {
        final identity = DeviceIdentity(
          companyId: _companyId,
          branchId: _branchId,
          deviceId: _deviceId,
          invoicePrefix: 'D1',
          label: 'SUNMI V3',
          activatedAtMs: _nowMs,
        );
        const member = Member(
          id: _memberId,
          displayName: 'أحمد المالك',
          roleId: SystemRoleId.owner,
          status: MemberStatus.active,
          createdAtMs: _nowMs,
          updatedAtMs: _nowMs,
        );
        const openShift = ShiftView(
          id: _shiftId,
          branchId: _branchId,
          deviceId: _deviceId,
          openedBy: _memberId,
          cashierName: 'أحمد المالك',
          openedAtMs: _nowMs - 3600000,
          businessDay: '20261216',
          openingCash: 100000,
          openSyncStatus: 'synced',
        );
        const categories = <ExpenseCategoryView>[
          ExpenseCategoryView(
            id: '01J0000000EXPCAT0000000001',
            name: 'كهرباء ومياه',
            isActive: true,
            revision: 1,
            updatedAtMs: _nowMs,
          ),
          ExpenseCategoryView(
            id: '01J0000000EXPCAT0000000002',
            name: 'إيجار',
            isActive: true,
            revision: 1,
            updatedAtMs: _nowMs,
          ),
          ExpenseCategoryView(
            id: '01J0000000EXPCAT0000000003',
            name: 'نقل وشحن',
            isActive: true,
            revision: 1,
            updatedAtMs: _nowMs,
          ),
        ];
        const recentExpenses = <CommittedExpense>[
          CommittedExpense(
            id: '01J0000000EXP0000000000001',
            expenseNo: 'EXP-D1-000012',
            branchId: _branchId,
            deviceId: _deviceId,
            deviceSeq: 12,
            deviceTimeMs: _nowMs - 1800000,
            businessDay: '20261216',
            createdBy: _memberId,
            cashierName: 'أحمد المالك',
            categoryId: '01J0000000EXPCAT0000000001',
            categoryName: 'كهرباء ومياه',
            source: ExpenseSource.drawer,
            shiftId: _shiftId,
            amount: 15000,
            note: 'فاتورة كهرباء الفرع',
            syncStatus: 'pending',
          ),
          CommittedExpense(
            id: '01J0000000EXP0000000000002',
            expenseNo: 'EXP-D1-000011',
            branchId: _branchId,
            deviceId: _deviceId,
            deviceSeq: 11,
            deviceTimeMs: _nowMs - 7200000,
            businessDay: '20261216',
            createdBy: _memberId,
            cashierName: 'أحمد المالك',
            categoryId: '01J0000000EXPCAT0000000002',
            categoryName: 'إيجار',
            source: ExpenseSource.safe,
            amount: 500000,
            note: 'إيجار شهر ديسمبر',
            syncStatus: 'synced',
          ),
        ];

        return GoldenTestGroup(
          columns: 1,
          children: [
            tashilScenario(
              name: 'ExpensesScreen (360dp RTL)',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: ProviderScope(
                overrides: [
                  enabledModulesProvider.overrideWithValue(AppModule.all),
                  deviceActivationProvider.overrideWith(
                    () => _StaticActivation(
                      DeviceActivationState.fromIdentity(identity),
                    ),
                  ),
                  memberSessionProvider.overrideWith(
                    () => _StaticSession(
                      const MemberSessionState(activeMember: member),
                    ),
                  ),
                  canViewExpensesProvider.overrideWithValue(true),
                  canCreateExpensesProvider.overrideWithValue(true),
                  activeShiftProvider.overrideWith(
                    (_) => Stream.value(openShift),
                  ),
                  activeExpenseCategoriesProvider.overrideWith(
                    (_) => Stream.value(categories),
                  ),
                  recentExpensesProvider.overrideWith(
                    (_) => Stream.value(recentExpenses),
                  ),
                  voidedExpenseIdsProvider.overrideWith(
                    (_) => Stream.value(const <String>{}),
                  ),
                ],
                child: const ExpensesScreen(),
              ),
            ),
          ],
        );
      },
    );
  });
}
