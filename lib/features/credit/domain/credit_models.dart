import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable;
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';

/// Pure integer evaluation of a customer's credit limit against an incoming
/// credit sale amount (`TAS2-39`, `docs/plan/steps/13-credit.md`).
///
/// Sign convention (`docs/database/tashil-erp.dbml`):
/// - Positive `balance` = party owes us (customer receivable).
/// - Negative `balance` = we owe party (customer advance / supplier payable).
/// - `creditLimit == 0` = cash-only customer (`core-schema §4.1`); any credit
///   sale resulting in `projectedBalance > 0` exceeds limit `0`.
@immutable
class CreditLimitEvaluation {
  const new({
    required this.currentBalance,
    required this.newCreditAmount,
    required this.creditLimit,
    required this.projectedBalance,
    required this.isOverLimit,
    required this.exceededBy,
  });

  /// Effective offline customer balance before this sale, in integer piastres.
  final int currentBalance;

  /// Credit portion of the new sale, in integer piastres (`>= 0`).
  final int newCreditAmount;

  /// Customer's configured credit limit in integer piastres (`0` = cash-only).
  final int creditLimit;

  /// Projected balance after adding [newCreditAmount], in integer piastres.
  final int projectedBalance;

  /// `true` when [newCreditAmount] > 0 and [projectedBalance] > [creditLimit].
  final bool isOverLimit;

  /// Positive amount in piastres above [creditLimit], or `0` when within
  /// limit.
  final int exceededBy;

  /// `true` when the customer has `creditLimit == 0`
  /// (no credit limit assigned).
  bool get isCashOnlyCustomer => creditLimit <= 0;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CreditLimitEvaluation &&
          currentBalance == other.currentBalance &&
          newCreditAmount == other.newCreditAmount &&
          creditLimit == other.creditLimit &&
          projectedBalance == other.projectedBalance &&
          isOverLimit == other.isOverLimit &&
          exceededBy == other.exceededBy;

  @override
  int get hashCode => Object.hash(
    currentBalance,
    newCreditAmount,
    creditLimit,
    projectedBalance,
    isOverLimit,
    exceededBy,
  );
}

/// Evaluates whether a credit sale of [newCreditAmount] piastres exceeds a
/// customer's [creditLimit] given their current effective [currentBalance].
///
/// Matches `shared/test-vectors/credit-ledger.json` 1-to-1.
CreditLimitEvaluation evaluateCreditLimit({
  required int currentBalance,
  required int newCreditAmount,
  required int creditLimit,
}) {
  final safeNewCredit = newCreditAmount < 0 ? 0 : newCreditAmount;
  final safeLimit = creditLimit < 0 ? 0 : creditLimit;
  final projected = currentBalance + safeNewCredit;
  if (safeNewCredit <= 0) {
    return CreditLimitEvaluation(
      currentBalance: currentBalance,
      newCreditAmount: 0,
      creditLimit: safeLimit,
      projectedBalance: currentBalance,
      isOverLimit: false,
      exceededBy: 0,
    );
  }
  final isOver = projected > safeLimit;
  return CreditLimitEvaluation(
    currentBalance: currentBalance,
    newCreditAmount: safeNewCredit,
    creditLimit: safeLimit,
    projectedBalance: projected,
    isOverLimit: isOver,
    exceededBy: isOver ? projected - safeLimit : 0,
  );
}

/// Extracts total integer piastres tendered with `method == 'credit'` from a
/// canonical JSON `sales.payments_json` array.
///
/// Mirrors `extractCreditAmountFromTenders` in
/// `functions/src/projector/registry.ts`.
int extractCreditAmountFromPaymentsJson(String paymentsJson) {
  if (paymentsJson.trim().isEmpty) return 0;
  try {
    final decoded = jsonDecode(paymentsJson);
    return extractCreditAmountFromTenderList(decoded);
  } on FormatException {
    return 0;
  }
}

/// Extracts total integer piastres refunded to `method == 'credit'` from a
/// `sale_returns` row, preferring `refundsJson` and falling back to
/// `refundMethod == 'credit' ? total : 0` for legacy rows without
/// `refundsJson`.
///
/// Mirrors `derivePartyLedgerEntriesForDocument` in
/// `functions/src/projector/registry.ts`.
int extractCreditAmountFromRefundsJson(
  String refundsJson, {
  required String refundMethod,
  required int total,
}) {
  if (refundsJson.trim().isNotEmpty) {
    try {
      final decoded = jsonDecode(refundsJson);
      if (decoded is List && decoded.isNotEmpty) {
        return extractCreditAmountFromTenderList(decoded);
      }
    } on FormatException {
      // Fall through to legacy refundMethod check.
    }
  }
  if (refundMethod == 'credit' && total > 0) {
    return total;
  }
  return 0;
}

/// Sums positive integer `amount` entries where `method == 'credit'`.
int extractCreditAmountFromTenderList(Object? rawList) {
  if (rawList is! List) return 0;
  var creditTotal = 0;
  for (final item in rawList) {
    if (item is! Map) continue;
    if (item['method'] != 'credit') continue;
    final rawAmount = item['amount'];
    if (rawAmount is int && rawAmount > 0) {
      creditTotal += rawAmount;
    }
  }
  return creditTotal;
}

/// Formats a signed party ledger balance in clear Arabic with Western digits
/// and unambiguous direction (`tashil-erp.dbml`: `+` = they owe us, `-` = we
/// owe them).
String formatPartyBalanceSummaryAr({
  required PartyKind kind,
  required int balancePiastres,
}) {
  if (balancePiastres == 0) return 'متوازن (0.00 ج.م)';
  final absText = Money.format(balancePiastres.abs());
  if (kind == PartyKind.customer) {
    return balancePiastres > 0 ? 'عليه $absText' : 'له $absText';
  }
  // Supplier: negative balance means we owe the supplier (payable).
  return balancePiastres < 0 ? 'له $absText' : 'عليه $absText';
}

/// Short directional tag (`عليه` / `له` / `متوازن`) for compact badges/chips.
String formatPartyBalanceTagAr({
  required PartyKind kind,
  required int balancePiastres,
}) {
  if (balancePiastres == 0) return 'متوازن';
  if (kind == PartyKind.customer) {
    return balancePiastres > 0 ? 'عليه' : 'له';
  }
  return balancePiastres < 0 ? 'له' : 'عليه';
}
