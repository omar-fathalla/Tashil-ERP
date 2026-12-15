import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/role.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/ids/ulid_factory.dart';
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/core/telemetry/telemetry_service.dart';

class _RecordingErrorTelemetry extends NoopTelemetryService {
  final List<(Object error, String? reason)> errors = [];

  @override
  Future<void> recordError(
    Object error,
    StackTrace stackTrace, {
    String? reason,
    bool fatal = false,
  }) async {
    errors.add((error, reason));
  }
}

void main() {
  group('OutboxWriter & OutboxBackupService (TAS2-108)', () {
    late AppDatabase db;
    late OutboxWriter writer;
    var clock = DateTime.utc(2026, 12, 15, 10);

    setUp(() {
      clock = DateTime.utc(2026, 12, 15, 10);
      db = AppDatabase(NativeDatabase.memory());
      writer = OutboxWriter(db, now: () => clock);
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'allocates seq from sync_state, writes canonical JSON + SHA-256, '
      'chains prev_hash, and rejects duplicate (collection, doc_id)',
      () async {
        final first = await db.transaction(
          () => writer.writeInTransaction(
            docType: 'sale',
            collection: 'sales',
            docId: '01J0000000000000000000SL01',
            buildPayload: (seq) => <String, Object?>{
              'z': 1,
              'deviceSeq': seq,
              'total': 4500,
              'serverReceivedAt': 'should-be-stripped',
            },
          ),
        );

        expect(first.seq, 1);
        expect(first.prevHash, '');
        expect(first.payloadHash, hasLength(64));
        expect(first.payloadJson, '{"deviceSeq":1,"total":4500,"z":1}');

        final second = await db.transaction(
          () => writer.writeInTransaction(
            docType: 'sale',
            collection: 'sales',
            docId: '01J0000000000000000000SL02',
            buildPayload: (seq) => <String, Object?>{
              'deviceSeq': seq,
              'total': 9000,
            },
          ),
        );

        expect(second.seq, 2);
        expect(second.prevHash, first.payloadHash);
        expect(await writer.countPending(), 2);
        expect(await writer.countUnsynced(), 2);

        // Duplicate (collection, doc_id) throws UNIQUE constraint error and
        // leaves sync_state untouched because the transaction rolls back.
        await expectLater(
          () => db.transaction(
            () => writer.writeInTransaction(
              docType: 'sale',
              collection: 'sales',
              docId: '01J0000000000000000000SL01',
              buildPayload: (seq) => <String, Object?>{'deviceSeq': seq},
            ),
          ),
          throwsA(isA<SqliteException>()),
        );

        final stateRows = await db.select(db.syncState).get();
        final state = {for (final r in stateRows) r.key: r.value};
        expect(state[SyncStateKeys.nextSeq], '3');
        expect(state[SyncStateKeys.lastHash], second.payloadHash);

        // Calling writeInTransaction outside AppDatabase.transaction throws.
        await expectLater(
          () => writer.writeInTransaction(
            docType: 'sale',
            collection: 'sales',
            docId: '01J0000000000000000000SL99',
            buildPayload: (seq) => <String, Object?>{'deviceSeq': seq},
          ),
          throwsStateError,
        );

        // Argument validation guards.
        await expectLater(
          () => db.transaction(
            () => writer.writeInTransaction(
              docType: ' ',
              collection: 'sales',
              docId: '01J0000000000000000000SL03',
              buildPayload: (seq) => const <String, Object?>{},
            ),
          ),
          throwsArgumentError,
        );
        await expectLater(
          () => db.transaction(
            () => writer.writeInTransaction(
              docType: 'sale',
              collection: '',
              docId: '01J0000000000000000000SL03',
              buildPayload: (seq) => const <String, Object?>{},
            ),
          ),
          throwsArgumentError,
        );
        await expectLater(
          () => db.transaction(
            () => writer.writeInTransaction(
              docType: 'sale',
              collection: 'sales',
              docId: '   ',
              buildPayload: (seq) => const <String, Object?>{},
            ),
          ),
          throwsArgumentError,
        );
      },
    );

    test(
      'pendingOutboxCountProvider reads live unsynced count from Drift',
      () async {
        await db.transaction(
          () => writer.writeInTransaction(
            docType: 'sale',
            collection: 'sales',
            docId: '01J0000000000000000000SL10',
            buildPayload: (seq) => <String, Object?>{'deviceSeq': seq},
          ),
        );
        await db.transaction(
          () => writer.writeInTransaction(
            docType: 'sale',
            collection: 'sales',
            docId: '01J0000000000000000000SL11',
            buildPayload: (seq) => <String, Object?>{'deviceSeq': seq},
          ),
        );
        // Mark seq 1 synced; seq 2 stays pending.
        await (db.update(db.syncOutbox)..where((t) => t.seq.equals(1))).write(
          const SyncOutboxCompanion(status: Value('synced')),
        );

        final container = ProviderContainer(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);

        final countFn = container.read(pendingOutboxCountProvider);
        expect(await countFn(), 1);
      },
    );

    test(
      'OutboxBackupService backs up unsynced rows, prunes synced rows, '
      'restores into a fresh DB, skips corrupt rows, and stays idempotent',
      () async {
        final tempDir = Directory.systemTemp.createTempSync('tashil_backup_');
        addTearDown(() => tempDir.deleteSync(recursive: true));
        final backupFile = outboxBackupFileNameForCompany(
          '01J0000000C0MPANYA00000001',
        );
        final backupPath = '${tempDir.path}/$backupFile';
        expect(
          backupPath,
          endsWith('tashil_01J0000000C0MPANYA00000001_outbox_backup.sqlite'),
        );
        expect(
          outboxBackupFileNameForCompany(null),
          'tashil_offline_outbox_backup.sqlite',
        );

        const backupService = OutboxBackupService();

        // Write 3 rows; mark seq 1 as synced, seq 2 pending, seq 3 failed.
        for (var i = 1; i <= 3; i++) {
          await db.transaction(
            () => writer.writeInTransaction(
              docType: 'sale',
              collection: 'sales',
              docId: '01J0000000000000000000BK0$i',
              buildPayload: (seq) => <String, Object?>{
                'deviceSeq': seq,
                'total': i * 1000,
              },
            ),
          );
        }

        // First backup captures all 3 unsynced rows.
        final firstStats = await backupService.backupUnsynced(
          sourceDb: db,
          backupPath: backupPath,
        );
        expect(firstStats.unsyncedBackedUpCount, 3);
        expect(firstStats.prunedSyncedCount, 0);

        // Mark seq 1 synced and seq 3 failed -> second backup prunes seq 1 and
        // retains seq 2 (pending) + seq 3 (failed).
        await (db.update(db.syncOutbox)..where((t) => t.seq.equals(1))).write(
          const SyncOutboxCompanion(status: Value('synced')),
        );
        await (db.update(db.syncOutbox)..where((t) => t.seq.equals(3))).write(
          const SyncOutboxCompanion(
            status: Value('failed'),
            lastError: Value('validation_error'),
          ),
        );
        final secondStats = await backupService.backupUnsynced(
          sourceDb: db,
          backupPath: backupPath,
        );
        expect(secondStats.unsyncedBackedUpCount, 2);
        expect(secondStats.prunedSyncedCount, 1);

        // Simulate primary DB loss: restore into a brand-new database.
        final recoveredDb = AppDatabase(NativeDatabase.memory());
        addTearDown(recoveredDb.close);

        final restore1 = await backupService.restoreUnsynced(
          targetDb: recoveredDb,
          backupPath: backupPath,
        );
        expect(restore1.restoredCount, 2);
        expect(restore1.skippedExistingCount, 0);
        expect(restore1.corruptedSkippedCount, 0);
        expect(restore1.highestRestoredSeq, 3);

        final recoveredRows = await (recoveredDb.select(
          recoveredDb.syncOutbox,
        )..orderBy([(t) => OrderingTerm.asc(t.seq)])).get();
        expect(recoveredRows.map((r) => r.seq).toList(), [2, 3]);
        expect(recoveredRows[1].status, 'failed');
        expect(recoveredRows[1].lastError, 'validation_error');

        // Re-running restore is 100% idempotent.
        final restore2 = await backupService.restoreUnsynced(
          targetDb: recoveredDb,
          backupPath: backupPath,
        );
        expect(restore2.restoredCount, 0);
        expect(restore2.skippedExistingCount, 2);

        // Next write on the recovered DB continues seamlessly at seq 4 with the
        // preserved hash chain!
        final recoveredWriter = OutboxWriter(recoveredDb, now: () => clock);
        final afterRecovery = await recoveredDb.transaction(
          () => recoveredWriter.writeInTransaction(
            docType: 'sale',
            collection: 'sales',
            docId: '01J0000000000000000000BK04',
            buildPayload: (seq) => <String, Object?>{'deviceSeq': seq},
          ),
        );
        expect(afterRecovery.seq, 4);
        expect(afterRecovery.prevHash, recoveredRows.last.payloadHash);
        final verify = await recoveredWriter.verifyHashChain();
        expect(verify.isValid, isTrue);

        // Corruption guard: tampering payload_json in backup file is skipped on
        // restore into a third DB.
        final rawBackup = sqlite.sqlite3.open(backupPath);
        try {
          rawBackup.execute(
            "UPDATE outbox_backup SET payload_json = '{\"tampered\":true}' "
            'WHERE seq = 2',
          );
        } finally {
          rawBackup.close();
        }
        final thirdDb = AppDatabase(NativeDatabase.memory());
        addTearDown(thirdDb.close);
        final corruptRestore = await backupService.restoreUnsynced(
          targetDb: thirdDb,
          backupPath: backupPath,
        );
        expect(corruptRestore.corruptedSkippedCount, 1);
        expect(corruptRestore.restoredCount, 1);
      },
    );

    test('documentCommitterProvider and sensitiveAuditRepositoryProvider '
        'mirror unsynced outbox rows on commit and fail open on '
        'backup error', () async {
      final tempDir = Directory.systemTemp.createTempSync('tashil_prov_bkp_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final backupPath = '${tempDir.path}/tashil_offline_outbox_backup.sqlite';

      final telemetry = _RecordingErrorTelemetry();
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => clock),
          outboxBackupPathProvider.overrideWithValue(() async => backupPath),
          telemetryServiceProvider.overrideWithValue(telemetry),
        ],
      );
      addTearDown(container.dispose);

      // 1. Commit via documentCommitterProvider -> backup receives seq 1.
      final committer = container.read(documentCommitterProvider);
      final committed = await committer.commit<void>(
        docType: 'sale',
        collection: 'sales',
        branchId: '01J0000000BRANCH0000000001',
        deviceId: '01J0000000DEV1CE0000000001',
        createdBy: '01J0000000MEMBER0000000001',
        buildPayload: (env) => <String, Object?>{
          'id': env.id,
          'deviceSeq': env.deviceSeq,
          'total': 2500,
        },
        writeDocument: (_) async {},
      );

      // 2. Append via sensitiveAuditRepositoryProvider (wired to
      //    documentCommitterProvider) -> backup file receives seq 2 too!
      final auditId = UlidFactory().next(clock.millisecondsSinceEpoch + 10);
      await container
          .read(sensitiveAuditRepositoryProvider)
          .append(
            SensitiveAuditEntry(
              id: auditId,
              action: 'sale.cancel',
              permission: AppPermission.posCancel,
              actorMemberId: '01J0000000MEMBER0000000001',
              actorName: 'سارة',
              occurredAtMs: clock.millisecondsSinceEpoch + 10,
              businessDay: '20261215',
            ),
          );

      expect(File(backupPath).existsSync(), isTrue);
      expect(telemetry.errors, isEmpty);

      final raw = sqlite.sqlite3.open(
        backupPath,
        mode: sqlite.OpenMode.readOnly,
      );
      try {
        final rows = raw.select(
          'SELECT seq, doc_type, doc_id FROM outbox_backup ORDER BY seq ASC',
        );
        expect(rows, hasLength(2));
        expect(rows[0]['seq'], 1);
        expect(rows[0]['doc_id'], committed.meta.id);
        expect(rows[1]['seq'], 2);
        expect(rows[1]['doc_type'], 'audit_log');
        expect(rows[1]['doc_id'], auditId);
      } finally {
        raw.close();
      }

      // 3. Fail-open guard: if backup path resolution throws, the committed
      //    document still succeeds and a non-fatal error is recorded.
      final failTelemetry = _RecordingErrorTelemetry();
      final failContainer = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => clock),
          outboxBackupPathProvider.overrideWithValue(
            () async => throw const FileSystemException('disk full'),
          ),
          telemetryServiceProvider.overrideWithValue(failTelemetry),
        ],
      );
      addTearDown(failContainer.dispose);

      final committed3 = await failContainer
          .read(documentCommitterProvider)
          .commit<void>(
            docType: 'sale',
            collection: 'sales',
            branchId: '01J0000000BRANCH0000000001',
            deviceId: '01J0000000DEV1CE0000000001',
            createdBy: '01J0000000MEMBER0000000001',
            buildPayload: (env) => <String, Object?>{
              'id': env.id,
              'deviceSeq': env.deviceSeq,
            },
            writeDocument: (_) async {},
          );
      expect(committed3.meta.deviceSeq, 3);
      expect(failTelemetry.errors, hasLength(1));
      expect(failTelemetry.errors.single.$2, 'outbox_backup_after_commit');
    });
  });
}
