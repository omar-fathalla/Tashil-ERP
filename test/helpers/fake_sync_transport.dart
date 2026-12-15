import 'dart:async';

import 'package:tashil_erp/core/providers.dart';

const String kSyncTestCompanyId = '01J0000000C0MPANYA00000001';
const String kSyncTestDeviceId = '01J0000000DEV1CE0000000001';
const String kSyncTestBranchId = '01J0000000BRANCH0000000001';
const String kSyncTestMemberId = '01J0000000MEMBER0000000001';

/// Shared Step 05 stateful fake `syncPush` transport (`TAS2-32` / `TAS2-100`).
///
/// Simulates server idempotency, hash conflicts, permanent rejections, offline
/// transport failures, post-write timeouts, and injectable mid-batch network
/// kills.
class FakeSyncPushTransport implements SyncPushTransport {
  final Map<String, ({String hash, Map<String, Object?> payload})> stored =
      <String, ({String hash, Map<String, Object?> payload})>{};
  final List<SyncPushRequest> receivedRequests = <SyncPushRequest>[];

  /// Optional per-seq server outcome history recorded across all pushes.
  final List<int> createdSeqs = <int>[];
  final List<int> duplicateSeqs = <int>[];

  /// When `false`, [pushBatch] throws a transient offline error before any
  /// server writes occur.
  bool online = true;

  /// When `true`, writes the full batch to [stored] first and then throws a
  /// transient `deadline-exceeded` timeout before returning the response.
  bool failAfterStoringBatch = false;

  /// When `true`, [pushBatch] throws an intermittent deadline timeout after
  /// server commits on EVERY call while enabled (reset manually by caller).
  bool alwaysTimeoutAfterStoringBatch = false;

  int? killAfterStoringCount;
  SyncPushTransportException? nextError;
  Error? nextUnexpectedError;
  Set<int> failSeqs = <int>{};
  Set<int> omitAckSeqs = <int>{};
  bool reportClockSkew = false;
  String deviceStatus = 'active';
  Completer<void>? gate;

  @override
  Future<SyncPushResponse> pushBatch(SyncPushRequest request) async {
    receivedRequests.add(request);
    if (gate != null) {
      await gate!.future;
    }

    if (!online) {
      throw const SyncPushTransportException(
        kind: SyncTransportErrorKind.transient,
        code: 'unavailable',
        message: 'Simulated offline network drop',
      );
    }

    if (nextUnexpectedError != null) {
      final err = nextUnexpectedError!;
      nextUnexpectedError = null;
      throw err;
    }

    if (nextError != null) {
      final err = nextError!;
      nextError = null;
      throw err;
    }

    final results = <SyncPushItemResult>[];
    var storedInThisBatch = 0;
    var lastAckedSeq = 0;

    for (final item in request.items) {
      if (killAfterStoringCount != null &&
          storedInThisBatch >= killAfterStoringCount!) {
        killAfterStoringCount = null;
        throw const SyncPushTransportException(
          kind: SyncTransportErrorKind.transient,
          code: 'unavailable',
          message: 'Simulated mid-batch network drop',
        );
      }

      if (omitAckSeqs.contains(item.seq)) {
        continue;
      }

      if (failSeqs.contains(item.seq)) {
        results.add(
          SyncPushItemResult(
            seq: item.seq,
            status: SyncPushItemStatus.failed,
            reason: 'disallowed_collection:test',
          ),
        );
        continue;
      }

      final key = '${item.collection}/${item.docId}';
      final existing = stored[key];
      if (existing == null) {
        stored[key] = (hash: item.hash, payload: item.payload);
        storedInThisBatch++;
        lastAckedSeq = item.seq;
        createdSeqs.add(item.seq);
        results.add(
          SyncPushItemResult(seq: item.seq, status: SyncPushItemStatus.created),
        );
      } else if (existing.hash == item.hash) {
        lastAckedSeq = item.seq;
        duplicateSeqs.add(item.seq);
        results.add(
          SyncPushItemResult(
            seq: item.seq,
            status: SyncPushItemStatus.duplicate,
          ),
        );
      } else {
        results.add(
          SyncPushItemResult(
            seq: item.seq,
            status: SyncPushItemStatus.conflict,
            reason: 'hash_conflict',
          ),
        );
      }
    }

    if (failAfterStoringBatch || alwaysTimeoutAfterStoringBatch) {
      failAfterStoringBatch = false;
      throw const SyncPushTransportException(
        kind: SyncTransportErrorKind.transient,
        code: 'deadline-exceeded',
        message: 'Simulated RPC timeout after server write',
      );
    }

    return SyncPushResponse(
      serverTimeMs: request.deviceNowMs + (reportClockSkew ? 600000 : 100),
      clockOffsetMs: reportClockSkew ? 600000 : 100,
      clockSkew: reportClockSkew,
      deviceStatus: deviceStatus,
      lastAckedSeq: lastAckedSeq,
      results: results,
    );
  }
}

/// Shared helper committing a deterministic `sales` document + outbox row
/// atomically through [DocumentCommitter].
Future<String> commitSampleSale(
  DocumentCommitter committer, {
  int totalPiastres = 1000,
  String? explicitDocId,
  String branchId = kSyncTestBranchId,
  String deviceId = kSyncTestDeviceId,
  String memberId = kSyncTestMemberId,
}) async {
  final result = await committer.commit<String>(
    docType: 'sale',
    collection: 'sales',
    branchId: branchId,
    deviceId: deviceId,
    createdBy: memberId,
    explicitDocId: explicitDocId,
    buildPayload: (env) => <String, Object?>{
      'id': env.id,
      'branchId': env.branchId,
      'deviceId': env.deviceId,
      'deviceSeq': env.deviceSeq,
      'deviceTime': env.deviceTimeUtc,
      'businessDay': env.businessDay,
      'totalPiastres': totalPiastres,
    },
    writeDocument: (meta) async => meta.id,
  );
  return result.value;
}
