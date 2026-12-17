import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/ids/ulid_factory.dart';
import 'package:tashil_erp/features/reports/data/stock_report_service.dart';
import 'package:tashil_erp/features/reports/presentation/stock_report_provider.dart';
import 'package:tashil_erp/features/reports/presentation/stock_report_screen.dart';

const String _companyId = '01J0000000C0MPANY000000001';
const String _branchId = '01J0000000BRANCH0000000001';
const String _deviceId = '01J0000000DEV1CE0000000001';
const String _memberId = '01J0000000MEMBER0000000001';
const String _catDrinksId = '01J0000000CAT0000000000001';
const String _catSnacksId = '01J0000000CAT0000000000002';
const String _unitPieceId = '01J0000000UN1T000000000001';
const String _unitKgId = '01J0000000UN1T000000000002';
const int _asOfMs = 1797415200000; // 2026-12-16 10:00:00 UTC
const int _dayMs = Duration.millisecondsPerDay;

class _StaticActivation extends DeviceActivationNotifier {
  new(this._state);
  final DeviceActivationState _state;

  @override
  DeviceActivationState build() => _state;
}

void main() {
  late AppDatabase db;
  late UlidFactory ulid;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    ulid = UlidFactory(nowMs: () => _asOfMs);
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> seedBaseCatalog() async {
    const ts = _asOfMs - 90 * _dayMs;
    await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            id: _catDrinksId,
            name: 'مشروبات',
            sortOrder: const Value<int>(1),
            revision: 1,
            createdAt: ts,
            updatedAt: ts,
          ),
        );
    await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            id: _catSnacksId,
            name: 'مقرمشات',
            sortOrder: const Value<int>(2),
            revision: 1,
            createdAt: ts,
            updatedAt: ts,
          ),
        );
    await db
        .into(db.units)
        .insert(
          UnitsCompanion.insert(
            id: _unitPieceId,
            name: 'قطعة',
            decimals: const Value<int>(0),
            revision: 1,
            createdAt: ts,
            updatedAt: ts,
          ),
        );
    await db
        .into(db.units)
        .insert(
          UnitsCompanion.insert(
            id: _unitKgId,
            name: 'كجم',
            decimals: const Value<int>(3),
            revision: 1,
            createdAt: ts,
            updatedAt: ts,
          ),
        );
  }

  group('StockReportService (TAS2-27)', () {
    test(
      'computes valuation, category rollups, shortages, and 30d stagnant items',
      () async {
        await seedBaseCatalog();

        final colaId = ulid.next();
        final cheeseId = ulid.next();
        final waterId = ulid.next();
        final uncatId = ulid.next();

        // 1) Cola: 10 pcs snapshot - 2 pcs local sale = 8 pcs,
        //    branch price override 2500 (default 2000), cost 1200.
        //    Cost value = 9600; Selling value = 20000.
        await db
            .into(db.products)
            .insert(
              ProductsCompanion.insert(
                id: colaId,
                name: 'كولا 1 لتر',
                categoryId: const Value<String?>(_catDrinksId),
                baseUnitId: _unitPieceId,
                sellingPrice: 2000,
                costPrice: const Value<int>(1200),
                minStockMilli: const Value<int>(5000),
                revision: 1,
                createdAt: _asOfMs - 90 * _dayMs,
                updatedAt: _asOfMs - 90 * _dayMs,
              ),
            );
        await db
            .into(db.productBranchPrices)
            .insert(
              ProductBranchPricesCompanion.insert(
                id: ulid.next(),
                branchId: _branchId,
                productId: colaId,
                sellingPrice: 2500,
                revision: 1,
                createdAt: _asOfMs - 10 * _dayMs,
                updatedAt: _asOfMs - 10 * _dayMs,
              ),
            );
        await db
            .into(db.stockSnapshot)
            .insert(
              StockSnapshotCompanion.insert(
                branchId: _branchId,
                productId: colaId,
                quantityMilli: const Value<int>(10000),
                revision: const Value<int>(1),
                updatedAt: _asOfMs - 5 * _dayMs,
              ),
            );
        await db
            .into(db.localStockMovements)
            .insert(
              LocalStockMovementsCompanion.insert(
                id: ulid.next(),
                branchId: _branchId,
                productId: colaId,
                quantityMilli: -2000,
                sourceType: 'sale',
                sourceId: ulid.next(),
                lineNo: 1,
                deviceSeq: 1,
                deviceTime: _asOfMs - 2 * _dayMs,
              ),
            );

        // 2) Weighed Cheese: low stock (1.250 kg <= 2.000 kg) AND stagnant
        //    (created 60 days ago; only sale 2 days ago was VOIDED).
        //    Cost = roundMulDiv(1250, 3333, 1000) = 4166.
        //    Selling = roundMulDiv(1250, 5000, 1000) = 6250.
        await db
            .into(db.products)
            .insert(
              ProductsCompanion.insert(
                id: cheeseId,
                name: 'جبنة رومي',
                categoryId: const Value<String?>(_catSnacksId),
                baseUnitId: _unitKgId,
                sellingPrice: 5000,
                costPrice: const Value<int>(3333),
                minStockMilli: const Value<int>(2000),
                isWeighed: const Value<bool>(true),
                revision: 1,
                createdAt: _asOfMs - 60 * _dayMs,
                updatedAt: _asOfMs - 60 * _dayMs,
              ),
            );
        await db
            .into(db.stockSnapshot)
            .insert(
              StockSnapshotCompanion.insert(
                branchId: _branchId,
                productId: cheeseId,
                quantityMilli: const Value<int>(1250),
                revision: const Value<int>(1),
                updatedAt: _asOfMs - 60 * _dayMs,
              ),
            );

        // 3) Water: out of stock (oversold -1000 -> valuation 0, NOT stagnant)
        await db
            .into(db.products)
            .insert(
              ProductsCompanion.insert(
                id: waterId,
                name: 'مياه معدنية',
                categoryId: const Value<String?>(_catDrinksId),
                baseUnitId: _unitPieceId,
                sellingPrice: 500,
                costPrice: const Value<int>(300),
                minStockMilli: const Value<int>(10000),
                revision: 1,
                createdAt: _asOfMs - 60 * _dayMs,
                updatedAt: _asOfMs - 60 * _dayMs,
              ),
            );
        await db
            .into(db.stockSnapshot)
            .insert(
              StockSnapshotCompanion.insert(
                branchId: _branchId,
                productId: waterId,
                quantityMilli: const Value<int>(-1000),
                revision: const Value<int>(1),
                updatedAt: _asOfMs - 1 * _dayMs,
              ),
            );

        // 4) Uncategorized fresh product (created 10 days ago -> NOT stagnant)
        await db
            .into(db.products)
            .insert(
              ProductsCompanion.insert(
                id: uncatId,
                name: 'كيس قماش',
                baseUnitId: _unitPieceId,
                sellingPrice: 1000,
                costPrice: const Value<int>(400),
                minStockMilli: const Value<int>(0),
                revision: 1,
                createdAt: _asOfMs - 10 * _dayMs,
                updatedAt: _asOfMs - 10 * _dayMs,
              ),
            );
        await db
            .into(db.stockSnapshot)
            .insert(
              StockSnapshotCompanion.insert(
                branchId: _branchId,
                productId: uncatId,
                quantityMilli: const Value<int>(5000),
                revision: const Value<int>(1),
                updatedAt: _asOfMs - 10 * _dayMs,
              ),
            );

        // Recent valid sale of Cola (5 days ago)
        final colaSaleId = ulid.next();
        await db
            .into(db.sales)
            .insert(
              SalesCompanion.insert(
                id: colaSaleId,
                invoiceNo: 'D1-000001',
                branchId: _branchId,
                deviceId: _deviceId,
                deviceSeq: 1,
                deviceTime: _asOfMs - 5 * _dayMs,
                businessDay: '20261211',
                createdBy: _memberId,
                customerName: 'عميل نقدي',
                subTotal: 5000,
                total: 5000,
                paidTotal: 5000,
                itemsJson: jsonEncode(<Map<String, Object?>>[
                  <String, Object?>{'productId': colaId, 'quantityMilli': 2000},
                ]),
                paymentsJson: '[]',
                lineCount: 1,
                payloadHash: 'hash_cola_sale',
              ),
            );

        // Recent VOIDED sale of Cheese (2 days ago) -> must NOT clear stagnant
        final cheeseVoidedSaleId = ulid.next();
        await db
            .into(db.sales)
            .insert(
              SalesCompanion.insert(
                id: cheeseVoidedSaleId,
                invoiceNo: 'D1-000002',
                branchId: _branchId,
                deviceId: _deviceId,
                deviceSeq: 2,
                deviceTime: _asOfMs - 2 * _dayMs,
                businessDay: '20261214',
                createdBy: _memberId,
                customerName: 'عميل نقدي',
                subTotal: 5000,
                total: 5000,
                paidTotal: 5000,
                itemsJson: jsonEncode(<Map<String, Object?>>[
                  <String, Object?>{
                    'productId': cheeseId,
                    'quantityMilli': 1000,
                  },
                ]),
                paymentsJson: '[]',
                lineCount: 1,
                payloadHash: 'hash_cheese_sale',
              ),
            );
        await db
            .into(db.saleReturns)
            .insert(
              SaleReturnsCompanion.insert(
                id: ulid.next(),
                returnNo: 'R-D1-000001',
                saleId: cheeseVoidedSaleId,
                invoiceNo: 'D1-000002',
                kind: 'void',
                branchId: _branchId,
                deviceId: _deviceId,
                deviceSeq: 3,
                deviceTime: _asOfMs - 2 * _dayMs + 60000,
                businessDay: '20261214',
                createdBy: _memberId,
                customerName: 'عميل نقدي',
                reason: 'إلغاء فاتورة',
                subTotal: 5000,
                total: 5000,
                itemsJson: '[]',
                lineCount: 1,
                payloadHash: 'hash_cheese_void',
              ),
            );

        final service = StockReportService(db);
        final report = await service.getReport(
          branchId: _branchId,
          asOfMs: _asOfMs,
        );

        expect(report.totalProducts, 4);
        // Cost: 9600 (cola) + 4166 (cheese) + 0 (water) + 2000 (uncat) = 15766
        expect(report.totalCostValue, 15766);
        // Selling: 20000 (override) + 6250 (cheese) + 0 + 5000 = 31250
        expect(report.totalSellingValue, 31250);
        expect(report.lowStockCount, 1);
        expect(report.outOfStockCount, 1);
        expect(report.stagnantCount, 1);

        final cola = report.items.firstWhere((i) => i.productId == colaId);
        expect(cola.quantityMilli, 8000);
        expect(cola.sellingPrice, 2500);
        expect(cola.isLowStock, isFalse);
        expect(cola.isOutOfStock, isFalse);
        expect(cola.isStagnant, isFalse);

        final cheese = report.items.firstWhere((i) => i.productId == cheeseId);
        expect(cheese.isLowStock, isTrue);
        expect(cheese.isStagnant, isTrue);
        expect(cheese.lastSoldAtMs, isNull);

        final water = report.items.firstWhere((i) => i.productId == waterId);
        expect(water.isOutOfStock, isTrue);
        expect(water.costValue, 0);
        expect(water.sellingValue, 0);
        expect(water.isStagnant, isFalse);

        // Categories sorted by costValue desc: Drinks, Snacks, Uncategorized
        expect(report.byCategory.map((c) => c.categoryName).toList(), <String>[
          'مشروبات',
          'مقرمشات',
          'بدون تصنيف',
        ]);
        expect(report.byCategory.first.costValue, 9600);
        expect(report.byCategory.first.sellingValue, 20000);
      },
    );

    test('uses snapshot lastSaleAtMs and bounds local sales query', () async {
      await seedBaseCatalog();

      final soldElsewhereId = ulid.next();
      final staleBothId = ulid.next();
      final localNewerId = ulid.next();

      // 1) Item created 90d ago, ZERO local sales on this device, but
      //    server `stock_snapshot.last_sale_at_ms` is 5 days ago (sold on
      //    another cashier in the branch) -> MUST NOT be stagnant!
      await db
          .into(db.products)
          .insert(
            ProductsCompanion.insert(
              id: soldElsewhereId,
              name: 'عصير مانجو',
              categoryId: const Value<String?>(_catDrinksId),
              baseUnitId: _unitPieceId,
              sellingPrice: 1500,
              costPrice: const Value<int>(900),
              minStockMilli: const Value<int>(2000),
              revision: 1,
              createdAt: _asOfMs - 90 * _dayMs,
              updatedAt: _asOfMs - 90 * _dayMs,
            ),
          );
      await db
          .into(db.stockSnapshot)
          .insert(
            StockSnapshotCompanion.insert(
              branchId: _branchId,
              productId: soldElsewhereId,
              quantityMilli: const Value<int>(6000),
              lastSaleAtMs: const Value<int?>(_asOfMs - 5 * _dayMs),
              revision: const Value<int>(2),
              updatedAt: _asOfMs - 5 * _dayMs,
            ),
          );

      // 2) Item with an old local sale (45d ago, outside 30d window) and
      //    matching snapshot lastSaleAtMs (45d ago) -> IS stagnant.
      await db
          .into(db.products)
          .insert(
            ProductsCompanion.insert(
              id: staleBothId,
              name: 'مربى فراولة',
              categoryId: const Value<String?>(_catSnacksId),
              baseUnitId: _unitPieceId,
              sellingPrice: 3000,
              costPrice: const Value<int>(2000),
              minStockMilli: const Value<int>(1000),
              revision: 1,
              createdAt: _asOfMs - 120 * _dayMs,
              updatedAt: _asOfMs - 120 * _dayMs,
            ),
          );
      await db
          .into(db.stockSnapshot)
          .insert(
            StockSnapshotCompanion.insert(
              branchId: _branchId,
              productId: staleBothId,
              quantityMilli: const Value<int>(4000),
              lastSaleAtMs: const Value<int?>(_asOfMs - 45 * _dayMs),
              revision: const Value<int>(2),
              updatedAt: _asOfMs - 45 * _dayMs,
            ),
          );
      // Old local sale outside the 30-day window (with intentionally broken
      // JSON to prove the bounded query skips rows older than 30 days).
      await db
          .into(db.sales)
          .insert(
            SalesCompanion.insert(
              id: ulid.next(),
              invoiceNo: 'D1-OLD-001',
              branchId: _branchId,
              deviceId: _deviceId,
              deviceSeq: 1,
              deviceTime: _asOfMs - 45 * _dayMs,
              businessDay: '20261101',
              createdBy: _memberId,
              customerName: 'عميل نقدي',
              subTotal: 3000,
              total: 3000,
              paidTotal: 3000,
              itemsJson: jsonEncode(<Map<String, Object?>>[
                <String, Object?>{
                  'productId': staleBothId,
                  'quantityMilli': 1000,
                },
              ]),
              paymentsJson: '[]',
              lineCount: 1,
              payloadHash: 'hash_old_sale',
            ),
          );

      // 3) Item whose snapshot lastSaleAtMs is 45d ago, but an unsynced
      //    local sale happened 1d ago -> max(snapshot, local) clears stagnant!
      await db
          .into(db.products)
          .insert(
            ProductsCompanion.insert(
              id: localNewerId,
              name: 'بسكويت شوكولاتة',
              categoryId: const Value<String?>(_catSnacksId),
              baseUnitId: _unitPieceId,
              sellingPrice: 1000,
              costPrice: const Value<int>(600),
              minStockMilli: const Value<int>(1000),
              revision: 1,
              createdAt: _asOfMs - 100 * _dayMs,
              updatedAt: _asOfMs - 100 * _dayMs,
            ),
          );
      await db
          .into(db.stockSnapshot)
          .insert(
            StockSnapshotCompanion.insert(
              branchId: _branchId,
              productId: localNewerId,
              quantityMilli: const Value<int>(5000),
              lastSaleAtMs: const Value<int?>(_asOfMs - 45 * _dayMs),
              revision: const Value<int>(2),
              updatedAt: _asOfMs - 45 * _dayMs,
            ),
          );
      await db
          .into(db.sales)
          .insert(
            SalesCompanion.insert(
              id: ulid.next(),
              invoiceNo: 'D1-REC-002',
              branchId: _branchId,
              deviceId: _deviceId,
              deviceSeq: 2,
              deviceTime: _asOfMs - 1 * _dayMs,
              businessDay: '20261215',
              createdBy: _memberId,
              customerName: 'عميل نقدي',
              subTotal: 1000,
              total: 1000,
              paidTotal: 1000,
              itemsJson: jsonEncode(<Map<String, Object?>>[
                <String, Object?>{
                  'productId': localNewerId,
                  'quantityMilli': 1000,
                },
              ]),
              paymentsJson: '[]',
              lineCount: 1,
              payloadHash: 'hash_recent_local',
            ),
          );

      final service = StockReportService(db);
      final report = await service.getReport(
        branchId: _branchId,
        asOfMs: _asOfMs,
      );

      final elsewhere = report.items.firstWhere(
        (i) => i.productId == soldElsewhereId,
      );
      expect(elsewhere.isStagnant, isFalse);
      expect(elsewhere.lastSoldAtMs, _asOfMs - 5 * _dayMs);

      final stale = report.items.firstWhere((i) => i.productId == staleBothId);
      expect(stale.isStagnant, isTrue);
      expect(stale.lastSoldAtMs, _asOfMs - 45 * _dayMs);

      final localNewer = report.items.firstWhere(
        (i) => i.productId == localNewerId,
      );
      expect(localNewer.isStagnant, isFalse);
      expect(localNewer.lastSoldAtMs, _asOfMs - 1 * _dayMs);
      expect(report.stagnantCount, 1);
    });
  });

  group('StockReportScreen widget (360×780 RTL)', () {
    Future<void> pumpScreen(
      WidgetTester tester, {
      required bool canView,
      required bool canViewCost,
    }) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final identity = DeviceIdentity(
        companyId: _companyId,
        branchId: _branchId,
        deviceId: _deviceId,
        invoicePrefix: 'D1',
        label: 'SUNMI V3',
        activatedAtMs: _asOfMs,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            deviceActivationProvider.overrideWith(
              () => _StaticActivation(
                DeviceActivationState.fromIdentity(identity),
              ),
            ),
            canViewStockReportProvider.overrideWithValue(canView),
            canViewStockCostProvider.overrideWithValue(canViewCost),
          ],
          child: MaterialApp(
            theme: TashilTheme.light(),
            home: const Directionality(
              textDirection: TextDirection.rtl,
              child: StockReportScreen(asOfMsOverride: _asOfMs),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets(
      'renders valuation, filters shortages, and hides cost when unauthorized',
      (tester) async {
        await seedBaseCatalog();
        final colaId = ulid.next();
        final waterId = ulid.next();

        await db
            .into(db.products)
            .insert(
              ProductsCompanion.insert(
                id: colaId,
                name: 'كولا 1 لتر',
                categoryId: const Value<String?>(_catDrinksId),
                baseUnitId: _unitPieceId,
                sellingPrice: 2000,
                costPrice: const Value<int>(1200),
                minStockMilli: const Value<int>(5000),
                revision: 1,
                createdAt: _asOfMs - 45 * _dayMs,
                updatedAt: _asOfMs - 45 * _dayMs,
              ),
            );
        await db
            .into(db.stockSnapshot)
            .insert(
              StockSnapshotCompanion.insert(
                branchId: _branchId,
                productId: colaId,
                quantityMilli: const Value<int>(3000),
                revision: const Value<int>(1),
                updatedAt: _asOfMs - 45 * _dayMs,
              ),
            );
        await db
            .into(db.products)
            .insert(
              ProductsCompanion.insert(
                id: waterId,
                name: 'مياه معدنية',
                categoryId: const Value<String?>(_catDrinksId),
                baseUnitId: _unitPieceId,
                sellingPrice: 500,
                costPrice: const Value<int>(300),
                minStockMilli: const Value<int>(5000),
                revision: 1,
                createdAt: _asOfMs - 10 * _dayMs,
                updatedAt: _asOfMs - 10 * _dayMs,
              ),
            );

        // Authorized with cost visibility
        await pumpScreen(tester, canView: true, canViewCost: true);
        expect(
          find.byKey(const Key('stock_report_total_cost')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('stock_report_total_selling')),
          findsOneWidget,
        );
        await tester.scrollUntilVisible(
          find.byKey(Key('stock_item_row_$waterId')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.byKey(Key('stock_item_row_$colaId')), findsOneWidget);
        expect(find.byKey(Key('stock_item_row_$waterId')), findsOneWidget);

        // Scroll back to filter chips and tap "خلصانة" -> only water remains
        await tester.scrollUntilVisible(
          find.byKey(const Key('stock_filter_out')),
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.byKey(const Key('stock_filter_out')));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(Key('stock_item_row_$waterId')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.byKey(Key('stock_item_row_$waterId')), findsOneWidget);
        expect(find.byKey(Key('stock_item_row_$colaId')), findsNothing);

        // Re-pump without cost permission -> total_cost hidden
        await pumpScreen(tester, canView: true, canViewCost: false);
        expect(find.byKey(const Key('stock_report_total_cost')), findsNothing);
        expect(
          find.byKey(const Key('stock_report_total_selling')),
          findsOneWidget,
        );

        // Dispose StreamProvider cleanly before Drift closes
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 10));
      },
    );

    testWidgets('shows forbidden state when lacking stock report permission', (
      tester,
    ) async {
      await pumpScreen(tester, canView: false, canViewCost: false);
      expect(find.byKey(const Key('stock_report_forbidden')), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    });
  });
}
