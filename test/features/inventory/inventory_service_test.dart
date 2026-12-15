import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:drift/drift.dart' show BooleanExpressionOperators, Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/role.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/features/inventory/data/inventory_service.dart';
import 'package:tashil_erp/features/inventory/domain/inventory_models.dart';
import 'package:tashil_erp/features/inventory/presentation/inventory_provider.dart';

/// In-memory cloud sync simulator for Step 09 end-to-end verification:
/// accepts `syncPush` batches (duplicate-safe on `(collection, docId)` + hash),
/// projects `OPENING`/`COUNT`/`WASTE` into `stockLevels` (`lastSeqByDevice`)
/// and `stockAlerts`, and serves `PullWorker` pages.
class _InMemoryInventoryCloud implements SyncPushTransport, SyncPullSource {
  final Map<String, ({String hash, Map<String, Object?> payload})> _docs =
      <String, ({String hash, Map<String, Object?> payload})>{};
  final Map<String, ({int qtyMilli, Map<String, int> lastSeq, int rev})>
  _levels = <String, ({int qtyMilli, Map<String, int> lastSeq, int rev})>{};
  final Map<String, PullDocument> _alerts = <String, PullDocument>{};
  int _clock = 1700000100000;
  int pushCallCount = 0;

  void seedAlert(PullDocument doc) {
    _alerts[doc.id] = doc;
  }

  @override
  Future<SyncPushResponse> pushBatch(SyncPushRequest request) async {
    pushCallCount++;
    final results = <SyncPushItemResult>[];
    for (final item in request.items) {
      final key = '${item.collection}/${item.docId}';
      final existing = _docs[key];
      if (existing != null) {
        if (existing.hash == item.hash) {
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
              reason: 'hash_mismatch',
            ),
          );
        }
        continue;
      }

      _docs[key] = (hash: item.hash, payload: item.payload);
      _projectDocument(item);
      results.add(
        SyncPushItemResult(seq: item.seq, status: SyncPushItemStatus.created),
      );
    }
    return SyncPushResponse(
      serverTimeMs: _clock,
      clockOffsetMs: 0,
      clockSkew: false,
      deviceStatus: 'active',
      lastAckedSeq: results.isEmpty ? 0 : results.last.seq,
      results: results,
    );
  }

  void _projectDocument(SyncPushItem item) {
    final p = item.payload;
    final branchId = p['branchId']! as String;
    final deviceId = p['deviceId']! as String;
    final deviceSeq = (p['deviceSeq']! as num).toInt();
    final lines = (p['lines'] as List<dynamic>? ?? const <dynamic>[])
        .cast<Map<String, Object?>>();

    for (final line in lines) {
      final productId = line['productId']! as String;
      final int delta;
      if (item.collection == 'openingBalances') {
        delta = (line['quantityMilli']! as num).toInt();
      } else if (item.collection == 'stockCounts') {
        delta = (line['diffMilli']! as num).toInt();
        if (delta == 0) continue;
      } else if (item.collection == 'stockWaste') {
        delta = -(line['quantityMilli']! as num).toInt();
      } else {
        continue;
      }

      final levelId = '${branchId}_$productId';
      final prev = _levels[levelId];
      final nextSeq = <String, int>{
        ...(prev?.lastSeq ?? const <String, int>{}),
      };
      if (deviceSeq > (nextSeq[deviceId] ?? 0)) {
        nextSeq[deviceId] = deviceSeq;
      }
      final nextQty = (prev?.qtyMilli ?? 0) + delta;
      _levels[levelId] = (
        qtyMilli: nextQty,
        lastSeq: nextSeq,
        rev: (prev?.rev ?? 0) + 1,
      );

      if (nextQty < 0) {
        _clock += 1000;
        final alertId = '${branchId}_${productId}_negative';
        _alerts[alertId] = PullDocument(
          id: alertId,
          revision: 1,
          createdAtMs: _clock,
          updatedAtMs: _clock,
          data: <String, Object?>{
            'branchId': branchId,
            'productId': productId,
            'type': 'negative_stock',
            'flag': 'oversold',
            'quantityMilli': nextQty,
            'triggeredByDocId': item.docId,
            'triggeredByDeviceId': deviceId,
            'triggeredByDeviceSeq': deviceSeq,
            'resolved': false,
            'resolvedAt': null,
          },
        );
      }
    }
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
    _clock += 1000;
    if (spec.collection == 'stockLevels') {
      final docs = <PullDocument>[];
      for (final entry in _levels.entries) {
        final parts = entry.key.split('_');
        final bId = parts.first;
        final pId = parts.sublist(1).join('_');
        if (bId != branchId) continue;
        docs.add(
          PullDocument(
            id: entry.key,
            revision: entry.value.rev,
            createdAtMs: _clock,
            updatedAtMs: _clock,
            data: <String, Object?>{
              'branchId': bId,
              'productId': pId,
              'quantityMilli': entry.value.qtyMilli,
              'lastSeqByDevice': entry.value.lastSeq,
            },
          ),
        );
      }
      return PullPage(documents: docs, hasMore: false);
    }
    if (spec.collection == 'stockAlerts') {
      final docs = _alerts.values
          .where((d) => d.data['branchId'] == branchId)
          .toList();
      return PullPage(documents: docs, hasMore: false);
    }
    return const PullPage(documents: <PullDocument>[], hasMore: false);
  }
}

void main() {
  const companyId = '01J0000000C0MPANY000000001';
  const branchId = '01J0000000BRANCH0000000001';
  const deviceId = '01J0000000DEV1CE0000000001';
  const memberId = '01J0000000MEMBER0000000001';
  const prodA = '01J0000000PR0DVCTA00000001';
  const prodB = '01J0000000PR0DVCTB00000002';
  const prodC = '01J0000000PR0DVCTC00000003';
  const prodService = '01J0000000PR0DVCTS00000004';
  const now = 1700000000000;

  Future<void> seedCatalog(AppDatabase db) async {
    await db
        .into(db.units)
        .insert(
          UnitsCompanion.insert(
            id: '01J0000000VN1T000000000001',
            name: 'قطعة',
            revision: 1,
            createdAt: now,
            updatedAt: now,
          ),
        );
    for (final item in <({String id, String name, int cost, bool track})>[
      (id: prodA, name: 'شاي العروسة 250جم', cost: 4000, track: true),
      (id: prodB, name: 'سكر 1 كيلو', cost: 3000, track: true),
      (id: prodC, name: 'زيت عباد الشمس', cost: 6000, track: true),
      (id: prodService, name: 'خدمة توصيل', cost: 1000, track: false),
    ]) {
      await db
          .into(db.products)
          .insert(
            ProductsCompanion.insert(
              id: item.id,
              name: item.name,
              baseUnitId: '01J0000000VN1T000000000001',
              sellingPrice: item.cost + 1000,
              costPrice: Value(item.cost),
              trackStock: Value(item.track),
              revision: 1,
              createdAt: now,
              updatedAt: now,
            ),
          );
    }
  }

  group('InventoryService (Step 09, TAS2-15)', () {
    test(
      'Step 09 AC #1: opening balance -> device available matches before and '
      'after sync (PushWorker + PullWorker compaction)',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await seedCatalog(db);

        final cloud = _InMemoryInventoryCloud();
        final service = InventoryService(db);
        final stockReader = StockReader(db);

        final opened = await service.commitOpeningBalance(
          branchId: branchId,
          deviceId: deviceId,
          createdBy: memberId,
          notes: 'رصيد أول المدة للفرع الرئيسي',
          lines: const <OpeningBalanceLineInput>[
            OpeningBalanceLineInput(
              productId: prodA,
              quantityMilli: 10000,
              unitCost: 4500,
            ),
            // Duplicate product lines merge cleanly.
            OpeningBalanceLineInput(productId: prodA, quantityMilli: 2500),
            OpeningBalanceLineInput(productId: prodB, quantityMilli: 5000),
            // Non-tracked service product is skipped silently.
            OpeningBalanceLineInput(
              productId: prodService,
              quantityMilli: 3000,
            ),
          ],
        );

        expect(opened.lines, hasLength(2));
        expect(opened.lines[0].quantityMilli, 12500);
        expect(opened.lines[0].unitCost, 4500);
        expect(opened.lines[1].unitCost, 3000);

        // Before sync: local movements drive StockReader.available().
        final beforeA = await stockReader.available(
          branchId: branchId,
          productId: prodA,
        );
        final beforeB = await stockReader.available(
          branchId: branchId,
          productId: prodB,
        );
        expect(beforeA, 12500);
        expect(beforeB, 5000);
        expect(
          await stockReader.available(
            branchId: branchId,
            productId: prodService,
          ),
          0,
        );

        // Push openingBalances -> Pull stockLevels (compacts local movements).
        final pushRes = await PushWorker(db, transport: cloud).drain();
        expect(pushRes.syncedCount, 1);

        final pullRes = await PullWorker(db, source: cloud).pullAll(
          companyId: companyId,
          branchId: branchId,
          deviceId: deviceId,
          enabledModules: {AppModule.inventory},
          forceFullSnapshot: true,
        );
        expect(pullRes.hasErrors, isFalse);

        // Local movements compacted once snapshot.appliedSeq caught up.
        final remainingLocal = await db.select(db.localStockMovements).get();
        expect(remainingLocal, isEmpty);

        // After sync: StockReader.available() is IDENTICAL!
        expect(
          await stockReader.available(branchId: branchId, productId: prodA),
          beforeA,
        );
        expect(
          await stockReader.available(branchId: branchId, productId: prodB),
          beforeB,
        );

        final watched = await service.watchOpeningBalances(branchId).first;
        expect(watched, hasLength(1));
        expect(watched.single.id, opened.id);
      },
    );

    test(
      'Step 09 AC #2: draft count never syncs; posting creates COUNT movements '
      'ONLY for differences, deletes draft atomically, and re-push is '
      'duplicate-safe',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await seedCatalog(db);

        final cloud = _InMemoryInventoryCloud();
        final service = InventoryService(db);
        final stockReader = StockReader(db);

        // Seed initial stock via opening balance: A=10.000, B=5.000, C=2.000.
        await service.commitOpeningBalance(
          branchId: branchId,
          deviceId: deviceId,
          createdBy: memberId,
          lines: const <OpeningBalanceLineInput>[
            OpeningBalanceLineInput(productId: prodA, quantityMilli: 10000),
            OpeningBalanceLineInput(productId: prodB, quantityMilli: 5000),
            OpeningBalanceLineInput(productId: prodC, quantityMilli: 2000),
          ],
        );

        // 1. Create a local-only draft and scan/set items.
        final draft = await service.createCountDraft(
          branchId: branchId,
          createdBy: memberId,
          notes: 'جرد الرف الأول',
        );

        // Barcode increment twice on prodA (+6000, +6000 => 12000; diff +2000).
        await service.recordDraftCountItem(
          draftId: draft.id,
          productId: prodA,
          incrementByMilli: 6000,
        );
        await service.recordDraftCountItem(
          draftId: draft.id,
          productId: prodA,
          incrementByMilli: 6000,
        );
        // Exact match on prodB (counted 5000 == expected 5000 => diff 0).
        await service.recordDraftCountItem(
          draftId: draft.id,
          productId: prodB,
          countedMilli: 5000,
        );
        // Shortage on prodC (counted 1000 vs expected 2000 => diff -1000).
        await service.recordDraftCountItem(
          draftId: draft.id,
          productId: prodC,
          countedMilli: 1000,
        );

        // Drafting MUST NOT enqueue outbox rows or create stock movements!
        expect(await db.select(db.syncOutbox).get(), hasLength(1));
        expect(await service.watchCountDrafts(branchId).first, hasLength(1));

        // 2. Post the draft!
        final posted = await service.postStockCount(
          draftId: draft.id,
          deviceId: deviceId,
          postedBy: memberId,
        );

        // Draft deleted atomically.
        expect(await service.getCountDraft(draft.id), isNull);

        // All 3 counted lines stored on document, but ONLY 2 have differences.
        expect(posted.lines, hasLength(3));
        expect(posted.diffLineCount, 2);
        // +2.000 * 4000 (8000) + -1.000 * 6000 (-6000) = +2000 piastres.
        expect(posted.totalDiffValuePiastres, 2000);

        // Local COUNT movements exist ONLY for prodA (+2000) and prodC (-1000);
        // ZERO movement for prodB!
        final countMovements =
            await (db.select(db.localStockMovements)..where(
                  (m) =>
                      m.sourceType.equals('COUNT') &
                      m.sourceId.equals(posted.id),
                ))
                .get();
        expect(countMovements, hasLength(2));
        expect(
          countMovements.map((m) => (m.productId, m.quantityMilli)),
          unorderedEquals([(prodA, 2000), (prodC, -1000)]),
        );

        // Available stock updated accurately.
        expect(
          await stockReader.available(branchId: branchId, productId: prodA),
          12000,
        );
        expect(
          await stockReader.available(branchId: branchId, productId: prodB),
          5000,
        );
        expect(
          await stockReader.available(branchId: branchId, productId: prodC),
          1000,
        );

        // 3. Push via PushWorker and verify duplicate-safe re-push.
        final pushRes = await PushWorker(db, transport: cloud).drain();
        expect(pushRes.syncedCount, 2);

        final countOutboxRow = await (db.select(
          db.syncOutbox,
        )..where((o) => o.docId.equals(posted.id))).getSingle();
        final dupRes = await cloud.pushBatch(
          SyncPushRequest(
            items: <SyncPushItem>[
              SyncPushItem(
                seq: countOutboxRow.seq,
                collection: countOutboxRow.collection,
                docType: countOutboxRow.docType,
                docId: countOutboxRow.docId,
                hash: countOutboxRow.payloadHash,
                prevHash: countOutboxRow.prevHash,
                deviceTime: posted.deviceTimeMs,
                payload: Map<String, Object?>.from(
                  jsonDecode(countOutboxRow.payloadJson) as Map,
                ),
              ),
            ],
            deviceNowMs: posted.deviceTimeMs + 5000,
            remainingPendingCount: 0,
          ),
        );
        expect(dupRes.results.single.status, SyncPushItemStatus.duplicate);

        // Pull back stockLevels -> exact same stock (no double-counting).
        await PullWorker(db, source: cloud).pullAll(
          companyId: companyId,
          branchId: branchId,
          deviceId: deviceId,
          enabledModules: {AppModule.inventory},
          forceFullSnapshot: true,
        );
        expect(
          await stockReader.available(branchId: branchId, productId: prodA),
          12000,
        );
        expect(
          await stockReader.available(branchId: branchId, productId: prodB),
          5000,
        );
        expect(
          await stockReader.available(branchId: branchId, productId: prodC),
          1000,
        );

        final watchedCounts = await service.watchStockCounts(branchId).first;
        expect(watchedCounts, hasLength(1));
        expect(watchedCounts.single.id, posted.id);
      },
    );

    test('commitStockWaste writes negative WASTE movements, pulls server '
        'stockAlerts on oversell, and validates edge cases', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await seedCatalog(db);

      final cloud = _InMemoryInventoryCloud();
      final service = InventoryService(db);
      final stockReader = StockReader(db);

      // Waste 1.5 units of prodC (starting from 0 -> -1500, triggers alert).
      final waste = await service.commitStockWaste(
        branchId: branchId,
        deviceId: deviceId,
        createdBy: memberId,
        reason: WasteReason.expired,
        notes: 'انتهاء صلاحية',
        lines: const <StockWasteLineInput>[
          StockWasteLineInput(productId: prodC, quantityMilli: 1500),
          StockWasteLineInput(productId: prodService, quantityMilli: 1000),
        ],
      );

      expect(waste.lines, hasLength(1));
      // 1.500 * 6000 = 9000 piastres.
      expect(waste.totalCostPiastres, 9000);
      expect(
        await stockReader.available(branchId: branchId, productId: prodC),
        -1500,
      );

      await PushWorker(db, transport: cloud).drain();
      await PullWorker(db, source: cloud).pullAll(
        companyId: companyId,
        branchId: branchId,
        deviceId: deviceId,
        enabledModules: {AppModule.inventory},
        forceFullSnapshot: true,
      );

      final alerts = await service.watchOpenStockAlerts(branchId).first;
      expect(alerts, hasLength(1));
      expect(alerts.single.productId, prodC);
      expect(alerts.single.productName, 'زيت عباد الشمس');
      expect(alerts.single.quantityMilli, -1500);
      expect(alerts.single.flag, 'oversold');

      final watchedWaste = await service.watchStockWaste(branchId).first;
      expect(watchedWaste, hasLength(1));
      expect(watchedWaste.single.reason, WasteReason.expired);

      // Draft item removal & deletion.
      final d = await service.createCountDraft(
        branchId: branchId,
        createdBy: memberId,
      );
      await service.recordDraftCountItem(
        draftId: d.id,
        productId: prodA,
        countedMilli: 1000,
      );
      final afterRemove = await service.removeDraftCountItem(
        draftId: d.id,
        productId: prodA,
      );
      expect(afterRemove.items, isEmpty);
      await expectLater(
        service.postStockCount(
          draftId: d.id,
          deviceId: deviceId,
          postedBy: memberId,
        ),
        throwsA(isA<InventoryException>()),
      );
      await service.deleteCountDraft(d.id);
      expect(await service.getCountDraft(d.id), isNull);

      // Validation guards.
      await expectLater(
        service.commitOpeningBalance(
          branchId: branchId,
          deviceId: deviceId,
          createdBy: memberId,
          lines: const <OpeningBalanceLineInput>[],
        ),
        throwsA(isA<InventoryException>()),
      );
      await expectLater(
        service.commitOpeningBalance(
          branchId: branchId,
          deviceId: deviceId,
          createdBy: memberId,
          lines: const <OpeningBalanceLineInput>[
            OpeningBalanceLineInput(productId: prodA, quantityMilli: 0),
          ],
        ),
        throwsA(isA<InventoryException>()),
      );
      await expectLater(
        service.commitStockWaste(
          branchId: branchId,
          deviceId: deviceId,
          createdBy: memberId,
          reason: WasteReason.damaged,
          lines: const <StockWasteLineInput>[
            StockWasteLineInput(productId: prodService, quantityMilli: 1000),
          ],
        ),
        throwsA(isA<InventoryException>()),
      );
      expect(
        StockMovementSourceType.tryFromCode('COUNT'),
        StockMovementSourceType.count,
      );
      expect(StockMovementSourceType.tryFromCode('UNKNOWN'), isNull);
      expect(WasteReason.fromCode('unknown'), WasteReason.other);
      expect(
        const InventoryException('خطأ مخزون').toString(),
        contains('خطأ مخزون'),
      );
    });

    test(
      'inventory providers enforce module + inventory.view/adjust/count roles',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);

        const member = Member(
          id: memberId,
          displayName: 'أمين المخزن',
          roleId: 'storekeeper',
          branchIds: <String>[branchId],
          pinHash: 'h',
          status: MemberStatus.active,
          createdAtMs: now,
          updatedAtMs: now,
        );

        final cDisabled = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            enabledModulesProvider.overrideWithValue({AppModule.core}),
          ],
        );
        addTearDown(cDisabled.dispose);
        expect(cDisabled.read(canViewInventoryProvider), isFalse);
        expect(cDisabled.read(canAdjustInventoryProvider), isFalse);
        expect(cDisabled.read(canCountInventoryProvider), isFalse);

        final cCounter = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            enabledModulesProvider.overrideWithValue({
              AppModule.core,
              AppModule.products,
              AppModule.inventory,
            }),
            memberSessionProvider.overrideWith(
              () => _FixedMemberSessionNotifier(
                const MemberSessionState(activeMember: member),
              ),
            ),
            activeMemberRoleProvider.overrideWith(
              (_) => const Role(
                id: 'storekeeper',
                name: 'أمين مخزن',
                permissions: <String>[
                  AppPermission.inventoryView,
                  AppPermission.inventoryCount,
                ],
                maxDiscountBp: 0,
                isSystem: true,
                createdAtMs: now,
                updatedAtMs: now,
              ),
            ),
          ],
        );
        addTearDown(cCounter.dispose);
        await cCounter.read(activeMemberRoleProvider.future);
        expect(cCounter.read(canViewInventoryProvider), isTrue);
        expect(cCounter.read(canCountInventoryProvider), isTrue);
        expect(cCounter.read(canAdjustInventoryProvider), isFalse);

        final draftSub = cCounter.listen(
          countDraftsStreamProvider(branchId),
          (_, _) {},
        );
        final alertSub = cCounter.listen(
          openStockAlertsStreamProvider(branchId),
          (_, _) {},
        );
        addTearDown(draftSub.close);
        addTearDown(alertSub.close);
        expect(
          await cCounter.read(countDraftsStreamProvider(branchId).future),
          isEmpty,
        );
        expect(
          await cCounter.read(openStockAlertsStreamProvider(branchId).future),
          isEmpty,
        );
      },
    );

    test('PullWorker stockAlerts: applies open alert, resolves alert with '
        'Firestore Timestamp resolvedAt, ignores stale update, and updates '
        'watchOpenStockAlerts', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await seedCatalog(db);

      final cloud = _InMemoryInventoryCloud();
      final service = InventoryService(db);
      final pullWorker = PullWorker(db, source: cloud);
      const alertId = '${branchId}_${prodC}_negative';

      // (a) Open negative_stock alert parsed via
      //     FirestoreSyncPullSource.parseDocumentMap with Timestamp fields.
      final openDoc = FirestoreSyncPullSource.parseDocumentMap(alertId, {
        'id': alertId,
        'branchId': branchId,
        'productId': prodC,
        'type': 'negative_stock',
        'flag': 'oversold',
        'quantityMilli': -2000,
        'triggeredByDocId': '01J0000000WASTE00000000001',
        'triggeredByDeviceId': deviceId,
        'triggeredByDeviceSeq': 3,
        'resolved': false,
        'resolvedAt': null,
        'createdAt': Timestamp.fromMillisecondsSinceEpoch(1700000100000),
        'updatedAt': Timestamp.fromMillisecondsSinceEpoch(1700000100000),
      });
      cloud.seedAlert(openDoc);

      final spec = kPullCollectionSpecs.firstWhere(
        (s) => s.collection == 'stockAlerts',
      );
      final openSummary = await pullWorker.pullCollection(
        companyId: companyId,
        branchId: branchId,
        deviceId: deviceId,
        spec: spec,
        fullSnapshot: true,
      );
      expect(openSummary.appliedCount, 1);
      expect(openSummary.invalidDocCount, 0);

      final openAlerts = await service.watchOpenStockAlerts(branchId).first;
      expect(openAlerts, hasLength(1));
      expect(openAlerts.single.id, alertId);
      expect(openAlerts.single.resolved, isFalse);
      expect(openAlerts.single.resolvedAtMs, isNull);

      // (b) Same alert later resolves with `resolvedAt` as a Firestore
      //     Timestamp (exact shape written by `projectorEngine.ts`).
      const resolvedTsMs = 1700000200000;
      final resolvedDoc = FirestoreSyncPullSource.parseDocumentMap(alertId, {
        'id': alertId,
        'branchId': branchId,
        'productId': prodC,
        'type': 'negative_stock',
        'flag': 'oversold',
        'quantityMilli': 3000,
        'triggeredByDocId': '01J0000000WASTE00000000001',
        'triggeredByDeviceId': deviceId,
        'triggeredByDeviceSeq': 3,
        'resolved': true,
        'resolvedAt': Timestamp.fromMillisecondsSinceEpoch(resolvedTsMs),
        'createdAt': Timestamp.fromMillisecondsSinceEpoch(1700000100000),
        'updatedAt': Timestamp.fromMillisecondsSinceEpoch(resolvedTsMs),
      });
      cloud.seedAlert(resolvedDoc);

      final resolvedSummary = await pullWorker.pullCollection(
        companyId: companyId,
        branchId: branchId,
        deviceId: deviceId,
        spec: spec,
        fullSnapshot: true,
      );
      expect(resolvedSummary.appliedCount, 1);
      expect(resolvedSummary.invalidDocCount, 0);

      final persisted = await (db.select(
        db.stockAlerts,
      )..where((t) => t.id.equals(alertId))).getSingle();
      expect(persisted.resolved, isTrue);
      expect(persisted.resolvedAt, resolvedTsMs);
      expect(persisted.quantityMilli, 3000);

      // `watchOpenStockAlerts` immediately drops the resolved alert!
      expect(await service.watchOpenStockAlerts(branchId).first, isEmpty);

      // (c) Stale update with older `updatedAtMs` must be ignored.
      cloud.seedAlert(openDoc);
      final staleSummary = await pullWorker.pullCollection(
        companyId: companyId,
        branchId: branchId,
        deviceId: deviceId,
        spec: spec,
        fullSnapshot: true,
      );
      expect(staleSummary.appliedCount, 0);
      expect(staleSummary.skippedStaleCount, 1);
      expect(staleSummary.invalidDocCount, 0);

      final stillResolved = await (db.select(
        db.stockAlerts,
      )..where((t) => t.id.equals(alertId))).getSingle();
      expect(stillResolved.resolved, isTrue);
      expect(stillResolved.resolvedAt, resolvedTsMs);
    });
  });
}

class _FixedMemberSessionNotifier extends MemberSessionNotifier {
  new(this._fixedState);
  final MemberSessionState _fixedState;

  @override
  MemberSessionState build() => _fixedState;
}
