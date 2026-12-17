import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable;

/// Derived lifecycle status of an inter-branch stock transfer (`TAS2-41`).
///
/// Both legs (`stockTransfers` and `transferReceipts`) are immutable documents
/// (`core-schema §1.7`): status is derived purely from whether a matching
/// `transfer_receipts` row exists and whether any shortage occurred.
enum StockTransferStatus {
  inTransit('في الطريق'),
  received('تم الاستلام'),
  receivedWithShortage('استلام ناقص');

  new(this.labelAr);

  final String labelAr;
}

/// Input line for sending an outbound inter-branch stock transfer.
@immutable
class StockTransferLineInput {
  const new({required this.productId, required this.quantityMilli});

  final String productId;

  /// Positive quantity in base-unit thousandths (`quantityMilli > 0`).
  final int quantityMilli;
}

/// Immutable snapshot of one outbound transfer line
/// (`stock_transfers.linesJson`).
@immutable
class StockTransferLineSnapshot {
  const new({
    required this.lineNo,
    required this.productId,
    required this.productName,
    required this.quantityMilli,
    required this.unitCost,
  });

  final int lineNo;
  final String productId;
  final String productName;
  final int quantityMilli;
  final int unitCost;

  Map<String, Object?> toJson() => <String, Object?>{
    'lineNo': lineNo,
    'productId': productId,
    'productName': productName,
    'quantityMilli': quantityMilli,
    'unitCost': unitCost,
  };

  static List<StockTransferLineSnapshot> decodeList(String jsonStr) {
    final decoded = jsonDecode(jsonStr);
    if (decoded is! List) return const <StockTransferLineSnapshot>[];
    final out = <StockTransferLineSnapshot>[];
    for (var i = 0; i < decoded.length; i++) {
      final raw = decoded[i];
      if (raw is! Map) continue;
      out.add(
        StockTransferLineSnapshot(
          lineNo: (raw['lineNo'] as num?)?.toInt() ?? (i + 1),
          productId: raw['productId'] as String? ?? '',
          productName: raw['productName'] as String? ?? '',
          quantityMilli: (raw['quantityMilli'] as num?)?.toInt() ?? 0,
          unitCost: (raw['unitCost'] as num?)?.toInt() ?? 0,
        ),
      );
    }
    return List<StockTransferLineSnapshot>.unmodifiable(out);
  }
}

/// Immutable snapshot of one inbound receipt line
/// (`transfer_receipts.linesJson`).
@immutable
class TransferReceiptLineSnapshot {
  const new({
    required this.lineNo,
    required this.productId,
    required this.productName,
    required this.sentQuantityMilli,
    required this.quantityMilli,
    required this.discrepancyMilli,
    required this.unitCost,
  });

  final int lineNo;
  final String productId;
  final String productName;
  final int sentQuantityMilli;

  /// Actual received quantity in base-unit thousandths
  /// (`0..sentQuantityMilli`).
  final int quantityMilli;

  /// Recorded shortage (`sentQuantityMilli - quantityMilli >= 0`).
  final int discrepancyMilli;
  final int unitCost;

  Map<String, Object?> toJson() => <String, Object?>{
    'lineNo': lineNo,
    'productId': productId,
    'productName': productName,
    'sentQuantityMilli': sentQuantityMilli,
    'quantityMilli': quantityMilli,
    'discrepancyMilli': discrepancyMilli,
    'unitCost': unitCost,
  };

  static List<TransferReceiptLineSnapshot> decodeList(String jsonStr) {
    final decoded = jsonDecode(jsonStr);
    if (decoded is! List) return const <TransferReceiptLineSnapshot>[];
    final out = <TransferReceiptLineSnapshot>[];
    for (var i = 0; i < decoded.length; i++) {
      final raw = decoded[i];
      if (raw is! Map) continue;
      final sent =
          (raw['sentQuantityMilli'] as num?)?.toInt() ??
          (raw['quantityMilli'] as num?)?.toInt() ??
          0;
      final recv = (raw['quantityMilli'] as num?)?.toInt() ?? 0;
      final disc = (raw['discrepancyMilli'] as num?)?.toInt() ?? (sent - recv);
      out.add(
        TransferReceiptLineSnapshot(
          lineNo: (raw['lineNo'] as num?)?.toInt() ?? (i + 1),
          productId: raw['productId'] as String? ?? '',
          productName: raw['productName'] as String? ?? '',
          sentQuantityMilli: sent,
          quantityMilli: recv,
          discrepancyMilli: disc < 0 ? 0 : disc,
          unitCost: (raw['unitCost'] as num?)?.toInt() ?? 0,
        ),
      );
    }
    return List<TransferReceiptLineSnapshot>.unmodifiable(out);
  }
}

/// Result returned after committing an outbound `stockTransfers` document.
@immutable
class CommittedStockTransfer {
  const new({
    required this.transferId,
    required this.transferNo,
    required this.fromBranchId,
    required this.toBranchId,
    required this.deviceSeq,
    required this.payloadHash,
    required this.businessDay,
    required this.lines,
    required this.totalSentMilli,
    required this.totalCostPiastres,
  });

  final String transferId;
  final String transferNo;
  final String fromBranchId;
  final String toBranchId;
  final int deviceSeq;
  final String payloadHash;
  final String businessDay;
  final List<StockTransferLineSnapshot> lines;
  final int totalSentMilli;
  final int totalCostPiastres;
}

/// Result returned after committing an inbound `transferReceipts` document.
@immutable
class CommittedTransferReceipt {
  const new({
    required this.receiptId,
    required this.transferId,
    required this.fromBranchId,
    required this.toBranchId,
    required this.deviceSeq,
    required this.payloadHash,
    required this.businessDay,
    required this.lines,
    required this.totalSentMilli,
    required this.totalReceivedMilli,
    required this.totalDiscrepancyMilli,
  });

  final String receiptId;
  final String transferId;
  final String fromBranchId;
  final String toBranchId;
  final int deviceSeq;
  final String payloadHash;
  final String businessDay;
  final List<TransferReceiptLineSnapshot> lines;
  final int totalSentMilli;
  final int totalReceivedMilli;
  final int totalDiscrepancyMilli;

  bool get hasShortage => totalDiscrepancyMilli > 0;
}

/// Enriched view combining one `stock_transfers` document with its optional
/// `transfer_receipts` document and resolved branch names (`TAS2-41`).
@immutable
class StockTransferView {
  const new({
    required this.id,
    required this.transferNo,
    required this.fromBranchId,
    required this.fromBranchName,
    required this.toBranchId,
    required this.toBranchName,
    required this.deviceTimeMs,
    required this.businessDay,
    required this.createdBy,
    required this.notes,
    required this.lines,
    required this.totalSentMilli,
    required this.totalCostPiastres,
    required this.syncStatus,
    this.receiptId,
    this.receivedAtMs,
    this.receivedBy,
    this.receiptNotes,
    this.receiptLines = const <TransferReceiptLineSnapshot>[],
    this.totalReceivedMilli,
    this.totalDiscrepancyMilli,
    this.receiptSyncStatus,
    this.receiptSyncError,
  });

  final String id;
  final String transferNo;
  final String fromBranchId;
  final String fromBranchName;
  final String toBranchId;
  final String toBranchName;
  final int deviceTimeMs;
  final String businessDay;
  final String createdBy;
  final String? notes;
  final List<StockTransferLineSnapshot> lines;
  final int totalSentMilli;
  final int totalCostPiastres;
  final String syncStatus;

  final String? receiptId;
  final int? receivedAtMs;
  final String? receivedBy;
  final String? receiptNotes;
  final List<TransferReceiptLineSnapshot> receiptLines;
  final int? totalReceivedMilli;
  final int? totalDiscrepancyMilli;
  final String? receiptSyncStatus;
  final String? receiptSyncError;

  bool get isReceived => receiptId != null && receiptId!.isNotEmpty;

  bool get hasSyncRejection =>
      syncStatus == 'poison' ||
      syncStatus == 'failed' ||
      receiptSyncStatus == 'poison' ||
      receiptSyncStatus == 'failed';

  StockTransferStatus get status {
    if (!isReceived) return StockTransferStatus.inTransit;
    if ((totalDiscrepancyMilli ?? 0) > 0) {
      return StockTransferStatus.receivedWithShortage;
    }
    return StockTransferStatus.received;
  }
}

/// Lightweight active branch option for transfer destination picker & report
/// branch filters (`TAS2-41`).
@immutable
class BranchOption {
  const new({
    required this.id,
    required this.name,
    required this.code,
    required this.kind,
  });

  final String id;
  final String name;
  final String code;

  /// `'store'` or `'warehouse'`.
  final String kind;

  bool get isWarehouse => kind == 'warehouse';
}

/// Server-rejected (`poison` / `failed`) outbox record for a stock transfer or
/// transfer receipt surfaced to the user in `StockTransfersScreen` (`TAS2-41`).
@immutable
class TransferSyncFailure {
  const new({
    required this.outboxSeq,
    required this.collection,
    required this.docId,
    required this.status,
    required this.reason,
    required this.createdAtMs,
  });

  final int outboxSeq;
  final String collection;
  final String docId;
  final String status;
  final String reason;
  final int createdAtMs;

  bool get isDuplicateReceipt => reason.contains('transfer_already_received');

  String get messageAr {
    if (isDuplicateReceipt) {
      return 'تم رفض استلام أحد التحويلات من الخادم '
          'لأنه تم استلامه مسبقاً من جهاز آخر.';
    }
    if (collection == 'transferReceipts') {
      return 'تعذّرت مزامنة مستند استلام تحويل ($reason).';
    }
    return 'تعذّرت مزامنة مستند تحويل مخزني ($reason).';
  }
}

/// Domain validation exception thrown by `StockTransferService`.
class StockTransferException implements Exception {
  const new(this.messageAr);

  final String messageAr;

  @override
  String toString() => messageAr;
}
