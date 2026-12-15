import 'package:flutter/foundation.dart' show immutable;

/// Outbox row counts grouped by canonical status (`core-schema §6.3`).
@immutable
class SyncOutboxStatusCounts {
  const new({
    this.pending = 0,
    this.inFlight = 0,
    this.synced = 0,
    this.poison = 0,
    this.failed = 0,
  });

  final int pending;
  final int inFlight;
  final int synced;
  final int poison;
  final int failed;

  int get total => pending + inFlight + synced + poison + failed;

  /// Rows requiring attention (`poison` = server hash conflict dead-letter;
  /// `failed` = permanent rejection).
  int get attentionCount => poison + failed;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SyncOutboxStatusCounts &&
          pending == other.pending &&
          inFlight == other.inFlight &&
          synced == other.synced &&
          poison == other.poison &&
          failed == other.failed;

  @override
  int get hashCode => Object.hash(pending, inFlight, synced, poison, failed);
}

/// Read-only projection of one `sync_outbox` row for the dev Sync Inspector
/// (`TAS2-110`).
@immutable
class SyncInspectorOutboxItem {
  const new({
    required this.seq,
    required this.docType,
    required this.collection,
    required this.docId,
    required this.status,
    required this.attempts,
    required this.createdAtMs,
    this.nextAttemptAtMs,
    this.lastError,
    this.ackedAtMs,
  });

  final int seq;
  final String docType;
  final String collection;
  final String docId;
  final String status;
  final int attempts;
  final int createdAtMs;
  final int? nextAttemptAtMs;
  final String? lastError;
  final int? ackedAtMs;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SyncInspectorOutboxItem &&
          seq == other.seq &&
          docType == other.docType &&
          collection == other.collection &&
          docId == other.docId &&
          status == other.status &&
          attempts == other.attempts &&
          createdAtMs == other.createdAtMs &&
          nextAttemptAtMs == other.nextAttemptAtMs &&
          lastError == other.lastError &&
          ackedAtMs == other.ackedAtMs;

  @override
  int get hashCode => Object.hash(
    seq,
    docType,
    collection,
    docId,
    status,
    attempts,
    createdAtMs,
    nextAttemptAtMs,
    lastError,
    ackedAtMs,
  );
}

/// Read-only projection of one `sync_cursors` row plus its optional
/// `last_full_snapshot_at:<collection>` timestamp.
@immutable
class SyncInspectorCursorItem {
  const new({
    required this.collection,
    required this.updatedAtMs,
    required this.docId,
    this.lastFullSnapshotAtMs,
  });

  final String collection;
  final int updatedAtMs;
  final String docId;
  final int? lastFullSnapshotAtMs;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SyncInspectorCursorItem &&
          collection == other.collection &&
          updatedAtMs == other.updatedAtMs &&
          docId == other.docId &&
          lastFullSnapshotAtMs == other.lastFullSnapshotAtMs;

  @override
  int get hashCode =>
      Object.hash(collection, updatedAtMs, docId, lastFullSnapshotAtMs);
}

/// Combined live snapshot rendered by the dev-only Sync Inspector screen
/// (`docs/plan/steps/06-sync-field-test.md`, `TAS2-110`).
@immutable
class SyncInspectorSnapshot {
  const new({
    this.outboxCounts = const SyncOutboxStatusCounts(),
    this.outboxRows = const <SyncInspectorOutboxItem>[],
    this.cursors = const <SyncInspectorCursorItem>[],
    this.lastPushAtMs,
    this.lastPullAtMs,
    this.clockSkew = false,
    this.nextSeq,
    this.ulidLastMs,
  });

  final SyncOutboxStatusCounts outboxCounts;
  final List<SyncInspectorOutboxItem> outboxRows;
  final List<SyncInspectorCursorItem> cursors;
  final int? lastPushAtMs;
  final int? lastPullAtMs;
  final bool clockSkew;
  final int? nextSeq;
  final int? ulidLastMs;
}
