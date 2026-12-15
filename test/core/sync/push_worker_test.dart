import 'dart:async';
import 'dart:io';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/auth/device_storage.dart';
import 'package:tashil_erp/core/auth/drift_role_store.dart';
import 'package:tashil_erp/core/auth/role.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/ids/ulid_factory.dart';
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/core/telemetry/telemetry_service.dart';

const String _companyId = '01J0000000C0MPANYA00000001';
const String _deviceId = '01J0000000DEV1CE0000000001';
const String _branchId = '01J0000000BRANCH0000000001';
const String _memberId = '01J0000000MEMBER0000000001';

/// Stateful fake `syncPush` transport that simulates server idempotency,
/// hash conflicts, permanent rejections, and injectable mid-batch network
/// kills (`docs/plan/steps/05-sync-engine.md` PR A).
class _FakeSyncPushTransport implements SyncPushTransport {
  final Map<String, ({String hash, Map<String, Object?> payload})> stored = {};
  final List<SyncPushRequest> receivedRequests = [];

  int? killAfterStoringCount;
  SyncPushTransportException? nextError;
  Error? nextUnexpectedError;
  Set<int> failSeqs = {};
  Set<int> omitAckSeqs = {};
  bool reportClockSkew = false;
  String deviceStatus = 'active';
  Completer<void>? gate;

  @override
  Future<SyncPushResponse> pushBatch(SyncPushRequest request) async {
    receivedRequests.add(request);
    if (gate != null) {
      await gate!.future;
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
        results.add(
          SyncPushItemResult(seq: item.seq, status: SyncPushItemStatus.created),
        );
      } else if (existing.hash == item.hash) {
        lastAckedSeq = item.seq;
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

void main() {
  group('SyncPush models, backoff & error classification (TAS2-32)', () {
    test(
      'PushBackoffPolicy grows exponentially with jitter and caps at 5 min',
      () {
        const minPolicy = PushBackoffPolicy(nextRandomUnit: _zero);
        const maxPolicy = PushBackoffPolicy(nextRandomUnit: _one);

        // Attempt 1: 1s..2s
        expect(minPolicy.delayMsForAttempt(1), 1000);
        expect(maxPolicy.delayMsForAttempt(1), 2000);

        // Attempt 2: 2s..4s
        expect(minPolicy.delayMsForAttempt(2), 2000);
        expect(maxPolicy.delayMsForAttempt(2), 4000);

        // High attempts cap cleanly at 5 minutes (300,000 ms)
        expect(minPolicy.delayMsForAttempt(15), 300000);
        expect(maxPolicy.delayMsForAttempt(25), 300000);

        // Reconnect jitter 0..10s
        expect(minPolicy.reconnectJitterMs(), 0);
        expect(maxPolicy.reconnectJitterMs(), 10000);
        expect(maxPolicy.reconnectJitterMs(maxJitterMs: 0), 0);
      },
    );

    test(
      'FirebaseSyncPushTransport classifies Functions error codes accurately',
      () {
        expect(
          FirebaseSyncPushTransport.classifyFunctionsErrorCode(
            'unauthenticated',
          ),
          SyncTransportErrorKind.authBlocked,
        );
        expect(
          FirebaseSyncPushTransport.classifyFunctionsErrorCode(
            'permission-denied',
          ),
          SyncTransportErrorKind.authBlocked,
        );
        expect(
          FirebaseSyncPushTransport.classifyFunctionsErrorCode(
            'invalid-argument',
          ),
          SyncTransportErrorKind.permanent,
        );
        expect(
          FirebaseSyncPushTransport.classifyFunctionsErrorCode(
            'failed-precondition',
          ),
          SyncTransportErrorKind.permanent,
        );
        expect(
          FirebaseSyncPushTransport.classifyFunctionsErrorCode('unavailable'),
          SyncTransportErrorKind.transient,
        );
        expect(
          FirebaseSyncPushTransport.classifyFunctionsErrorCode(
            'deadline-exceeded',
          ),
          SyncTransportErrorKind.transient,
        );
        expect(
          FirebaseSyncPushTransport.classifyFunctionsErrorCode('aborted'),
          SyncTransportErrorKind.transient,
        );
        expect(
          FirebaseSyncPushTransport.classifyFunctionsErrorCode(
            'custom-unknown',
          ),
          SyncTransportErrorKind.transient,
        );
      },
    );

    test(
      'SyncPushResponse & SyncPushRequest JSON serialization round-trips',
      () {
        final request = SyncPushRequest(
          deviceNowMs: 1735000000000,
          items: [
            SyncPushItem(
              seq: 1,
              docType: 'sale',
              collection: 'sales',
              docId: '01J00000000000000000000001',
              payload: const <String, Object?>{'totalPiastres': 1250},
              hash: 'a' * 64,
              prevHash: '',
              deviceTime: 1735000000000,
            ),
          ],
        );
        final encoded = request.toJson();
        expect(encoded['deviceNowMs'], 1735000000000);
        expect((encoded['docs']! as List).length, 1);

        final response = SyncPushResponse.fromJson(<String, Object?>{
          'serverTimeMs': 1735000000100,
          'clockOffsetMs': 100,
          'clockSkew': true,
          'deviceStatus': 'revoked',
          'lastAckedSeq': 4,
          'results': <Object?>[
            <String, Object?>{
              'seq': 1,
              'status': 'created',
              'flags': <String>['clock_skew'],
            },
            <String, Object?>{'seq': 2, 'status': 'duplicate'},
            <String, Object?>{
              'seq': 3,
              'status': 'conflict',
              'reason': 'hash_conflict',
            },
            <String, Object?>{
              'seq': 4,
              'status': 'failed',
              'reason': 'module_disabled:pos',
            },
          ],
        });
        expect(response.clockSkew, isTrue);
        expect(response.deviceStatus, 'revoked');
        expect(response.results.map((r) => r.status).toList(), [
          SyncPushItemStatus.created,
          SyncPushItemStatus.duplicate,
          SyncPushItemStatus.conflict,
          SyncPushItemStatus.failed,
        ]);
        expect(response.results.first.flags, ['clock_skew']);

        expect(() => SyncPushItemStatus.parse('bogus'), throwsFormatException);
        expect(
          () => SyncPushResponse.fromJson(const <String, Object?>{}),
          throwsFormatException,
        );
      },
    );
  });

  group('PushWorker outbox state machine & fake transport (TAS2-32)', () {
    late AppDatabase db;
    late _FakeSyncPushTransport transport;
    late DateTime now;
    late DocumentCommitter committer;
    late UlidFactory ulids;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      transport = _FakeSyncPushTransport();
      now = DateTime.utc(2026, 12, 15, 10);
      ulids = UlidFactory();
      committer = DocumentCommitter(db, ulidFactory: ulids, now: () => now);
    });

    tearDown(() async {
      await db.close();
    });

    Future<String> enqueueSale({
      int totalPiastres = 1000,
      String? explicitDocId,
    }) async {
      final result = await committer.commit<String>(
        docType: 'sale',
        collection: 'sales',
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _memberId,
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

    test(
      'transitions pending -> in_flight -> synced/poison/failed, mirrors '
      'sensitive_audit_logs, and never lets poison/failed block later rows',
      () async {
        final auditRepo = DriftSensitiveAuditRepository(
          db,
          branchId: () => _branchId,
          deviceId: () => _deviceId,
          now: () => now,
          committer: committer,
        );

        final audit1Id = ulids.next(now.millisecondsSinceEpoch);
        final audit2Id = ulids.next(now.millisecondsSinceEpoch + 1);
        final audit3Id = ulids.next(now.millisecondsSinceEpoch + 2);

        // Pre-seed server with a conflicting hash for audit2Id so server
        // returns `conflict` -> `poison`.
        transport.stored['auditLogs/$audit2Id'] = (
          hash: 'f' * 64,
          payload: const <String, Object?>{'tampered': true},
        );

        Future<void> logAudit(String id, String action) {
          return auditRepo.append(
            SensitiveAuditEntry(
              id: id,
              action: action,
              permission: 'pos.discount',
              actorMemberId: _memberId,
              actorName: 'كاشير 1',
              occurredAtMs: now.millisecondsSinceEpoch,
              businessDay: '20261215',
            ),
          );
        }

        await logAudit(audit1Id, 'pos.discount_override'); // seq 1 -> created
        await logAudit(audit2Id, 'pos.void_sale'); // seq 2 -> conflict (poison)
        await logAudit(audit3Id, 'pos.refund'); // seq 3 -> failed
        final sale4Id = await enqueueSale(totalPiastres: 2500); // seq 4 -> ok

        transport
          ..failSeqs = {3}
          ..reportClockSkew = true;

        final worker = PushWorker(
          db,
          transport: transport,
          now: () => now,
          backoffPolicy: const PushBackoffPolicy(nextRandomUnit: _zero),
        );

        final summary = await worker.drain();
        expect(summary.batchesSent, 1);
        expect(summary.syncedCount, 2); // seq 1 & seq 4
        expect(summary.poisonCount, 1); // seq 2
        expect(summary.failedCount, 1); // seq 3
        expect(summary.clockSkew, isTrue);

        final outboxRows = await (db.select(
          db.syncOutbox,
        )..orderBy([(t) => OrderingTerm.asc(t.seq)])).get();
        expect(outboxRows.map((r) => r.status).toList(), [
          'synced',
          'poison',
          'failed',
          'synced',
        ]);
        expect(outboxRows[0].ackedAt, now.millisecondsSinceEpoch);
        expect(outboxRows[1].lastError, 'hash_conflict');
        expect(outboxRows[2].lastError, 'disallowed_collection:test');
        expect(outboxRows[3].ackedAt, now.millisecondsSinceEpoch);

        // Document table status mirrored accurately for sensitive_audit_logs.
        final auditRows = await (db.select(
          db.sensitiveAuditLogs,
        )..orderBy([(t) => OrderingTerm.asc(t.deviceSeq)])).get();
        expect(auditRows.map((r) => r.syncStatus).toList(), [
          'synced',
          'poison',
          'failed',
        ]);
        expect(auditRows[0].syncedAt, now.millisecondsSinceEpoch);
        expect(auditRows[1].syncedAt, isNull);
        expect(auditRows[2].syncedAt, isNull);

        // Next sale commits cleanly and drains despite earlier poison/failed rows.
        final sale5Id = await enqueueSale(totalPiastres: 3500);
        final summary2 = await worker.drain();
        expect(summary2.syncedCount, 1);
        expect(transport.stored.containsKey('sales/$sale4Id'), isTrue);
        expect(transport.stored.containsKey('sales/$sale5Id'), isTrue);
      },
    );

    test('kill network mid-batch: retry sends same seq/ULID and yields zero '
        'duplicates', () async {
      for (var i = 0; i < 5; i++) {
        await enqueueSale(totalPiastres: 1000 * (i + 1));
      }

      // Server persists first 3 docs then connection drops before ACK.
      transport.killAfterStoringCount = 3;

      final worker = PushWorker(
        db,
        transport: transport,
        now: () => now,
        backoffPolicy: const PushBackoffPolicy(nextRandomUnit: _zero),
      );

      final firstTry = await worker.drain();
      expect(firstTry.batchesSent, 1);
      expect(firstTry.syncedCount, 0);
      expect(firstTry.retriedCount, 5);
      expect(transport.stored.length, 3);

      // All 5 rows rolled back to `pending` with backoff (`attempts = 1`).
      final afterDrop = await (db.select(
        db.syncOutbox,
      )..orderBy([(t) => OrderingTerm.asc(t.seq)])).get();
      expect(afterDrop.every((r) => r.status == 'pending'), isTrue);
      expect(afterDrop.every((r) => r.attempts == 1), isTrue);
      expect(
        afterDrop.every(
          (r) => r.nextAttemptAt == now.millisecondsSinceEpoch + 1000,
        ),
        isTrue,
      );

      // Immediate retry before backoff window expires sends nothing.
      final tooEarly = await worker.drain();
      expect(tooEarly.batchesSent, 0);

      // Advance clock past backoff -> retry succeeds with 3 duplicates +
      // 2 created.
      now = now.add(const Duration(seconds: 2));
      final retryResult = await worker.drain();
      expect(retryResult.batchesSent, 1);
      expect(retryResult.syncedCount, 5);
      expect(retryResult.duplicateCount, 3);
      expect(transport.stored.length, 5);

      // Verify exact same docIds & seqs were retried (never minted new ULIDs).
      final firstBatchIds = transport.receivedRequests[0].items
          .map((e) => '${e.seq}:${e.docId}')
          .toList();
      final retryBatchIds = transport.receivedRequests[1].items
          .map((e) => '${e.seq}:${e.docId}')
          .toList();
      expect(retryBatchIds, firstBatchIds);
    });

    test(
      'drains 45 pending rows in ordered batches capped at 20 (20, 20, 5)',
      () async {
        for (var i = 0; i < 45; i++) {
          await enqueueSale(totalPiastres: 100 + i);
        }

        final worker = PushWorker(db, transport: transport, now: () => now);
        final summary = await worker.drain();

        expect(summary.batchesSent, 3);
        expect(summary.syncedCount, 45);
        expect(transport.receivedRequests.map((r) => r.items.length).toList(), [
          20,
          20,
          5,
        ]);

        final allSeqs = transport.receivedRequests
            .expand((r) => r.items.map((i) => i.seq))
            .toList();
        expect(allSeqs, List<int>.generate(45, (i) => i + 1));
      },
    );

    test(
      'recovers stale in_flight rows, handles authBlocked without data loss, '
      'handles missing server ACK and local JSON corruption',
      () async {
        await enqueueSale(totalPiastres: 500); // seq 1
        await enqueueSale(totalPiastres: 600); // seq 2
        await enqueueSale(totalPiastres: 700); // seq 3

        // Simulate crash leaving seq 1 in `in_flight` and seq 2 corrupted JSON.
        await (db.update(db.syncOutbox)..where((t) => t.seq.equals(1))).write(
          const SyncOutboxCompanion(status: Value('in_flight')),
        );
        await (db.update(db.syncOutbox)..where((t) => t.seq.equals(2))).write(
          const SyncOutboxCompanion(payloadJson: Value('{broken-json')),
        );

        final worker = PushWorker(
          db,
          transport: transport,
          now: () => now,
          backoffPolicy: const PushBackoffPolicy(nextRandomUnit: _zero),
        );

        // First call hits authBlocked -> seq 1 & 3 stay `pending`, seq 2
        // `failed`.
        transport.nextError = const SyncPushTransportException(
          kind: SyncTransportErrorKind.authBlocked,
          code: 'unauthenticated',
          message: 'Device token expired',
        );
        final blocked = await worker.drain();
        expect(blocked.authBlocked, isTrue);
        expect(blocked.failedCount, 1);

        final rowsAfterAuth = await (db.select(
          db.syncOutbox,
        )..orderBy([(t) => OrderingTerm.asc(t.seq)])).get();
        expect(rowsAfterAuth.map((r) => r.status).toList(), [
          'pending',
          'failed',
          'pending',
        ]);

        // Next call omits ACK for seq 3 -> seq 1 synced, seq 3 rolled back
        // with backoff.
        transport.omitAckSeqs = {3};
        final partialAck = await worker.pushOnce();
        expect(partialAck.syncedCount, 1);
        expect(partialAck.retriedCount, 1);

        // Advance clock and clear omitAckSeqs -> seq 3 syncs.
        transport.omitAckSeqs = {};
        now = now.add(const Duration(seconds: 5));
        final finalRun = await worker.drain();
        expect(finalRun.syncedCount, 1);
      },
    );

    test(
      'enforces single-flight guard and invokes onAfterAck backup pruning',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'tashil_push_bk_',
        );
        addTearDown(() => tempDir.delete(recursive: true));
        final backupPath = p.join(tempDir.path, 'backup.sqlite');
        const backupService = OutboxBackupService();

        await enqueueSale();
        await enqueueSale(totalPiastres: 2000);
        final initialBk = await backupService.backupUnsynced(
          sourceDb: db,
          backupPath: backupPath,
        );
        expect(initialBk.unsyncedBackedUpCount, 2);

        final gate = Completer<void>();
        transport.gate = gate;

        var afterAckCalls = 0;
        final worker = PushWorker(
          db,
          transport: transport,
          now: () => now,
          onAfterAck: () async {
            afterAckCalls++;
            await backupService.backupUnsynced(
              sourceDb: db,
              backupPath: backupPath,
            );
          },
        );

        // Launch two concurrent drains while transport is gated.
        final f1 = worker.drain();
        final f2 = worker.pushOnce();
        expect(worker.isRunning, isTrue);
        gate.complete();

        final results = await Future.wait([f1, f2]);
        expect(transport.receivedRequests.length, 1);
        expect(results[0].syncedCount, 2);
        expect(results[1].syncedCount, 2);
        expect(afterAckCalls, 1);

        // Backup SQLite file now has 0 unsynced rows after ACK pruning.
        final freshDb = AppDatabase(NativeDatabase.memory());
        addTearDown(freshDb.close);
        final restoreRes = await backupService.restoreUnsynced(
          targetDb: freshDb,
          backupPath: backupPath,
        );
        expect(restoreRes.restoredCount, 0);
        expect(restoreRes.corruptedSkippedCount, 0);
      },
    );

    test('PushSyncScheduler handles post-commit coalescing, reconnect jitter, '
        'and empty-outbox battery safeguard', () async {
      final recordedDelays = <Duration>[];
      final worker = PushWorker(db, transport: transport, now: () => now);
      final outboxWriter = OutboxWriter(db, now: () => now);

      final scheduler = PushSyncScheduler(
        worker: worker,
        countPending: outboxWriter.countPending,
        backoffPolicy: const PushBackoffPolicy(nextRandomUnit: _half),
        sleep: (delay) async => recordedDelays.add(delay),
      );
      addTearDown(scheduler.dispose);

      // Empty outbox: triggerIfPending and notifyOnline skip sleep & network.
      expect(await scheduler.triggerIfPending(), isNull);
      expect(await scheduler.notifyOnline(), isNull);
      expect(recordedDelays, isEmpty);
      expect(transport.receivedRequests, isEmpty);

      // Enqueue 1 doc and trigger notifyOnline -> sleeps 5s jitter
      // (0.5 * 10s), then pushes.
      await enqueueSale(totalPiastres: 400);
      final onlineRes = await scheduler.notifyOnline();
      expect(recordedDelays, [const Duration(seconds: 5)]);
      expect(onlineRes?.syncedCount, 1);

      // Coalesced commit arriving mid-flight triggers a follow-up drain.
      await enqueueSale(totalPiastres: 500);
      final gate = Completer<void>();
      transport.gate = gate;

      final inFlightCommit = scheduler.notifyCommit();
      // Wait until first request hits transport.
      await Future<void>.delayed(Duration.zero);
      await enqueueSale(totalPiastres: 600);
      final coalesced = await scheduler.notifyCommit();
      expect(coalesced, isNull); // queued for follow-up

      transport.gate = null;
      gate.complete();
      final combined = await inFlightCommit;
      expect(combined?.syncedCount, 2);
      expect(transport.stored.length, 3);

      // Periodic timer start/dispose lifecycle.
      scheduler.start();
      expect(scheduler.isRunning, isTrue);
      scheduler.dispose();
      expect(scheduler.isRunning, isFalse);
    });

    test('lastSyncAtProvider, syncStatusSnapshotProvider, and '
        'documentCommitterProvider auto-push wire cleanly', () async {
      final identity = DeviceIdentity(
        companyId: _companyId,
        deviceId: _deviceId,
        branchId: _branchId,
        invoicePrefix: 'D1',
        label: 'كاشير 1',
        activatedAtMs: now.millisecondsSinceEpoch,
      );

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
          initialDeviceIdentityProvider.overrideWithValue(identity),
          syncPushTransportProvider.overrideWithValue(transport),
          outboxBackupPathProvider.overrideWithValue(() async => null),
          pushBackoffPolicyProvider.overrideWithValue(
            const PushBackoffPolicy(nextRandomUnit: _zero),
          ),
        ],
      );
      addTearDown(container.dispose);

      final lastSyncSub = container.listen(lastSyncAtProvider, (_, _) {});
      final snapshotSub = container.listen(
        syncStatusSnapshotProvider,
        (_, _) {},
      );
      addTearDown(lastSyncSub.close);
      addTearDown(snapshotSub.close);

      expect(await container.read(lastSyncAtProvider.future), isNull);

      // Committing via documentCommitterProvider automatically triggers push!
      final wiredCommitter = container.read(documentCommitterProvider);
      await wiredCommitter.commit<void>(
        docType: 'sale',
        collection: 'sales',
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _memberId,
        buildPayload: (env) => <String, Object?>{
          'id': env.id,
          'branchId': env.branchId,
          'deviceId': env.deviceId,
          'deviceSeq': env.deviceSeq,
          'deviceTime': env.deviceTimeUtc,
          'businessDay': env.businessDay,
          'totalPiastres': 9900,
        },
        writeDocument: (_) async {},
      );

      // Allow microtasks / async auto-push and Drift stream notifications to
      // settle cleanly.
      int? lastSyncAt;
      SyncStatusSnapshot? snapshot;
      for (var i = 0; i < 50; i++) {
        lastSyncAt = container.read(lastSyncAtProvider).asData?.value;
        snapshot = container.read(syncStatusSnapshotProvider).asData?.value;
        if (transport.stored.isNotEmpty &&
            lastSyncAt == now.millisecondsSinceEpoch &&
            snapshot != null &&
            snapshot.lastSyncAtMs == now.millisecondsSinceEpoch &&
            snapshot.pendingCount == 0) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }

      expect(transport.stored.length, 1);
      expect(lastSyncAt, now.millisecondsSinceEpoch);
      expect(snapshot, isNotNull);
      expect(snapshot!.pendingCount, 0);
      expect(snapshot.attentionCount, 0);
      expect(snapshot.lastSyncAtMs, now.millisecondsSinceEpoch);
      expect(snapshot.clockSkew, isFalse);
    });

    test('FirebaseSyncPushTransport parses valid responses and maps every '
        'error category cleanly', () async {
      final sampleReq = SyncPushRequest(
        deviceNowMs: now.millisecondsSinceEpoch,
        items: [
          SyncPushItem(
            seq: 1,
            docType: 'sale',
            collection: 'sales',
            docId: ulids.next(now.millisecondsSinceEpoch),
            payload: const <String, Object?>{'totalPiastres': 100},
            hash: 'a' * 64,
            prevHash: '',
            deviceTime: now.millisecondsSinceEpoch,
          ),
        ],
      );

      final okTransport = FirebaseSyncPushTransport(
        invokeCallable: (_) async => <String, Object?>{
          'serverTimeMs': 1735000000000,
          'clockOffsetMs': 0,
          'clockSkew': false,
          'deviceStatus': 'active',
          'lastAckedSeq': 1,
          'results': <Object?>[
            <String, Object?>{'seq': 1, 'status': 'created'},
          ],
        },
      );
      final okRes = await okTransport.pushBatch(sampleReq);
      expect(okRes.results.single.status, SyncPushItemStatus.created);

      final nonMap = FirebaseSyncPushTransport(
        invokeCallable: (_) async => 'unexpected-string',
      );
      await expectLater(
        () => nonMap.pushBatch(sampleReq),
        throwsA(
          isA<SyncPushTransportException>().having(
            (e) => e.kind,
            'kind',
            SyncTransportErrorKind.permanent,
          ),
        ),
      );

      final authFail = FirebaseSyncPushTransport(
        invokeCallable: (_) async => throw FirebaseFunctionsException(
          code: 'permission-denied',
          message: 'locked',
        ),
      );
      await expectLater(
        () => authFail.pushBatch(sampleReq),
        throwsA(
          isA<SyncPushTransportException>()
              .having((e) => e.kind, 'kind', SyncTransportErrorKind.authBlocked)
              .having((e) => e.toString(), 'toString', contains('locked')),
        ),
      );

      final timedOut = FirebaseSyncPushTransport(
        invokeCallable: (_) async => throw TimeoutException('slow'),
      );
      await expectLater(
        () => timedOut.pushBatch(sampleReq),
        throwsA(
          isA<SyncPushTransportException>().having(
            (e) => e.kind,
            'kind',
            SyncTransportErrorKind.transient,
          ),
        ),
      );

      final badFormat = FirebaseSyncPushTransport(
        invokeCallable: (_) async => <String, Object?>{
          'results': <Object?>['not-a-map'],
        },
      );
      await expectLater(
        () => badFormat.pushBatch(sampleReq),
        throwsA(
          isA<SyncPushTransportException>().having(
            (e) => e.kind,
            'kind',
            SyncTransportErrorKind.permanent,
          ),
        ),
      );

      final genericErr = FirebaseSyncPushTransport(
        invokeCallable: (_) async => throw StateError('socket closed'),
      );
      await expectLater(
        () => genericErr.pushBatch(sampleReq),
        throwsA(
          isA<SyncPushTransportException>().having(
            (e) => e.kind,
            'kind',
            SyncTransportErrorKind.transient,
          ),
        ),
      );
    });

    test('handles non-object JSON payload, unexpected transport error, and '
        'fail-open backup telemetry in pushWorkerProvider', () async {
      // Row with JSON array payload (valid JSON, not an object) fails
      // permanently without making a network call when alone in a batch.
      await enqueueSale();
      await (db.update(db.syncOutbox)..where((t) => t.seq.equals(1))).write(
        const SyncOutboxCompanion(payloadJson: Value('[1,2,3]')),
      );

      final worker = PushWorker(
        db,
        transport: transport,
        now: () => now,
        backoffPolicy: const PushBackoffPolicy(nextRandomUnit: _zero),
      );
      final corruptOnly = await worker.pushOnce();
      expect(corruptOnly.batchesSent, 0);
      expect(corruptOnly.failedCount, 1);

      // Next sale hits an unexpected non-SyncPushTransportException error.
      await enqueueSale(totalPiastres: 1200);
      transport.nextUnexpectedError = StateError('unexpected crash');
      final unexpected = await worker.pushOnce();
      expect(unexpected.retriedCount, 1);
      expect(unexpected.lastError, contains('unexpected crash'));

      // Verify provider defaults and fail-open onAfterAck backup telemetry.
      final recordedReasons = <String?>[];
      final recordingTelemetry = _RecordingErrorTelemetry(recordedReasons);
      final tempDir = await Directory.systemTemp.createTemp('tashil_pv_bk_');
      addTearDown(() => tempDir.delete(recursive: true));
      final validBackupPath = p.join(tempDir.path, 'outbox_backup.sqlite');

      final defaultContainer = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
          telemetryServiceProvider.overrideWithValue(recordingTelemetry),
          outboxBackupPathProvider.overrideWithValue(
            () async => validBackupPath,
          ),
        ],
      );
      addTearDown(defaultContainer.dispose);
      expect(
        defaultContainer.read(syncPushTransportProvider),
        isA<FirebaseSyncPushTransport>(),
      );
      expect(
        defaultContainer.read(pushBackoffPolicyProvider),
        isA<PushBackoffPolicy>(),
      );

      // Advance clock past backoff so seq 2 succeeds with real backup refresh
      // and then test failing backup path records non-fatal telemetry.
      now = now.add(const Duration(seconds: 5));
      final failingBackupContainer = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
          syncPushTransportProvider.overrideWithValue(transport),
          telemetryServiceProvider.overrideWithValue(recordingTelemetry),
          outboxBackupPathProvider.overrideWithValue(
            () async => throw StateError('disk full'),
          ),
        ],
      );
      addTearDown(failingBackupContainer.dispose);

      final wiredWorker = failingBackupContainer.read(pushWorkerProvider);
      final acked = await wiredWorker.drain();
      expect(acked.syncedCount, 1);
      expect(recordedReasons, contains('outbox_backup_after_ack'));
    });

    test(
      'syncLifecycleProvider starts scheduler on activation, drains on '
      'connectivity online event and app resume, and stays off when inactive',
      () async {
        // Pure connectivity_plus result classification.
        expect(ConnectivityPlusMonitor.isOnlineFromResults(const []), isFalse);
        expect(
          ConnectivityPlusMonitor.isOnlineFromResults(const [
            ConnectivityResult.none,
          ]),
          isFalse,
        );
        expect(
          ConnectivityPlusMonitor.isOnlineFromResults(const [
            ConnectivityResult.wifi,
          ]),
          isTrue,
        );
        expect(
          ConnectivityPlusMonitor.isOnlineFromResults(const [
            ConnectivityResult.none,
            ConnectivityResult.mobile,
          ]),
          isTrue,
        );

        // Unactivated device -> lifecycle stays inactive without opening DB.
        final inactiveContainer = ProviderContainer(
          overrides: [initialDeviceIdentityProvider.overrideWithValue(null)],
        );
        addTearDown(inactiveContainer.dispose);
        final inactiveCtrl = inactiveContainer.read(syncLifecycleProvider);
        expect(inactiveCtrl.isActive, isFalse);
        expect(inactiveCtrl.isSchedulerRunning, isFalse);
        expect(await inactiveCtrl.onAppResumed(), isNull);

        // Activated device -> scheduler starts automatically, connectivity
        // online event triggers drain, and app resume drains pending rows.
        final identity = DeviceIdentity(
          companyId: _companyId,
          deviceId: _deviceId,
          branchId: _branchId,
          invoicePrefix: 'D1',
          label: 'كاشير 1',
          activatedAtMs: now.millisecondsSinceEpoch,
        );
        final onlineController = StreamController<bool>.broadcast();
        addTearDown(onlineController.close);

        final activeContainer = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            clockProvider.overrideWithValue(() => now),
            initialDeviceIdentityProvider.overrideWithValue(identity),
            syncPushTransportProvider.overrideWithValue(transport),
            outboxBackupPathProvider.overrideWithValue(() async => null),
            pushBackoffPolicyProvider.overrideWithValue(
              const PushBackoffPolicy(nextRandomUnit: _zero),
            ),
            connectivityMonitorProvider.overrideWithValue(
              StreamConnectivityMonitor(onlineController.stream),
            ),
          ],
        );
        addTearDown(activeContainer.dispose);

        final lifecycle = activeContainer.read(syncLifecycleProvider);
        expect(lifecycle.isActive, isTrue);
        expect(lifecycle.isSchedulerRunning, isTrue);

        // Enqueue offline doc directly into Drift (bypassing commit hook),
        // then emit an online connectivity transition -> triggers drain!
        await enqueueSale(totalPiastres: 3300);
        onlineController.add(true);
        for (var i = 0; i < 30; i++) {
          if (transport.stored.isNotEmpty) break;
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(transport.stored.length, 1);

        // Enqueue another doc and simulate app resume -> triggers drain!
        await enqueueSale(totalPiastres: 4400);
        final resumed = await lifecycle.onAppResumed();
        expect(resumed?.syncedCount, 1);
        expect(transport.stored.length, 2);

        // Regression test (TAS2-32 review): rebuilding syncLifecycleProvider on
        // identity changes (revocation -> reload/re-activation with updated
        // label) must stop and cleanly restart the shared PushSyncScheduler
        // without permanently disposing it.
        final storage = InMemoryDeviceIdentityStorage();
        final updatedIdentity = identity.copyWith(label: 'كاشير 1 (محدّث)');
        await storage.write(updatedIdentity);

        final rebuildContainer = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            clockProvider.overrideWithValue(() => now),
            deviceIdentityStorageProvider.overrideWithValue(storage),
            initialDeviceIdentityProvider.overrideWithValue(identity),
            syncPushTransportProvider.overrideWithValue(transport),
            outboxBackupPathProvider.overrideWithValue(() async => null),
            pushBackoffPolicyProvider.overrideWithValue(
              const PushBackoffPolicy(nextRandomUnit: _zero),
            ),
            connectivityMonitorProvider.overrideWithValue(
              StreamConnectivityMonitor(onlineController.stream),
            ),
          ],
        );
        addTearDown(rebuildContainer.dispose);

        final sub = rebuildContainer.listen(syncLifecycleProvider, (_, _) {});
        addTearDown(sub.close);
        expect(sub.read().isSchedulerRunning, isTrue);

        // Revoke -> lifecycle rebuilds to inactive (calls stop(), not dispose).
        await rebuildContainer
            .read(deviceActivationProvider.notifier)
            .markRevoked();
        expect(sub.read().isActive, isFalse);
        expect(sub.read().isSchedulerRunning, isFalse);

        // Re-activate / write updated label to storage & reload -> lifecycle
        // rebuilds active and restarts the SAME shared scheduler cleanly.
        await storage.write(updatedIdentity);
        await rebuildContainer.read(deviceActivationProvider.notifier).reload();
        expect(sub.read().isActive, isTrue);
        expect(sub.read().isSchedulerRunning, isTrue);

        // Post-commit notifyCommit still drains after rebuild!
        await enqueueSale(totalPiastres: 5500);
        final afterCommit = await rebuildContainer
            .read(pushSyncSchedulerProvider)
            .notifyCommit();
        expect(afterCommit?.syncedCount, 1);
        expect(transport.stored.length, 3);

        // Connectivity event still drains after rebuild!
        await enqueueSale(totalPiastres: 6600);
        onlineController.add(true);
        for (var i = 0; i < 30; i++) {
          if (transport.stored.length >= 4) break;
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(transport.stored.length, 4);

        // Disposing container stops the periodic scheduler cleanly.
        activeContainer.dispose();
        expect(lifecycle.isSchedulerRunning, isFalse);
      },
    );

    test('in_flight lease guard protects active flights from concurrent '
        'clobbering while still recovering expired flights', () async {
      await enqueueSale(totalPiastres: 1100); // seq 1
      await enqueueSale(totalPiastres: 2200); // seq 2

      // Mark seq 1 as actively `in_flight` with an unexpired 60s lease,
      // and seq 2 as stale `in_flight` whose lease already expired.
      await (db.update(db.syncOutbox)..where((t) => t.seq.equals(1))).write(
        SyncOutboxCompanion(
          status: const Value('in_flight'),
          nextAttemptAt: Value(now.millisecondsSinceEpoch + 60000),
        ),
      );
      await (db.update(db.syncOutbox)..where((t) => t.seq.equals(2))).write(
        SyncOutboxCompanion(
          status: const Value('in_flight'),
          nextAttemptAt: Value(now.millisecondsSinceEpoch - 1000),
        ),
      );

      final worker = PushWorker(
        db,
        transport: transport,
        now: () => now,
        backoffPolicy: const PushBackoffPolicy(nextRandomUnit: _zero),
      );

      // Only expired seq 2 is recovered & pushed; active seq 1 stays
      // untouched!
      final first = await worker.pushOnce();
      expect(first.syncedCount, 1);
      expect(
        transport.receivedRequests.single.items.map((i) => i.seq).toList(),
        [2],
      );

      // Once clock passes seq 1's lease, seq 1 is recovered & pushed.
      now = now.add(const Duration(seconds: 61));
      final second = await worker.pushOnce();
      expect(second.syncedCount, 1);
      expect(transport.receivedRequests.last.items.map((i) => i.seq).toList(), [
        1,
      ]);
    });

    test('PushWorker reports accurate remainingPendingCount across multi-batch '
        'drains for soft-revoked Auth cleanup (TAS2-82)', () async {
      await enqueueSale();
      await enqueueSale(totalPiastres: 2000);
      await enqueueSale(totalPiastres: 3000);

      final worker = PushWorker(
        db,
        transport: transport,
        now: () => now,
        batchSize: 2,
        backoffPolicy: const PushBackoffPolicy(nextRandomUnit: _zero),
      );

      final summary = await worker.drain();
      expect(summary.batchesSent, 2);
      expect(summary.syncedCount, 3);
      expect(transport.receivedRequests.length, 2);
      expect(transport.receivedRequests[0].remainingPendingCount, 1);
      expect(
        transport.receivedRequests[0].toJson()['remainingPendingCount'],
        1,
      );
      expect(transport.receivedRequests[1].remainingPendingCount, 0);
      expect(
        transport.receivedRequests[1].toJson()['remainingPendingCount'],
        0,
      );
    });
  });
}

class _RecordingErrorTelemetry extends NoopTelemetryService {
  new(this.reasons);

  final List<String?> reasons;

  @override
  Future<void> recordError(
    Object error,
    StackTrace? stackTrace, {
    String? reason,
    bool fatal = false,
  }) async {
    reasons.add(reason);
  }
}

double _zero() => 0;
double _half() => 0.5;
double _one() => 1;
