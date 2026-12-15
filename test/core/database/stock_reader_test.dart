import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/providers.dart';

const String _branchA = '01J0000000BRANCH0000000001';
const String _branchB = '01J0000000BRANCH0000000002';
const String _unitId = '01J000000000000000000000U1';
const String _prodA = '01J0000000PR0DCT0000000001';
const String _prodB = '01J0000000PR0DCT0000000002';
const int _nowMs = 1700000000000;

void main() {
  group('StockReader (core-schema §5.4, TAS2-108)', () {
    late AppDatabase db;
    late StockReader reader;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      reader = StockReader(db);
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'computes available = snapshot + SUM(local WHERE device_seq > '
      'applied_seq) across synced, unsynced, negative, and multi-branch rows',
      () async {
        // Unknown product with neither snapshot nor local movements -> 0.
        expect(
          await reader.available(branchId: _branchA, productId: _prodA),
          0,
        );

        // Snapshot at applied_seq = 5 with 20.000 units (20000 milli).
        await db
            .into(db.stockSnapshot)
            .insert(
              StockSnapshotCompanion.insert(
                branchId: _branchA,
                productId: _prodA,
                quantityMilli: const Value(20000),
                appliedSeq: const Value(5),
                revision: const Value(3),
                updatedAt: _nowMs,
              ),
            );

        // Movement at seq 4 (<= applied_seq 5) -> already folded, MUST ignore!
        await db
            .into(db.localStockMovements)
            .insert(
              LocalStockMovementsCompanion.insert(
                id: '01J0000000000000000000MV04',
                branchId: _branchA,
                productId: _prodA,
                quantityMilli: -7000,
                sourceType: 'SALE',
                sourceId: '01J0000000000000000000SL04',
                lineNo: 1,
                deviceSeq: 4,
                deviceTime: _nowMs,
              ),
            );

        // Movement at exact boundary seq 5 (== applied_seq 5) -> MUST ignore!
        await db
            .into(db.localStockMovements)
            .insert(
              LocalStockMovementsCompanion.insert(
                id: '01J0000000000000000000MV05',
                branchId: _branchA,
                productId: _prodA,
                quantityMilli: -3000,
                sourceType: 'SALE',
                sourceId: '01J0000000000000000000SL05',
                lineNo: 1,
                deviceSeq: 5,
                deviceTime: _nowMs,
              ),
            );

        // Unsynced movements at seq 6 (-2.500) and seq 7 (+5.000) -> INCLUDED!
        await db
            .into(db.localStockMovements)
            .insert(
              LocalStockMovementsCompanion.insert(
                id: '01J0000000000000000000MV06',
                branchId: _branchA,
                productId: _prodA,
                quantityMilli: -2500,
                sourceType: 'SALE',
                sourceId: '01J0000000000000000000SL06',
                lineNo: 1,
                deviceSeq: 6,
                deviceTime: _nowMs,
              ),
            );
        await db
            .into(db.localStockMovements)
            .insert(
              LocalStockMovementsCompanion.insert(
                id: '01J0000000000000000000MV07',
                branchId: _branchA,
                productId: _prodA,
                quantityMilli: 5000,
                sourceType: 'PURCHASE',
                sourceId: '01J0000000000000000000PU07',
                lineNo: 1,
                deviceSeq: 7,
                deviceTime: _nowMs,
              ),
            );

        // Another branch's movement at seq 8 -> MUST NOT leak into _branchA!
        await db
            .into(db.localStockMovements)
            .insert(
              LocalStockMovementsCompanion.insert(
                id: '01J0000000000000000000MV08',
                branchId: _branchB,
                productId: _prodA,
                quantityMilli: -9000,
                sourceType: 'SALE',
                sourceId: '01J0000000000000000000SL08',
                lineNo: 1,
                deviceSeq: 8,
                deviceTime: _nowMs,
              ),
            );

        // 20000 - 2500 + 5000 = 22500 on _branchA; -9000 on _branchB.
        expect(
          await reader.available(branchId: _branchA, productId: _prodA),
          22500,
        );
        expect(
          await reader.available(branchId: _branchB, productId: _prodA),
          -9000,
        );

        // Batch read returns exact values for present + absent products.
        final batch = await reader.availableMany(
          branchId: _branchA,
          productIds: const [_prodA, _prodB],
        );
        expect(batch, <String, int>{_prodA: 22500, _prodB: 0});
        expect(
          await reader.availableMany(branchId: _branchA, productIds: const []),
          isEmpty,
        );

        // Pull advances snapshot applied_seq to 7 with folded quantity 22500 ->
        // local movements 6 & 7 are now ignored and available stays 22500 (no
        // double counting!).
        await db
            .into(db.stockSnapshot)
            .insertOnConflictUpdate(
              StockSnapshotCompanion.insert(
                branchId: _branchA,
                productId: _prodA,
                quantityMilli: const Value(22500),
                appliedSeq: const Value(7),
                revision: const Value(4),
                updatedAt: _nowMs + 1000,
              ),
            );
        expect(
          await reader.available(branchId: _branchA, productId: _prodA),
          22500,
        );
      },
    );

    test('watchAvailable, watchBranchStock, and lowStockProvider react live '
        'to offline local_stock_movements', () async {
      await db
          .into(db.units)
          .insert(
            UnitsCompanion.insert(
              id: _unitId,
              name: 'قطعة',
              revision: 1,
              createdAt: _nowMs,
              updatedAt: _nowMs,
            ),
          );
      await db
          .into(db.products)
          .insert(
            ProductsCompanion.insert(
              id: _prodA,
              name: 'عصير مانجو',
              baseUnitId: _unitId,
              sellingPrice: 1500,
              minStockMilli: const Value(5000),
              revision: 1,
              createdAt: _nowMs,
              updatedAt: _nowMs,
            ),
          );
      await db
          .into(db.stockSnapshot)
          .insert(
            StockSnapshotCompanion.insert(
              branchId: _branchA,
              productId: _prodA,
              quantityMilli: const Value(8000),
              appliedSeq: const Value(1),
              revision: const Value(1),
              updatedAt: _nowMs,
            ),
          );

      expect(
        await reader
            .watchAvailable(branchId: _branchA, productId: _prodA)
            .first,
        8000,
      );
      expect(
        await reader.watchBranchStock(branchId: _branchA).first,
        <String, int>{_prodA: 8000},
      );

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          initialDeviceIdentityProvider.overrideWithValue(
            DeviceIdentity(
              companyId: '01J0000000C0MPANYA00000001',
              deviceId: '01J0000000DEV1CE0000000001',
              branchId: _branchA,
              invoicePrefix: 'D1',
              label: 'كاشير 1',
              activatedAtMs: _nowMs,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      // Initially 8000 > minStockMilli 5000 -> NOT low stock.
      final sub = container.listen(lowStockProvider, (_, _) {});
      addTearDown(sub.close);
      expect(await container.read(lowStockProvider.future), isEmpty);

      // Offline sale removes 4000 milli (seq 2 > applied_seq 1) -> 4000.
      await db
          .into(db.localStockMovements)
          .insert(
            LocalStockMovementsCompanion.insert(
              id: '01J0000000000000000000MV10',
              branchId: _branchA,
              productId: _prodA,
              quantityMilli: -4000,
              sourceType: 'SALE',
              sourceId: '01J0000000000000000000SL10',
              lineNo: 1,
              deviceSeq: 2,
              deviceTime: _nowMs,
            ),
          );

      // Wait for reactive stream emission reflecting the offline sale.
      final updated = await reader
          .watchAvailable(branchId: _branchA, productId: _prodA)
          .firstWhere((v) => v == 4000);
      expect(updated, 4000);

      final lowItems = await container.read(lowStockProvider.future);
      expect(lowItems, hasLength(1));
      expect(lowItems.single.availableMilli, 4000);
    });
  });
}
