import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;
import 'package:tashil_erp/core/hash/canonical_json.dart' as canonical;

/// Maximum number of outbox rows sent per `syncPush` batch
/// (`sync-strategy §3`, `docs/plan/steps/05-sync-engine.md` PR A).
const int kMaxSyncPushBatchSize = 20;

/// One immutable document row serialized for the `syncPush` callable.
class SyncPushItem {
  const new({
    required this.seq,
    required this.docType,
    required this.collection,
    required this.docId,
    required this.payload,
    required this.hash,
    required this.prevHash,
    required this.deviceTime,
    this.hashVersion = canonical.hashVersion,
  });

  final int seq;
  final String docType;
  final String collection;
  final String docId;
  final Map<String, Object?> payload;
  final String hash;
  final String prevHash;
  final int deviceTime;
  final String hashVersion;

  Map<String, Object?> toJson() => <String, Object?>{
    'seq': seq,
    'docType': docType,
    'collection': collection,
    'docId': docId,
    'payload': payload,
    'hash': hash,
    'prevHash': prevHash,
    'deviceTime': deviceTime,
    'hashVersion': hashVersion,
  };
}

/// Ordered batch payload sent to `syncPush`.
class SyncPushRequest {
  const new({
    required this.items,
    required this.deviceNowMs,
    this.remainingPendingCount,
  });

  final List<SyncPushItem> items;
  final int deviceNowMs;

  /// Number of other `pending` outbox rows still queued on the device after
  /// this batch (`0` signals an empty queue so a soft-revoked device's Auth
  /// account can be disabled cleanly per `sync-strategy §3.2`, `TAS2-82`).
  final int? remainingPendingCount;

  Map<String, Object?> toJson() => <String, Object?>{
    'docs': items.map((item) => item.toJson()).toList(growable: false),
    'deviceNowMs': deviceNowMs,
    if (remainingPendingCount != null)
      'remainingPendingCount': remainingPendingCount,
  };
}

/// Per-document outcome returned by `syncPush` (`sync-strategy §3.1`).
enum SyncPushItemStatus {
  created,
  duplicate,
  conflict,
  failed;

  static SyncPushItemStatus parse(String raw) {
    return switch (raw) {
      'created' => SyncPushItemStatus.created,
      'duplicate' => SyncPushItemStatus.duplicate,
      'conflict' => SyncPushItemStatus.conflict,
      'failed' => SyncPushItemStatus.failed,
      _ => throw FormatException('Unknown syncPush item status: $raw'),
    };
  }
}

/// Typed conflict payload returned by `syncPush`, `upsertMaster`, or local
/// Drift uniqueness checks when a barcode already belongs to another active
/// product (`TAS2-116`).
@immutable
class BarcodeConflictInfo {
  const new({
    required this.barcode,
    required this.existingProductId,
    required this.existingProductName,
    required this.existingSellingPrice,
  });

  static const String outboxReasonPrefix = 'barcode_already_exists:';

  final String barcode;
  final String existingProductId;
  final String existingProductName;

  /// Existing product's company selling price in integer piastres.
  final int existingSellingPrice;

  Map<String, Object?> toJson() => <String, Object?>{
    'barcode': barcode,
    'existingProductId': existingProductId,
    'existingProductName': existingProductName,
    'existingSellingPrice': existingSellingPrice,
  };

  /// Encodes this conflict into a structured `sync_outbox.last_error` value
  /// that stays human-readable and carries the existing product metadata.
  String encodeOutboxReason() => '$outboxReasonPrefix${jsonEncode(toJson())}';

  /// Parses a structured conflict map from `syncPush` (`conflict`) or
  /// `upsertMaster` (`details`). Returns `null` if required fields are absent.
  static BarcodeConflictInfo? tryParse(Object? raw) {
    if (raw is! Map<Object?, Object?>) return null;
    final barcode = raw['barcode'];
    final existingProductId = raw['existingProductId'];
    if (barcode is! String ||
        barcode.trim().isEmpty ||
        existingProductId is! String ||
        existingProductId.trim().isEmpty) {
      return null;
    }
    final nameRaw = raw['existingProductName'];
    final priceRaw = raw['existingSellingPrice'];
    return BarcodeConflictInfo(
      barcode: barcode.trim(),
      existingProductId: existingProductId.trim(),
      existingProductName: nameRaw is String ? nameRaw : '',
      existingSellingPrice: priceRaw is num ? priceRaw.toInt() : 0,
    );
  }

  /// Decodes a `sync_outbox.last_error` string previously written by
  /// [encodeOutboxReason], or returns `null` for non-barcode errors.
  static BarcodeConflictInfo? tryDecodeOutboxReason(String? raw) {
    if (raw == null || !raw.startsWith(outboxReasonPrefix)) return null;
    final jsonPart = raw.substring(outboxReasonPrefix.length);
    try {
      return tryParse(jsonDecode(jsonPart));
    } on Object {
      return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BarcodeConflictInfo &&
          barcode == other.barcode &&
          existingProductId == other.existingProductId &&
          existingProductName == other.existingProductName &&
          existingSellingPrice == other.existingSellingPrice;

  @override
  int get hashCode => Object.hash(
    barcode,
    existingProductId,
    existingProductName,
    existingSellingPrice,
  );
}

/// Per-document result inside [SyncPushResponse].
class SyncPushItemResult {
  const new({
    required this.seq,
    required this.status,
    this.reason,
    this.flags = const <String>[],
    this.conflict,
  });

  factory fromJson(Map<Object?, Object?> json) {
    final seqRaw = json['seq'];
    if (seqRaw is! num) {
      throw FormatException('Missing numeric seq in syncPush result: $json');
    }
    final statusRaw = json['status'];
    if (statusRaw is! String) {
      throw FormatException('Missing status in syncPush result: $json');
    }
    final rawFlags = json['flags'];
    final flags = rawFlags is List
        ? List<String>.unmodifiable(rawFlags.whereType<String>())
        : const <String>[];
    final reasonRaw = json['reason'];
    return SyncPushItemResult(
      seq: seqRaw.toInt(),
      status: SyncPushItemStatus.parse(statusRaw),
      reason: reasonRaw is String ? reasonRaw : null,
      flags: flags,
      conflict: BarcodeConflictInfo.tryParse(json['conflict']),
    );
  }

  final int seq;
  final SyncPushItemStatus status;
  final String? reason;
  final List<String> flags;
  final BarcodeConflictInfo? conflict;
}

/// Typed response returned by the `syncPush` callable.
class SyncPushResponse {
  const new({
    required this.serverTimeMs,
    required this.clockOffsetMs,
    required this.clockSkew,
    required this.deviceStatus,
    required this.lastAckedSeq,
    required this.results,
  });

  factory fromJson(Map<Object?, Object?> json) {
    final rawResults = json['results'];
    if (rawResults is! List) {
      throw FormatException('Missing results list in syncPush response: $json');
    }
    final results = <SyncPushItemResult>[];
    for (final entry in rawResults) {
      if (entry is! Map<Object?, Object?>) {
        throw FormatException('Invalid syncPush result entry: $entry');
      }
      results.add(SyncPushItemResult.fromJson(entry));
    }

    return SyncPushResponse(
      serverTimeMs: (json['serverTimeMs'] as num?)?.toInt() ?? 0,
      clockOffsetMs: (json['clockOffsetMs'] as num?)?.toInt() ?? 0,
      clockSkew: json['clockSkew'] == true,
      deviceStatus: (json['deviceStatus'] as String?) ?? 'active',
      lastAckedSeq: (json['lastAckedSeq'] as num?)?.toInt() ?? 0,
      results: List<SyncPushItemResult>.unmodifiable(results),
    );
  }

  final int serverTimeMs;
  final int clockOffsetMs;
  final bool clockSkew;
  final String deviceStatus;
  final int lastAckedSeq;
  final List<SyncPushItemResult> results;
}

/// Error classification for [SyncPushTransport] failures
/// (`sync-strategy §11.3`).
enum SyncTransportErrorKind {
  /// Network loss, timeout, `ABORTED`, `UNAVAILABLE`, `DEADLINE_EXCEEDED`,
  /// `INTERNAL`, `RESOURCE_EXHAUSTED`, `CANCELLED` — retry with backoff.
  transient,

  /// `UNAUTHENTICATED` or `PERMISSION_DENIED` (e.g. expired token or locked
  /// revoked device) — keep rows pending without deleting sales and surface
  /// an alert to the operator.
  authBlocked,

  /// Non-retryable protocol / envelope rejection (`INVALID_ARGUMENT`,
  /// `FAILED_PRECONDITION`, malformed response).
  permanent,
}

/// Exception thrown by [SyncPushTransport.pushBatch].
class SyncPushTransportException implements Exception {
  const new({required this.kind, required this.message, this.code});

  final SyncTransportErrorKind kind;
  final String message;
  final String? code;

  @override
  String toString() =>
      'SyncPushTransportException($kind, code=$code, message=$message)';
}

/// Pluggable transport abstraction so `PushWorker` can be exercised against
/// both the real `syncPush` Firebase Callable and deterministic fake
/// transports (including mid-batch network kills and partial failures).
abstract interface class SyncPushTransport {
  Future<SyncPushResponse> pushBatch(SyncPushRequest request);
}

/// Exponential backoff with jitter for transient push retries
/// (`sync-strategy §11.3(3)`: starts at 1–2s, caps at 5 minutes).
class PushBackoffPolicy {
  const new({
    this.baseDelayMs = 1000,
    this.maxDelayMs = 5 * 60 * 1000,
    this.nextRandomUnit,
  });

  /// Base delay in milliseconds (`1000` ms).
  final int baseDelayMs;

  /// Upper bound in milliseconds (`300000` ms = 5 minutes).
  final int maxDelayMs;

  final double Function()? nextRandomUnit;

  /// Computes delay for 1-based [attempt]:
  /// `min(maxDelayMs, baseDelayMs * 2^(attempt - 1))` plus up to 100% jitter
  /// (capped at [maxDelayMs]), yielding `1–2s` on attempt 1.
  int delayMsForAttempt(int attempt) {
    final safeAttempt = attempt < 1 ? 1 : attempt;
    final shift = safeAttempt - 1 > 20 ? 20 : safeAttempt - 1;
    final exponential = math.min(maxDelayMs, baseDelayMs * (1 << shift));
    final unit = (nextRandomUnit ?? _defaultRandomUnit)().clamp(0.0, 1.0);
    final jitter = (exponential * unit).round();
    return math.min(maxDelayMs, exponential + jitter);
  }

  /// Random reconnect jitter (`0..10s`, `sync-strategy §11.5`) when a store's
  /// internet recovers so multiple terminals do not stampede at the exact same
  /// millisecond.
  int reconnectJitterMs({int maxJitterMs = 10 * 1000}) {
    if (maxJitterMs <= 0) return 0;
    final unit = (nextRandomUnit ?? _defaultRandomUnit)().clamp(0.0, 1.0);
    return (maxJitterMs * unit).round();
  }

  static final math.Random _rng = math.Random();
  static double _defaultRandomUnit() => _rng.nextDouble();
}

/// Summary of one `PushWorker.pushOnce()` or `PushWorker.drain()` execution.
class PushRunSummary {
  const new({
    this.batchesSent = 0,
    this.processedCount = 0,
    this.syncedCount = 0,
    this.duplicateCount = 0,
    this.poisonCount = 0,
    this.failedCount = 0,
    this.retriedCount = 0,
    this.clockSkew = false,
    this.deviceRevoked = false,
    this.authBlocked = false,
    this.lastError,
  });

  final int batchesSent;
  final int processedCount;
  final int syncedCount;
  final int duplicateCount;
  final int poisonCount;
  final int failedCount;
  final int retriedCount;
  final bool clockSkew;
  final bool deviceRevoked;
  final bool authBlocked;
  final String? lastError;

  bool get hadWork => processedCount > 0 || retriedCount > 0;

  PushRunSummary merge(PushRunSummary other) {
    return PushRunSummary(
      batchesSent: batchesSent + other.batchesSent,
      processedCount: processedCount + other.processedCount,
      syncedCount: syncedCount + other.syncedCount,
      duplicateCount: duplicateCount + other.duplicateCount,
      poisonCount: poisonCount + other.poisonCount,
      failedCount: failedCount + other.failedCount,
      retriedCount: retriedCount + other.retriedCount,
      clockSkew: clockSkew || other.clockSkew,
      deviceRevoked: deviceRevoked || other.deviceRevoked,
      authBlocked: authBlocked || other.authBlocked,
      lastError: other.lastError ?? lastError,
    );
  }
}

/// Read-only snapshot surfaced in the Home sync indicator (`TAS2-32`,
/// `TAS2-78`).
class SyncStatusSnapshot {
  const new({
    required this.pendingCount,
    this.poisonCount = 0,
    this.failedCount = 0,
    this.lastSyncAtMs,
    this.clockSkew = false,
  });

  final int pendingCount;
  final int poisonCount;
  final int failedCount;
  final int? lastSyncAtMs;
  final bool clockSkew;

  int get attentionCount => poisonCount + failedCount;
}
