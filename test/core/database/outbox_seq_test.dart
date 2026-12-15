import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/document_committer.dart';
import 'package:tashil_erp/core/database/outbox_writer.dart';
import 'package:tashil_erp/core/ids/ulid_factory.dart';

const String _branchId = '01J0000000BRANCH0000000001';
const String _deviceId = '01J0000000DEV1CE0000000001';
const String _memberId = '01J0000000MEMBER0000000001';

void main() {
  group('Outbox seq & ULID monotonicity across restarts & clock rollback '
      '(TAS2-108)', () {
    test('seq strictly increases and is never reused across close/reopen even '
        'when clock moves backwards by a full day', () async {
      final tempDir = Directory.systemTemp.createTempSync('tashil_seq_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final dbFile = File('${tempDir.path}/tashil_seq_test.sqlite');

      var wallClock = DateTime.utc(2026, 12, 15, 14);
      final mintedIds = <String>[];
      final mintedSeqs = <int>[];

      // Session 1: write 5 documents on 2026-12-15 14:00 UTC.
      final db1 = AppDatabase(NativeDatabase(dbFile));
      try {
        final committer1 = DocumentCommitter(db1, now: () => wallClock);
        for (var i = 0; i < 5; i++) {
          final committed = await committer1.commit<void>(
            docType: 'sale',
            collection: 'sales',
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _memberId,
            buildPayload: (env) => <String, Object?>{
              'id': env.id,
              'deviceSeq': env.deviceSeq,
              'deviceTime': env.deviceTimeUtc,
              'idx': i,
            },
            writeDocument: (_) async {},
          );
          mintedIds.add(committed.meta.id);
          mintedSeqs.add(committed.meta.deviceSeq);
        }
      } finally {
        await db1.close();
      }

      expect(mintedSeqs, [1, 2, 3, 4, 5]);

      // Simulate cold restart + device wall clock moved BACKWARDS by 24 hours!
      wallClock = wallClock.subtract(const Duration(days: 1));

      final db2 = AppDatabase(NativeDatabase(dbFile));
      try {
        final committer2 = DocumentCommitter(db2, now: () => wallClock);
        for (var i = 5; i < 10; i++) {
          final committed = await committer2.commit<void>(
            docType: 'sale',
            collection: 'sales',
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _memberId,
            buildPayload: (env) => <String, Object?>{
              'id': env.id,
              'deviceSeq': env.deviceSeq,
              'deviceTime': env.deviceTimeUtc,
              'idx': i,
            },
            writeDocument: (_) async {},
          );
          mintedIds.add(committed.meta.id);
          mintedSeqs.add(committed.meta.deviceSeq);
        }

        // Simulate compaction of rows 1..5, then close & reopen again.
        await (db2.delete(
          db2.syncOutbox,
        )..where((t) => t.seq.isSmallerOrEqualValue(5))).go();
      } finally {
        await db2.close();
      }

      // Session 3: even after earlier rows were deleted, seq continues at 11!
      final db3 = AppDatabase(NativeDatabase(dbFile));
      try {
        final committer3 = DocumentCommitter(db3, now: () => wallClock);
        for (var i = 10; i < 13; i++) {
          final committed = await committer3.commit<void>(
            docType: 'sale',
            collection: 'sales',
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _memberId,
            buildPayload: (env) => <String, Object?>{
              'id': env.id,
              'deviceSeq': env.deviceSeq,
              'deviceTime': env.deviceTimeUtc,
              'idx': i,
            },
            writeDocument: (_) async {},
          );
          mintedIds.add(committed.meta.id);
          mintedSeqs.add(committed.meta.deviceSeq);
        }

        // Remaining rows 6..13 have an unbroken, verified hash chain.
        final verify = await OutboxWriter(db3).verifyHashChain();
        expect(verify.isValid, isTrue);
        expect(verify.rowCount, 8);
        expect(verify.lastSeq, 13);
      } finally {
        await db3.close();
      }

      // Strictly increasing sequence 1..13, zero reuse.
      expect(mintedSeqs, List<int>.generate(13, (i) => i + 1));

      // All ULIDs valid, unique, and strictly lexicographically increasing
      // across restarts after the -24h clock rollback (`sync-strategy §10.6`).
      expect(mintedIds.toSet().length, 13);
      var prevTs = 0;
      for (var i = 0; i < mintedIds.length; i++) {
        final id = mintedIds[i];
        expect(isValidUlid(id), isTrue);
        final ts = extractUlidTimestampMs(id);
        expect(ts, greaterThanOrEqualTo(prevTs));
        if (i > 0) {
          expect(
            mintedIds[i - 1].compareTo(id),
            lessThan(0),
            reason:
                'ULID[$i] ($id) must sort strictly after '
                'ULID[${i - 1}] (${mintedIds[i - 1]})',
          );
        }
        prevTs = ts;
      }
    });
  });
}
