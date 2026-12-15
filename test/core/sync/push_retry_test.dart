import 'dart:async';
import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/ids/ulid_factory.dart';
import 'package:tashil_erp/core/providers.dart';

import '../../helpers/fake_sync_transport.dart';

void main() {
  group('PushWorker timeout retry & bounded backoff (TAS2-100)', () {
    test('FakeTransport times out after server write; retry avoids duplicates '
        'with bounded logged backoff (fake_async + clock)', () {
      fakeAsync((async) {
        final db = AppDatabase(NativeDatabase.memory());
        final transport = FakeSyncPushTransport();
        final committer = DocumentCommitter(
          db,
          ulidFactory: UlidFactory(),
          now: clock.now,
        );
        final backoffPolicy = PushBackoffPolicy(
          nextRandomUnit: () => 0.5, // Deterministic 1.5x jitter in band.
        );
        final worker = PushWorker(
          db,
          transport: transport,
          now: clock.now,
          backoffPolicy: backoffPolicy,
        );

        final docIds = <String>[];
        Future<void> runAsyncBody() async {
          docIds
            ..add(await commitSampleSale(committer, totalPiastres: 1500))
            ..add(await commitSampleSale(committer, totalPiastres: 2750));

          // 1. Server writes the batch, then times out before returning ACK.
          transport.alwaysTimeoutAfterStoringBatch = true;

          final loggedDelaysMs = <int>[];
          const maxAttempts = 12;

          for (var attempt = 1; attempt <= maxAttempts; attempt++) {
            final beforeMs = clock.now().toUtc().millisecondsSinceEpoch;
            final summary = await worker.pushOnce();

            expect(summary.batchesSent, 1);
            expect(summary.retriedCount, docIds.length);
            expect(summary.syncedCount, 0);

            // Server already holds exact committed docs without duplicates.
            expect(transport.stored, hasLength(docIds.length));

            final rows = await (db.select(
              db.syncOutbox,
            )..orderBy([(t) => OrderingTerm.asc(t.seq)])).get();
            expect(rows, hasLength(docIds.length));

            final firstRow = rows.first;
            expect(firstRow.status, 'pending');
            expect(firstRow.attempts, attempt);
            expect(firstRow.lastError, contains('Simulated RPC timeout'));
            expect(firstRow.nextAttemptAt, isNotNull);

            final delayMs = firstRow.nextAttemptAt! - beforeMs;
            loggedDelaysMs.add(delayMs);

            // Backoff bounds: base * 2^(a-1) .. min(max, base * 2^a), <= 5m.
            final shift = math.min(20, attempt - 1);
            final minExpected = math.min(
              backoffPolicy.maxDelayMs,
              backoffPolicy.baseDelayMs * (1 << shift),
            );
            final maxExpected = math.min(
              backoffPolicy.maxDelayMs,
              minExpected * 2,
            );
            expect(delayMs, inInclusiveRange(minExpected, maxExpected));
            expect(delayMs, lessThanOrEqualTo(backoffPolicy.maxDelayMs));

            debugPrint(
              '[TAS2-100 push_retry_test] attempt=$attempt '
              'delayMs=$delayMs maxBoundMs=${backoffPolicy.maxDelayMs} '
              'clock=${clock.now().toIso8601String()}',
            );

            // Calling pushOnce before backoff elapses skips network work.
            final requestsBeforeEarlyCall = transport.receivedRequests.length;
            if (delayMs > 2) {
              async.elapse(Duration(milliseconds: delayMs ~/ 2));
              final earlySummary = await worker.pushOnce();
              expect(earlySummary.batchesSent, 0);
              expect(
                transport.receivedRequests.length,
                requestsBeforeEarlyCall,
              );
            }

            // Advance past remaining scheduled backoff via fake_async.
            final nowMs = clock.now().toUtc().millisecondsSinceEpoch;
            final remainingWaitMs = firstRow.nextAttemptAt! - nowMs;
            if (remainingWaitMs > 0) {
              async.elapse(Duration(milliseconds: remainingWaitMs));
            }
          }

          // Confirm later attempts saturate cleanly at the 5-minute ceiling.
          expect(loggedDelaysMs.first, inInclusiveRange(1000, 2000));
          expect(loggedDelaysMs.last, backoffPolicy.maxDelayMs);

          // 2. Network stops timing out: retry sends existing docs cleanly.
          transport.alwaysTimeoutAfterStoringBatch = false;
          final retrySummary = await worker.pushOnce();

          expect(retrySummary.batchesSent, 1);
          expect(retrySummary.syncedCount, docIds.length);
          expect(retrySummary.duplicateCount, docIds.length);
          expect(retrySummary.retriedCount, 0);

          // Zero duplicate documents created on server or locally.
          expect(transport.stored, hasLength(docIds.length));
          expect(transport.createdSeqs.toSet(), hasLength(docIds.length));

          final syncedRows = await (db.select(
            db.syncOutbox,
          )..orderBy([(t) => OrderingTerm.asc(t.seq)])).get();
          final ackTimeMs = clock.now().toUtc().millisecondsSinceEpoch;
          for (final row in syncedRows) {
            expect(row.status, 'synced');
            expect(row.ackedAt, ackTimeMs);
            expect(row.nextAttemptAt, isNull);
            expect(row.lastError, isNull);
          }

          await db.close();
        }

        var done = false;
        Object? failure;
        StackTrace? failureStack;
        unawaited(
          runAsyncBody().then(
            (_) => done = true,
            onError: (Object err, StackTrace st) {
              failure = err;
              failureStack = st;
            },
          ),
        );

        async.flushMicrotasks();
        if (failure != null) {
          Error.throwWithStackTrace(failure!, failureStack!);
        }
        expect(done, isTrue);
      }, initialTime: DateTime.utc(2026, 12, 15, 9));
    });
  });
}
