import 'package:flutter/foundation.dart' show immutable;

/// Funding source for an immutable branch expense (`expenses/{id}`,
/// `docs/database/tashil-erp.dbml`, `TAS2-40`).
enum ExpenseSource {
  /// Paid out of the active register cash drawer (requires an open shift and
  /// reduces `ShiftCashSummary.expectedCash`).
  drawer('drawer', 'درج الكاش'),

  /// Paid out of the branch safe (does NOT touch any shift cash drawer).
  safe('safe', 'الخزنة');

  new(this.code, this.labelAr);

  final String code;
  final String labelAr;

  static ExpenseSource fromCode(String raw) => switch (raw) {
    'drawer' => ExpenseSource.drawer,
    'safe' => ExpenseSource.safe,
    _ => ExpenseSource.drawer,
  };
}

/// Domain exception raised by `ExpenseService` with Arabic user-facing message
/// and stable machine-readable [code].
class ExpenseException implements Exception {
  const new(this.messageAr, {required this.code});

  final String messageAr;
  final String code;

  @override
  String toString() => 'ExpenseException($code): $messageAr';
}

/// Read-only view of a pulled `expense_categories` reference row.
@immutable
class ExpenseCategoryView {
  const new({
    required this.id,
    required this.name,
    required this.isActive,
    required this.revision,
    required this.updatedAtMs,
  });

  final String id;
  final String name;
  final bool isActive;
  final int revision;
  final int updatedAtMs;
}

/// Read-only view of an immutable `expenses` document (`TAS2-40`).
@immutable
class CommittedExpense {
  const new({
    required this.id,
    required this.expenseNo,
    required this.branchId,
    required this.deviceId,
    required this.deviceSeq,
    required this.deviceTimeMs,
    required this.businessDay,
    required this.createdBy,
    required this.cashierName,
    required this.categoryId,
    required this.categoryName,
    required this.source,
    required this.amount,
    required this.syncStatus,
    this.shiftId,
    this.note,
    this.voidOfId,
  });

  final String id;
  final String expenseNo;
  final String branchId;
  final String deviceId;
  final int deviceSeq;
  final int deviceTimeMs;
  final String businessDay;
  final String createdBy;
  final String cashierName;
  final String categoryId;
  final String categoryName;
  final ExpenseSource source;
  final String? shiftId;

  /// Signed integer piastres (`> 0` expense, `< 0` immutable void reversal).
  final int amount;
  final String? note;
  final String? voidOfId;
  final String syncStatus;

  bool get isVoid => voidOfId != null && voidOfId!.trim().isNotEmpty;

  /// Absolute magnitude in integer piastres.
  int get absAmount => amount.abs();
}
