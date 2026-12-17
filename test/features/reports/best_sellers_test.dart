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
import 'package:tashil_erp/features/reports/data/best_sellers_report_service.dart';
import 'package:tashil_erp/features/reports/domain/best_sellers_models.dart';
import 'package:tashil_erp/features/reports/presentation/best_sellers_provider.dart';
import 'package:tashil_erp/features/reports/presentation/best_sellers_screen.dart';

const String _companyId = '01J0000000C0MPANY000000001';
const String _branchId = '01J0000000BRANCH0000000001';
const String _deviceId = '01J0000000DEV1CE0000000001';
const String _memberId = '01J0000000MEMBER0000000001';
const String _catDrinks = '01J0000000CAT0000000000001';
const String _catSnacks = '01J0000000CAT0000000000002';
const String _unitPc = '01J0000000UN1T000000000001';
final DateTime _asOfUtc = DateTime.utc(2026, 12, 16, 10);
final int _asOfMs = _asOfUtc.millisecondsSinceEpoch;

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

  Future<void> seedCatalog() async {
    await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            id: _catDrinks,
            name: 'مشروبات',
            sortOrder: const Value<int>(1),
            revision: 1,
            createdAt: _asOfMs,
            updatedAt: _asOfMs,
          ),
        );
    await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            id: _catSnacks,
            name: 'مقرمشات',
            sortOrder: const Value<int>(2),
            revision: 1,
            createdAt: _asOfMs,
            updatedAt: _asOfMs,
          ),
        );
    await db
        .into(db.units)
        .insert(
          UnitsCompanion.insert(
            id: _unitPc,
            name: 'قطعة',
            decimals: const Value<int>(0),
            revision: 1,
            createdAt: _asOfMs,
            updatedAt: _asOfMs,
          ),
        );
  }

  group('BestSellersReportService (TAS2-28)', () {
    test('allocates invoice-discount delta identically to Cloud Functions', () {
      expect(allocateIntegerDelta(-100, <int>[3000, 1000]), <int>[-75, -25]);
      final shares = allocateIntegerDelta(-10, <int>[3000, 3000, 3000]);
      expect(shares.reduce((a, b) => a + b), -10);
      expect(shares, <int>[-4, -3, -3]);
    });

    test(
      'does not skew valid product totals when a line lacks productId',
      () async {
        await seedCatalog();
        final prodA = ulid.next();
        await db
            .into(db.products)
            .insert(
              ProductsCompanion.insert(
                id: prodA,
                name: 'كولا 1 لتر',
                categoryId: const Value<String?>(_catDrinks),
                baseUnitId: _unitPc,
                sellingPrice: 2000,
                costPrice: const Value<int>(1000),
                revision: 1,
                createdAt: _asOfMs,
                updatedAt: _asOfMs,
              ),
            );
        await db
            .into(db.sales)
            .insert(
              SalesCompanion.insert(
                id: ulid.next(),
                invoiceNo: 'D1-SKIP-001',
                branchId: _branchId,
                deviceId: _deviceId,
                deviceSeq: 1,
                deviceTime: _asOfMs,
                businessDay: '20261216',
                createdBy: _memberId,
                customerName: 'عميل نقدي',
                subTotal: 3000,
                tax: const Value<int>(300),
                total: 3000,
                paidTotal: 3000,
                itemsJson: jsonEncode(<Map<String, Object?>>[
                  <String, Object?>{
                    'productId': prodA,
                    'productName': 'كولا 1 لتر',
                    'baseQuantityMilli': 1000,
                    'unitCost': 1000,
                    'lineTotal': 2000,
                    'lineTax': 200,
                  },
                  <String, Object?>{
                    'productId': '',
                    'productName': 'خدمة توصيل',
                    'baseQuantityMilli': 1000,
                    'unitCost': 0,
                    'lineTotal': 1000,
                    'lineTax': 100,
                  },
                ]),
                paymentsJson: '[]',
                lineCount: 2,
                payloadHash: 'hash_skip_line',
              ),
            );

        final service = BestSellersReportService(db);
        final report = await service.getReport(
          branchId: _branchId,
          fromBusinessDay: '20261216',
          toBusinessDay: '20261216',
        );

        expect(report.items, hasLength(1));
        expect(report.items.single.netSalesTotal, 2000);
        expect(report.items.single.taxTotal, 200);
        expect(report.items.single.netRevenueExVat, 1800);
        expect(report.items.single.grossProfit, 800);
      },
    );

    test('ranks top 20 by qty/revenue/profit, filters category, nets returns', () async {
      await seedCatalog();

      // Seed 22 products to verify top-20 cap.
      final productIds = <String>[];
      for (var i = 0; i < 22; i++) {
        final pid = ulid.next();
        productIds.add(pid);
        await db
            .into(db.products)
            .insert(
              ProductsCompanion.insert(
                id: pid,
                name: 'صنف $i',
                categoryId: Value<String?>(i < 11 ? _catDrinks : _catSnacks),
                baseUnitId: _unitPc,
                sellingPrice: 1000,
                costPrice: const Value<int>(600),
                revision: 1,
                createdAt: _asOfMs,
                updatedAt: _asOfMs,
              ),
            );
      }

      // Product 0 (Drinks): highest quantity (10 sold - 2 returned = 8),
      //   unitPrice 500 -> netSales 4000, tax 0, cost 8*400=3200 -> profit 800
      // Product 1 (Drinks): highest revenue (2 sold @ 5000 = 10000),
      //   cost 2*4500=9000 -> profit 1000
      // Product 11 (Snacks): highest profit (3 sold @ 3000 = 9000),
      //   cost 3*1000=3000 -> profit 6000
      // Remaining 19 products: 1 sold @ 1000, cost 900 -> profit 100
      final saleItems = <Map<String, Object?>>[
        <String, Object?>{
          'productId': productIds[0],
          'productName': 'صنف 0',
          'baseQuantityMilli': 10000,
          'unitCost': 400,
          'lineTax': 0,
          'lineTotal': 5000,
        },
        <String, Object?>{
          'productId': productIds[1],
          'productName': 'صنف 1',
          'baseQuantityMilli': 2000,
          'unitCost': 4500,
          'lineTax': 0,
          'lineTotal': 10000,
        },
        <String, Object?>{
          'productId': productIds[11],
          'productName': 'صنف 11',
          'baseQuantityMilli': 3000,
          'unitCost': 1000,
          'lineTax': 0,
          'lineTotal': 9000,
        },
        for (var i = 2; i < 22; i++)
          if (i != 11)
            <String, Object?>{
              'productId': productIds[i],
              'productName': 'صنف $i',
              'baseQuantityMilli': 1000,
              'unitCost': 900,
              'lineTax': 0,
              'lineTotal': 1000,
            },
      ];
      final saleTotal = saleItems.fold<int>(
        0,
        (sum, e) => sum + (e['lineTotal']! as int),
      );
      final saleId = ulid.next();
      await db
          .into(db.sales)
          .insert(
            SalesCompanion.insert(
              id: saleId,
              invoiceNo: 'D1-000001',
              branchId: _branchId,
              deviceId: _deviceId,
              deviceSeq: 1,
              deviceTime: _asOfMs,
              businessDay: '20261216',
              createdBy: _memberId,
              customerName: 'عميل نقدي',
              subTotal: saleTotal,
              total: saleTotal,
              paidTotal: saleTotal,
              itemsJson: jsonEncode(saleItems),
              paymentsJson: '[]',
              lineCount: saleItems.length,
              payloadHash: 'hash_sale_top22',
            ),
          );

      // Return 2 units of Product 0 (1000 piastres, cost 800)
      await db
          .into(db.saleReturns)
          .insert(
            SaleReturnsCompanion.insert(
              id: ulid.next(),
              returnNo: 'R-D1-000001',
              saleId: saleId,
              invoiceNo: 'D1-000001',
              kind: 'return',
              branchId: _branchId,
              deviceId: _deviceId,
              deviceSeq: 2,
              deviceTime: _asOfMs + 60000,
              businessDay: '20261216',
              createdBy: _memberId,
              customerName: 'عميل نقدي',
              reason: 'مرتجع',
              subTotal: 1000,
              total: 1000,
              itemsJson: jsonEncode(<Map<String, Object?>>[
                <String, Object?>{
                  'productId': productIds[0],
                  'productName': 'صنف 0',
                  'baseQuantityMilli': 2000,
                  'unitCost': 400,
                  'lineTax': 0,
                  'lineTotal': 1000,
                },
              ]),
              lineCount: 1,
              payloadHash: 'hash_ret_top22',
            ),
          );

      final service = BestSellersReportService(db);
      final report = await service.getReport(
        branchId: _branchId,
        fromBusinessDay: '20261201',
        toBusinessDay: '20261216',
      );

      expect(report.items.length, 22);
      expect(report.totalNetSales, saleTotal - 1000);

      // Top 20 cap enforced
      final byQty = report.topItems();
      expect(byQty.length, 20);
      expect(byQty.first.productId, productIds[0]);
      expect(byQty.first.netQuantityMilli, 8000);

      // Sort by revenue -> Product 1 wins (10000)
      final byRev = report.topItems(sortBy: BestSellersSortBy.revenue);
      expect(byRev.first.productId, productIds[1]);
      expect(byRev.first.netSalesTotal, 10000);

      // Sort by profit -> Product 11 wins (6000)
      final byProfit = report.topItems(sortBy: BestSellersSortBy.profit);
      expect(byProfit.first.productId, productIds[11]);
      expect(byProfit.first.grossProfit, 6000);

      // Category filter -> Snacks only (11 items, top is Product 11)
      final snacks = report.topItems(
        sortBy: BestSellersSortBy.revenue,
        categoryId: _catSnacks,
      );
      expect(snacks.length, 11);
      expect(snacks.first.productId, productIds[11]);

      // Category profit rollups present for both categories
      expect(report.byCategory.length, 2);
    });
  });

  group('BestSellersScreen widget (360×780 RTL)', () {
    Future<void> pumpScreen(
      WidgetTester tester, {
      required bool canView,
      required bool canViewProfit,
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
            canViewBestSellersProvider.overrideWithValue(canView),
            canViewBestSellersProfitProvider.overrideWithValue(canViewProfit),
          ],
          child: MaterialApp(
            theme: TashilTheme.light(),
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: BestSellersScreen(asOfDateOverride: _asOfUtc),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('renders top items, filters category, and gates profit', (
      tester,
    ) async {
      await seedCatalog();
      final p1 = ulid.next();
      final p2 = ulid.next();
      await db
          .into(db.products)
          .insert(
            ProductsCompanion.insert(
              id: p1,
              name: 'كولا 1 لتر',
              categoryId: const Value<String?>(_catDrinks),
              baseUnitId: _unitPc,
              sellingPrice: 2000,
              costPrice: const Value<int>(1200),
              revision: 1,
              createdAt: _asOfMs,
              updatedAt: _asOfMs,
            ),
          );
      await db
          .into(db.products)
          .insert(
            ProductsCompanion.insert(
              id: p2,
              name: 'شيبسي عائلي',
              categoryId: const Value<String?>(_catSnacks),
              baseUnitId: _unitPc,
              sellingPrice: 1500,
              costPrice: const Value<int>(500),
              revision: 1,
              createdAt: _asOfMs,
              updatedAt: _asOfMs,
            ),
          );
      await db
          .into(db.sales)
          .insert(
            SalesCompanion.insert(
              id: ulid.next(),
              invoiceNo: 'D1-000010',
              branchId: _branchId,
              deviceId: _deviceId,
              deviceSeq: 1,
              deviceTime: _asOfMs,
              businessDay: '20261216',
              createdBy: _memberId,
              customerName: 'عميل نقدي',
              subTotal: 7500,
              total: 7500,
              paidTotal: 7500,
              itemsJson: jsonEncode(<Map<String, Object?>>[
                <String, Object?>{
                  'productId': p1,
                  'productName': 'كولا 1 لتر',
                  'baseQuantityMilli': 3000,
                  'unitCost': 1200,
                  'lineTax': 0,
                  'lineTotal': 6000,
                },
                <String, Object?>{
                  'productId': p2,
                  'productName': 'شيبسي عائلي',
                  'baseQuantityMilli': 1000,
                  'unitCost': 500,
                  'lineTax': 0,
                  'lineTotal': 1500,
                },
              ]),
              paymentsJson: '[]',
              lineCount: 2,
              payloadHash: 'hash_widget_bs',
            ),
          );

      // With profit permission
      await pumpScreen(tester, canView: true, canViewProfit: true);
      expect(
        find.byKey(const Key('best_sellers_total_profit')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('best_sellers_sort_profit')), findsOneWidget);

      // Filter by Snacks -> only p2 visible
      await tester.tap(find.byKey(const Key('best_sellers_cat_$_catSnacks')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(Key('best_seller_row_$p2')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(Key('best_seller_row_$p2')), findsOneWidget);
      expect(find.byKey(Key('best_seller_row_$p1')), findsNothing);

      // Without profit permission -> profit KPI and profit sort chip hidden
      await pumpScreen(tester, canView: true, canViewProfit: false);
      expect(find.byKey(const Key('best_sellers_total_profit')), findsNothing);
      expect(find.byKey(const Key('best_sellers_sort_profit')), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    });

    testWidgets('shows forbidden state when lacking reports.view_sales', (
      tester,
    ) async {
      await pumpScreen(tester, canView: false, canViewProfit: false);
      expect(find.byKey(const Key('best_sellers_forbidden')), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    });
  });
}
