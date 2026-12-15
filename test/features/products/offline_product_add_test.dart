import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/member_repository.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/role.dart';
import 'package:tashil_erp/core/auth/role_repository.dart';
import 'package:tashil_erp/core/auth/roles_permissions_provider.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/arabic_fts.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/database/outbox_writer.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/printing/printing_provider.dart'
    show isDevFlavorProvider;
import 'package:tashil_erp/core/sync/master_data_client.dart';
import 'package:tashil_erp/core/sync/push_worker.dart';
import 'package:tashil_erp/core/sync/sync_models.dart';
import 'package:tashil_erp/core/sync/sync_provider.dart';
import 'package:tashil_erp/features/products/data/product_repository.dart';
import 'package:tashil_erp/features/products/data/product_search_repository.dart';
import 'package:tashil_erp/features/products/domain/product_form_models.dart';
import 'package:tashil_erp/features/products/presentation/product_form_provider.dart';
import 'package:tashil_erp/features/products/presentation/product_form_screen.dart';
import 'package:tashil_erp/features/products/presentation/product_search_screen.dart';
import 'package:tashil_erp/features/sync/presentation/sync_inspector_screen.dart';

const _nowMs = 1765792800000;
const _companyId = '01J0000000C0MPANYA00000001';
const _branchA = '01J0000000BRANCH000000000A';
const _deviceId = '01J0000000DEV1CE0000000001';
const _unitPiece = '01J0000000VN1T000000000001';
const _memberOwnerId = '01J0000000MEMBER0000000001';
const _memberCashierId = '01J0000000MEMBER0000000002';

final _identity = DeviceIdentity(
  companyId: _companyId,
  deviceId: _deviceId,
  branchId: _branchA,
  invoicePrefix: 'D1',
  label: 'SUNMI V3',
  activatedAtMs: _nowMs,
);

Future<void> _seedBaseUnit(AppDatabase db) async {
  await db
      .into(db.units)
      .insert(
        UnitsCompanion.insert(
          id: _unitPiece,
          name: 'قطعة',
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
}

class _FakeMasterClient implements MasterDataClient {
  final List<Map<String, Object?>> calls = <Map<String, Object?>>[];
  UpsertMasterException? nextError;

  @override
  Future<UpsertMasterResult> upsert({
    required String collection,
    required String id,
    required Map<String, Object?> data,
    int? expectedRevision,
  }) async {
    if (nextError != null) {
      final err = nextError!;
      nextError = null;
      throw err;
    }
    calls.add(<String, Object?>{
      'collection': collection,
      'id': id,
      'data': data,
      'expectedRevision': expectedRevision,
    });
    return UpsertMasterResult(
      collection: collection,
      id: id,
      revision: (expectedRevision ?? 0) + 1,
      deleted: false,
    );
  }

  @override
  Future<UpsertMasterResult> tombstone({
    required String collection,
    required String id,
    required int expectedRevision,
  }) async {
    return UpsertMasterResult(
      collection: collection,
      id: id,
      revision: expectedRevision + 1,
      deleted: true,
    );
  }
}

class _FakePushTransport implements SyncPushTransport {
  new(this._handler);

  final SyncPushResponse Function(SyncPushRequest request) _handler;

  @override
  Future<SyncPushResponse> pushBatch(SyncPushRequest request) async {
    return _handler(request);
  }
}

class _CashierSessionNotifier extends MemberSessionNotifier {
  @override
  MemberSessionState build() => const MemberSessionState(
    activeMember: Member(
      id: _memberCashierId,
      displayName: 'كاشير الفرع',
      roleId: SystemRoleId.cashier,
      branchIds: <String>[_branchA],
      status: MemberStatus.active,
      createdAtMs: _nowMs,
      updatedAtMs: _nowMs,
    ),
  );
}

class _OwnerSessionNotifier extends MemberSessionNotifier {
  @override
  MemberSessionState build() => const MemberSessionState(
    activeMember: Member(
      id: _memberOwnerId,
      displayName: 'صاحب المحل',
      roleId: SystemRoleId.owner,
      branchIds: <String>[_branchA],
      status: MemberStatus.active,
      createdAtMs: _nowMs,
      updatedAtMs: _nowMs,
    ),
  );
}

void main() {
  group('Offline product add & sync confirmation (TAS2-116)', () {
    test(
      'saves product as pending (revision=0) + outbox row, immediately '
      'searchable by name & barcode, then PushWorker confirms revision=1',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await _seedBaseUnit(db);

        final client = _FakeMasterClient();
        var outboxTriggered = 0;
        final repo = ProductRepository(
          db,
          client: client,
          now: () => _nowMs,
          onAfterOutboxWrite: () async => outboxTriggered++,
        );

        final saved = await repo.createProductOffline(
          const ProductFormDraft(
            name: 'زبادي جهينة طبيعي',
            baseUnitId: _unitPiece,
            sellingPrice: 1250,
            barcodes: <ProductBarcodeDraft>[
              ProductBarcodeDraft(barcode: '٦٢٢١١١٢٢٢٣٣٣٤'),
            ],
          ),
          createdBy: _memberOwnerId,
          deviceId: _deviceId,
          branchId: _branchA,
        );

        expect(saved.queuedOffline, isTrue);
        expect(saved.revision, 0);
        expect(saved.barcodes, ['6221112223334']);
        expect(outboxTriggered, 1);
        expect(client.calls, isEmpty);

        // Immediately usable in offline search & exact barcode lookup!
        final searchRepo = ProductSearchRepository(db);
        final byBarcode = await searchRepo.lookupByBarcode('6221112223334');
        expect(byBarcode, isNotNull);
        expect(byBarcode!.productId, saved.productId);
        expect(byBarcode.name, 'زبادي جهينة طبيعي');
        expect(byBarcode.resolvedPrice, 1250);
        expect(byBarcode.isPendingSync, isTrue);

        final byName = await searchRepo.searchProducts('زبادي');
        expect(byName.map((h) => h.productId), contains(saved.productId));

        // Verify single sync_outbox row with docType='product_create'.
        final outboxRows = await db.select(db.syncOutbox).get();
        expect(outboxRows, hasLength(1));
        expect(outboxRows.single.collection, 'products');
        expect(outboxRows.single.docType, 'product_create');
        expect(outboxRows.single.docId, saved.productId);
        expect(outboxRows.single.status, 'pending');

        // PushWorker receives server `created` ACK -> pending flag cleared!
        final worker = PushWorker(
          db,
          transport: _FakePushTransport(
            (req) => SyncPushResponse(
              serverTimeMs: _nowMs + 5000,
              clockOffsetMs: 0,
              clockSkew: false,
              deviceStatus: 'active',
              lastAckedSeq: req.items.last.seq,
              results: [
                SyncPushItemResult(
                  seq: req.items.single.seq,
                  status: SyncPushItemStatus.created,
                ),
              ],
            ),
          ),
          now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs + 5000),
        );
        final pushSummary = await worker.pushOnce();
        expect(pushSummary.syncedCount, 1);

        final confirmedProd = await (db.select(
          db.products,
        )..where((t) => t.id.equals(saved.productId))).getSingle();
        expect(confirmedProd.revision, 1);

        final confirmedBc = await (db.select(
          db.productBarcodes,
        )..where((t) => t.barcode.equals('6221112223334'))).getSingle();
        expect(confirmedBc.revision, 1);

        final refreshedHit = await searchRepo.lookupByBarcode('6221112223334');
        expect(refreshedHit!.isPendingSync, isFalse);
      },
    );

    test('PushWorker stores typed barcode conflict on poison row, and '
        'resolvePendingProductConflict discards pending copy & re-points '
        'local stock movements and stock-count drafts', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await _seedBaseUnit(db);

      const existingProductId = '01J0000000PR0DVCT000000010';
      const sharedBarcode = '6225556667778';
      final repo = ProductRepository(
        db,
        client: _FakeMasterClient(),
        now: () => _nowMs,
      );

      // Create pending product offline (before existing product was pulled).
      final pending = await repo.createProductOffline(
        const ProductFormDraft(
          name: 'شاي ليبتون أوفلاين',
          baseUnitId: _unitPiece,
          sellingPrice: 3200,
          barcodes: <ProductBarcodeDraft>[
            ProductBarcodeDraft(barcode: sharedBarcode),
          ],
        ),
        createdBy: _memberOwnerId,
        deviceId: _deviceId,
        branchId: _branchA,
      );

      // Simulate local references created against the pending product while
      // offline: a local stock movement + an open stock-count draft.
      await db
          .into(db.localStockMovements)
          .insert(
            LocalStockMovementsCompanion.insert(
              id: '01J0000000M0VEMNT000000001',
              branchId: _branchA,
              productId: pending.productId,
              quantityMilli: -2000,
              sourceType: 'SALE',
              sourceId: '01J0000000SALE000000000001',
              deviceSeq: 99,
              lineNo: 1,
              deviceTime: _nowMs + 1000,
            ),
          );
      await db
          .into(db.stockCountDrafts)
          .insert(
            StockCountDraftsCompanion.insert(
              id: '01J0000000DRAFT00000000001',
              branchId: _branchA,
              createdBy: _memberOwnerId,
              createdAt: _nowMs,
              updatedAt: _nowMs,
              itemsJson: Value(
                jsonEncode([
                  {
                    'productId': pending.productId,
                    'countedMilli': 5000,
                    'expectedMilli': 0,
                    'unitCost': 0,
                    'updatedAt': _nowMs,
                  },
                ]),
              ),
            ),
          );

      // Server rejects with typed duplicate-barcode conflict.
      const serverConflict = BarcodeConflictInfo(
        barcode: sharedBarcode,
        existingProductId: existingProductId,
        existingProductName: 'شاي ليبتون 100 فتلة',
        existingSellingPrice: 3500,
      );
      final worker = PushWorker(
        db,
        transport: _FakePushTransport(
          (req) => SyncPushResponse(
            serverTimeMs: _nowMs + 2000,
            clockOffsetMs: 0,
            clockSkew: false,
            deviceStatus: 'active',
            lastAckedSeq: 0,
            results: [
              SyncPushItemResult(
                seq: req.items.single.seq,
                status: SyncPushItemStatus.conflict,
                reason: 'barcode_already_exists',
                conflict: serverConflict,
              ),
            ],
          ),
        ),
        now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs + 2000),
      );
      final summary = await worker.pushOnce();
      expect(summary.poisonCount, 1);

      // Conflict is emitted on watchPendingProductConflicts().
      final conflicts = await repo.watchPendingProductConflicts().first;
      expect(conflicts, hasLength(1));
      expect(conflicts.single.pendingProductId, pending.productId);
      expect(conflicts.single.pendingProductName, 'شاي ليبتون أوفلاين');
      expect(conflicts.single.conflict, serverConflict);

      // Simulate existing product pulled to local Drift, then resolve!
      await db
          .into(db.products)
          .insert(
            ProductsCompanion.insert(
              id: existingProductId,
              name: 'شاي ليبتون 100 فتلة',
              baseUnitId: _unitPiece,
              sellingPrice: 3500,
              revision: 2,
              createdAt: _nowMs,
              updatedAt: _nowMs,
            ),
          );

      await repo.resolvePendingProductConflict(
        pendingProductId: pending.productId,
        existingProductId: existingProductId,
      );

      // Pending product + its pending barcode + FTS entry are discarded.
      final pendingRow = await (db.select(
        db.products,
      )..where((t) => t.id.equals(pending.productId))).getSingleOrNull();
      expect(pendingRow, isNull);

      // Local stock movement & stock-count draft re-pointed to existing ID!
      final movedRow = await db.select(db.localStockMovements).getSingle();
      expect(movedRow.productId, existingProductId);

      final updatedDraft = await db.select(db.stockCountDrafts).getSingle();
      final items = jsonDecode(updatedDraft.itemsJson) as List<dynamic>;
      expect(
        (items.single as Map<String, dynamic>)['productId'],
        existingProductId,
      );

      // Outbox row is marked resolved (`synced`), zero unresolved conflicts.
      final remaining = await repo.watchPendingProductConflicts().first;
      expect(remaining, isEmpty);
      final outbox = await db.select(db.syncOutbox).getSingle();
      expect(outbox.status, 'synced');
      expect(outbox.lastError, 'resolved_to:$existingProductId');
    });

    test(
      'pending product sold offline -> PushWorker holds back referencing sale '
      'until product_create resolves -> conflict re-points outbox payload, '
      'remaps packaging units, keeps hash chain valid, and pushes cleanly',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await _seedBaseUnit(db);

        const existingProductId = '01J0000000PR0DVCT000000020';
        const existingCartonUnitId = '01J0000000VN1T000000000020';
        const sharedBarcode = '6227778889990';
        final outboxWriter = OutboxWriter(
          db,
          now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
        );
        final repo = ProductRepository(
          db,
          client: _FakeMasterClient(),
          outboxWriter: outboxWriter,
          now: () => _nowMs,
        );

        // 1. Offline product add with 2 packaging units: carton 12 (matches
        //    existing product's carton 12) and pack 4 (unmatched -> base unit).
        final pending = await repo.createProductOffline(
          const ProductFormDraft(
            name: 'مياه بركة أوفلاين',
            baseUnitId: _unitPiece,
            sellingPrice: 600,
            units: <ProductUnitDraft>[
              ProductUnitDraft(name: 'كرتونة 12', factorMilli: 12000),
              ProductUnitDraft(name: 'باكت 4', factorMilli: 4000),
            ],
            barcodes: <ProductBarcodeDraft>[
              ProductBarcodeDraft(barcode: sharedBarcode),
            ],
          ),
          createdBy: _memberOwnerId,
          deviceId: _deviceId,
          branchId: _branchA,
        );
        final pendingCartonId = pending.unitIds[0];
        final pendingPackId = pending.unitIds[1];

        // 2. Offline sale (seq=2) referencing pending product + both units,
        //    followed by another unrelated sale (seq=3) chained after it.
        const saleId = '01J0000000SALE000000000002';
        const sale2Id = '01J0000000SALE000000000003';
        await db.transaction(() async {
          await outboxWriter.writeInTransaction(
            docType: 'sale',
            collection: 'sales',
            docId: saleId,
            buildPayload: (seq) => <String, Object?>{
              'id': saleId,
              'branchId': _branchA,
              'deviceSeq': seq,
              'lines': <Map<String, Object?>>[
                <String, Object?>{
                  'lineNo': 1,
                  'productId': pending.productId,
                  'productUnitId': pendingCartonId,
                  'quantityMilli': 12000,
                },
                <String, Object?>{
                  'lineNo': 2,
                  'productId': pending.productId,
                  'productUnitId': pendingPackId,
                  'quantityMilli': 4000,
                },
              ],
            },
            createdAtMs: _nowMs + 1000,
          );
          await outboxWriter.writeInTransaction(
            docType: 'sale',
            collection: 'sales',
            docId: sale2Id,
            buildPayload: (seq) => <String, Object?>{
              'id': sale2Id,
              'branchId': _branchA,
              'deviceSeq': seq,
              'lines': <Map<String, Object?>>[],
            },
            createdAtMs: _nowMs + 2000,
          );
        });

        // 3. First push: PushWorker sends ONLY seq=1 (`product_create`) and
        //    holds back seq=2 & seq=3! Server returns duplicate-barcode
        //    conflict.
        final sentBatches = <List<SyncPushItem>>[];
        final worker = PushWorker(
          db,
          transport: _FakePushTransport((req) {
            sentBatches.add(req.items);
            return SyncPushResponse(
              serverTimeMs: _nowMs + 3000,
              clockOffsetMs: 0,
              clockSkew: false,
              deviceStatus: 'active',
              lastAckedSeq: 0,
              results: [
                for (final item in req.items)
                  if (item.collection == 'products')
                    SyncPushItemResult(
                      seq: item.seq,
                      status: SyncPushItemStatus.conflict,
                      reason: 'barcode_already_exists',
                      conflict: const BarcodeConflictInfo(
                        barcode: sharedBarcode,
                        existingProductId: existingProductId,
                        existingProductName: 'مياه بركة 600 مل',
                        existingSellingPrice: 650,
                      ),
                    )
                  else
                    SyncPushItemResult(
                      seq: item.seq,
                      status: SyncPushItemStatus.created,
                    ),
              ],
            );
          }),
          now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs + 3000),
        );

        final firstSummary = await worker.drain();
        expect(firstSummary.poisonCount, 1);
        expect(firstSummary.syncedCount, 0);
        expect(sentBatches, hasLength(1));
        expect(sentBatches.single.map((i) => i.seq), [1]);

        // 4. Seed existing product + its matching carton unit
        //    (`factorMilli=12000`), then resolve conflict!
        await db
            .into(db.products)
            .insert(
              ProductsCompanion.insert(
                id: existingProductId,
                name: 'مياه بركة 600 مل',
                baseUnitId: _unitPiece,
                sellingPrice: 650,
                revision: 2,
                createdAt: _nowMs,
                updatedAt: _nowMs,
              ),
            );
        await db
            .into(db.productUnits)
            .insert(
              ProductUnitsCompanion.insert(
                id: existingCartonUnitId,
                productId: existingProductId,
                name: 'كرتونة 12',
                factorMilli: 12000,
              ),
            );

        await repo.resolvePendingProductConflict(
          pendingProductId: pending.productId,
          existingProductId: existingProductId,
        );

        // Hash chain across the entire outbox (seq=1 resolved + seq=2 rewritten
        // + seq=3 re-chained) is 100% valid!
        final chainCheck = await outboxWriter.verifyHashChain();
        expect(chainCheck.isValid, isTrue, reason: chainCheck.failureReason);

        // 5. Next drain pushes seq=2 & seq=3 cleanly; seq=2 arrives at server
        //    with `existingProductId`, `existingCartonUnitId`, and `null` (base
        //    unit fallback for unmatched pack 4)!
        final secondSummary = await worker.drain();
        expect(secondSummary.syncedCount, 2);
        expect(sentBatches, hasLength(2));
        final pushedSale = sentBatches[1].firstWhere((i) => i.seq == 2);
        final lines = pushedSale.payload['lines']! as List<dynamic>;
        final line1 = lines[0] as Map<String, dynamic>;
        final line2 = lines[1] as Map<String, dynamic>;
        expect(line1['productId'], existingProductId);
        expect(line1['productUnitId'], existingCartonUnitId);
        expect(line2['productId'], existingProductId);
        expect(line2['productUnitId'], isNull);
      },
    );

    test(
      'happy path: PushWorker.drain sends product_create first, clears '
      'pending flag, then immediately sends held-back sale in next batch',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await _seedBaseUnit(db);

        final outboxWriter = OutboxWriter(
          db,
          now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
        );
        final repo = ProductRepository(
          db,
          client: _FakeMasterClient(),
          outboxWriter: outboxWriter,
          now: () => _nowMs,
        );

        final pending = await repo.createProductOffline(
          const ProductFormDraft(
            name: 'بسكويت أوريو',
            baseUnitId: _unitPiece,
            sellingPrice: 1500,
            barcodes: <ProductBarcodeDraft>[
              ProductBarcodeDraft(barcode: '6220011223344'),
            ],
          ),
          createdBy: _memberOwnerId,
          deviceId: _deviceId,
          branchId: _branchA,
        );

        await db.transaction(() async {
          await outboxWriter.writeInTransaction(
            docType: 'sale',
            collection: 'sales',
            docId: '01J0000000SALE000000000010',
            buildPayload: (seq) => <String, Object?>{
              'id': '01J0000000SALE000000000010',
              'branchId': _branchA,
              'deviceSeq': seq,
              'lines': <Map<String, Object?>>[
                <String, Object?>{
                  'lineNo': 1,
                  'productId': pending.productId,
                  'quantityMilli': 1000,
                },
              ],
            },
            createdAtMs: _nowMs + 1000,
          );
        });

        final batchSeqs = <List<int>>[];
        final worker = PushWorker(
          db,
          transport: _FakePushTransport((req) {
            batchSeqs.add(req.items.map((i) => i.seq).toList());
            return SyncPushResponse(
              serverTimeMs: _nowMs + 2000,
              clockOffsetMs: 0,
              clockSkew: false,
              deviceStatus: 'active',
              lastAckedSeq: req.items.last.seq,
              results: [
                for (final i in req.items)
                  SyncPushItemResult(
                    seq: i.seq,
                    status: SyncPushItemStatus.created,
                  ),
              ],
            );
          }),
          now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs + 2000),
        );

        final summary = await worker.drain();
        expect(summary.syncedCount, 2);
        expect(batchSeqs, [
          [1],
          [2],
        ]);
      },
    );
  });

  group('UI: offline add, conflict dialog, Sync Inspector & cashier guard', () {
    testWidgets('cashier is blocked from ProductSearchScreen add button and '
        'ProductFormScreen directly', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await _seedBaseUnit(db);

      final roleRepo = InMemoryRoleRepository(<Role>[
        const Role(
          id: SystemRoleId.cashier,
          name: 'كاشير',
          permissions: <String>[AppPermission.posSell],
          maxDiscountBp: 500,
          isSystem: true,
          createdAtMs: _nowMs,
          updatedAtMs: _nowMs,
        ),
      ]);
      final memberRepo = InMemoryMemberRepository(<Member>[
        const Member(
          id: _memberCashierId,
          displayName: 'كاشير الفرع',
          roleId: SystemRoleId.cashier,
          branchIds: <String>[_branchA],
          status: MemberStatus.active,
          createdAtMs: _nowMs,
          updatedAtMs: _nowMs,
        ),
      ]);

      // 1. Cashier cannot see Add Product button on ProductSearchScreen.
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            roleRepositoryProvider.overrideWithValue(roleRepo),
            memberRepositoryProvider.overrideWithValue(memberRepo),
            memberSessionProvider.overrideWith(_CashierSessionNotifier.new),
            isOnlineProvider.overrideWithValue(false),
          ],
          child: MaterialApp(
            locale: TashilLocale.arabic,
            supportedLocales: TashilLocale.supported,
            localizationsDelegates: TashilLocale.delegates,
            theme: TashilTheme.light(),
            home: const ProductSearchScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('product_search_add_button')), findsNothing);

      // 2. Cashier navigating directly to ProductFormScreen is blocked!
      await tester.pumpWidget(
        ProviderScope(
          key: const Key('cashier_direct_form_scope'),
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            roleRepositoryProvider.overrideWithValue(roleRepo),
            memberRepositoryProvider.overrideWithValue(memberRepo),
            memberSessionProvider.overrideWith(_CashierSessionNotifier.new),
            isOnlineProvider.overrideWithValue(false),
          ],
          child: MaterialApp(
            locale: TashilLocale.arabic,
            supportedLocales: TashilLocale.supported,
            localizationsDelegates: TashilLocale.delegates,
            theme: TashilTheme.light(),
            home: const ProductFormScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('product_form_readonly_banner')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('product_form_save_button')), findsNothing);
      expect(find.byKey(const Key('product_form_name_field')), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    });

    testWidgets(
      'owner adds product offline (and before activation) and local duplicate '
      'barcode shows Arabic conflict dialog with تعديل / إلغاء',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await _seedBaseUnit(db);

        // Seed an existing product locally to test offline duplicate dialog.
        const existingId = '01J0000000PR0DVCT000000055';
        await db
            .into(db.products)
            .insert(
              ProductsCompanion.insert(
                id: existingId,
                name: 'مكرونة روجينا 400 جم',
                baseUnitId: _unitPiece,
                sellingPrice: 1850,
                revision: 1,
                createdAt: _nowMs,
                updatedAt: _nowMs,
              ),
            );
        await db
            .into(db.productBarcodes)
            .insert(
              ProductBarcodesCompanion.insert(
                barcode: '6221002003004',
                productId: existingId,
                createdAt: _nowMs,
                updatedAt: _nowMs,
              ),
            );
        await ProductsFtsIndex(db)
            .upsertProduct(productId: existingId, name: 'مكرونة روجينا 400 جم');

        SavedProductResult? savedResult;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              memberSessionProvider.overrideWith(_OwnerSessionNotifier.new),
              isOnlineProvider.overrideWithValue(false),
              canEditProductsProvider.overrideWithValue(true),
              canChangeProductPriceProvider.overrideWithValue(true),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: FilledButton(
                      key: const Key('open_offline_add'),
                      onPressed: () async {
                        savedResult = await Navigator.of(context)
                            .push<SavedProductResult>(
                              MaterialPageRoute<SavedProductResult>(
                                builder: (_) => const ProductFormScreen(),
                              ),
                            );
                      },
                      child: const Text('فتح'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('open_offline_add')));
        await tester.pumpAndSettle();

        // Enter duplicate barcode -> shows Arabic conflict dialog with existing
        // product name & price + تعديل & إلغاء.
        await tester.scrollUntilVisible(
          find.byKey(const Key('product_form_barcode_field')),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.enterText(
          find.byKey(const Key('product_form_barcode_field')),
          '6221002003004',
        );
        await tester.tap(
          find.byKey(const Key('product_form_add_barcode_button')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('duplicate_barcode_conflict_dialog')),
          findsOneWidget,
        );
        expect(find.text('مكرونة روجينا 400 جم'), findsOneWidget);
        expect(find.textContaining('18.50'), findsOneWidget);
        expect(find.text('تعديل'), findsOneWidget);
        expect(find.text('إلغاء'), findsOneWidget);

        // Tap إلغاء, then enter a unique barcode and save offline!
        await tester.tap(
          find.byKey(const Key('duplicate_barcode_cancel_button')),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('product_form_barcode_field')),
          '6221002009999',
        );
        await tester.tap(
          find.byKey(const Key('product_form_add_barcode_button')),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.byKey(const Key('product_form_name_field')),
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.enterText(
          find.byKey(const Key('product_form_name_field')),
          'صلصة هاينز 360 جم',
        );
        await tester.enterText(
          find.byKey(const Key('product_form_price_field')),
          '27.50',
        );

        await tester.scrollUntilVisible(
          find.byKey(const Key('product_form_save_button')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(
          find.byKey(const Key('product_form_save_button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('product_form_save_button')));
        await tester.pumpAndSettle();

        expect(savedResult, isNotNull);
        expect(savedResult!.queuedOffline, isTrue);
        expect(savedResult!.revision, 0);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'Sync Inspector displays product barcode conflict and resolves it via '
      'تعديل -> edit existing -> discard pending',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await _seedBaseUnit(db);

        const existingId = '01J0000000PR0DVCT000000088';
        const sharedBarcode = '6228889990001';
        final cloud = _FakeMasterClient();
        final repo = ProductRepository(db, client: cloud, now: () => _nowMs);

        // 1. Seed pending offline product & simulate server barcode conflict.
        final pending = await repo.createProductOffline(
          const ProductFormDraft(
            name: 'جبنة رومي أوفلاين',
            baseUnitId: _unitPiece,
            sellingPrice: 12000,
            barcodes: <ProductBarcodeDraft>[
              ProductBarcodeDraft(barcode: sharedBarcode),
            ],
          ),
          createdBy: _memberOwnerId,
          deviceId: _deviceId,
          branchId: _branchA,
        );

        const conflict = BarcodeConflictInfo(
          barcode: sharedBarcode,
          existingProductId: existingId,
          existingProductName: 'جبنة رومي قديمة',
          existingSellingPrice: 13500,
        );
        await (db.update(
          db.syncOutbox,
        )..where((t) => t.docId.equals(pending.productId))).write(
          SyncOutboxCompanion(
            status: const Value('poison'),
            lastError: Value(conflict.encodeOutboxReason()),
          ),
        );

        // Seed existing product locally (pulled from server).
        await db
            .into(db.products)
            .insert(
              ProductsCompanion.insert(
                id: existingId,
                name: 'جبنة رومي قديمة',
                baseUnitId: _unitPiece,
                sellingPrice: 13500,
                revision: 2,
                createdAt: _nowMs,
                updatedAt: _nowMs,
              ),
            );
        await db
            .into(db.productBarcodes)
            .insertOnConflictUpdate(
              ProductBarcodesCompanion.insert(
                barcode: sharedBarcode,
                productId: existingId,
                revision: const Value(2),
                createdAt: _nowMs,
                updatedAt: _nowMs,
              ),
            );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              masterDataClientProvider.overrideWithValue(cloud),
              initialDeviceIdentityProvider.overrideWithValue(_identity),
              isDevFlavorProvider.overrideWithValue(true),
              isOnlineProvider.overrideWithValue(true),
              canEditProductsProvider.overrideWithValue(true),
              canChangeProductPriceProvider.overrideWithValue(true),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const SyncInspectorScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Scroll to the outbox conflict row & tap حل التعارض.
        await tester.scrollUntilVisible(
          find.byKey(const Key('sync_outbox_resolve_1')),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(
          find.byKey(const Key('sync_outbox_resolve_1')),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('جبنة رومي قديمة'), findsOneWidget);
        await tester.tap(find.byKey(const Key('sync_outbox_resolve_1')));
        await tester.pumpAndSettle();

        // Dialog opens with existing product name, price, and تعديل / إلغاء.
        expect(
          find.byKey(const Key('duplicate_barcode_conflict_dialog')),
          findsOneWidget,
        );
        expect(find.textContaining('135.00'), findsOneWidget);

        // Tap تعديل -> opens ProductFormScreen for existingId!
        await tester.tap(
          find.byKey(const Key('duplicate_barcode_edit_button')),
        );
        await tester.pumpAndSettle();

        expect(find.text('تعديل صنف'), findsOneWidget);

        // Save edits on existing product -> discards pending copy & marks
        // conflict resolved!
        await tester.scrollUntilVisible(
          find.byKey(const Key('product_form_save_button')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(
          find.byKey(const Key('product_form_save_button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('product_form_save_button')));
        await tester.pumpAndSettle();

        final discarded = await (db.select(
          db.products,
        )..where((t) => t.id.equals(pending.productId))).getSingleOrNull();
        expect(discarded, isNull);

        final outbox = await db.select(db.syncOutbox).getSingle();
        expect(outbox.status, 'synced');
        expect(outbox.lastError, 'resolved_to:$existingId');
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );
  });
}
