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
import 'package:tashil_erp/features/expenses/domain/expenses_report_models.dart';
import 'package:tashil_erp/features/expenses/presentation/expense_categories_screen.dart';
import 'package:tashil_erp/features/expenses/presentation/expenses_provider.dart';
import 'package:tashil_erp/features/expenses/presentation/expenses_report_screen.dart';
import 'package:tashil_erp/features/inventory/domain/stock_transfer_models.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_transfers_provider.dart';

import 'harness.dart';

const String _companyId = '01J0000000C0MPANY000000001';
const String _branchId = '01J0000000BRANCH0000000001';
const String _deviceId = '01J0000000DEV1CE0000000001';
const String _memberId = '01J0000000MEMBER0000000001';
const String _catElecId = '01J0000000EXPCAT0000000001';
const String _catRentId = '01J0000000EXPCAT0000000002';
const String _catShipId = '01J0000000EXPCAT0000000003';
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
  group('ExpensesReport & ExpenseCategories goldens (SUNMI V3, TAS2-48)', () {
    tashilBrightnessGoldenTests(
      description: 'ExpensesReportScreen & ExpenseCategoriesScreen RTL 360dp',
      fileNamePrefix: 'expenses_report_and_categories',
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
        const categories = <ExpenseCategoryView>[
          ExpenseCategoryView(
            id: _catElecId,
            name: 'كهرباء ومياه',
            isActive: true,
            revision: 1,
            updatedAtMs: _nowMs,
          ),
          ExpenseCategoryView(
            id: _catRentId,
            name: 'إيجار',
            isActive: true,
            revision: 1,
            updatedAtMs: _nowMs,
          ),
          ExpenseCategoryView(
            id: _catShipId,
            name: 'نقل وشحن',
            isActive: false,
            revision: 2,
            updatedAtMs: _nowMs,
          ),
        ];
        const sampleReport = ExpensesReportData(
          branchId: _branchId,
          fromBusinessDay: '20261216',
          toBusinessDay: '20261216',
          totalExpenses: 65000,
          drawerExpenses: 15000,
          safeExpenses: 50000,
          activeCount: 2,
          voidsCount: 0,
          byCategory: <ExpenseCategoryBreakdown>[
            ExpenseCategoryBreakdown(
              categoryId: _catRentId,
              categoryName: 'إيجار',
              netAmount: 50000,
              drawerAmount: 0,
              safeAmount: 50000,
              activeCount: 1,
              voidsCount: 0,
              shareBp: 7692,
            ),
            ExpenseCategoryBreakdown(
              categoryId: _catElecId,
              categoryName: 'كهرباء ومياه',
              netAmount: 15000,
              drawerAmount: 15000,
              safeAmount: 0,
              activeCount: 1,
              voidsCount: 0,
              shareBp: 2308,
            ),
          ],
          items: <CommittedExpense>[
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
              categoryId: _catElecId,
              categoryName: 'كهرباء ومياه',
              source: ExpenseSource.drawer,
              shiftId: '01J0000000SH1FT00000000001',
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
              categoryId: _catRentId,
              categoryName: 'إيجار',
              source: ExpenseSource.safe,
              amount: 50000,
              note: 'دفعة إيجار',
              syncStatus: 'synced',
            ),
          ],
        );

        const queryKey = (
          branchId: _branchId,
          fromBusinessDay: '20261216',
          toBusinessDay: '20261216',
          categoryIdFilter: null,
        );

        return GoldenTestGroup(
          columns: 2,
          children: [
            tashilScenario(
              name: 'ExpensesReportScreen (360dp RTL)',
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
                  activeCompanyBranchesProvider.overrideWith(
                    (_) => Stream.value(const <BranchOption>[]),
                  ),
                  allExpenseCategoriesProvider.overrideWith(
                    (_) => Stream.value(categories),
                  ),
                  expensesReportProvider(queryKey)
                      .overrideWith((_) => Stream.value(sampleReport)),
                ],
                child: const ExpensesReportScreen(
                  initialBusinessDayOverride: '20261216',
                ),
              ),
            ),
            tashilScenario(
              name: 'ExpenseCategoriesScreen (360dp RTL)',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: ProviderScope(
                overrides: [
                  enabledModulesProvider.overrideWithValue(AppModule.all),
                  canViewExpensesProvider.overrideWithValue(true),
                  activeCompanyBranchesProvider.overrideWith(
                    (_) => Stream.value(const <BranchOption>[]),
                  ),
                  canCreateExpensesProvider.overrideWithValue(true),
                  allExpenseCategoriesProvider.overrideWith(
                    (_) => Stream.value(categories),
                  ),
                ],
                child: const ExpenseCategoriesScreen(),
              ),
            ),
          ],
        );
      },
    );
  });
}
