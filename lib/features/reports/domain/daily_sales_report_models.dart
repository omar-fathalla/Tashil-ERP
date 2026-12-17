import 'package:flutter/foundation.dart' show immutable;

/// Payment-method breakdown in exact integer piastres (`TAS2-26`).
@immutable
class DailySalesPaymentBreakdown {
  const new({this.cash = 0, this.card = 0, this.wallet = 0, this.credit = 0});

  final int cash;
  final int card;
  final int wallet;
  final int credit;

  int get total => cash + card + wallet + credit;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DailySalesPaymentBreakdown &&
          other.cash == cash &&
          other.card == card &&
          other.wallet == wallet &&
          other.credit == credit;

  @override
  int get hashCode => Object.hash(cash, card, wallet, credit);
}

/// Per-cashier sales & returns totals in exact integer piastres (`TAS2-26`).
@immutable
class DailySalesCashierBreakdown {
  const new({
    required this.memberId,
    required this.memberName,
    required this.salesCount,
    required this.salesTotal,
    required this.discountsTotal,
    required this.returnsCount,
    required this.returnsTotal,
  });

  final String memberId;
  final String memberName;
  final int salesCount;
  final int salesTotal;
  final int discountsTotal;
  final int returnsCount;
  final int returnsTotal;

  int get netSalesTotal => salesTotal - returnsTotal;
}

/// Offline-first daily (or date-range) sales report aggregated directly from
/// immutable Drift `sales` and `sale_returns` documents (`TAS2-26`, Step 12).
///
/// Formulas mirror `functions/src/projector/dailySummary.ts` 1-to-1 so local
/// device figures match `dailySummaries/{branchId}_{yyyyMMdd}` to the piastre:
/// - `returnsCount` = `voidsCount + partialReturnsCount`
/// - `returnsTotal` = `voidsTotal + partialReturnsTotal`
/// - `netSalesTotal` = `salesTotal - returnsTotal`
/// - `taxTotal` = `salesTaxTotal - returnsTaxTotal`
/// - `netRevenueExVat` = `netSalesTotal - taxTotal`
/// - `costTotal` = `salesCostTotal - returnsCostTotal` (restocked returns only)
/// - `grossProfit` = `netRevenueExVat - costTotal`
@immutable
class DailySalesReportData {
  const new({
    required this.branchId,
    required this.fromBusinessDay,
    required this.toBusinessDay,
    required this.salesCount,
    required this.returnsCount,
    required this.voidsCount,
    required this.partialReturnsCount,
    required this.grossTotal,
    required this.discountsTotal,
    required this.salesTaxTotal,
    required this.returnsTaxTotal,
    required this.salesTotal,
    required this.returnsTotal,
    required this.voidsTotal,
    required this.partialReturnsTotal,
    required this.salesCostTotal,
    required this.returnsCostTotal,
    required this.salesByPayment,
    required this.refundsByPayment,
    required this.byCashier,
    this.expensesTotal = 0,
    this.pendingSyncCount = 0,
  });

  factory empty({
    required String branchId,
    required String fromBusinessDay,
    required String toBusinessDay,
  }) => DailySalesReportData(
    branchId: branchId,
    fromBusinessDay: fromBusinessDay,
    toBusinessDay: toBusinessDay,
    salesCount: 0,
    returnsCount: 0,
    voidsCount: 0,
    partialReturnsCount: 0,
    grossTotal: 0,
    discountsTotal: 0,
    salesTaxTotal: 0,
    returnsTaxTotal: 0,
    salesTotal: 0,
    returnsTotal: 0,
    voidsTotal: 0,
    partialReturnsTotal: 0,
    salesCostTotal: 0,
    returnsCostTotal: 0,
    salesByPayment: const DailySalesPaymentBreakdown(),
    refundsByPayment: const DailySalesPaymentBreakdown(),
    byCashier: const <DailySalesCashierBreakdown>[],
  );

  final String branchId;
  final String fromBusinessDay;
  final String toBusinessDay;
  final int salesCount;
  final int returnsCount;
  final int voidsCount;
  final int partialReturnsCount;
  final int grossTotal;
  final int discountsTotal;
  final int salesTaxTotal;
  final int returnsTaxTotal;
  final int salesTotal;
  final int returnsTotal;
  final int voidsTotal;
  final int partialReturnsTotal;
  final int salesCostTotal;
  final int returnsCostTotal;
  final DailySalesPaymentBreakdown salesByPayment;
  final DailySalesPaymentBreakdown refundsByPayment;
  final List<DailySalesCashierBreakdown> byCashier;

  /// Net expenses (regular minus voids) for the same branch and business day
  /// range in integer piastres (`TAS2-48`).
  final int expensesTotal;
  final int pendingSyncCount;

  bool get isSingleDay => fromBusinessDay == toBusinessDay;
  bool get isEmpty =>
      salesCount == 0 && returnsCount == 0 && expensesTotal == 0;

  int get taxTotal => salesTaxTotal - returnsTaxTotal;
  int get netSalesTotal => salesTotal - returnsTotal;
  int get netRevenueExVat => netSalesTotal - taxTotal;
  int get costTotal => salesCostTotal - returnsCostTotal;
  int get grossProfit => netRevenueExVat - costTotal;

  /// Net profit (`صافي الربح = إجمالي الربح − المصروفات`) in integer piastres
  /// (`TAS2-48`, `docs/plan/steps/14-expenses.md`).
  int get netProfit => grossProfit - expensesTotal;

  DailySalesPaymentBreakdown get byPayment => DailySalesPaymentBreakdown(
    cash: salesByPayment.cash - refundsByPayment.cash,
    card: salesByPayment.card - refundsByPayment.card,
    wallet: salesByPayment.wallet - refundsByPayment.wallet,
    credit: salesByPayment.credit - refundsByPayment.credit,
  );
}

/// Availability status of the optional online server summary comparison row.
enum ServerDailySummaryStatus {
  /// Server figures loaded from `dailySummaries/{branchId}_{yyyyMMdd}`.
  loaded,

  /// Online check succeeded but no server summary document exists yet for this
  /// range (e.g. zero synced sales or pending first push).
  empty,

  /// Offline, `reports` module disabled, or Firestore rules denied read.
  /// The UI hides the server row gracefully without showing an error banner.
  unavailable,
}

/// Server-aggregated `dailySummaries` totals fetched online for comparison
/// against the local Drift report (`docs/plan/steps/12-daily-report.md`).
@immutable
class ServerDailySummarySnapshot {
  const new({
    required this.status,
    this.daysCount = 0,
    this.salesCount = 0,
    this.returnsCount = 0,
    this.grossTotal = 0,
    this.discountsTotal = 0,
    this.taxTotal = 0,
    this.salesTotal = 0,
    this.returnsTotal = 0,
    this.netSalesTotal = 0,
    this.costTotal = 0,
    this.grossProfit = 0,
    this.expensesTotal = 0,
    this.byPayment = const DailySalesPaymentBreakdown(),
  });

  const new unavailable()
    : status = ServerDailySummaryStatus.unavailable,
      daysCount = 0,
      salesCount = 0,
      returnsCount = 0,
      grossTotal = 0,
      discountsTotal = 0,
      taxTotal = 0,
      salesTotal = 0,
      returnsTotal = 0,
      netSalesTotal = 0,
      costTotal = 0,
      grossProfit = 0,
      expensesTotal = 0,
      byPayment = const DailySalesPaymentBreakdown();

  const new empty()
    : status = ServerDailySummaryStatus.empty,
      daysCount = 0,
      salesCount = 0,
      returnsCount = 0,
      grossTotal = 0,
      discountsTotal = 0,
      taxTotal = 0,
      salesTotal = 0,
      returnsTotal = 0,
      netSalesTotal = 0,
      costTotal = 0,
      grossProfit = 0,
      expensesTotal = 0,
      byPayment = const DailySalesPaymentBreakdown();

  final ServerDailySummaryStatus status;
  final int daysCount;
  final int salesCount;
  final int returnsCount;
  final int grossTotal;
  final int discountsTotal;
  final int taxTotal;
  final int salesTotal;
  final int returnsTotal;
  final int netSalesTotal;
  final int costTotal;
  final int grossProfit;
  final int expensesTotal;
  final DailySalesPaymentBreakdown byPayment;

  int get netProfit => grossProfit - expensesTotal;

  bool get isVisible => status != ServerDailySummaryStatus.unavailable;

  bool matchesLocal(DailySalesReportData local) =>
      salesCount == local.salesCount &&
      returnsCount == local.returnsCount &&
      salesTotal == local.salesTotal &&
      returnsTotal == local.returnsTotal &&
      netSalesTotal == local.netSalesTotal &&
      expensesTotal == local.expensesTotal;
}

/// Complete data bundle rendered to the 58mm thermal daily sales report slip.
@immutable
class DailySalesPrintDocument {
  const new({
    required this.report,
    required this.storeName,
    required this.printedAtLabel,
    this.storeSubtitle,
    this.branchName,
    this.printedByName,
    this.includeProfit = false,
  });

  final DailySalesReportData report;
  final String storeName;
  final String? storeSubtitle;
  final String? branchName;
  final String? printedByName;
  final String printedAtLabel;
  final bool includeProfit;
}

/// Formats a Cairo `yyyyMMdd` business day into a clean Western-digit display
/// date (`yyyy-MM-dd`).
String formatBusinessDayDisplay(String businessDay) {
  if (businessDay.length == 8) {
    final y = businessDay.substring(0, 4);
    final m = businessDay.substring(4, 6);
    final d = businessDay.substring(6, 8);
    return '$y-$m-$d';
  }
  return businessDay;
}

/// Formats a [DateTime] (calendar year/month/day) as `yyyyMMdd`.
String formatCalendarBusinessDay(DateTime date) {
  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '$y$m$d';
}

/// Parses a `yyyyMMdd` string into a local calendar [DateTime].
DateTime parseBusinessDayDate(String businessDay) {
  if (businessDay.length == 8) {
    final y = int.tryParse(businessDay.substring(0, 4));
    final m = int.tryParse(businessDay.substring(4, 6));
    final d = int.tryParse(businessDay.substring(6, 8));
    if (y != null && m != null && d != null) {
      return DateTime(y, m, d);
    }
  }
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

/// Enumerates every inclusive `yyyyMMdd` business day between
/// [fromBusinessDay] and [toBusinessDay] (capped at [maxDays]).
List<String> enumerateBusinessDays(
  String fromBusinessDay,
  String toBusinessDay, {
  int maxDays = 90,
}) {
  final start = parseBusinessDayDate(fromBusinessDay);
  final end = parseBusinessDayDate(toBusinessDay);
  if (end.isBefore(start)) {
    return <String>[fromBusinessDay];
  }
  final days = <String>[];
  var cursor = start;
  while (!cursor.isAfter(end) && days.length < maxDays) {
    days.add(formatCalendarBusinessDay(cursor));
    cursor = DateTime(cursor.year, cursor.month, cursor.day + 1);
  }
  return days;
}
