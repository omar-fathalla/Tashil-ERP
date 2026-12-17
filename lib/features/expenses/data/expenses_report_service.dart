import 'package:drift/drift.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/money/money_math.dart';
import 'package:tashil_erp/features/expenses/domain/expense_models.dart';
import 'package:tashil_erp/features/expenses/domain/expenses_report_models.dart';

const List<String> _rejectedSyncStatuses = <String>[
  'failed',
  'conflict',
  'poison',
];

/// Offline-first branch expenses report service aggregating local Drift
/// `expenses` by category and date range (`TAS2-48`).
class ExpensesReportService {
  const new(this._db);

  final AppDatabase _db;

  /// Computes [ExpensesReportData] for [branchId] across inclusive Cairo
  /// business days `[fromBusinessDay, toBusinessDay]` with optional
  /// [categoryIdFilter].
  Future<ExpensesReportData> getReport({
    required String branchId,
    required String fromBusinessDay,
    required String toBusinessDay,
    String? categoryIdFilter,
  }) async {
    final cleanFilter = categoryIdFilter?.trim().isEmpty ?? true
        ? null
        : categoryIdFilter!.trim();

    if (branchId.trim().isEmpty) {
      return ExpensesReportData.empty(
        branchId: branchId,
        fromBusinessDay: fromBusinessDay,
        toBusinessDay: toBusinessDay,
        categoryIdFilter: cleanFilter,
      );
    }

    final normalizedFrom = fromBusinessDay.compareTo(toBusinessDay) <= 0
        ? fromBusinessDay
        : toBusinessDay;
    final normalizedTo = fromBusinessDay.compareTo(toBusinessDay) <= 0
        ? toBusinessDay
        : fromBusinessDay;

    final query = _db.select(_db.expenses)
      ..where((t) {
        var pred =
            t.branchId.equals(branchId) &
            t.businessDay.isBiggerOrEqualValue(normalizedFrom) &
            t.businessDay.isSmallerOrEqualValue(normalizedTo) &
            t.syncStatus.isNotIn(_rejectedSyncStatuses);
        if (cleanFilter != null) {
          pred = pred & t.categoryId.equals(cleanFilter);
        }
        return pred;
      })
      ..orderBy(<OrderingTerm Function(Expenses)>[
        (t) => OrderingTerm.desc(t.deviceTime),
        (t) => OrderingTerm.desc(t.deviceSeq),
      ]);

    final rows = await query.get();
    var totalExpenses = 0;
    var drawerExpenses = 0;
    var safeExpenses = 0;
    var activeCount = 0;
    var voidsCount = 0;

    final byCatAcc = <String, _CatAcc>{};
    final items = <CommittedExpense>[];

    for (final r in rows) {
      final source = ExpenseSource.fromCode(r.source);
      final isVoid = r.voidOfId != null && r.voidOfId!.trim().isNotEmpty;

      totalExpenses += r.amount;
      if (source == ExpenseSource.drawer) {
        drawerExpenses += r.amount;
      } else {
        safeExpenses += r.amount;
      }
      if (isVoid) {
        voidsCount++;
      } else {
        activeCount++;
      }

      final acc = byCatAcc.putIfAbsent(
        r.categoryId,
        () => _CatAcc(categoryName: r.categoryName),
      )..netAmount += r.amount;
      if (source == ExpenseSource.drawer) {
        acc.drawerAmount += r.amount;
      } else {
        acc.safeAmount += r.amount;
      }
      if (isVoid) {
        acc.voidsCount++;
      } else {
        acc.activeCount++;
      }

      items.add(
        CommittedExpense(
          id: r.id,
          expenseNo: r.expenseNo,
          branchId: r.branchId,
          deviceId: r.deviceId,
          deviceSeq: r.deviceSeq,
          deviceTimeMs: r.deviceTime,
          businessDay: r.businessDay,
          createdBy: r.createdBy,
          cashierName: r.cashierName,
          categoryId: r.categoryId,
          categoryName: r.categoryName,
          source: source,
          shiftId: r.shiftId,
          amount: r.amount,
          note: r.note,
          voidOfId: r.voidOfId,
          syncStatus: r.syncStatus,
        ),
      );
    }

    final positiveTotal = totalExpenses > 0 ? totalExpenses : 0;
    final byCategory =
        byCatAcc.entries
            .map((e) {
              final net = e.value.netAmount;
              final shareBp = positiveTotal > 0 && net > 0
                  ? roundMulDiv(net, 10000, positiveTotal)
                  : 0;
              return ExpenseCategoryBreakdown(
                categoryId: e.key,
                categoryName: e.value.categoryName,
                netAmount: net,
                drawerAmount: e.value.drawerAmount,
                safeAmount: e.value.safeAmount,
                activeCount: e.value.activeCount,
                voidsCount: e.value.voidsCount,
                shareBp: shareBp,
              );
            })
            .toList(growable: false)
          ..sort((a, b) {
            final amtCmp = b.netAmount.compareTo(a.netAmount);
            if (amtCmp != 0) return amtCmp;
            return a.categoryName.compareTo(b.categoryName);
          });

    return ExpensesReportData(
      branchId: branchId,
      fromBusinessDay: normalizedFrom,
      toBusinessDay: normalizedTo,
      categoryIdFilter: cleanFilter,
      totalExpenses: totalExpenses,
      drawerExpenses: drawerExpenses,
      safeExpenses: safeExpenses,
      activeCount: activeCount,
      voidsCount: voidsCount,
      byCategory: byCategory,
      items: items,
    );
  }

  /// Watches [ExpensesReportData] reactively whenever `expenses` rows change.
  Stream<ExpensesReportData> watchReport({
    required String branchId,
    required String fromBusinessDay,
    required String toBusinessDay,
    String? categoryIdFilter,
  }) {
    final normalizedFrom = fromBusinessDay.compareTo(toBusinessDay) <= 0
        ? fromBusinessDay
        : toBusinessDay;
    final normalizedTo = fromBusinessDay.compareTo(toBusinessDay) <= 0
        ? toBusinessDay
        : fromBusinessDay;

    return _db
        .customSelect(
          'SELECT COUNT(*) AS c FROM expenses '
          'WHERE branch_id = ? AND business_day >= ? AND business_day <= ?',
          variables: <Variable<Object>>[
            Variable.withString(branchId),
            Variable.withString(normalizedFrom),
            Variable.withString(normalizedTo),
          ],
          readsFrom: <TableInfo<Table, Object?>>{_db.expenses},
        )
        .watch()
        .asyncMap(
          (_) => getReport(
            branchId: branchId,
            fromBusinessDay: normalizedFrom,
            toBusinessDay: normalizedTo,
            categoryIdFilter: categoryIdFilter,
          ),
        );
  }
}

class _CatAcc {
  new({required this.categoryName});

  final String categoryName;
  int netAmount = 0;
  int drawerAmount = 0;
  int safeAmount = 0;
  int activeCount = 0;
  int voidsCount = 0;
}
