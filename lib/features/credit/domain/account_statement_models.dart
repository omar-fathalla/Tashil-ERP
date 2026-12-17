import 'package:flutter/foundation.dart' show immutable;
import 'package:tashil_erp/features/parties/domain/party_models.dart';

/// Canonical source document types in a party account statement (`TAS2-47`,
/// `docs/database/tashil-erp.dbml` `account_entries.source_type`).
enum StatementSourceType {
  sale('SALE', 'فاتورة بيع آجل'),
  saleReturn('SALE_RETURN', 'مرتجع مبيعات'),
  purchase('PURCHASE', 'فاتورة شراء آجل'),
  purchaseReturn('PURCHASE_RETURN', 'مرتجع مشتريات'),
  purchaseVoid('PURCHASE_VOID', 'إلغاء شراء'),
  voucher('VOUCHER', 'سند'),
  opening('OPENING', 'رصيد افتتاحي');

  new(this.code, this.defaultLabelAr);

  final String code;
  final String defaultLabelAr;

  static StatementSourceType fromCode(String raw) {
    final upper = raw.trim().toUpperCase();
    for (final value in values) {
      if (value.code == upper) return value;
    }
    return StatementSourceType.opening;
  }
}

/// Filter options for debt aging buckets (`docs/plan/steps/13-credit.md`).
enum AgingBucketFilter {
  all('الكل'),
  days0to30('0–30'),
  days31to60('31–60'),
  days61to90('61–90'),
  over90('+90');

  new(this.labelAr);

  final String labelAr;
}

/// One chronological ledger entry for a customer or supplier (`TAS2-47`).
///
/// Sign convention (`docs/database/tashil-erp.dbml`):
/// - `deltaBalance = debit - credit`.
/// - `+` means they owe us (customer receivable / supplier debit).
/// - `-` means we owe them (supplier payable / customer advance).
@immutable
class AccountStatementEntry {
  const new({
    required this.entryId,
    required this.sourceType,
    required this.sourceId,
    required this.referenceNo,
    required this.descriptionAr,
    required this.occurredAtMs,
    required this.businessDay,
    required this.debit,
    required this.credit,
    this.isFromCloud = false,
  });

  /// Deterministic ID matching `accountEntries/{sourceType}_{sourceId}`.
  final String entryId;
  final StatementSourceType sourceType;
  final String sourceId;
  final String referenceNo;
  final String descriptionAr;

  /// Epoch milliseconds UTC.
  final int occurredAtMs;

  /// Business day in `Africa/Cairo` formatted as `yyyyMMdd`.
  final String businessDay;

  /// Positive debit amount in integer piastres (`>= 0`).
  final int debit;

  /// Positive credit amount in integer piastres (`>= 0`).
  final int credit;

  /// `true` when hydrated from cloud `accountEntries` rather than local Drift.
  final bool isFromCloud;

  int get deltaBalance => debit - credit;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AccountStatementEntry &&
          entryId == other.entryId &&
          sourceType == other.sourceType &&
          sourceId == other.sourceId &&
          referenceNo == other.referenceNo &&
          descriptionAr == other.descriptionAr &&
          occurredAtMs == other.occurredAtMs &&
          businessDay == other.businessDay &&
          debit == other.debit &&
          credit == other.credit &&
          isFromCloud == other.isFromCloud;

  @override
  int get hashCode => Object.hash(
    entryId,
    sourceType,
    sourceId,
    referenceNo,
    descriptionAr,
    occurredAtMs,
    businessDay,
    debit,
    credit,
    isFromCloud,
  );
}

/// A statement line paired with its cumulative signed [runningBalance].
@immutable
class AccountStatementRow {
  const new({required this.entry, required this.runningBalance});

  final AccountStatementEntry entry;

  /// Signed ledger balance after this entry, in integer piastres.
  final int runningBalance;
}

/// Complete party account statement over `[fromBusinessDay, toBusinessDay]`.
@immutable
class PartyAccountStatement {
  const new({
    required this.partyKind,
    required this.partyId,
    required this.partyName,
    required this.partyPhone,
    required this.fromBusinessDay,
    required this.toBusinessDay,
    required this.openingBalance,
    required this.totalDebit,
    required this.totalCredit,
    required this.closingBalance,
    required this.currentEffectiveBalance,
    required this.rows,
    this.includesCloudHistory = false,
    this.isHistoryIncomplete = false,
    this.isBranchScoped = false,
  });

  final PartyKind partyKind;
  final String partyId;
  final String partyName;
  final String partyPhone;
  final String fromBusinessDay;
  final String toBusinessDay;

  /// Signed balance immediately before [fromBusinessDay], in integer piastres.
  final int openingBalance;

  /// Sum of debits within `[fromBusinessDay, toBusinessDay]`.
  final int totalDebit;

  /// Sum of credits within `[fromBusinessDay, toBusinessDay]`.
  final int totalCredit;

  /// Signed balance at end of `[fromBusinessDay, toBusinessDay]`.
  final int closingBalance;

  /// Current overall effective party balance (company-wide, including entries
  /// after [toBusinessDay] or in other branches).
  final int currentEffectiveBalance;

  final List<AccountStatementRow> rows;
  final bool includesCloudHistory;

  /// `true` when cloud history pagination reached the hard safety cap and
  /// older/newer entries within the requested window could not all be loaded.
  final bool isHistoryIncomplete;

  /// `true` when the statement is filtered to a single branch rather than
  /// company-wide (so [openingBalance]/[closingBalance] reflect only this
  /// branch's entries and are never reconciled against the company-wide
  /// [currentEffectiveBalance]).
  final bool isBranchScoped;
}

/// Four-bucket integer-piastre debt aging breakdown (`docs/plan/steps/13-credit.md`):
/// `0–30`, `31–60`, `61–90`, and `90+` days.
@immutable
class AgingBuckets {
  const new({
    this.days0to30 = 0,
    this.days31to60 = 0,
    this.days61to90 = 0,
    this.over90 = 0,
  });

  static const AgingBuckets zero = AgingBuckets();

  final int days0to30;
  final int days31to60;
  final int days61to90;
  final int over90;

  /// Combined amount aged over 60 days (`31–60` excluded; `61–90` + `90+`).
  int get over60 => days61to90 + over90;

  /// Total outstanding debt across all four buckets.
  int get total => days0to30 + days31to60 + days61to90 + over90;

  bool get hasDebt => total > 0;

  int amountForFilter(AgingBucketFilter filter) => switch (filter) {
    AgingBucketFilter.all => total,
    AgingBucketFilter.days0to30 => days0to30,
    AgingBucketFilter.days31to60 => days31to60,
    AgingBucketFilter.days61to90 => days61to90,
    AgingBucketFilter.over90 => over90,
  };

  AgingBuckets operator +(AgingBuckets other) => AgingBuckets(
    days0to30: days0to30 + other.days0to30,
    days31to60: days31to60 + other.days31to60,
    days61to90: days61to90 + other.days61to90,
    over90: over90 + other.over90,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AgingBuckets &&
          days0to30 == other.days0to30 &&
          days31to60 == other.days31to60 &&
          days61to90 == other.days61to90 &&
          over90 == other.over90;

  @override
  int get hashCode => Object.hash(days0to30, days31to60, days61to90, over90);
}

/// One party row in the debt aging list (`TAS2-47`).
@immutable
class PartyAgingItem {
  const new({
    required this.partyKind,
    required this.partyId,
    required this.partyName,
    required this.partyPhone,
    required this.effectiveBalance,
    required this.outstandingDebt,
    required this.buckets,
    required this.oldestUnpaidDays,
    this.unclassifiedPiastres = 0,
  });

  final PartyKind partyKind;
  final String partyId;
  final String partyName;
  final String partyPhone;

  /// Signed party balance (`+` customer owes us, `-` we owe supplier).
  final int effectiveBalance;

  /// Positive outstanding debt in integer piastres (`> 0`).
  final int outstandingDebt;

  final AgingBuckets buckets;

  /// Age in calendar days of the oldest unpaid bucket/charge (`>= 0`).
  final int oldestUnpaidDays;

  /// Portion of [outstandingDebt] not backed by itemized local entries (e.g.
  /// opening/migrated balance or unsynced cloud history from another device).
  final int unclassifiedPiastres;
}

/// Complete debt aging & receivables/payables totals report (`TAS2-47`).
@immutable
class DebtAgingReport {
  const new({
    required this.asOfBusinessDay,
    required this.totalReceivablePiastres,
    required this.totalPayablePiastres,
    required this.customerItems,
    required this.supplierItems,
    required this.customerTotals,
    required this.supplierTotals,
  });

  final String asOfBusinessDay;

  /// Total owed to us by customers (`إجمالي المستحق لنا`), integer piastres.
  final int totalReceivablePiastres;

  /// Total owed by us to suppliers (`إجمالي المستحق علينا`), integer piastres.
  final int totalPayablePiastres;

  final List<PartyAgingItem> customerItems;
  final List<PartyAgingItem> supplierItems;
  final AgingBuckets customerTotals;
  final AgingBuckets supplierTotals;

  /// Net credit position (`receivable - payable`), integer piastres.
  int get netCreditPositionPiastres =>
      totalReceivablePiastres - totalPayablePiastres;
}

/// Parses a `yyyyMMdd` business day into a UTC calendar date.
DateTime? parseBusinessDayUtc(String yyyyMmDd) {
  final clean = yyyyMmDd.trim();
  if (clean.length != 8) return null;
  final year = int.tryParse(clean.substring(0, 4));
  final month = int.tryParse(clean.substring(4, 6));
  final day = int.tryParse(clean.substring(6, 8));
  if (year == null || month == null || day == null) return null;
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  final dt = DateTime.utc(year, month, day);
  if (dt.year != year || dt.month != month || dt.day != day) return null;
  return dt;
}

/// Formats a UTC calendar date as `yyyyMMdd`.
String formatBusinessDayCompact(DateTime date) {
  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '$y$m$d';
}

/// Formats `yyyyMMdd` as `YYYY-MM-DD` (Western digits).
String formatBusinessDayDisplay(String yyyyMmDd) {
  final clean = yyyyMmDd.trim();
  if (clean.length != 8) return clean;
  return '${clean.substring(0, 4)}-${clean.substring(4, 6)}-'
      '${clean.substring(6, 8)}';
}

/// Shifts a `yyyyMMdd` business day by [deltaDays] calendar days.
String shiftBusinessDay(String yyyyMmDd, int deltaDays) {
  final parsed = parseBusinessDayUtc(yyyyMmDd);
  if (parsed == null) return yyyyMmDd;
  return formatBusinessDayCompact(parsed.add(Duration(days: deltaDays)));
}

/// Calendar day difference `toYyyyMmDd - fromYyyyMmDd` (pure UTC, no DST skew).
int businessDayDiffDays(String fromYyyyMmDd, String toYyyyMmDd) {
  final from = parseBusinessDayUtc(fromYyyyMmDd);
  final to = parseBusinessDayUtc(toYyyyMmDd);
  if (from == null || to == null) return 0;
  return to.difference(from).inDays;
}

/// Builds a chronologically sorted [PartyAccountStatement] over
/// `[fromBusinessDay, toBusinessDay]`.
///
/// - For company-wide statements (`isBranchScoped == false`,
///   `isHistoryIncomplete == false`): computes
///   `openingBalance = currentEffectiveBalance - sum(entries >= startDay)` so
///   cloud queries bounded to `businessDay >= startDay` yield the exact opening
///   balance and running balances without transferring older history.
/// - For branch-scoped statements (`isBranchScoped == true`) or incomplete
///   history (`isHistoryIncomplete == true`): does NOT fold unseen branches or
///   truncated cloud movements into `openingBalance`; instead computes
///   `openingBalance` strictly from known entries before `startDay`.
PartyAccountStatement buildPartyAccountStatement({
  required PartyKind partyKind,
  required String partyId,
  required String partyName,
  required String partyPhone,
  required String fromBusinessDay,
  required String toBusinessDay,
  required int currentEffectiveBalance,
  required List<AccountStatementEntry> allEntries,
  bool includesCloudHistory = false,
  bool isHistoryIncomplete = false,
  bool isBranchScoped = false,
}) {
  final startDay = fromBusinessDay.compareTo(toBusinessDay) <= 0
      ? fromBusinessDay
      : toBusinessDay;
  final endDay = fromBusinessDay.compareTo(toBusinessDay) <= 0
      ? toBusinessDay
      : fromBusinessDay;

  final sorted = List<AccountStatementEntry>.of(allEntries)
    ..sort((a, b) {
      final byDay = a.businessDay.compareTo(b.businessDay);
      if (byDay != 0) return byDay;
      final byTime = a.occurredAtMs.compareTo(b.occurredAtMs);
      if (byTime != 0) return byTime;
      return a.entryId.compareTo(b.entryId);
    });

  var beforeStartSum = 0;
  var fromStartOnwardSum = 0;
  for (final e in sorted) {
    if (e.businessDay.compareTo(startDay) < 0) {
      beforeStartSum += e.deltaBalance;
    } else {
      fromStartOnwardSum += e.deltaBalance;
    }
  }

  final openingBalance = (isBranchScoped || isHistoryIncomplete)
      ? beforeStartSum
      : currentEffectiveBalance - fromStartOnwardSum;

  var running = openingBalance;
  var totalDebit = 0;
  var totalCredit = 0;
  final rows = <AccountStatementRow>[];

  for (final e in sorted) {
    if (e.businessDay.compareTo(startDay) < 0 ||
        e.businessDay.compareTo(endDay) > 0) {
      continue;
    }
    totalDebit += e.debit;
    totalCredit += e.credit;
    running += e.deltaBalance;
    rows.add(AccountStatementRow(entry: e, runningBalance: running));
  }

  return PartyAccountStatement(
    partyKind: partyKind,
    partyId: partyId,
    partyName: partyName,
    partyPhone: partyPhone,
    fromBusinessDay: startDay,
    toBusinessDay: endDay,
    openingBalance: openingBalance,
    totalDebit: totalDebit,
    totalCredit: totalCredit,
    closingBalance: running,
    currentEffectiveBalance: currentEffectiveBalance,
    rows: List<AccountStatementRow>.unmodifiable(rows),
    includesCloudHistory: includesCloudHistory,
    isHistoryIncomplete: isHistoryIncomplete,
    isBranchScoped: isBranchScoped,
  );
}

/// Pure integer FIFO debt aging computation (`TAS2-47`, `13-credit.md`).
///
/// Under FIFO settlement (oldest invoices paid first), the unpaid portion of a
/// party's outstanding debt corresponds to the most recent debt-creating
/// charges up to `outstandingDebt`:
/// - Customer receivable (`effectiveBalance > 0`): allocates positive-delta
///   entries (`debit > credit`, e.g. credit sales, voided receipts) newest to
///   oldest.
/// - Supplier payable (`effectiveBalance < 0`): allocates negative-delta
///   entries (`credit > debit`, e.g. credit purchases, voided payments) newest
///   to oldest.
/// - Any remaining unallocated historical balance is aged using
///   [fallbackBusinessDay] (e.g. the party's created/opening date when known,
///   or `over90` when unknown) AND reported in `unclassifiedPiastres` so
///   `buckets.total == outstanding` ALWAYS holds while surfacing unitemized
///   balances clearly.
({AgingBuckets buckets, int oldestUnpaidDays, int unclassifiedPiastres})
computePartyAging({
  required PartyKind kind,
  required int effectiveBalance,
  required List<AccountStatementEntry> entries,
  required String asOfBusinessDay,
  String? fallbackBusinessDay,
}) {
  final outstanding = kind == PartyKind.customer
      ? (effectiveBalance > 0 ? effectiveBalance : 0)
      : (effectiveBalance < 0 ? -effectiveBalance : 0);
  if (outstanding <= 0) {
    return (
      buckets: AgingBuckets.zero,
      oldestUnpaidDays: 0,
      unclassifiedPiastres: 0,
    );
  }

  // Filter debt-increasing charges and walk newest -> oldest (FIFO equivalent).
  final charges =
      entries.where((e) {
        if (e.businessDay.compareTo(asOfBusinessDay) > 0) return false;
        return kind == PartyKind.customer
            ? e.deltaBalance > 0
            : e.deltaBalance < 0;
      }).toList()..sort((a, b) {
        final byDay = b.businessDay.compareTo(a.businessDay);
        if (byDay != 0) return byDay;
        final byTime = b.occurredAtMs.compareTo(a.occurredAtMs);
        if (byTime != 0) return byTime;
        return b.entryId.compareTo(a.entryId);
      });

  var remaining = outstanding;
  var b0to30 = 0;
  var b31to60 = 0;
  var b61to90 = 0;
  var bOver90 = 0;
  var oldestDays = 0;

  for (final charge in charges) {
    if (remaining <= 0) break;
    final chargeAmount = charge.deltaBalance.abs();
    final allocated = remaining < chargeAmount ? remaining : chargeAmount;
    final rawAge = businessDayDiffDays(charge.businessDay, asOfBusinessDay);
    final age = rawAge < 0 ? 0 : rawAge;
    if (age > oldestDays) oldestDays = age;

    if (age <= 30) {
      b0to30 += allocated;
    } else if (age <= 60) {
      b31to60 += allocated;
    } else if (age <= 90) {
      b61to90 += allocated;
    } else {
      bOver90 += allocated;
    }
    remaining -= allocated;
  }

  final unclassified = remaining;
  if (remaining > 0) {
    final fallbackAge =
        fallbackBusinessDay != null && fallbackBusinessDay.length == 8
        ? businessDayDiffDays(fallbackBusinessDay, asOfBusinessDay)
        : 91;
    final clampedAge = fallbackAge < 0 ? 0 : fallbackAge;
    if (clampedAge > oldestDays) oldestDays = clampedAge;
    if (clampedAge <= 30) {
      b0to30 += remaining;
    } else if (clampedAge <= 60) {
      b31to60 += remaining;
    } else if (clampedAge <= 90) {
      b61to90 += remaining;
    } else {
      bOver90 += remaining;
    }
  }

  return (
    buckets: AgingBuckets(
      days0to30: b0to30,
      days31to60: b31to60,
      days61to90: b61to90,
      over90: bOver90,
    ),
    oldestUnpaidDays: oldestDays,
    unclassifiedPiastres: unclassified,
  );
}
