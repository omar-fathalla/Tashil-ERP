import 'dart:async';
import 'dart:math' as math;

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/ids/ulid_factory.dart';
import 'package:tashil_erp/core/providers.dart';

import '../../helpers/fake_sync_transport.dart';

void main() {
  group('Sync chaos: 50 connectivity flaps (TAS2-100)', () {
    late AppDatabase db;
    late FakeSyncPushTransport transport;
    late StreamController<bool> connectivityController;
    late DateTime now;
    late DocumentCommitter committer;
    late PushWorker worker;
    late PushSyncScheduler scheduler;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      transport = FakeSyncPushTransport();
      connectivityController = StreamController<bool>.broadcast();
      now = DateTime.utc(2026, 12, 15, 8);
      final ulids = UlidFactory();
      committer = DocumentCommitter(db, ulidFactory: ulids, now: () => now);
    });

    tearDown(() async {
      scheduler.dispose();
      await connectivityController.close();
      await db.close();
    });

    test('50 seeded connectivity flaps while sales commit ack every outbox row '
        'with server count == local count', () async {
      const seed = 20261215;
      final rng = math.Random(seed);
      final backoffPolicy = PushBackoffPolicy(nextRandomUnit: rng.nextDouble);
      final ackedUniqueKeys = <String>{};
      var ackCallbackCount = 0;

      worker = PushWorker(
        db,
        transport: transport,
        now: () => now,
        backoffPolicy: backoffPolicy,
        batchSize: 5,
        documentMirrors: <String, DocumentStatusMirrorCallback>{
          'sales':
              (
                database, {
                required docId,
                required syncStatus,
                syncedAtMs,
              }) async {
                if (syncStatus == 'synced') {
                  ackedUniqueKeys.add('sales/$docId');
                  ackCallbackCount += 1;
                }
              },
        },
      );

      scheduler = PushSyncScheduler(
        worker: worker,
        countPending: () async {
          final rows = await (db.select(
            db.syncOutbox,
          )..where((t) => t.status.equals('pending'))).get();
          return rows.length;
        },
        backoffPolicy: backoffPolicy,
        sleep: (_) async {},
      );

      final connectivityMonitor = StreamConnectivityMonitor(
        connectivityController.stream,
      );
      final connectivitySub = connectivityMonitor.onOnlineChanged.listen((
        online,
      ) {
        if (online) {
          unawaited(scheduler.notifyOnline(maxJitterMs: 0));
        }
      });
      addTearDown(connectivitySub.cancel);

      final committedDocIds = <String>[];
      var saleAmountPiastres = 1000;

      for (var flap = 0; flap < 50; flap++) {
        // Alternate and perturb network state with deterministic chaos faults.
        final goOnline = flap.isEven ? rng.nextBool() : !transport.online;
        transport.online = goOnline;

        if (goOnline) {
          final faultRoll = rng.nextInt(5);
          if (faultRoll == 0) {
            transport.killAfterStoringCount = 1;
          } else if (faultRoll == 1) {
            transport.failAfterStoringBatch = true;
          }
        }

        // Advance clock across jitter / backoff windows during flaps.
        now = now.add(Duration(seconds: 2 + rng.nextInt(15)));

        // Commit 1..3 sales per flap regardless of connectivity state.
        final newSalesCount = 1 + rng.nextInt(3);
        for (var s = 0; s < newSalesCount; s++) {
          now = now.add(const Duration(milliseconds: 5));
          saleAmountPiastres += 250;
          final docId = await commitSampleSale(
            committer,
            totalPiastres: saleAmountPiastres,
          );
          committedDocIds.add(docId);

          if (transport.online && rng.nextBool()) {
            unawaited(scheduler.notifyCommit());
          }
        }

        connectivityController.add(transport.online);
        await Future<void>.delayed(Duration.zero);
      }

      // Wait for any active flight to settle, then restore clean connectivity
      // and drain past max backoff.
      while (worker.isRunning) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }

      transport
        ..online = true
        ..killAfterStoringCount = null
        ..failAfterStoringBatch = false;
      now = now.add(const Duration(minutes: 6));

      final finalSummary = await scheduler.notifyOnline(maxJitterMs: 0);
      expect(finalSummary?.authBlocked ?? false, isFalse);

      // Drain any trailing batches beyond maxBatches or periodic tick.
      for (var guard = 0; guard < 10; guard++) {
        final remaining = await (db.select(
          db.syncOutbox,
        )..where((t) => t.status.equals('pending'))).get();
        if (remaining.isEmpty) break;
        now = now.add(const Duration(minutes: 6));
        await worker.drain();
      }

      final outboxRows = await (db.select(
        db.syncOutbox,
      )..orderBy([(t) => OrderingTerm.asc(t.seq)])).get();

      // 1. Local outbox count matches every committed sale.
      expect(outboxRows, hasLength(committedDocIds.length));

      // 2. Every outbox row is synced and acked locally exactly once.
      for (final row in outboxRows) {
        expect(row.status, 'synced');
        expect(row.ackedAt, isNotNull);
        expect(ackedUniqueKeys, contains('sales/${row.docId}'));
      }
      expect(ackCallbackCount, committedDocIds.length);
      expect(ackedUniqueKeys, hasLength(committedDocIds.length));

      // 3. Server doc count equals local count, with identical hashes.
      expect(transport.stored, hasLength(committedDocIds.length));
      for (final row in outboxRows) {
        final serverEntry = transport.stored['sales/${row.docId}'];
        expect(serverEntry, isNotNull);
        expect(serverEntry!.hash, row.payloadHash);
      }

      // 4. Every row was created on server at most once (zero duplicates).
      expect(transport.createdSeqs.toSet(), hasLength(committedDocIds.length));
    });
  });
}
