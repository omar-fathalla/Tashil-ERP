import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/auth/authorization_service.dart';
import 'package:tashil_erp/core/auth/drift_role_store.dart';
import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/member_repository.dart';
import 'package:tashil_erp/core/auth/member_session_service.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/pin_hasher.dart';
import 'package:tashil_erp/core/auth/role.dart';
import 'package:tashil_erp/core/auth/role_repository.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/hash/canonical_json.dart';
import 'package:tashil_erp/core/sync/push_worker.dart';
import 'package:tashil_erp/core/sync/sync_models.dart';

const String _kBranchId = '01J0000000BRANCH0000000001';
const String _kDeviceId = '01J0000000DEV1CE0000000001';
const String _kManagerId = '01J0000000MEMBER0000000001';
const String _kCashierId = '01J0000000MEMBER0000000002';
const int _kBaseMs = 1797501600000; // 2026-12-17 10:00 UTC (12:00 Cairo)

class _RecordingAuditPushTransport implements SyncPushTransport {
  final List<SyncPushRequest> requests = <SyncPushRequest>[];
  SyncPushItemStatus Function(SyncPushItem item) statusForItem = (_) =>
      SyncPushItemStatus.created;
  int serverTimeMs = _kBaseMs + 5000;

  @override
  Future<SyncPushResponse> pushBatch(SyncPushRequest request) async {
    requests.add(request);
    return SyncPushResponse(
      serverTimeMs: serverTimeMs,
      clockOffsetMs: 0,
      clockSkew: false,
      deviceStatus: 'active',
      lastAckedSeq: request.items.isEmpty ? 0 : request.items.last.seq,
      results: <SyncPushItemResult>[
        for (final item in request.items)
          SyncPushItemResult(
            seq: item.seq,
            status: statusForItem(item),
            reason: statusForItem(item) == SyncPushItemStatus.conflict
                ? 'hash_mismatch_existing_doc'
                : null,
          ),
      ],
    );
  }
}

void main() {
  group(
    'Offline Manager PIN Override -> auditLogs syncPush ACK (TAS2-112)',
    () {
      test(
        'uploads pending auditLogs outbox rows and marks sensitive_audit_logs '
        'synced with synced_at on created/duplicate ACK, and handles conflict '
        'without blocking later rows',
        () async {
          final db = AppDatabase(NativeDatabase.memory());
          addTearDown(db.close);

          var currentMs = _kBaseMs;
          DateTime clock() =>
              DateTime.fromMillisecondsSinceEpoch(currentMs, isUtc: true);

          final roles = <Role>[
            for (final t in kSystemRoles) Role.fromSystemTemplate(t, _kBaseMs),
          ];
          final manager = Member(
            id: _kManagerId,
            displayName: 'المدير محمد',
            roleId: SystemRoleId.manager,
            branchIds: const <String>[_kBranchId],
            pinHash: hashPin('1234', iterations: kMinPinIterations),
            status: MemberStatus.active,
            createdAtMs: _kBaseMs,
            updatedAtMs: _kBaseMs,
          );
          final cashier = Member(
            id: _kCashierId,
            displayName: 'الكاشير كريم',
            roleId: SystemRoleId.cashier,
            branchIds: const <String>[_kBranchId],
            pinHash: hashPin('5678', iterations: kMinPinIterations),
            status: MemberStatus.active,
            createdAtMs: _kBaseMs,
            updatedAtMs: _kBaseMs,
          );

          final auditRepo = DriftSensitiveAuditRepository(
            db,
            branchId: () => _kBranchId,
            deviceId: () => _kDeviceId,
            now: clock,
          );
          final memberRepo = InMemoryMemberRepository(<Member>[
            manager,
            cashier,
          ]);
          final sessionService = MemberSessionService(
            repository: memberRepo,
            lockoutStore: InMemoryPinLockoutStore(),
            now: clock,
            pinVerifier: (pin, encoded) async => verifyPin(pin, encoded),
          );
          final authz = AuthorizationService(
            roleRepository: InMemoryRoleRepository(roles),
            auditRepository: auditRepo,
            sessionService: sessionService,
            enabledModules: () => AppModule.all,
            now: clock,
          );

          // 1) Offline Manager PIN Override for cashier voiding a sale.
          final overrideResult = await authz.verifyManagerOverride(
            actor: cashier,
            approverMemberId: manager.id,
            pin: '1234',
            permission: AppPermission.posCancel,
            action: 'pos.void_sale',
            entityType: 'sale',
            entityId: '01J0000000SA1E000000000001',
            details: const <String, Object?>{'reason': 'خطأ كاشير'},
          );
          expect(overrideResult.isAllowed, isTrue);
          expect(overrideResult.usedManagerOverride, isTrue);

          // Verify atomic write: sensitive_audit_logs + sync_outbox pending.
          final logsBefore = await db.select(db.sensitiveAuditLogs).get();
          expect(logsBefore, hasLength(1));
          final auditId1 = logsBefore.single.id;
          expect(logsBefore.single.syncStatus, 'pending');
          expect(logsBefore.single.syncedAt, isNull);
          expect(logsBefore.single.actorMemberId, _kCashierId);
          expect(logsBefore.single.approvedByMemberId, _kManagerId);

          final outboxBefore = await db.select(db.syncOutbox).get();
          expect(outboxBefore, hasLength(1));
          expect(outboxBefore.single.docType, 'audit_log');
          expect(outboxBefore.single.collection, 'auditLogs');
          expect(outboxBefore.single.docId, auditId1);
          expect(outboxBefore.single.status, 'pending');
          final parsedPayload = jsonDecode(
            outboxBefore.single.payloadJson,
          ) as Map<String, Object?>;
          expect(
            computePayloadHash(parsedPayload),
            outboxBefore.single.payloadHash,
          );

          // 2) PushWorker uploads auditLogs and marks sensitive_audit_logs
          //    synced with synced_at == clock now.
          currentMs += 15000;
          final syncTime1 = currentMs;
          final transport = _RecordingAuditPushTransport()
            ..serverTimeMs = syncTime1;
          final worker = PushWorker(db, transport: transport, now: clock);

          final res1 = await worker.pushOnce();
          expect(res1.syncedCount, 1);
          expect(transport.requests, hasLength(1));
          final sentItem = transport.requests.single.items.single;
          expect(sentItem.collection, 'auditLogs');
          expect(sentItem.docType, 'audit_log');
          expect(sentItem.docId, auditId1);
          expect(sentItem.hash, outboxBefore.single.payloadHash);
          expect(sentItem.prevHash, '');

          final logsAfter1 = await db.select(db.sensitiveAuditLogs).get();
          expect(logsAfter1.single.syncStatus, 'synced');
          expect(logsAfter1.single.syncedAt, syncTime1);

          final outboxAfter1 = await db.select(db.syncOutbox).get();
          expect(outboxAfter1.single.status, 'synced');

          // 3) Enqueue two more audit logs: #2 gets `conflict`, #3 gets
          //    `duplicate` -> conflict never blocks #3, and #3 becomes synced.
          currentMs += 2000;
          final resOverride2 = await authz.verifyManagerOverride(
            actor: cashier,
            approverMemberId: manager.id,
            pin: '1234',
            permission: AppPermission.posPriceOverride,
            action: 'pos.price_override',
            entityType: 'sale',
            entityId: '01J0000000SA1E000000000002',
          );
          expect(resOverride2.isAllowed, isTrue);

          currentMs += 2000;
          final resOverride3 = await authz.verifyManagerOverride(
            actor: cashier,
            approverMemberId: manager.id,
            pin: '1234',
            permission: AppPermission.posDiscount,
            action: 'pos.discount_override',
            entityType: 'sale',
            entityId: '01J0000000SA1E000000000003',
          );
          expect(resOverride3.isAllowed, isTrue);

          final pendingLogs = await (db.select(
            db.sensitiveAuditLogs,
          )..where((t) => t.syncStatus.equals('pending'))).get();
          expect(pendingLogs, hasLength(2));
          final auditId2 = pendingLogs[0].id;
          final auditId3 = pendingLogs[1].id;

          currentMs += 11000;
          final syncTime2 = currentMs;
          transport
            ..serverTimeMs = syncTime2
            ..statusForItem = (item) => item.docId == auditId2
                ? SyncPushItemStatus.conflict
                : SyncPushItemStatus.duplicate;

          final drainRes = await worker.drain();
          expect(drainRes.poisonCount, 1);
          expect(drainRes.duplicateCount, 1);

          final allLogs = {
            for (final row in await db.select(db.sensitiveAuditLogs).get())
              row.id: row,
          };
          expect(allLogs[auditId1]!.syncStatus, 'synced');
          expect(allLogs[auditId2]!.syncStatus, 'poison');
          expect(allLogs[auditId3]!.syncStatus, 'synced');
          expect(allLogs[auditId3]!.syncedAt, syncTime2);
        },
      );
    },
  );
}
