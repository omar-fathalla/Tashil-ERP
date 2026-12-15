import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/features/catalog/data/catalog_repository.dart';
import 'package:tashil_erp/features/sync/data/sync_inspector_repository.dart';

import '../helpers/fake_sync_transport.dart';

/// Shared in-process cloud server backing TWO independent [AppDatabase]
/// instances (Device A and Device B) for Step 06 scenarios a, b, c, and e
/// (`docs/qa/sync-scenarios.md`, `TAS2-110`).
class _SharedCloudServer implements MasterDataClient, SyncPullSource {
  int _serverTimeMs = 1760000000000;
  final Map<String, Map<String, _StoredDoc>> _collections =
      <String, Map<String, _StoredDoc>>{
        'categories': <String, _StoredDoc>{},
        'units': <String, _StoredDoc>{},
      };

  final FakeSyncPushTransport pushTransport = FakeSyncPushTransport();

  int _tick() => _serverTimeMs += 1000;

  @override
  Future<UpsertMasterResult> upsert({
    required String collection,
    required String id,
    required Map<String, Object?> data,
    int? expectedRevision,
  }) async {
    final bucket = _collections.putIfAbsent(
      collection,
      () => <String, _StoredDoc>{},
    );
    final existing = bucket[id];
    if (existing == null) {
      if (expectedRevision != null && expectedRevision != 0) {
        throw const UpsertMasterException(
          kind: UpsertMasterErrorKind.revisionConflict,
          code: 'failed-precondition',
          message: 'Revision conflict on create',
          messageAr:
              'تم تعديل السجل من جهاز آخر. '
              'جاري تحديث البيانات — حاول مرة أخرى.',
        );
      }
      final ts = _tick();
      bucket[id] = _StoredDoc(
        id: id,
        revision: 1,
        createdAtMs: ts,
        updatedAtMs: ts,
        deletedAtMs: null,
        data: Map<String, Object?>.from(data),
      );
      return UpsertMasterResult(
        collection: collection,
        id: id,
        revision: 1,
        deleted: false,
      );
    }

    if (expectedRevision != null && expectedRevision != existing.revision) {
      throw UpsertMasterException(
        kind: UpsertMasterErrorKind.revisionConflict,
        code: 'failed-precondition',
        message:
            'Revision conflict: expected $expectedRevision, '
            'current is ${existing.revision}.',
        messageAr:
            'تم تعديل السجل من جهاز آخر. جاري تحديث البيانات — حاول مرة أخرى.',
      );
    }

    final nextRev = existing.revision + 1;
    final ts = _tick();
    bucket[id] = _StoredDoc(
      id: id,
      revision: nextRev,
      createdAtMs: existing.createdAtMs,
      updatedAtMs: ts,
      deletedAtMs: null,
      data: Map<String, Object?>.from(data),
    );
    return UpsertMasterResult(
      collection: collection,
      id: id,
      revision: nextRev,
      deleted: false,
    );
  }

  @override
  Future<UpsertMasterResult> tombstone({
    required String collection,
    required String id,
    required int expectedRevision,
  }) async {
    final bucket = _collections[collection];
    final existing = bucket?[id];
    if (existing == null) {
      throw const UpsertMasterException(
        kind: UpsertMasterErrorKind.notFound,
        code: 'not-found',
        message: 'Document not found',
        messageAr: 'السجل المطلوب غير موجود على الخادم.',
      );
    }
    if (expectedRevision != existing.revision) {
      throw const UpsertMasterException(
        kind: UpsertMasterErrorKind.revisionConflict,
        code: 'failed-precondition',
        message: 'Revision conflict on tombstone',
        messageAr:
            'تم تعديل السجل من جهاز آخر. جاري تحديث البيانات — حاول مرة أخرى.',
      );
    }
    final nextRev = existing.revision + 1;
    final ts = _tick();
    bucket![id] = _StoredDoc(
      id: id,
      revision: nextRev,
      createdAtMs: existing.createdAtMs,
      updatedAtMs: ts,
      deletedAtMs: ts,
      data: Map<String, Object?>.from(existing.data),
    );
    return UpsertMasterResult(
      collection: collection,
      id: id,
      revision: nextRev,
      deleted: true,
    );
  }

  @override
  Future<PullDocument?> fetchCompanyDoc({required String companyId}) async =>
      null;

  @override
  Future<PullDocument?> fetchBranchDoc({
    required String companyId,
    required String branchId,
  }) async => null;

  @override
  Future<PullPage> fetchCollectionPage({
    required String companyId,
    required PullCollectionSpec spec,
    required String branchId,
    required int windowStartUpdatedAtMs,
    required PullCursor? pageAfterCursor,
    required int pageSize,
  }) async {
    final bucket = _collections[spec.collection];
    if (bucket == null || bucket.isEmpty) {
      return PullPage(
        documents: const <PullDocument>[],
        hasMore: false,
        lastCursor: pageAfterCursor,
      );
    }

    final matching =
        bucket.values
            .where((doc) => doc.updatedAtMs >= windowStartUpdatedAtMs)
            .map(
              (doc) => PullDocument(
                id: doc.id,
                revision: doc.revision,
                updatedAtMs: doc.updatedAtMs,
                createdAtMs: doc.createdAtMs,
                deletedAtMs: doc.deletedAtMs,
                data: Map<String, Object?>.unmodifiable(doc.data),
              ),
            )
            .toList()
          ..sort((a, b) => a.cursor.compareTo(b.cursor));

    final after = pageAfterCursor == null || pageAfterCursor.isInitial
        ? matching
        : matching
              .where((d) => d.cursor.compareTo(pageAfterCursor) > 0)
              .toList();

    final hasMore = after.length > pageSize;
    final pageDocs = hasMore ? after.sublist(0, pageSize) : after;
    return PullPage(
      documents: pageDocs,
      hasMore: hasMore,
      lastCursor: pageDocs.isEmpty ? pageAfterCursor : pageDocs.last.cursor,
    );
  }
}

class _StoredDoc {
  const new({
    required this.id,
    required this.revision,
    required this.createdAtMs,
    required this.updatedAtMs,
    required this.deletedAtMs,
    required this.data,
  });

  final String id;
  final int revision;
  final int createdAtMs;
  final int updatedAtMs;
  final int? deletedAtMs;
  final Map<String, Object?> data;
}

class _NullDeadLetterSource implements DeadLetterCountSource {
  @override
  Future<int?> fetchDeadLetterCount({required String companyId}) async => 0;
}

void main() {
  const companyId = kSyncTestCompanyId;
  const branchId = kSyncTestBranchId;
  const deviceAId = '01J0000000DEV1CE000000000A';
  const deviceBId = '01J0000000DEV1CE000000000B';

  group('Two-database sync integration scenarios a, b, c, e (TAS2-110)', () {
    late _SharedCloudServer cloud;
    late AppDatabase dbA;
    late AppDatabase dbB;
    late PullWorker pullA;
    late PullWorker pullB;
    late PushWorker pushA;
    late CatalogRepository catalogA;
    late CatalogRepository catalogB;
    late SyncInspectorRepository inspectorA;
    late SyncInspectorRepository inspectorB;
    var clockMs = 1760000000000;

    DateTime nextClock() =>
        DateTime.fromMillisecondsSinceEpoch(clockMs += 100, isUtc: true);

    Future<PullRunSummary> runPullB() => pullB.pullAll(
      companyId: companyId,
      branchId: branchId,
      deviceId: deviceBId,
      enabledModules: AppModule.all,
    );

    Future<PullRunSummary> runPullA() => pullA.pullAll(
      companyId: companyId,
      branchId: branchId,
      deviceId: deviceAId,
      enabledModules: AppModule.all,
    );

    setUp(() {
      cloud = _SharedCloudServer();
      dbA = AppDatabase(NativeDatabase.memory());
      dbB = AppDatabase(NativeDatabase.memory());
      clockMs = 1760000000000;

      pullA = PullWorker(dbA, source: cloud, now: nextClock);
      pullB = PullWorker(dbB, source: cloud, now: nextClock);
      pushA = PushWorker(
        dbA,
        transport: cloud.pushTransport,
        now: nextClock,
        backoffPolicy: PushBackoffPolicy(
          baseDelayMs: 100,
          maxDelayMs: 200,
          nextRandomUnit: () => 0,
        ),
      );

      catalogA = CatalogRepository(
        dbA,
        client: cloud,
        now: () => nextClock().millisecondsSinceEpoch,
        onAfterMutation: () async {
          await runPullA();
        },
      );
      catalogB = CatalogRepository(
        dbB,
        client: cloud,
        now: () => nextClock().millisecondsSinceEpoch,
        onAfterMutation: () async {
          await runPullB();
        },
      );

      inspectorA = SyncInspectorRepository(
        dbA,
        deadLetterSource: _NullDeadLetterSource(),
      );
      inspectorB = SyncInspectorRepository(
        dbB,
        deadLetterSource: _NullDeadLetterSource(),
      );
    });

    tearDown(() async {
      await dbA.close();
      await dbB.close();
    });

    test(
      'Scenario a: create category & unit on Device A appears on Device B',
      () async {
        final cat = await catalogA.saveCategory(name: 'مشروبات', sortOrder: 1);
        final unit = await catalogA.saveUnit(
          name: 'كيلو',
          etaUnitCode: 'KGM',
          decimals: 3,
        );

        // Reference writes never enter sync_outbox on Device A.
        expect((await inspectorA.readSnapshot()).outboxCounts.total, 0);

        // Device B pulls -> sees identical category and fractional unit.
        final pullSummary = await runPullB();
        expect(pullSummary.totalApplied, 2);

        final bCats = await catalogB.watchCategories().first;
        final bUnits = await catalogB.watchUnits().first;
        expect(bCats.single.id, cat.id);
        expect(bCats.single.name, 'مشروبات');
        expect(bCats.single.revision, 1);

        expect(bUnits.single.id, unit.id);
        expect(bUnits.single.name, 'كيلو');
        expect(bUnits.single.etaUnitCode, 'KGM');
        expect(bUnits.single.decimals, 3);
        expect(bUnits.single.allowsFractionalQuantity, isTrue);

        final snapB = await inspectorB.readSnapshot();
        expect(snapB.lastPullAtMs, isNotNull);
        expect(
          snapB.cursors.map((c) => c.collection),
          containsAll(<String>['categories', 'units']),
        );
      },
    );

    test('Scenario b: network cut mid-push recovers cleanly', () async {
      final writerA = OutboxWriter(dbA, now: nextClock);

      // Enqueue 3 immutable documents offline on Device A.
      for (var i = 1; i <= 3; i++) {
        await dbA.transaction(() async {
          await writerA.writeInTransaction(
            docType: 'audit_log',
            collection: 'auditLogs',
            docId: '01J0000000000000000000AD0$i',
            buildPayload: (seq) => <String, Object?>{
              'id': '01J0000000000000000000AD0$i',
              'branchId': branchId,
              'deviceId': deviceAId,
              'deviceSeq': seq,
              'action': 'pos.discount',
              'seqIndex': i,
            },
          );
        });
      }

      // Cut network mid-batch AFTER server stores item 1, BEFORE ACK returns.
      cloud.pushTransport.killAfterStoringCount = 1;
      final interrupted = await pushA.drain();
      expect(interrupted.retriedCount, 3);
      expect(interrupted.syncedCount, 0);
      expect(cloud.pushTransport.stored.length, 1);

      // Inspector shows all 3 still pending with attempts=1 and lastError set.
      final midSnap = await inspectorA.readSnapshot();
      expect(midSnap.outboxCounts.pending, 3);
      expect(midSnap.outboxCounts.synced, 0);
      expect(midSnap.outboxRows.every((r) => r.attempts == 1), isTrue);

      // Operator taps Retry Push in Sync Inspector -> clears backoff & drains.
      await inspectorA.clearBackoffForPending();
      final recovered = await pushA.drain();
      expect(recovered.retriedCount, 0);
      expect(recovered.syncedCount, 3);
      expect(recovered.duplicateCount, 1); // item 1 ACKed as duplicate

      // Exactly 3 docs on server, zero duplicates, all 3 synced on Device A.
      expect(cloud.pushTransport.stored.length, 3);
      final finalSnap = await inspectorA.readSnapshot();
      expect(finalSnap.outboxCounts.pending, 0);
      expect(finalSnap.outboxCounts.synced, 3);
      expect(finalSnap.outboxCounts.poison, 0);
      expect(finalSnap.outboxCounts.failed, 0);
      expect(finalSnap.lastPushAtMs, isNotNull);
    });

    test(
      'Scenario c: concurrent edit — revision wins and loser pulls winner',
      () async {
        // Seed shared category at revision 1 on both devices.
        final created = await catalogA.saveCategory(name: 'مشروبات');
        await runPullB();
        final bInitial = (await catalogB.watchCategories().first).single;
        expect(bInitial.revision, 1);

        // Device A edits first -> wins revision 2.
        final winner = await catalogA.saveCategory(
          id: created.id,
          name: 'مشروبات باردة',
          expectedRevision: 1,
        );
        expect(winner.revision, 2);

        // Device B edits stale revision 1 -> rejected with revisionConflict
        // and automatically pulls the winning revision 2 from cloud.
        await expectLater(
          catalogB.saveCategory(
            id: bInitial.id,
            name: 'مشروبات ساخنة',
            expectedRevision: bInitial.revision,
          ),
          throwsA(
            isA<UpsertMasterException>().having(
              (e) => e.kind,
              'kind',
              UpsertMasterErrorKind.revisionConflict,
            ),
          ),
        );

        // Device B now displays the winner ("مشروبات باردة", rev 2).
        final bAfter = (await catalogB.watchCategories().first).single;
        expect(bAfter.name, 'مشروبات باردة');
        expect(bAfter.revision, 2);
      },
    );

    test(
      'Scenario e: delete tombstone propagates from A to B without hard-delete',
      () async {
        final cat = await catalogA.saveCategory(name: 'مخبوزات');
        final unit = await catalogA.saveUnit(
          name: 'علبة',
          etaUnitCode: 'BX',
          decimals: 0,
        );
        await runPullB();
        expect((await catalogB.watchCategories().first).single.id, cat.id);
        expect((await catalogB.watchUnits().first).single.id, unit.id);

        // Tombstone both on Device A.
        await catalogA.deleteCategory(id: cat.id, expectedRevision: 1);
        await catalogA.deleteUnit(id: unit.id, expectedRevision: 1);
        expect(await catalogA.watchCategories().first, isEmpty);
        expect(await catalogA.watchUnits().first, isEmpty);

        // Device B pulls -> both disappear from active streams, yet remain as
        // tombstones (deletedAt != null, rev 2) in Drift.
        final pullSummary = await runPullB();
        expect(pullSummary.totalTombstones, 2);
        expect(await catalogB.watchCategories().first, isEmpty);
        expect(await catalogB.watchUnits().first, isEmpty);

        final rawCat = await (dbB.select(
          dbB.categories,
        )..where((t) => t.id.equals(cat.id))).getSingle();
        expect(rawCat.deletedAt, isNotNull);
        expect(rawCat.revision, 2);

        final rawUnit = await (dbB.select(
          dbB.units,
        )..where((t) => t.id.equals(unit.id))).getSingle();
        expect(rawUnit.deletedAt, isNotNull);
        expect(rawUnit.revision, 2);
      },
    );
  });
}
