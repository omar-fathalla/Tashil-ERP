import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/telemetry/telemetry_service.dart';
import 'package:tashil_erp/features/inventory/data/inventory_service.dart';
import 'package:tashil_erp/features/inventory/data/stock_ledger_repository.dart';
import 'package:tashil_erp/features/inventory/domain/inventory_models.dart';
import 'package:tashil_erp/features/inventory/domain/stock_ledger_models.dart';

typedef _CapturedRemoteQuery = ({
  String companyId,
  String branchId,
  String productId,
  String? sourceTypeCode,
  int? fromMs,
  int? toMs,
  Object? cursor,
  int limit,
});

class _FakeRemoteMovementsSource implements StockMovementsRemoteSource {
  new({this.entries = const <StockMovementEntry>[], this.throwError = false});

  final List<StockMovementEntry> entries;
  final bool throwError;
  final List<_CapturedRemoteQuery> calls = <_CapturedRemoteQuery>[];

  @override
  Future<RemoteMovementsPage> fetchProductMovements({
    required String companyId,
    required String branchId,
    required String productId,
    String? sourceTypeCode,
    int? fromMs,
    int? toMs,
    Object? cursor,
    int limit = 50,
  }) async {
    calls.add((
      companyId: companyId,
      branchId: branchId,
      productId: productId,
      sourceTypeCode: sourceTypeCode,
      fromMs: fromMs,
      toMs: toMs,
      cursor: cursor,
      limit: limit,
    ));
    if (throwError) {
      throw StateError('firestore unavailable');
    }

    // Mirror server-side Firestore query predicates (sourceType + occurredAt
    // range + descending order + cursor offset pagination).
    final matched = entries.where((e) {
      if (e.branchId != branchId || e.productId != productId) return false;
      if (sourceTypeCode != null &&
          sourceTypeCode.isNotEmpty &&
          e.sourceTypeCode != sourceTypeCode) {
        return false;
      }
      if (fromMs != null && e.occurredAtMs < fromMs) return false;
      if (toMs != null && e.occurredAtMs > toMs) return false;
      return true;
    }).toList()..sort((a, b) => b.occurredAtMs.compareTo(a.occurredAtMs));

    final startIndex = cursor is int ? cursor : 0;
    if (startIndex >= matched.length) {
      return const RemoteMovementsPage(entries: [], hasMore: false);
    }
    final endIndex = (startIndex + limit).clamp(0, matched.length);
    final page = matched.sublist(startIndex, endIndex);
    final hasMore = endIndex < matched.length;
    return RemoteMovementsPage(
      entries: page,
      hasMore: hasMore,
      nextCursor: hasMore ? endIndex : null,
    );
  }
}

class _RecordingTelemetry extends NoopTelemetryService {
  final List<({Object error, String? reason})> recordedErrors =
      <({Object error, String? reason})>[];

  @override
  Future<void> recordError(
    Object error,
    StackTrace? stackTrace, {
    String? reason,
    bool fatal = false,
  }) async {
    recordedErrors.add((error: error, reason: reason));
  }
}

void main() {
  const companyId = '01J0000000C0MPNY0000000001';
  const branchId = '01J0000000BRANCH0000000001';
  const deviceId = '01J0000000DEV1CE0000000001';
  const memberA = '01J0000000MEMBER0000000001';
  const memberB = '01J0000000MEMBER0000000002';
  const unknownMember = '01J0000000MEMBER0000000099';
  const prodA = '01J0000000PR0DVCTA00000001';
  const prodB = '01J0000000PR0DVCTB00000002';
  const prodC = '01J0000000PR0DVCTC00000003';
  const serviceProd = '01J0000000SERV1CE000000004';
  const unitId = '01J0000000VN1T000000000001';
  const baseMs = 1700000000000;

  late AppDatabase db;
  late InventoryService inventory;

  Future<void> seedCatalog() async {
    await db
        .into(db.units)
        .insert(
          UnitsCompanion.insert(
            id: unitId,
            name: 'كجم',
            revision: 1,
            createdAt: baseMs,
            updatedAt: baseMs,
          ),
        );
    await db
        .into(db.members)
        .insert(
          MembersCompanion.insert(
            id: memberA,
            displayName: 'أحمد مدير الفرع',
            roleId: 'owner',
            revision: 1,
            createdAt: baseMs,
            updatedAt: baseMs,
          ),
        );
    await db
        .into(db.members)
        .insert(
          MembersCompanion.insert(
            id: memberB,
            displayName: 'سارة كاشير',
            roleId: 'cashier',
            revision: 1,
            createdAt: baseMs,
            updatedAt: baseMs,
          ),
        );
    await db
        .into(db.products)
        .insert(
          ProductsCompanion.insert(
            id: prodA,
            name: 'أرز بسمتي',
            sku: const Value('RICE-01'),
            baseUnitId: unitId,
            sellingPrice: 6000,
            costPrice: const Value(3333),
            minStockMilli: const Value(5000),
            revision: 1,
            createdAt: baseMs,
            updatedAt: baseMs,
          ),
        );
    await db
        .into(db.products)
        .insert(
          ProductsCompanion.insert(
            id: prodB,
            name: 'سكر أبيض',
            sku: const Value('SUG-02'),
            baseUnitId: unitId,
            sellingPrice: 3500,
            costPrice: const Value(2500),
            minStockMilli: const Value(10000),
            revision: 1,
            createdAt: baseMs,
            updatedAt: baseMs,
          ),
        );
    await db
        .into(db.products)
        .insert(
          ProductsCompanion.insert(
            id: prodC,
            name: 'زيت ذرة',
            sku: const Value('OIL-03'),
            baseUnitId: unitId,
            sellingPrice: 9000,
            costPrice: const Value(7000),
            minStockMilli: const Value(2000),
            revision: 1,
            createdAt: baseMs,
            updatedAt: baseMs,
          ),
        );
    await db
        .into(db.products)
        .insert(
          ProductsCompanion.insert(
            id: serviceProd,
            name: 'خدمة توصيل',
            baseUnitId: unitId,
            sellingPrice: 2000,
            trackStock: const Value(false),
            revision: 1,
            createdAt: baseMs,
            updatedAt: baseMs,
          ),
        );
    await db
        .into(db.productBarcodes)
        .insert(
          ProductBarcodesCompanion.insert(
            barcode: '6220001112223',
            productId: prodB,
            revision: const Value(1),
            createdAt: baseMs,
            updatedAt: baseMs,
          ),
        );
  }

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    inventory = InventoryService(
      db,
      now: () => DateTime.fromMillisecondsSinceEpoch(baseMs, isUtc: true),
    );
    await seedCatalog();
  });

  tearDown(() async {
    await db.close();
  });

  group('StockLedgerRepository — branch balances & valuation (TAS2-16)', () {
    test('computes live balance from stock_snapshot + pending local movements '
        'and excludes non-tracked service products', () async {
      await db
          .into(db.stockSnapshot)
          .insert(
            StockSnapshotCompanion.insert(
              branchId: branchId,
              productId: prodA,
              quantityMilli: const Value(1000),
              appliedSeq: const Value(0),
              revision: const Value(1),
              updatedAt: baseMs,
            ),
          );
      await inventory.commitOpeningBalance(
        branchId: branchId,
        deviceId: deviceId,
        createdBy: memberA,
        lines: const [
          OpeningBalanceLineInput(
            productId: prodA,
            quantityMilli: 1500,
            unitCost: 3333,
          ),
        ],
      );

      final repo = StockLedgerRepository(db);
      final snap = await repo.loadBranchProductStock(branchId: branchId);

      expect(snap.totalTrackedProducts, 3);
      expect(snap.items.any((i) => i.productId == serviceProd), isFalse);
      final itemA = snap.items.firstWhere((i) => i.productId == prodA);
      expect(itemA.availableMilli, 2500);
      expect(itemA.unitName, 'كجم');
    });

    test('calculates exact integer cost valuation with half-away-from-zero '
        'roundMulDiv and aggregates totals', () async {
      await db
          .into(db.stockSnapshot)
          .insert(
            StockSnapshotCompanion.insert(
              branchId: branchId,
              productId: prodA,
              quantityMilli: const Value(2500),
              appliedSeq: const Value(1),
              revision: const Value(1),
              updatedAt: baseMs,
            ),
          );
      await db
          .into(db.stockSnapshot)
          .insert(
            StockSnapshotCompanion.insert(
              branchId: branchId,
              productId: prodB,
              quantityMilli: const Value(12000),
              appliedSeq: const Value(1),
              revision: const Value(1),
              updatedAt: baseMs,
            ),
          );

      final repo = StockLedgerRepository(db);
      final snap = await repo.loadBranchProductStock(branchId: branchId);

      final itemA = snap.items.firstWhere((i) => i.productId == prodA);
      final itemB = snap.items.firstWhere((i) => i.productId == prodB);
      // 3333 * 2500 / 1000 = 8332.5 -> 8333 (half away from zero)
      expect(itemA.costValuePiastres, 8333);
      // 2500 * 12000 / 1000 = 30000
      expect(itemB.costValuePiastres, 30000);
      expect(snap.totalCostValuePiastres, 38333);
    });

    test(
      'searches products by normalized Arabic name, SKU, and barcode',
      () async {
        final repo = StockLedgerRepository(db);

        // Normalized hamza ("ارز" matches "أرز بسمتي")
        final byArabic = await repo.loadBranchProductStock(
          branchId: branchId,
          query: 'ارز',
        );
        expect(byArabic.items.map((i) => i.productId), [prodA]);

        final bySku = await repo.loadBranchProductStock(
          branchId: branchId,
          query: 'oil-03',
        );
        expect(bySku.items.map((i) => i.productId), [prodC]);

        final byBarcode = await repo.loadBranchProductStock(
          branchId: branchId,
          query: '6220001112223',
        );
        expect(byBarcode.items.map((i) => i.productId), [prodB]);
      },
    );

    test(
      'filters by StockListFilter (all, low, outOrNegative) accurately',
      () async {
        await db
            .into(db.stockSnapshot)
            .insert(
              StockSnapshotCompanion.insert(
                branchId: branchId,
                productId: prodA,
                quantityMilli: const Value(2500), // <= min 5000 (low)
                appliedSeq: const Value(1),
                revision: const Value(1),
                updatedAt: baseMs,
              ),
            );
        await db
            .into(db.stockSnapshot)
            .insert(
              StockSnapshotCompanion.insert(
                branchId: branchId,
                productId: prodB,
                quantityMilli: const Value(12000), // > min 10000 (healthy)
                appliedSeq: const Value(1),
                revision: const Value(1),
                updatedAt: baseMs,
              ),
            );
        // prodC has 0 (outOrNegative AND low since min=2000).

        final repo = StockLedgerRepository(db);
        final allSnap = await repo.loadBranchProductStock(branchId: branchId);
        expect(allSnap.lowStockCount, 2);
        expect(allSnap.outOfStockCount, 1);

        final lowSnap = await repo.loadBranchProductStock(
          branchId: branchId,
          filter: StockListFilter.low,
        );
        expect(lowSnap.items.map((i) => i.productId).toSet(), {prodA, prodC});

        final outSnap = await repo.loadBranchProductStock(
          branchId: branchId,
          filter: StockListFilter.outOrNegative,
        );
        expect(outSnap.items.map((i) => i.productId), [prodC]);
      },
    );
  });

  group('StockLedgerRepository — movement ledger & filtering (TAS2-16)', () {
    test('deduplicates local and remote movements by '
        '{sourceType}_{sourceId}_{lineNo}', () async {
      final opening = await inventory.commitOpeningBalance(
        branchId: branchId,
        deviceId: deviceId,
        createdBy: memberA,
        lines: const [
          OpeningBalanceLineInput(
            productId: prodA,
            quantityMilli: 10000,
            unitCost: 3333,
          ),
        ],
      );

      final remote = _FakeRemoteMovementsSource(
        entries: [
          // Exact same movement projected on server -> must collapse to 1 row
          StockMovementEntry(
            id: 'OPENING_${opening.id}_1',
            branchId: branchId,
            productId: prodA,
            quantityMilli: 10000,
            unitCostPiastres: 3333,
            sourceTypeCode: 'OPENING',
            sourceId: opening.id,
            lineNo: 1,
            deviceSeq: opening.deviceSeq,
            occurredAtMs: baseMs,
            isLocalPending: false,
            createdBy: memberA,
          ),
          // Separate remote SALE from another device
          const StockMovementEntry(
            id: 'SALE_01J0000000SALE0000000001_1',
            branchId: branchId,
            productId: prodA,
            quantityMilli: -2000,
            unitCostPiastres: 3333,
            sourceTypeCode: 'SALE',
            sourceId: '01J0000000SALE0000000001',
            lineNo: 1,
            deviceSeq: 9,
            occurredAtMs: baseMs + 5000,
            isLocalPending: false,
            createdBy: memberB,
          ),
        ],
      );

      final repo = StockLedgerRepository(db, remoteSource: remote);
      final res = await repo.loadProductMovements(
        branchId: branchId,
        productId: prodA,
        isOnline: true,
        companyId: companyId,
      );

      expect(res.loadedRemote, isTrue);
      expect(res.remoteLoadFailed, isFalse);
      expect(res.movements, hasLength(2));
      expect(res.movements[0].sourceTypeCode, 'SALE');
      expect(res.movements[1].id, 'OPENING_${opening.id}_1');
      expect(res.movements[1].isLocalPending, isFalse);
    });

    test('resolves display name from local members by createdBy, returns null '
        'for unknown/legacy rows, and builds referenceLabel from sourceType + sourceId', () async {
      final remote = _FakeRemoteMovementsSource(
        entries: const [
          StockMovementEntry(
            id: 'SALE_01J0000000SALE0000001111_1',
            branchId: branchId,
            productId: prodA,
            quantityMilli: -1000,
            unitCostPiastres: 3333,
            sourceTypeCode: 'SALE',
            sourceId: '01J0000000SALE0000001111',
            lineNo: 1,
            deviceSeq: 3,
            occurredAtMs: baseMs + 3000,
            isLocalPending: false,
            createdBy: memberB,
          ),
          StockMovementEntry(
            id: 'SALE_01J0000000SALE0000002222_1',
            branchId: branchId,
            productId: prodA,
            quantityMilli: -500,
            unitCostPiastres: 3333,
            sourceTypeCode: 'SALE',
            sourceId: '01J0000000SALE0000002222',
            lineNo: 1,
            deviceSeq: 2,
            occurredAtMs: baseMs + 2000,
            isLocalPending: false,
            createdBy: unknownMember,
          ),
          StockMovementEntry(
            id: 'PURCHASE_01J0000000PURCH000003333_1',
            branchId: branchId,
            productId: prodA,
            quantityMilli: 5000,
            unitCostPiastres: 3200,
            sourceTypeCode: 'PURCHASE',
            sourceId: '01J0000000PURCH000003333',
            lineNo: 1,
            deviceSeq: 1,
            occurredAtMs: baseMs + 1000,
            isLocalPending: false,
            // Legacy row without createdBy (null)
          ),
        ],
      );

      final repo = StockLedgerRepository(db, remoteSource: remote);
      final res = await repo.loadProductMovements(
        branchId: branchId,
        productId: prodA,
        isOnline: true,
        companyId: companyId,
      );

      expect(res.movements, hasLength(3));
      // Known member resolved from local members table:
      expect(res.movements[0].actorDisplayName, 'سارة كاشير');
      expect(res.movements[0].referenceLabel, 'مبيعات #00001111');
      // Unknown member ID -> null (UI renders '—', never raw ULID):
      expect(res.movements[1].createdBy, unknownMember);
      expect(res.movements[1].actorDisplayName, isNull);
      expect(res.movements[1].referenceLabel, 'مبيعات #00002222');
      // Legacy null createdBy -> null (UI renders '—'):
      expect(res.movements[2].createdBy, isNull);
      expect(res.movements[2].actorDisplayName, isNull);
      expect(res.movements[2].referenceLabel, 'استلام بضاعة #00003333');
    });

    test('pushes date range (fromMs/toMs) and sourceTypeCode directly into '
        'remoteSource.fetchProductMovements before page limit', () async {
      final remote = _FakeRemoteMovementsSource(
        entries: [
          // Older movement inside the requested historical range
          const StockMovementEntry(
            id: 'PURCHASE_01J0000000OLD000000001_1',
            branchId: branchId,
            productId: prodA,
            quantityMilli: 4000,
            unitCostPiastres: 3000,
            sourceTypeCode: 'PURCHASE',
            sourceId: '01J0000000OLD000000001',
            lineNo: 1,
            deviceSeq: 1,
            occurredAtMs: baseMs - 100000,
            isLocalPending: false,
            createdBy: memberA,
          ),
          // Newer movements outside the requested range
          for (var i = 0; i < 5; i++)
            StockMovementEntry(
              id: 'SALE_01J0000000NEW00000000${i}_1',
              branchId: branchId,
              productId: prodA,
              quantityMilli: -1000,
              unitCostPiastres: 3333,
              sourceTypeCode: 'SALE',
              sourceId: '01J0000000NEW00000000$i',
              lineNo: 1,
              deviceSeq: 10 + i,
              occurredAtMs: baseMs + (i + 1) * 1000,
              isLocalPending: false,
              createdBy: memberB,
            ),
        ],
      );

      final repo = StockLedgerRepository(db, remoteSource: remote);
      final res = await repo.loadProductMovements(
        branchId: branchId,
        productId: prodA,
        isOnline: true,
        companyId: companyId,
        pageSize: 2, // Smaller than total newer rows!
        filter: const StockMovementFilter(
          sourceTypeCode: 'PURCHASE',
          fromMs: baseMs - 200000,
          toMs: baseMs - 50000,
        ),
      );

      expect(remote.calls, hasLength(1));
      expect(remote.calls.single.sourceTypeCode, 'PURCHASE');
      expect(remote.calls.single.fromMs, baseMs - 200000);
      expect(remote.calls.single.toMs, baseMs - 50000);
      expect(remote.calls.single.limit, 2);
      // Historical row was NOT clipped by the 5 newer rows!
      expect(res.movements, hasLength(1));
      expect(res.movements.single.sourceTypeCode, 'PURCHASE');
    });

    test('supports paginated remote loading via hasMoreRemote and '
        'nextRemoteCursor', () async {
      final remote = _FakeRemoteMovementsSource(
        entries: [
          for (var i = 1; i <= 5; i++)
            StockMovementEntry(
              id: 'SALE_01J0000000PAGE0000000${i}_1',
              branchId: branchId,
              productId: prodA,
              quantityMilli: -1000 * i,
              unitCostPiastres: 3333,
              sourceTypeCode: 'SALE',
              sourceId: '01J0000000PAGE0000000$i',
              lineNo: 1,
              deviceSeq: i,
              occurredAtMs: baseMs + i * 1000,
              isLocalPending: false,
              createdBy: memberB,
            ),
        ],
      );

      final repo = StockLedgerRepository(db, remoteSource: remote);
      final page1 = await repo.loadProductMovements(
        branchId: branchId,
        productId: prodA,
        isOnline: true,
        companyId: companyId,
        pageSize: 3,
      );
      expect(page1.movements, hasLength(3));
      expect(page1.hasMoreRemote, isTrue);
      expect(page1.nextRemoteCursor, isNotNull);

      final page2 = await repo.loadProductMovements(
        branchId: branchId,
        productId: prodA,
        isOnline: true,
        companyId: companyId,
        pageSize: 3,
        remoteCursor: page1.nextRemoteCursor,
      );
      expect(page2.movements, hasLength(2));
      expect(page2.hasMoreRemote, isFalse);
      expect(page2.nextRemoteCursor, isNull);
      expect(remote.calls, hasLength(2));
      expect(remote.calls[1].cursor, page1.nextRemoteCursor);
    });

    test('logs remote errors to telemetry, sets remoteLoadFailed without '
        'hard-coded UI text, and preserves local movements', () async {
      await inventory.commitOpeningBalance(
        branchId: branchId,
        deviceId: deviceId,
        createdBy: memberA,
        lines: const [
          OpeningBalanceLineInput(
            productId: prodA,
            quantityMilli: 10000,
            unitCost: 3333,
          ),
        ],
      );

      final telemetry = _RecordingTelemetry();
      var callbackCount = 0;
      final repo = StockLedgerRepository(
        db,
        remoteSource: _FakeRemoteMovementsSource(throwError: true),
        telemetry: telemetry,
        onRemoteError: (_, _) => callbackCount++,
      );

      final res = await repo.loadProductMovements(
        branchId: branchId,
        productId: prodA,
        isOnline: true,
        companyId: companyId,
      );

      expect(res.loadedRemote, isFalse);
      expect(res.remoteLoadFailed, isTrue);
      expect(res.movements, hasLength(1));
      expect(res.movements.single.actorDisplayName, 'أحمد مدير الفرع');
      expect(callbackCount, 1);
      expect(telemetry.recordedErrors, hasLength(1));
      expect(
        telemetry.recordedErrors.single.reason,
        'stock_movements_remote_fetch',
      );
    });
  });
}
