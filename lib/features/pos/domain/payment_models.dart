import 'package:flutter/foundation.dart' show immutable;
import 'package:tashil_erp/core/design/money.dart';
import 'package:tashil_erp/core/design/widgets/pos_widgets.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';

/// Supported digital wallet labels recorded on `sales.payments[].reference`
/// (`TAS2-23`: recording only, no external payment integration).
enum PosWalletProvider {
  instapay('InstaPay'),
  vodafoneCash('فودافون كاش'),
  other('محفظة أخرى');

  new(this.labelAr);

  final String labelAr;
}

/// Quick Egyptian banknote denominations in integer piastres (`TAS2-23`).
const List<int> kPosQuickDenominationsPiastres = <int>[
  5000, // 50 EGP
  10000, // 100 EGP
  20000, // 200 EGP
];

/// Formats the optional payment reference stored on
/// `sales.payments[].reference` (`TAS2-23`).
///
/// For [SalePaymentMethod.cash], returns `null`.
/// For [SalePaymentMethod.wallet], prefixes the selected [walletProvider] label
/// (`InstaPay`, `فودافون كاش`, or `محفظة أخرى`) and appends any typed reference
/// number separated by ` · `.
/// For [SalePaymentMethod.card] / [SalePaymentMethod.credit], trims [reference]
/// and returns `null` when blank.
String? formatPaymentReference({
  required SalePaymentMethod method,
  PosWalletProvider? walletProvider,
  String? reference,
}) {
  if (method == SalePaymentMethod.cash) return null;
  final cleanRef = reference?.trim() ?? '';
  if (method == SalePaymentMethod.wallet) {
    final providerLabel =
        (walletProvider ?? PosWalletProvider.instapay).labelAr;
    if (cleanRef.isEmpty) return providerLabel;
    return '$providerLabel · $cleanRef';
  }
  return cleanRef.isEmpty ? null : cleanRef;
}

/// Integer-only keypad input buffer for POS tendered amounts (`TAS2-23`).
///
/// Accepts digits (`0`–`9`), `'00'`, `.` (max 2 decimal places), and backspace,
/// and converts cleanly to/from integer piastres without ever touching
/// `double`.
abstract final class PosPaymentKeypadBuffer {
  static const int maxWholeDigits = 9;

  /// Applies a [NumericKeypad] [key] to [currentRaw].
  ///
  /// When [replaceOnDigit] is `true` (e.g. immediately after pre-filling the
  /// exact invoice total), typing a digit or decimal replaces the pre-filled
  /// string instead of appending to it.
  static String applyKey(
    String currentRaw,
    KeypadKey key, {
    bool replaceOnDigit = false,
  }) {
    if (key is BackspaceKey) {
      if (currentRaw.isEmpty) return '';
      return currentRaw.substring(0, currentRaw.length - 1);
    }

    if (key is DigitKey) {
      final token = key.value;
      final base = replaceOnDigit ? '' : currentRaw;

      if (token == '.') {
        if (base.contains('.')) return base;
        return base.isEmpty ? '0.' : '$base.';
      }

      if (!RegExp(r'^(?:\d|00)$').hasMatch(token)) {
        return currentRaw;
      }

      final dotIndex = base.indexOf('.');
      if (dotIndex != -1) {
        final frac = base.substring(dotIndex + 1);
        final remainingSlots = 2 - frac.length;
        if (remainingSlots <= 0) return base;
        final toAppend = token.length <= remainingSlots
            ? token
            : token.substring(0, remainingSlots);
        return '$base$toAppend';
      }

      // Whole-pound segment.
      if (base == '0') {
        if (token == '0' || token == '00') return '0';
        return token;
      }
      if (base.isEmpty && token == '00') {
        return '0';
      }

      final next = '$base$token';
      if (next.length > maxWholeDigits) return base;
      return next;
    }

    return currentRaw;
  }

  /// Parses a raw keypad buffer string into integer piastres (`0` when empty or
  /// invalid). Never uses `double`.
  static int toPiastres(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 0;
    return Money.parsePiastres(trimmed) ?? 0;
  }

  /// Formats integer piastres into a clean keypad buffer string with no
  /// grouping commas (e.g. `10000` -> `'100'`, `12550` -> `'125.50'`,
  /// `0` -> `''`).
  static String fromPiastres(int piastres) {
    if (piastres <= 0) return '';
    final pounds = piastres ~/ 100;
    final rem = piastres % 100;
    if (rem == 0) return '$pounds';
    return '$pounds.${rem.toString().padLeft(2, '0')}';
  }
}

/// One tender line drafted on the POS payment screen before committing to
/// `SalesService.commitSale` (`TAS2-23`).
@immutable
class PosPaymentDraftLine {
  const new({
    required this.method,
    required this.amountPiastres,
    this.walletProvider,
    this.reference,
  });

  final SalePaymentMethod method;
  final int amountPiastres;
  final PosWalletProvider? walletProvider;
  final String? reference;

  String? get formattedReference => formatPaymentReference(
    method: method,
    walletProvider: walletProvider,
    reference: reference,
  );

  SalePaymentInput toSalePaymentInput() => SalePaymentInput(
    method: method,
    amount: amountPiastres,
    reference: formattedReference,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PosPaymentDraftLine &&
          method == other.method &&
          amountPiastres == other.amountPiastres &&
          walletProvider == other.walletProvider &&
          reference == other.reference;

  @override
  int get hashCode =>
      Object.hash(method, amountPiastres, walletProvider, reference);
}

/// Pure immutable state for the POS payment & change-due screen (`TAS2-23`).
///
/// All monetary calculations are strictly integer piastres (`int`) and match
/// `SalesService.commitSale` validation rules (`paidTotal >= total`,
/// `changeDue <= cashPaidTotal`).
@immutable
class PosPaymentState {
  const new({
    required this.totalPiastres,
    required this.activeAmountRaw,
    this.committedTenders = const <PosPaymentDraftLine>[],
    this.activeMethod = SalePaymentMethod.cash,
    this.activeWalletProvider = PosWalletProvider.instapay,
    this.activeReference = '',
    this.hasUserEditedAmount = false,
  });

  /// Creates the initial single-tap-ready payment state for [totalPiastres],
  /// pre-filling the exact invoice total on [SalePaymentMethod.cash].
  factory initial({required int totalPiastres}) {
    final safeTotal = totalPiastres < 0 ? 0 : totalPiastres;
    return PosPaymentState(
      totalPiastres: safeTotal,
      activeAmountRaw: PosPaymentKeypadBuffer.fromPiastres(safeTotal),
    );
  }

  final int totalPiastres;
  final List<PosPaymentDraftLine> committedTenders;
  final SalePaymentMethod activeMethod;
  final PosWalletProvider activeWalletProvider;
  final String activeReference;
  final String activeAmountRaw;

  /// `false` while [activeAmountRaw] holds an auto-prefilled amount so the
  /// cashier's first digit tap replaces it cleanly.
  final bool hasUserEditedAmount;

  int get activeAmountPiastres =>
      PosPaymentKeypadBuffer.toPiastres(activeAmountRaw);

  int get committedPaidPiastres {
    var sum = 0;
    for (final t in committedTenders) {
      sum += t.amountPiastres;
    }
    return sum;
  }

  /// Remaining invoice balance before applying the active keypad input.
  int get remainingBeforeActivePiastres {
    final diff = totalPiastres - committedPaidPiastres;
    return diff > 0 ? diff : 0;
  }

  /// Effective list of tenders that will be submitted to `SalesService`.
  List<PosPaymentDraftLine> get effectiveTenders {
    final list = <PosPaymentDraftLine>[...committedTenders];
    if (activeAmountPiastres > 0 || (totalPiastres == 0 && list.isEmpty)) {
      list.add(
        PosPaymentDraftLine(
          method: activeMethod,
          amountPiastres: activeAmountPiastres,
          walletProvider: activeMethod == SalePaymentMethod.wallet
              ? activeWalletProvider
              : null,
          reference: activeReference,
        ),
      );
    }
    return List<PosPaymentDraftLine>.unmodifiable(list);
  }

  int get paidTotalPiastres {
    var sum = 0;
    for (final t in effectiveTenders) {
      sum += t.amountPiastres;
    }
    return sum;
  }

  int get cashPaidTotalPiastres {
    var sum = 0;
    for (final t in effectiveTenders) {
      if (t.method == SalePaymentMethod.cash) {
        sum += t.amountPiastres;
      }
    }
    return sum;
  }

  /// Total integer piastres tendered as customer credit
  /// (`SalePaymentMethod.credit`) across committed + active tenders
  /// (`TAS2-39`).
  int get creditPaidTotalPiastres {
    var sum = 0;
    for (final t in effectiveTenders) {
      if (t.method == SalePaymentMethod.credit) {
        sum += t.amountPiastres;
      }
    }
    return sum;
  }

  /// `true` when either the active method or any committed tender is `credit`.
  bool get hasCreditTender =>
      activeMethod == SalePaymentMethod.credit ||
      committedTenders.any((t) => t.method == SalePaymentMethod.credit);

  /// Amount still owed by the customer (`0` once paid covers total).
  int get shortfallPiastres {
    final diff = totalPiastres - paidTotalPiastres;
    return diff > 0 ? diff : 0;
  }

  /// Change due back to the customer (`0` while underpaid).
  int get changeDuePiastres {
    final diff = paidTotalPiastres - totalPiastres;
    return diff > 0 ? diff : 0;
  }

  /// Mirrors `SalesService` `change_exceeds_cash`: non-cash tenders cannot
  /// generate cash change.
  bool get changeExceedsCash => changeDuePiastres > cashPaidTotalPiastres;

  /// Inline Arabic validation message, or `null` when valid.
  String? get validationErrorAr {
    if (changeExceedsCash) {
      return 'الباقي لا يمكن أن يتجاوز المبلغ المدفوع نقداً.';
    }
    return null;
  }

  /// `true` when the active tenders satisfy all `SalesService.commitSale`
  /// payment rules and can be committed immediately.
  bool get canSubmit =>
      effectiveTenders.isNotEmpty &&
      paidTotalPiastres >= totalPiastres &&
      !changeExceedsCash;

  /// `true` when the current active amount is a partial payment (`> 0` and
  /// strictly less than remaining balance), allowing the cashier to lock it
  /// into a split payment and collect the rest on another method.
  bool get canAddSplitTender =>
      activeAmountPiastres > 0 &&
      activeAmountPiastres < remainingBeforeActivePiastres;

  List<SalePaymentInput> toSalePaymentInputs() =>
      List<SalePaymentInput>.unmodifiable([
        for (final t in effectiveTenders) t.toSalePaymentInput(),
      ]);

  /// Switches the active tender method (`cash`, `card`, `wallet`).
  ///
  /// When switching to a non-cash method (`card` or `wallet`), clamps any
  /// overpaid amount to [remainingBeforeActivePiastres] so the cashier never
  /// hits `change_exceeds_cash` accidentally.
  PosPaymentState selectMethod(SalePaymentMethod method) {
    if (method == activeMethod) return this;
    final rem = remainingBeforeActivePiastres;
    final shouldResetToRemaining =
        !hasUserEditedAmount ||
        (method != SalePaymentMethod.cash && activeAmountPiastres > rem);
    return PosPaymentState(
      totalPiastres: totalPiastres,
      committedTenders: committedTenders,
      activeMethod: method,
      activeWalletProvider: activeWalletProvider,
      activeReference: method == SalePaymentMethod.cash ? '' : activeReference,
      activeAmountRaw: shouldResetToRemaining
          ? PosPaymentKeypadBuffer.fromPiastres(rem)
          : activeAmountRaw,
      hasUserEditedAmount: !shouldResetToRemaining && hasUserEditedAmount,
    );
  }

  PosPaymentState selectWalletProvider(PosWalletProvider provider) {
    return PosPaymentState(
      totalPiastres: totalPiastres,
      committedTenders: committedTenders,
      activeMethod: activeMethod,
      activeWalletProvider: provider,
      activeReference: activeReference,
      activeAmountRaw: activeAmountRaw,
      hasUserEditedAmount: hasUserEditedAmount,
    );
  }

  PosPaymentState setReference(String reference) {
    return PosPaymentState(
      totalPiastres: totalPiastres,
      committedTenders: committedTenders,
      activeMethod: activeMethod,
      activeWalletProvider: activeWalletProvider,
      activeReference: reference,
      activeAmountRaw: activeAmountRaw,
      hasUserEditedAmount: hasUserEditedAmount,
    );
  }

  PosPaymentState applyKeypadKey(KeypadKey key) {
    final nextRaw = PosPaymentKeypadBuffer.applyKey(
      activeAmountRaw,
      key,
      replaceOnDigit: !hasUserEditedAmount,
    );
    return PosPaymentState(
      totalPiastres: totalPiastres,
      committedTenders: committedTenders,
      activeMethod: activeMethod,
      activeWalletProvider: activeWalletProvider,
      activeReference: activeReference,
      activeAmountRaw: nextRaw,
      hasUserEditedAmount: true,
    );
  }

  /// Applies a quick amount preset (`50`, `100`, `200`, or exact `مضبوط`).
  PosPaymentState applyQuickAmount(int amountPiastres) {
    final safe = amountPiastres < 0 ? 0 : amountPiastres;
    return PosPaymentState(
      totalPiastres: totalPiastres,
      committedTenders: committedTenders,
      activeMethod: activeMethod,
      activeWalletProvider: activeWalletProvider,
      activeReference: activeReference,
      activeAmountRaw: PosPaymentKeypadBuffer.fromPiastres(safe),
    );
  }

  /// Locks the current partial tender into [committedTenders] and prepares the
  /// remaining balance on the next convenient tender method.
  PosPaymentState addCurrentTenderAndContinue() {
    if (!canAddSplitTender) return this;
    final added = PosPaymentDraftLine(
      method: activeMethod,
      amountPiastres: activeAmountPiastres,
      walletProvider: activeMethod == SalePaymentMethod.wallet
          ? activeWalletProvider
          : null,
      reference: activeReference,
    );
    final updated = List<PosPaymentDraftLine>.unmodifiable([
      ...committedTenders,
      added,
    ]);
    var nextCommittedPaid = 0;
    for (final t in updated) {
      nextCommittedPaid += t.amountPiastres;
    }
    final nextRemaining = totalPiastres > nextCommittedPaid
        ? totalPiastres - nextCommittedPaid
        : 0;
    final nextMethod = activeMethod == SalePaymentMethod.cash
        ? SalePaymentMethod.card
        : SalePaymentMethod.cash;
    return PosPaymentState(
      totalPiastres: totalPiastres,
      committedTenders: updated,
      activeMethod: nextMethod,
      activeWalletProvider: activeWalletProvider,
      activeAmountRaw: PosPaymentKeypadBuffer.fromPiastres(nextRemaining),
    );
  }

  /// Locks the current partial tender into [committedTenders] and automatically
  /// assigns the remaining unpaid balance to [SalePaymentMethod.credit]
  /// (`TAS2-39`: one-tap partial credit sale).
  PosPaymentState addCurrentTenderWithRemainingCredit() {
    if (!canAddSplitTender || activeMethod == SalePaymentMethod.credit) {
      return this;
    }
    final added = PosPaymentDraftLine(
      method: activeMethod,
      amountPiastres: activeAmountPiastres,
      walletProvider: activeMethod == SalePaymentMethod.wallet
          ? activeWalletProvider
          : null,
      reference: activeReference,
    );
    final updated = List<PosPaymentDraftLine>.unmodifiable([
      ...committedTenders,
      added,
    ]);
    var nextCommittedPaid = 0;
    for (final t in updated) {
      nextCommittedPaid += t.amountPiastres;
    }
    final nextRemaining = totalPiastres > nextCommittedPaid
        ? totalPiastres - nextCommittedPaid
        : 0;
    return PosPaymentState(
      totalPiastres: totalPiastres,
      committedTenders: updated,
      activeMethod: SalePaymentMethod.credit,
      activeWalletProvider: activeWalletProvider,
      activeAmountRaw: PosPaymentKeypadBuffer.fromPiastres(nextRemaining),
    );
  }

  /// Removes a previously added split tender line at [index].
  PosPaymentState removeCommittedTenderAt(int index) {
    if (index < 0 || index >= committedTenders.length) return this;
    final updated = <PosPaymentDraftLine>[...committedTenders]..removeAt(index);
    var nextCommittedPaid = 0;
    for (final t in updated) {
      nextCommittedPaid += t.amountPiastres;
    }
    final nextRemaining = totalPiastres > nextCommittedPaid
        ? totalPiastres - nextCommittedPaid
        : 0;
    return PosPaymentState(
      totalPiastres: totalPiastres,
      committedTenders: List<PosPaymentDraftLine>.unmodifiable(updated),
      activeMethod: activeMethod,
      activeWalletProvider: activeWalletProvider,
      activeReference: activeReference,
      activeAmountRaw: hasUserEditedAmount
          ? activeAmountRaw
          : PosPaymentKeypadBuffer.fromPiastres(nextRemaining),
      hasUserEditedAmount: hasUserEditedAmount,
    );
  }
}
