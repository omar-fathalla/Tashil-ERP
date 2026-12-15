import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/auth/drift_role_store.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/role.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/document_committer.dart';
import 'package:tashil_erp/core/database/sync_state_keys.dart';
import 'package:tashil_erp/core/hash/canonical_json.dart';
import 'package:tashil_erp/core/ids/ulid_factory.dart';

const String _branchId = '01J0000000BRANCH0000000001';
const String _deviceId = '01J0000000DEV1CE0000000001';
const String _memberId = '01J0000000MEMBER0000000001';
const String _productId = '01J0000000PR0DCT0000000001';

void main() {
  group('DocumentCommitter atomic transactions (TAS2-108)', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'writes document, local_stock_movements, and one sync_outbox row '
      'atomically with ULID, deviceSeq, Cairo businessDay, and hash',
      () async {
        // 2026-12-15 22:30 UTC == 2026-12-16 00:30 Africa/Cairo (EET UTC+2).
        final winterMidnightUtc = DateTime.utc(2026, 12, 15, 22, 30);
        var afterCommitCalls = 0;

        final committer = DocumentCommitter(
          db,
          now: () => winterMidnightUtc,
          onAfterCommit: () async {
            afterCommitCalls++;
          },
        );

        final result = await committer.commit<String>(
          docType: 'audit_log',
          collection: 'auditLogs',
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _memberId,
          movements: const <LocalMovementInput>[
            LocalMovementInput(
              productId: _productId,
              quantityMilli: -2500,
              sourceType: 'SALE',
              lineNo: 1,
            ),
            LocalMovementInput(
              productId: _productId,
              quantityMilli: -500,
              sourceType: 'SALE',
              lineNo: 2,
            ),
          ],
          buildPayload: (env) => <String, Object?>{
            'id': env.id,
            'branchId': env.branchId,
            'deviceId': env.deviceId,
            'deviceSeq': env.deviceSeq,
            'deviceTime': env.deviceTimeUtc,
            'businessDay': env.businessDay,
            'createdBy': env.createdBy,
            'hashVersion': hashVersion,
          },
          writeDocument: (meta) async {
            await db
                .into(db.sensitiveAuditLogs)
                .insert(
                  SensitiveAuditLogsCompanion.insert(
                    id: meta.id,
                    branchId: meta.branchId,
                    deviceId: meta.deviceId,
                    deviceSeq: meta.deviceSeq,
                    deviceTime: meta.deviceTimeMs,
                    businessDay: meta.businessDay,
                    createdBy: meta.createdBy,
                    payloadHash: meta.payloadHash,
                    action: 'sale.cancel',
                    permission: AppPermission.posCancel,
                    actorMemberId: _memberId,
                    actorName: 'كاشير 1',
                  ),
                );
            return meta.id;
          },
        );

        expect(afterCommitCalls, 1);
        expect(isValidUlid(result.meta.id), isTrue);
        expect(result.value, result.meta.id);
        expect(result.meta.deviceSeq, 1);
        expect(result.meta.businessDay, '20261216');
        expect(result.meta.prevHash, '');
        expect(sha256Hex(result.meta.payloadJson), result.meta.payloadHash);

        // Verify all three tables received matching rows.
        final docs = await db.select(db.sensitiveAuditLogs).get();
        expect(docs, hasLength(1));
        expect(docs.single.id, result.meta.id);
        expect(docs.single.deviceSeq, 1);
        expect(docs.single.businessDay, '20261216');

        final moves = await db.select(db.localStockMovements).get();
        expect(moves, hasLength(2));
        expect(moves.every((m) => m.sourceId == result.meta.id), isTrue);
        expect(moves.every((m) => m.deviceSeq == 1), isTrue);
        expect(moves.every((m) => m.createdBy == _memberId), isTrue);
        expect(moves.every((m) => isValidUlid(m.id)), isTrue);
        expect(moves[0].id.compareTo(moves[1].id), lessThan(0));

        final outbox = await db.select(db.syncOutbox).get();
        expect(outbox, hasLength(1));
        expect(outbox.single.seq, 1);
        expect(outbox.single.docId, result.meta.id);
        expect(outbox.single.payloadHash, result.meta.payloadHash);
      },
    );

    test('forced failure inside transaction rolls back document, movements, '
        'sync_outbox, and sync_state atomically', () async {
      final now = DateTime.utc(2026, 7, 10, 21, 30); // DST UTC+3 -> 20260711
      var afterCommitCalls = 0;
      final committer = DocumentCommitter(
        db,
        now: () => now,
        onAfterCommit: () async {
          afterCommitCalls++;
        },
      );

      await expectLater(
        () => committer.commit<void>(
          docType: 'audit_log',
          collection: 'auditLogs',
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _memberId,
          movements: const <LocalMovementInput>[
            LocalMovementInput(
              productId: _productId,
              quantityMilli: -1000,
              sourceType: 'SALE',
              lineNo: 1,
            ),
          ],
          buildPayload: (env) => <String, Object?>{
            'id': env.id,
            'deviceSeq': env.deviceSeq,
            'businessDay': env.businessDay,
          },
          writeDocument: (meta) async {
            await db
                .into(db.sensitiveAuditLogs)
                .insert(
                  SensitiveAuditLogsCompanion.insert(
                    id: meta.id,
                    branchId: meta.branchId,
                    deviceId: meta.deviceId,
                    deviceSeq: meta.deviceSeq,
                    deviceTime: meta.deviceTimeMs,
                    businessDay: meta.businessDay,
                    createdBy: meta.createdBy,
                    payloadHash: meta.payloadHash,
                    action: 'sale.cancel',
                    permission: AppPermission.posCancel,
                    actorMemberId: _memberId,
                    actorName: 'كاشير 1',
                  ),
                );
            // Force failure AFTER document, movements, and outbox inserts!
            throw StateError('simulated disk error inside transaction');
          },
        ),
        throwsStateError,
      );

      expect(afterCommitCalls, 0);
      expect(await db.select(db.sensitiveAuditLogs).get(), isEmpty);
      expect(await db.select(db.localStockMovements).get(), isEmpty);
      expect(await db.select(db.syncOutbox).get(), isEmpty);
      expect(await db.select(db.syncState).get(), isEmpty);

      // Subsequent healthy commit still allocates seq 1 cleanly (no gap left).
      final next = await committer.commit<void>(
        docType: 'audit_log',
        collection: 'auditLogs',
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _memberId,
        buildPayload: (env) => <String, Object?>{
          'id': env.id,
          'deviceSeq': env.deviceSeq,
          'businessDay': env.businessDay,
        },
        writeDocument: (_) async {},
      );
      expect(next.meta.deviceSeq, 1);
      expect(next.meta.businessDay, '20260711');
      expect(afterCommitCalls, 1);

      final stateRows = await db.select(db.syncState).get();
      final state = {for (final r in stateRows) r.key: r.value};
      expect(state[SyncStateKeys.nextSeq], '2');
      expect(state[SyncStateKeys.lastHash], next.meta.payloadHash);
    });

    test(
      'DriftSensitiveAuditRepository delegates cleanly to DocumentCommitter',
      () async {
        final now = DateTime.utc(2026, 12, 15, 10);
        final repo = DriftSensitiveAuditRepository(
          db,
          branchId: () => _branchId,
          deviceId: () => _deviceId,
          now: () => now,
        );
        final id = UlidFactory().next(now.millisecondsSinceEpoch);
        await repo.append(
          SensitiveAuditEntry(
            id: id,
            action: 'role.update',
            permission: AppPermission.adminRoles,
            actorMemberId: _memberId,
            actorName: 'أحمد علي',
            occurredAtMs: now.millisecondsSinceEpoch,
            businessDay: '20261215',
          ),
        );

        final outbox = await db.select(db.syncOutbox).get();
        expect(outbox, hasLength(1));
        expect(outbox.single.seq, 1);
        expect(outbox.single.docId, id);
        expect(outbox.single.docType, 'audit_log');
        expect(outbox.single.collection, 'auditLogs');
      },
    );
  });
}
