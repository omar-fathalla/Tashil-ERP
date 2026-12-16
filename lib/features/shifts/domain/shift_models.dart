import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable;

/// Standard Egyptian pound banknotes in integer piastres (highest to lowest)
/// for optional denomination counting when closing a shift (`TAS2-35` AC #3).
const List<int> kEgyptianBanknotesPiastres = <int>[
  20000, // 200 EGP
  10000, // 100 EGP
  5000, // 50 EGP
  2000, // 20 EGP
  1000, // 10 EGP
  500, // 5 EGP
  100, // 1 EGP
];

/// Derived lifecycle status of a shift (`core-schema §1.7`).
///
/// Never mutated on `shifts/{id}` — derived from whether an active
/// `shiftCloses/{shiftId}` document exists.
enum ShiftStatus {
  open('open', 'مفتوحة'),
  closed('closed', 'مغلقة');

  new(this.code, this.labelAr);

  final String code;
  final String labelAr;
}

/// Domain exception raised by `ShiftService` with Arabic user-facing message
/// and stable machine-readable [code].
class ShiftException implements Exception {
  const new(this.messageAr, {required this.code});

  final String messageAr;
  final String code;

  @override
  String toString() => 'ShiftException($code): $messageAr';
}

/// Live or closed cash-drawer summary for one shift, computed exclusively from
/// source documents (`sales`, `sale_returns`, and future `cash_movements` /
/// `expenses`) in integer piastres (`tashil-erp.dbml`, `TAS2-35`).
@immutable
class ShiftCashSummary {
  const new({
    required this.openingCash,
    this.cashSalesNet = 0,
    this.cardSales = 0,
    this.walletSales = 0,
    this.creditSales = 0,
    this.discountsTotal = 0,
    this.taxTotal = 0,
    this.cashRefunds = 0,
    this.cardRefunds = 0,
    this.walletRefunds = 0,
    this.creditRefunds = 0,
    this.cashIn = 0,
    this.cashOut = 0,
    this.cashVoucherReceipts = 0,
    this.cashVoucherPayments = 0,
    this.cashExpenses = 0,
    this.salesCount = 0,
    this.returnsCount = 0,
    this.voidsCount = 0,
    this.partialReturnsCount = 0,
    this.cashInCount = 0,
    this.cashOutCount = 0,
    this.voucherReceiptsCount = 0,
    this.voucherPaymentsCount = 0,
  });

  final int openingCash;

  /// Net cash received from sales (`cash tender - changeDue`), piastres.
  final int cashSalesNet;
  final int cardSales;
  final int walletSales;
  final int creditSales;

  /// Total line + invoice discounts across committed sales in this shift,
  /// in integer piastres (`TAS2-45`).
  final int discountsTotal;

  /// Net VAT across committed sales minus returns in this shift, in piastres.
  final int taxTotal;

  /// Cash refunded from the drawer on voids and partial returns, piastres.
  final int cashRefunds;
  final int cardRefunds;
  final int walletRefunds;
  final int creditRefunds;

  /// Manual drawer deposits (`cash_in`, `TAS2-44`), piastres.
  final int cashIn;

  /// Manual drawer withdrawals (`cash_out`, `TAS2-44`), piastres.
  final int cashOut;

  /// Cash customer receipt vouchers received into the drawer (`TAS2-46`),
  /// piastres.
  final int cashVoucherReceipts;

  /// Cash supplier payment vouchers paid out of the drawer (`TAS2-46`),
  /// piastres.
  final int cashVoucherPayments;

  /// Cash expenses paid from the drawer (`expenses`, Step 14), piastres.
  final int cashExpenses;

  final int salesCount;
  final int returnsCount;
  final int voidsCount;
  final int partialReturnsCount;
  final int cashInCount;
  final int cashOutCount;
  final int voucherReceiptsCount;
  final int voucherPaymentsCount;

  /// Expected cash inside the physical drawer in integer piastres:
  /// `openingCash + cashSalesNet - cashRefunds + cashIn - cashOut`
  /// `+ cashVoucherReceipts - cashVoucherPayments - cashExpenses`.
  int get expectedCash =>
      openingCash +
      cashSalesNet -
      cashRefunds +
      cashIn -
      cashOut +
      cashVoucherReceipts -
      cashVoucherPayments -
      cashExpenses;

  /// Gross sales across all tenders before returns, in piastres.
  int get grossSales => cashSalesNet + cardSales + walletSales + creditSales;

  /// Total refunds across all tenders, in piastres.
  int get totalRefunds =>
      cashRefunds + cardRefunds + walletRefunds + creditRefunds;

  /// Net sales across all tenders after returns, in piastres.
  int get netSales => grossSales - totalRefunds;
}

/// Read-only view combining an immutable `shifts/{id}` open document with its
/// optional immutable `shiftCloses/{id}` close document (`TAS2-35`).
@immutable
class ShiftView {
  const new({
    required this.id,
    required this.branchId,
    required this.deviceId,
    required this.openedBy,
    required this.cashierName,
    required this.openedAtMs,
    required this.businessDay,
    required this.openingCash,
    required this.openSyncStatus,
    this.openNotes,
    this.closedAtMs,
    this.closedBy,
    this.cashSalesNet = 0,
    this.cashRefunds = 0,
    this.cashIn = 0,
    this.cashOut = 0,
    this.cashExpenses = 0,
    this.expectedCash,
    this.countedCash,
    this.difference,
    this.denominations = const <int, int>{},
    this.closeNotes,
    this.closeSyncStatus,
  });

  final String id;
  final String branchId;
  final String deviceId;
  final String openedBy;
  final String cashierName;
  final int openedAtMs;
  final String businessDay;
  final int openingCash;
  final String openSyncStatus;
  final String? openNotes;

  final int? closedAtMs;
  final String? closedBy;
  final int cashSalesNet;
  final int cashRefunds;
  final int cashIn;
  final int cashOut;
  final int cashExpenses;
  final int? expectedCash;
  final int? countedCash;
  final int? difference;
  final Map<int, int> denominations;
  final String? closeNotes;
  final String? closeSyncStatus;

  bool get isClosed => closedAtMs != null;
  bool get isOpen => !isClosed;
  ShiftStatus get status => isClosed ? ShiftStatus.closed : ShiftStatus.open;

  /// Effective sync status for UI display (shows pending when closed offline).
  String get effectiveSyncStatus => closeSyncStatus ?? openSyncStatus;
}

/// Direction of a manual cash-drawer movement during an open shift
/// (`cashMovements/{id}`, `tashil-erp.dbml`, `TAS2-44`).
enum CashMovementType {
  cashIn('cash_in', 'إيداع'),
  cashOut('cash_out', 'سحب');

  new(this.code, this.labelAr);

  final String code;
  final String labelAr;

  static CashMovementType parse(String raw) =>
      raw == cashOut.code ? cashOut : cashIn;
}

/// Immutable committed manual cash-drawer deposit (`cash_in`) or withdrawal
/// (`cash_out`) linked to an open shift (`TAS2-44`).
@immutable
class CashMovementView {
  const new({
    required this.id,
    required this.shiftId,
    required this.branchId,
    required this.deviceId,
    required this.type,
    required this.amount,
    required this.reason,
    required this.createdBy,
    required this.deviceTimeMs,
    required this.businessDay,
    required this.syncStatus,
    this.approvedBy,
  });

  final String id;
  final String shiftId;
  final String branchId;
  final String deviceId;
  final CashMovementType type;

  /// Positive amount in integer piastres.
  final int amount;
  final String reason;
  final String createdBy;
  final String? approvedBy;
  final int deviceTimeMs;
  final String businessDay;
  final String syncStatus;
}

/// Complete immutable end-of-shift Z-Report payload (`TAS2-45`), combining
/// `shifts/{id}`, `shiftCloses/{id}`, linked `sales`, `sale_returns`, and
/// `cash_movements` in integer piastres.
@immutable
class ShiftZReportData {
  const new({
    required this.shift,
    required this.summary,
    required this.storeName,
    this.storeSubtitle,
    this.closedByName,
    this.movements = const <CashMovementView>[],
    this.isCopy = false,
  });

  final ShiftView shift;
  final ShiftCashSummary summary;
  final String storeName;
  final String? storeSubtitle;
  final String? closedByName;
  final List<CashMovementView> movements;
  final bool isCopy;

  /// Deterministic Z-Report code printed on the 58mm slip (Western ASCII).
  String get reportNo {
    final suffix = shift.id.length >= 6
        ? shift.id.substring(shift.id.length - 6)
        : shift.id;
    return 'Z-${shift.businessDay}-$suffix';
  }

  /// Expected drawer cash from the immutable close snapshot when closed, or
  /// live summary otherwise.
  int get expectedCash => shift.expectedCash ?? summary.expectedCash;

  /// Actual counted drawer cash from the close snapshot (0 if not yet closed).
  int get countedCash => shift.countedCash ?? 0;

  /// Variance (`countedCash - expectedCash`): `< 0` shortage, `> 0` overage.
  int get difference => shift.difference ?? (countedCash - expectedCash);

  ShiftZReportData copyWith({bool? isCopy}) => ShiftZReportData(
    shift: shift,
    summary: summary,
    storeName: storeName,
    storeSubtitle: storeSubtitle,
    closedByName: closedByName,
    movements: movements,
    isCopy: isCopy ?? this.isCopy,
  );
}

/// Computes the exact integer piastre sum of banknote denomination counts
/// (`denominationPiastres -> count`).
int computeDenominationTotalPiastres(Map<int, int> counts) {
  var total = 0;
  for (final entry in counts.entries) {
    if (entry.key > 0 && entry.value > 0) {
      total += entry.key * entry.value;
    }
  }
  return total;
}

/// Converts a denomination map to canonical JSON-safe `<String, int>` sorted by
/// denomination descending (omitting zero counts), or `null` if empty.
Map<String, int>? normalizeDenominationsPayload(Map<int, int>? counts) {
  if (counts == null || counts.isEmpty) return null;
  final entries = counts.entries.where((e) => e.value > 0).toList()
    ..sort((a, b) => b.key.compareTo(a.key));
  if (entries.isEmpty) return null;
  return <String, int>{for (final e in entries) '${e.key}': e.value};
}

/// Encodes normalized denominations to JSON string, or `null` when empty.
String? encodeDenominationsJson(Map<int, int>? counts) {
  final map = normalizeDenominationsPayload(counts);
  if (map == null) return null;
  return jsonEncode(map);
}

/// Decodes persisted `shift_closes.denominationsJson` back into `<int, int>`.
Map<int, int> decodeDenominationsJson(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const <int, int>{};
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<Object?, Object?>) return const <int, int>{};
    final out = <int, int>{};
    for (final entry in decoded.entries) {
      final denom = int.tryParse('${entry.key}');
      final count = entry.value is num ? (entry.value! as num).toInt() : null;
      if (denom != null && denom > 0 && count != null && count > 0) {
        out[denom] = count;
      }
    }
    return Map<int, int>.unmodifiable(out);
  } on FormatException {
    return const <int, int>{};
  }
}
