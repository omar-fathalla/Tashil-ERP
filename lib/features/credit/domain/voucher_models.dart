import 'package:flutter/foundation.dart' show immutable;
import 'package:tashil_erp/features/parties/domain/party_models.dart';

/// Voucher direction (`docs/database/tashil-erp.dbml` `vouchers.kind`,
/// `TAS2-46`).
enum VoucherKind {
  /// Customer receipt voucher (سند قبض من عميل).
  receipt('receipt', 'تحصيل عميل', 'RCV'),

  /// Supplier payment voucher (سند صرف لمورد).
  payment('payment', 'سداد مورد', 'PAY');

  new(this.code, this.labelAr, this.numberPrefix);

  final String code;
  final String labelAr;
  final String numberPrefix;

  PartyKind get partyKind =>
      this == VoucherKind.receipt ? PartyKind.customer : PartyKind.supplier;

  static VoucherKind fromCode(String raw) => switch (raw.trim()) {
    'payment' => VoucherKind.payment,
    _ => VoucherKind.receipt,
  };
}

/// Payment tender method for a receipt or payment voucher
/// (`docs/database/tashil-erp.dbml` `vouchers.method`, `TAS2-46`).
enum VoucherPaymentMethod {
  cash('cash', 'نقدي'),
  card('card', 'بطاقة'),
  wallet('wallet', 'محفظة'),
  bank('bank', 'بنك');

  new(this.code, this.labelAr);

  final String code;
  final String labelAr;

  static VoucherPaymentMethod fromCode(String raw) => switch (raw.trim()) {
    'card' => VoucherPaymentMethod.card,
    'wallet' => VoucherPaymentMethod.wallet,
    'bank' => VoucherPaymentMethod.bank,
    _ => VoucherPaymentMethod.cash,
  };
}

/// Domain exception raised by `VoucherService` with Arabic user-facing message
/// and stable machine-readable [code].
class VoucherException implements Exception {
  const new(this.messageAr, {required this.code});

  final String messageAr;
  final String code;

  @override
  String toString() => 'VoucherException($code): $messageAr';
}

/// Immutable committed voucher snapshot persisted in Drift `vouchers` and
/// pushed via `sync_outbox` (`TAS2-46`).
@immutable
class CommittedVoucher {
  const new({
    required this.id,
    required this.voucherNo,
    required this.branchId,
    required this.deviceId,
    required this.deviceSeq,
    required this.deviceTimeMs,
    required this.businessDay,
    required this.createdBy,
    required this.cashierName,
    required this.kind,
    required this.partyId,
    required this.partyName,
    required this.amount,
    required this.method,
    required this.balanceBefore,
    required this.balanceAfter,
    required this.syncStatus,
    this.shiftId,
    this.voidOfId,
    this.reference,
    this.note,
  });

  final String id;
  final String voucherNo;
  final String branchId;
  final String deviceId;
  final int deviceSeq;
  final int deviceTimeMs;
  final String businessDay;
  final String createdBy;
  final String cashierName;
  final VoucherKind kind;
  final String partyId;
  final String partyName;

  /// Positive voucher amount in integer piastres.
  final int amount;
  final VoucherPaymentMethod method;

  /// Active open shift ULID when cash moved through the register drawer.
  final String? shiftId;

  /// Original voucher ULID when this document voids a prior voucher.
  final String? voidOfId;
  final String? reference;
  final String? note;

  /// Snapshot of party ledger balance BEFORE this voucher, in piastres.
  final int balanceBefore;

  /// Snapshot of party ledger balance AFTER this voucher, in piastres.
  final int balanceAfter;
  final String syncStatus;

  bool get isVoid => voidOfId != null && voidOfId!.trim().isNotEmpty;

  /// Signed delta applied to `partyBalances` (`tashil-erp.dbml` sign rule):
  /// - Customer receipt: `-amount` (void: `+amount`)
  /// - Supplier payment: `+amount` (void: `-amount`)
  int get ledgerDelta {
    if (kind == VoucherKind.receipt) {
      return isVoid ? amount : -amount;
    }
    return isVoid ? -amount : amount;
  }
}

/// Printable 58mm thermal slip document for a committed voucher (`TAS2-46`).
@immutable
class VoucherPrintDocument {
  const new({
    required this.voucher,
    required this.storeName,
    this.branchName,
    this.storePhone,
    this.footer,
    this.isCopy = false,
  });

  final CommittedVoucher voucher;
  final String storeName;
  final String? branchName;
  final String? storePhone;
  final String? footer;
  final bool isCopy;
}
