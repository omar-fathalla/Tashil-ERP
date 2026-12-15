import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/features/inventory/data/inventory_service.dart';
import 'package:tashil_erp/features/inventory/data/stock_ledger_repository.dart';
import 'package:tashil_erp/features/inventory/domain/inventory_models.dart';
import 'package:tashil_erp/features/inventory/domain/stock_ledger_models.dart';

class _FakeRemoteMovementsSource implements StockMovementsRemoteSource {
  new({this.entries = const [], this.shouldThrow = false});

  final List<StockMovementEntry> entries;
  final bool shouldThrow;

  @override
  Future<List<StockMovementEntry>> fetchProductMovements({
    required String companyId,
    required String branchId,
    required String productId,
    int limit = 200,
  }) async {
    if (shouldThrow) {
      throw Exception('network_unavailable');
    }
    return entries
        .where((e) => e.branchId == branchId && e.productId == productId)
        .take(limit)
        .toList();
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
  const unitId = '01J0000000VN1T000000000001';
  const baseTime = 1700000000000;

  Future<void> seedFixture(AppDatabase db) async {
    await db
        .into(db.units)
        .insert(
          UnitsCompanion.insert(
            id: unitId,
            name: 'قطعة',
            revision: 1,
            createdAt: baseTime,
            updatedAt: baseTime,
          ),
        );
    await db
        .into(db.members)
        .insert(
          MembersCompanion.insert(
            id: memberId,
            displayName: 'أحمد أمين المخزن',
            roleId: 'owner',
            revision: 1,
            createdAt: baseTime,
            updatedAt: baseTime,
          ),
        );
    for (final p
        in <
          ({
            String id,
            String name,
            String sku,
            int cost,
            int minMilli,
            bool track,
          })
        >[
          (
            id: prodA,
            name: 'أرز مصري 1 كيلو',
            sku: 'RICE-01',
            cost: 3500,
            minMilli: 5000,
            track: true,
          ),
          (
            id: prodB,
            name: 'سكر أبيض 1 كيلو',
            sku: 'SUGAR-02',
            cost: 3000,
            minMilli: 10000,
            track: true,
          ),
          (
            id: prodC,
            name: 'زيت ذرة 1 لتر',
            sku: 'OIL-03',
            cost: 8000,
            minMilli: 3000,
            track: true,
          ),
          (
            id: prodService,
            name: 'خدمة تغليف',
            sku: 'SRV-01',
            cost: 500,
            minMilli: 0,
            track: false,
          ),
        ]) {
      await db
          .into(db.products)
          .insert(
            ProductsCompanion.insert(
              id: p.id,
              name: p.name,
              sku: Value(p.sku),
              baseUnitId: unitId,
              sellingPrice: p.cost + 500,
              costPrice: Value(p.cost),
              minStockMilli: Value(p.minMilli),
              trackStock: Value(p.track),
              revision: 1,
              createdAt: baseTime,
              updatedAt: baseTime,
            ),
          );
    }
    await db
        .into(db.productBarcodes)
        .insert(
          ProductBarcodesCompanion.insert(
            barcode: '6221234567890',
            productId: prodA,
            revision: const Value(1),
            createdAt: baseTime,
            updatedAt: baseTime,
          ),
        );
  }

  group('StockLedgerRepository (Step 09, TAS2-16)', () {
    test('computes live branch balances, exact integer cost values, search '
        '(Arabic / SKU / barcode), and status filters', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await seedFixture(db);

      // Snapshot: prodA = 10.000 (above min 5), prodB = 4.000 (low <= 10),
      // prodC = 0 (out).
      await db
          .into(db.stockSnapshot)
          .insert(
            StockSnapshotCompanion.insert(
              branchId: branchId,
              productId: prodA,
              quantityMilli: const Value(10000),
              appliedSeq: const Value(0),
              revision: const Value(1),
              updatedAt: baseTime,
            ),
          );
      await db
          .into(db.stockSnapshot)
          .insert(
            StockSnapshotCompanion.insert(
              branchId: branchId,
              productId: prodB,
              quantityMilli: const Value(4000),
              appliedSeq: const Value(0),
              revision: const Value(1),
              updatedAt: baseTime,
            ),
          );

      // Add local movement via InventoryService: +2.500 to prodA (now 12.500).
      final inv = InventoryService(db);
      await inv.commitOpeningBalance(
        branchId: branchId,
        deviceId: deviceId,
        createdBy: memberId,
        lines: const [
          OpeningBalanceLineInput(
            productId: prodA,
            quantityMilli: 2500,
            unitCost: 3500,
          ),
        ],
      );

      final repo = StockLedgerRepository(db);
      final all = await repo.watchBranchProductStock(branchId: branchId).first;

      // Only 3 tracked products (service excluded).
      expect(all.totalTrackedProducts, 3);
      expect(all.lowStockCount, 2); // prodB (4<=10) & prodC (0<=3)
      expect(all.outOfStockCount, 1); // prodC (0)
      // Value: prodA 12.5*3500 = 43750; prodB 4*3000 = 12000; prodC 0 -> 55750.
      expect(all.totalCostValuePiastres, 55750);

      final a = all.items.firstWhere((i) => i.productId == prodA);
      expect(a.availableMilli, 12500);
      expect(a.costValuePiastres, 43750);
      expect(a.unitName, 'قطعة');

      // Arabic normalized search (`ارز` without hamza matches `أرز`).
      final byArabic = await repo.loadBranchProductStock(
        branchId: branchId,
        query: 'ارز',
      );
      expect(byArabic.items.map((i) => i.productId), [prodA]);

      // Barcode search.
      final byBarcode = await repo.loadBranchProductStock(
        branchId: branchId,
        query: '622123456',
      );
      expect(byBarcode.items.map((i) => i.productId), [prodA]);

      // SKU search.
      final bySku = await repo.loadBranchProductStock(
        branchId: branchId,
        query: 'sugar',
      );
      expect(bySku.items.map((i) => i.productId), [prodB]);

      // Low-stock & out-of-stock filters.
      final lowOnly = await repo.loadBranchProductStock(
        branchId: branchId,
        filter: StockListFilter.low,
      );
      expect(
        lowOnly.items.map((i) => i.productId),
        unorderedEquals([prodB, prodC]),
      );

      final outOnly = await repo.loadBranchProductStock(
        branchId: branchId,
        filter: StockListFilter.outOrNegative,
      );
      expect(outOnly.items.map((i) => i.productId), [prodC]);
    });

    test(
      'merges local & pulled movements with deduplication, enriches actor '
      'names, filters by date/type, and handles remote errors gracefully',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await seedFixture(db);

        var clockMs = baseTime;
        final inv = InventoryService(
          db,
          now: () => DateTime.fromMillisecondsSinceEpoch(clockMs, isUtc: true),
        );

        // 1. Opening balance (+10.000) at t0.
        final opening = await inv.commitOpeningBalance(
          branchId: branchId,
          deviceId: deviceId,
          createdBy: memberId,
          notes: 'جرد افتتاحي',
          lines: const [
            OpeningBalanceLineInput(
              productId: prodA,
              quantityMilli: 10000,
              unitCost: 3500,
            ),
          ],
        );

        // 2. Stock count (counted 12.000 -> diff +2.000) at t0 + 1 day.
        clockMs = baseTime + const Duration(days: 1).inMilliseconds;
        await inv.commitStockCount(
          branchId: branchId,
          deviceId: deviceId,
          createdBy: memberId,
          notes: 'جرد أسبوعي',
          lines: const [
            StockCountLineInput(productId: prodA, countedMilli: 12000),
          ],
        );

        // 3. Stock waste (-1.000) at t0 + 2 days.
        clockMs = baseTime + const Duration(days: 2).inMilliseconds;
        await inv.commitStockWaste(
          branchId: branchId,
          deviceId: deviceId,
          createdBy: memberId,
          reason: WasteReason.damaged,
          notes: 'كيس ممزق',
          lines: const [
            StockWasteLineInput(productId: prodA, quantityMilli: 1000),
          ],
        );

        // Remote server already has the OPENING movement (same canonical ID ->
        // must deduplicate with isLocalPending=false!) PLUS a pulled SALE
        // movement from another device at t0 + 3 days.
        final saleTime = baseTime + const Duration(days: 3).inMilliseconds;
        final remote = _FakeRemoteMovementsSource(
          entries: <StockMovementEntry>[
            StockMovementEntry(
              id: 'OPENING_${opening.id}_1',
              branchId: branchId,
              productId: prodA,
              quantityMilli: 10000,
              unitCostPiastres: 3500,
              sourceTypeCode: 'OPENING',
              sourceId: opening.id,
              lineNo: 1,
              deviceSeq: opening.deviceSeq,
              occurredAtMs: opening.deviceTimeMs,
              isLocalPending: false,
            ),
            StockMovementEntry(
              id: 'SALE_01J0000000SALE000000000001_1',
              branchId: branchId,
              productId: prodA,
              quantityMilli: -3000,
              unitCostPiastres: 3500,
              sourceTypeCode: 'SALE',
              sourceId: '01J0000000SALE000000000001',
              lineNo: 1,
              deviceSeq: 9,
              occurredAtMs: saleTime,
              isLocalPending: false,
              actorName: 'كاشير الفرع',
            ),
          ],
        );

        final repo = StockLedgerRepository(db, remoteSource: remote);
        final merged = await repo.loadProductMovements(
          companyId: companyId,
          branchId: branchId,
          productId: prodA,
          isOnline: true,
        );

        expect(merged.loadedRemote, isTrue);
        expect(merged.remoteErrorMessage, isNull);
        // 4 unique movements (OPENING deduplicated), newest first.
        expect(merged.movements, hasLength(4));
        expect(merged.movements.map((m) => m.sourceTypeCode).toList(), [
          'SALE',
          'WASTE',
          'COUNT',
          'OPENING',
        ]);

        // OPENING deduplicated with server flag & enriched with local metadata.
        final openingEntry = merged.movements.last;
        expect(openingEntry.isLocalPending, isFalse);
        expect(openingEntry.actorName, 'أحمد أمين المخزن');
        expect(openingEntry.referenceNote, 'جرد افتتاحي');

        // WASTE is still local pending and includes reason + notes.
        final wasteEntry = merged.movements[1];
        expect(wasteEntry.isLocalPending, isTrue);
        expect(wasteEntry.quantityMilli, -1000);
        expect(wasteEntry.referenceNote, contains('تالف'));

        // Filter by sourceType = COUNT.
        final countsOnly = await repo.loadProductMovements(
          companyId: companyId,
          branchId: branchId,
          productId: prodA,
          isOnline: true,
          filter: const StockMovementFilter(sourceTypeCode: 'COUNT'),
        );
        expect(countsOnly.movements, hasLength(1));
        expect(countsOnly.movements.single.quantityMilli, 2000);

        // Filter by date range [t0 + 1 day, t0 + 2 days] -> COUNT & WASTE only.
        final rangeOnly = await repo.loadProductMovements(
          companyId: companyId,
          branchId: branchId,
          productId: prodA,
          isOnline: true,
          filter: StockMovementFilter(
            fromMs: baseTime + const Duration(days: 1).inMilliseconds,
            toMs: baseTime + const Duration(days: 2).inMilliseconds,
          ),
        );
        expect(rangeOnly.movements.map((m) => m.sourceTypeCode).toList(), [
          'WASTE',
          'COUNT',
        ]);

        // Graceful fallback when remote fails.
        final failingRepo = StockLedgerRepository(
          db,
          remoteSource: _FakeRemoteMovementsSource(shouldThrow: true),
        );
        final fallback = await failingRepo.loadProductMovements(
          companyId: companyId,
          branchId: branchId,
          productId: prodA,
          isOnline: true,
        );
        expect(fallback.loadedRemote, isFalse);
        expect(fallback.remoteErrorMessage, isNotNull);
        expect(fallback.movements, hasLength(3));
      },
    );
  });
}
