import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/features/home/home_screen.dart';
import 'package:tashil_erp/features/inventory/data/stock_ledger_repository.dart';
import 'package:tashil_erp/features/inventory/domain/stock_ledger_models.dart';
import 'package:tashil_erp/features/inventory/presentation/inventory_provider.dart';
import 'package:tashil_erp/features/inventory/presentation/product_movements_screen.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_alerts_provider.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_alerts_screen.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_balance_screen.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_ledger_provider.dart';
import 'package:tashil_erp/features/products/presentation/product_search_screen.dart';

class _EmptyRemoteMovements implements StockMovementsRemoteSource {
  const new();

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
  }) async => const RemoteMovementsPage(entries: [], hasMore: false);
}

class _FixedActivationNotifier extends DeviceActivationNotifier {
  new(this._fixedState);

  final DeviceActivationState _fixedState;

  @override
  DeviceActivationState build() => _fixedState;
}

void main() {
  const companyId = '01J0000000C0MPNY0000000001';
  const branchId = '01J0000000BRANCH0000000001';
  const deviceId = '01J0000000DEV1CE0000000001';
  const unitId = '01J0000000VN1T000000000001';
  const prodOut = '01J0000000PR0DVCT100000001';
  const prodLow = '01J0000000PR0DVCT200000002';
  const prodHealthy = '01J0000000PR0DVCT300000003';
  const nowMs = 1700000000000;

  final activatedIdentity = DeviceIdentity(
    companyId: companyId,
    deviceId: deviceId,
    branchId: branchId,
    invoicePrefix: 'D1',
    label: 'SUNMI V3',
    activatedAtMs: nowMs,
    companyName: 'تسهيل ماركت',
    branchName: 'الفرع الرئيسي',
  );

  Future<void> seedBranch(AppDatabase db) async {
    await db
        .into(db.units)
        .insert(
          UnitsCompanion.insert(
            id: unitId,
            name: 'علبة',
            revision: 1,
            createdAt: nowMs,
            updatedAt: nowMs,
          ),
        );
    // Out-of-stock / negative (-1 <= min 5 -> shortfall 6)
    await db
        .into(db.products)
        .insert(
          ProductsCompanion.insert(
            id: prodOut,
            name: 'لبن كامل الدسم',
            sku: const Value('MILK-01'),
            baseUnitId: unitId,
            sellingPrice: 4000,
            costPrice: const Value(3000),
            minStockMilli: const Value(5000),
            revision: 1,
            createdAt: nowMs,
            updatedAt: nowMs,
          ),
        );
    // Low stock (2 <= min 4 -> shortfall 2)
    await db
        .into(db.products)
        .insert(
          ProductsCompanion.insert(
            id: prodLow,
            name: 'عصير مانجو',
            sku: const Value('JUI-02'),
            baseUnitId: unitId,
            sellingPrice: 2500,
            costPrice: const Value(1800),
            minStockMilli: const Value(4000),
            revision: 1,
            createdAt: nowMs,
            updatedAt: nowMs,
          ),
        );
    // Healthy stock (20 > min 5)
    await db
        .into(db.products)
        .insert(
          ProductsCompanion.insert(
            id: prodHealthy,
            name: 'مياه معدنية',
            sku: const Value('WAT-03'),
            baseUnitId: unitId,
            sellingPrice: 800,
            costPrice: const Value(500),
            minStockMilli: const Value(5000),
            revision: 1,
            createdAt: nowMs,
            updatedAt: nowMs,
          ),
        );

    await db
        .into(db.stockSnapshot)
        .insert(
          StockSnapshotCompanion.insert(
            branchId: branchId,
            productId: prodOut,
            quantityMilli: const Value(-1000),
            appliedSeq: const Value(1),
            revision: const Value(1),
            updatedAt: nowMs,
          ),
        );
    await db
        .into(db.stockSnapshot)
        .insert(
          StockSnapshotCompanion.insert(
            branchId: branchId,
            productId: prodLow,
            quantityMilli: const Value(2000),
            appliedSeq: const Value(1),
            revision: const Value(1),
            updatedAt: nowMs,
          ),
        );
    await db
        .into(db.stockSnapshot)
        .insert(
          StockSnapshotCompanion.insert(
            branchId: branchId,
            productId: prodHealthy,
            quantityMilli: const Value(20000),
            appliedSeq: const Value(1),
            revision: const Value(1),
            updatedAt: nowMs,
          ),
        );

    // Server-projected oversold alert for prodOut.
    await db
        .into(db.stockAlerts)
        .insert(
          StockAlertsCompanion.insert(
            id: '${branchId}_${prodOut}_negative',
            branchId: branchId,
            productId: prodOut,
            type: 'negative_stock',
            flag: 'oversold',
            quantityMilli: -1000,
            triggeredByDocId: const Value('01J0000000SALE0000008888'),
            triggeredByDeviceId: const Value(deviceId),
            triggeredByDeviceSeq: const Value(1),
            resolved: const Value(false),
            createdAt: nowMs,
            updatedAt: nowMs,
          ),
        );
  }

  group('StockAlertsScreen & low-stock indicators (SUNMI V3 360dp RTL, '
      'TAS2-17)', () {
    testWidgets(
      'displays low-stock list sorted by urgency, opens receiving hook or '
      'fallback sheet, and shows server oversold stockAlerts tab',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await seedBranch(db);

        // 1. Default (Step 10 hook not yet wired): opens restock sheet +
        //    switches to server oversold alerts tab.
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('stock_alerts_default_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              isOnlineProvider.overrideWithValue(false),
              canViewInventoryProvider.overrideWithValue(true),
              activeInventoryBranchIdProvider.overrideWithValue(branchId),
              stockMovementsRemoteSourceProvider.overrideWithValue(
                const _EmptyRemoteMovements(),
              ),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const StockAlertsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('stock_alerts_summary_card')),
          findsOneWidget,
        );
        // Only low/out items appear; healthy product is excluded.
        expect(find.text('لبن كامل الدسم'), findsOneWidget);
        expect(find.text('عصير مانجو'), findsOneWidget);
        expect(find.text('مياه معدنية'), findsNothing);
        // Shortfall text rendered with integer math.
        expect(find.textContaining('النقص: 6 علبة'), findsOneWidget);
        expect(find.textContaining('النقص: 2 علبة'), findsOneWidget);

        // Out/negative item appears above low item (higher urgency).
        final outY = tester
            .getTopLeft(find.byKey(const Key('stock_alert_low_item_$prodOut')))
            .dy;
        final lowY = tester
            .getTopLeft(find.byKey(const Key('stock_alert_low_item_$prodLow')))
            .dy;
        expect(outY, lessThan(lowY));

        // Search narrows low-stock list.
        await tester.enterText(
          find.byKey(const Key('stock_alerts_search_field')),
          'مانجو',
        );
        await tester.pumpAndSettle();
        expect(find.text('عصير مانجو'), findsOneWidget);
        expect(find.text('لبن كامل الدسم'), findsNothing);

        // Tap receive button -> opens fallback restock sheet -> open movements.
        await tester.tap(
          find.byKey(const Key('stock_alert_receive_button_$prodLow')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('stock_alert_receiving_sheet')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const Key('stock_alert_sheet_movements_button')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(ProductMovementsScreen), findsOneWidget);

        // Pop back and switch to Server Oversold Alerts tab via ButtonGroup.
        Navigator.of(tester.element(find.byType(ProductMovementsScreen))).pop();
        await tester.pumpAndSettle();

        await tester.tap(
          find.descendant(
            of: find.byKey(const Key('stock_alerts_tab_group')),
            matching: find.textContaining('سالب'),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(
            const Key(
              'stock_alert_server_item_${branchId}_${prodOut}_negative',
            ),
          ),
          findsOneWidget,
        );
        expect(find.text('مخزون سالب'), findsOneWidget);
        expect(find.textContaining('#00008888'), findsOneWidget);

        // Tap server alert -> opens ProductMovementsScreen.
        await tester.tap(
          find.byKey(
            const Key(
              'stock_alert_server_item_${branchId}_${prodOut}_negative',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(ProductMovementsScreen), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 2. Step 10 Receiving hook (`receiveStockOpenerProvider`) runs on tap.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
        String? receivedProductId;
        String? receivedBranchId;
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('stock_alerts_hook_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              canViewInventoryProvider.overrideWithValue(true),
              activeInventoryBranchIdProvider.overrideWithValue(branchId),
              receiveStockOpenerProvider.overrideWithValue((_, product, bid) {
                receivedProductId = product.productId;
                receivedBranchId = bid;
              }),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const StockAlertsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('stock_alert_low_item_$prodOut')),
        );
        await tester.pumpAndSettle();
        expect(receivedProductId, prodOut);
        expect(receivedBranchId, branchId);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'guards unactivated device & missing permission and renders empty states',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);

        // 1. No permission.
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('alerts_no_perm'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              canViewInventoryProvider.overrideWithValue(false),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const StockAlertsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('stock_alerts_no_permission')),
          findsOneWidget,
        );

        // 2. Unactivated device.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('alerts_unactivated'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              canViewInventoryProvider.overrideWithValue(true),
              activeInventoryBranchIdProvider.overrideWithValue(null),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const StockAlertsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('stock_alerts_unactivated_state')),
          findsOneWidget,
        );

        // 3. Empty low-stock & server-alerts tabs.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('alerts_empty'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              canViewInventoryProvider.overrideWithValue(true),
              activeInventoryBranchIdProvider.overrideWithValue(branchId),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const StockAlertsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('stock_alerts_low_empty')), findsOneWidget);
        await tester.tap(
          find.descendant(
            of: find.byKey(const Key('stock_alerts_tab_group')),
            matching: find.textContaining('سالب'),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('stock_alerts_server_empty')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'ProductSearchScreen displays clear low-stock & out-of-stock badges and '
      'HomeScreen + StockBalanceScreen open StockAlertsScreen',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await seedBranch(db);

        // 1. ProductSearchScreen (sale picker) badges.
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('search_low_badge_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              deviceActivationProvider.overrideWith(
                () => _FixedActivationNotifier(
                  DeviceActivationState(
                    status: DeviceActivationStatus.activated,
                    identity: activatedIdentity,
                  ),
                ),
              ),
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

        expect(
          find.byKey(const Key('product_low_stock_badge_$prodOut')),
          findsOneWidget,
        );
        expect(find.text('نفد المخزون'), findsOneWidget);
        expect(
          find.byKey(const Key('product_low_stock_badge_$prodLow')),
          findsOneWidget,
        );
        expect(find.text('مخزون منخفض'), findsOneWidget);
        expect(
          find.byKey(const Key('product_low_stock_badge_$prodHealthy')),
          findsNothing,
        );

        // 2. StockBalanceScreen AppBar alerts button -> StockAlertsScreen.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('balance_to_alerts_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              canViewInventoryProvider.overrideWithValue(true),
              activeInventoryBranchIdProvider.overrideWithValue(branchId),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const StockBalanceScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('stock_balance_alerts_button')));
        await tester.pumpAndSettle();
        expect(find.byType(StockAlertsScreen), findsOneWidget);

        // 3. HomeScreen alerts tile -> StockAlertsScreen.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('home_to_alerts_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              isOnlineProvider.overrideWithValue(true),
              enabledModulesProvider.overrideWithValue(AppModule.all),
              activeInventoryBranchIdProvider.overrideWithValue(branchId),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const HomeScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final tile = find.byKey(const Key('home_inventory_alerts_tile'));
        await tester.scrollUntilVisible(
          tile,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(tile);
        await tester.pumpAndSettle();
        expect(find.byType(StockAlertsScreen), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );
  });
}
