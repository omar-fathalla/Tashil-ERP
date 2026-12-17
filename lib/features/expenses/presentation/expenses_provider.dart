import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/roles_permissions_provider.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/database/document_committer.dart';
import 'package:tashil_erp/core/sync/sync_provider.dart';
import 'package:tashil_erp/features/expenses/data/expense_service.dart';
import 'package:tashil_erp/features/expenses/domain/expense_models.dart';

bool _watchExpensePermission(Ref ref, String permission) {
  final enabledModules = ref.watch(enabledModulesProvider);
  if (!enabledModules.contains(AppModule.expenses)) return false;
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

/// Whether the active member can view expenses (`expenses` module enabled +
/// `owner`, `expenses.view`, or `expenses.create`).
final Provider<bool> canViewExpensesProvider = Provider<bool>(
  (ref) =>
      _watchExpensePermission(ref, AppPermission.expensesView) ||
      _watchExpensePermission(ref, AppPermission.expensesCreate),
);

/// Whether the active member can record or void expenses (`expenses` module
/// enabled + `owner` or `expenses.create`).
final Provider<bool> canCreateExpensesProvider = Provider<bool>(
  (ref) => _watchExpensePermission(ref, AppPermission.expensesCreate),
);

/// Offline-first [ExpenseService] wired with `AppDatabase`, [clockProvider],
/// [enabledModulesProvider], and background sync trigger (`TAS2-40`).
final Provider<ExpenseService> expenseServiceProvider =
    Provider<ExpenseService>((ref) {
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
      return ExpenseService(
        db,
        committer: committer,
        now: clock,
        enabledModules: () => ref.read(enabledModulesProvider),
      );
    });

/// Active company-wide expense categories pulled from Firestore.
final StreamProvider<List<ExpenseCategoryView>>
activeExpenseCategoriesProvider =
    StreamProvider.autoDispose<List<ExpenseCategoryView>>((ref) {
      return ref.watch(expenseServiceProvider).watchActiveCategories();
    });

/// Recent immutable expenses recorded on the activated branch.
final StreamProvider<List<CommittedExpense>> recentExpensesProvider =
    StreamProvider.autoDispose<List<CommittedExpense>>((ref) {
      final branchId = ref.watch(
        deviceActivationProvider.select((s) => s.identity?.branchId),
      );
      if (branchId == null || branchId.isEmpty) {
        return Stream<List<CommittedExpense>>.value(const <CommittedExpense>[]);
      }
      return ref
          .watch(expenseServiceProvider)
          .watchExpenses(branchId: branchId);
    });

/// Set of original expense ULIDs that already have an active void reversal.
final StreamProvider<Set<String>> voidedExpenseIdsProvider =
    StreamProvider.autoDispose<Set<String>>((ref) {
      final branchId = ref.watch(
        deviceActivationProvider.select((s) => s.identity?.branchId),
      );
      if (branchId == null || branchId.isEmpty) {
        return Stream<Set<String>>.value(const <String>{});
      }
      return ref.watch(expenseServiceProvider).watchVoidedExpenseIds(branchId);
    });
