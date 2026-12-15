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
import 'package:tashil_erp/features/inventory/data/inventory_service.dart';
import 'package:tashil_erp/features/inventory/data/stock_ledger_repository.dart';
import 'package:tashil_erp/features/inventory/domain/inventory_models.dart';
import 'package:tashil_erp/features/inventory/domain/stock_ledger_models.dart';
import 'package:tashil_erp/features/inventory/presentation/inventory_provider.dart';
import 'package:tashil_erp/features/inventory/presentation/product_movements_screen.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_balance_screen.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_ledger_provider.dart';

class _StubRemoteMovements implements StockMovementsRemoteSource {
  const new({
    this.entries = const <StockMovementEntry>[],
    this.pageSize = 50,
    this.throwError = false,
  });

  final List<StockMovementEntry> entries;
  final int pageSize;
  final bool throwError;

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
    if (throwError) {
      throw StateError('failed precondition');
    }
    final effectiveLimit = limit < pageSize ? limit : pageSize;
    final matched = entries.where((e) {
      if (sourceTypeCode != null &&
          sourceTypeCode.isNotEmpty &&
          e.sourceTypeCode != sourceTypeCode) {
        return false;
      }
      if (fromMs != null && e.occurredAtMs < fromMs) return false;
      if (toMs != null && e.occurredAtMs > toMs) return false;
      return true;
    }).toList()..sort((a, b) => b.occurredAtMs.compareTo(a.occurredAtMs));

    final start = cursor is int ? cursor : 0;
    if (start >= matched.length) {
      return const RemoteMovementsPage(entries: [], hasMore: false);
    }
    final end = (start + effectiveLimit).clamp(0, matched.length);
    final hasMore = end < matched.length;
    return RemoteMovementsPage(
      entries: matched.sublist(start, end),
      hasMore: hasMore,
      nextCursor: hasMore ? end : null,
    );
  }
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
  const memberId = '01J0000000MEMBER0000000001';
  const prodA = '01J0000000PR0DVCTA00000001';
  const prodB = '01J0000000PR0DVCTB00000002';
  const unitId = '01J0000000VN1T000000000001';
  const nowMs = 1700000000000;

  final activatedIdentity = DeviceIdentity(
    deviceId: deviceId,
    companyId: companyId,
    branchId: branchId,
    companyName: 'تسهيل ماركت',
    branchName: 'الفرع الرئيسي',
    invoicePrefix: 'D1',
    label: 'SUNMI V3',
    activatedAtMs: nowMs,
  );

  Future<void> seedDb(AppDatabase db) async {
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
    await db
        .into(db.members)
        .insert(
          MembersCompanion.insert(
            id: memberId,
            displayName: 'محمود أمين المخزن',
            roleId: 'owner',
            revision: 1,
            createdAt: nowMs,
            updatedAt: nowMs,
          ),
        );
    await db
        .into(db.products)
        .insert(
          ProductsCompanion.insert(
            id: prodA,
            name: 'شاي العروسة',
            sku: const Value('TEA-01'),
            baseUnitId: unitId,
            sellingPrice: 5000,
            costPrice: const Value(4000),
            minStockMilli: const Value(5000),
            revision: 1,
            createdAt: nowMs,
            updatedAt: nowMs,
          ),
        );
    await db
        .into(db.products)
        .insert(
          ProductsCompanion.insert(
            id: prodB,
            name: 'نسكافيه جولد',
            sku: const Value('COF-02'),
            baseUnitId: unitId,
            sellingPrice: 12000,
            costPrice: const Value(9000),
            minStockMilli: const Value(3000),
            revision: 1,
            createdAt: nowMs,
            updatedAt: nowMs,
          ),
        );

    final inv = InventoryService(
      db,
      now: () => DateTime.fromMillisecondsSinceEpoch(nowMs, isUtc: true),
    );
    await inv.commitOpeningBalance(
      branchId: branchId,
      deviceId: deviceId,
      createdBy: memberId,
      lines: const [
        OpeningBalanceLineInput(
          productId: prodA,
          quantityMilli: 10000,
          unitCost: 4000,
        ),
        OpeningBalanceLineInput(
          productId: prodB,
          quantityMilli: 2000,
          unitCost: 9000,
        ),
      ],
    );
    await inv.commitStockWaste(
      branchId: branchId,
      deviceId: deviceId,
      createdBy: memberId,
      reason: WasteReason.damaged,
      lines: const [StockWasteLineInput(productId: prodA, quantityMilli: 1000)],
    );
  }

  group('StockBalanceScreen & ProductMovementsScreen (SUNMI V3 360dp RTL, '
      'TAS2-16)', () {
    testWidgets(
      'StockBalanceScreen shows totals, filters by search & low stock, and '
      'opens ProductMovementsScreen with date, type, reference & actor columns',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await seedDb(db);

        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('stock_balance_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              isOnlineProvider.overrideWithValue(false),
              canViewInventoryProvider.overrideWithValue(true),
              activeInventoryBranchIdProvider.overrideWithValue(branchId),
              stockMovementsRemoteSourceProvider.overrideWithValue(
                const _StubRemoteMovements(),
              ),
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

        expect(
          find.byKey(const Key('stock_balance_summary_card')),
          findsOneWidget,
        );
        expect(find.text('شاي العروسة'), findsOneWidget);
        expect(find.text('نسكافيه جولد'), findsOneWidget);
        // Total: prodA (9*4000=36000) + prodB (2*9000=18000) = 540.00 ج.م.
        expect(find.text('540.00 ج.م'), findsOneWidget);

        // Filter to low stock -> only نسكافيه جولد (2 <= 3).
        await tester.tap(find.byKey(const Key('stock_balance_filter_low')));
        await tester.pumpAndSettle();
        expect(find.text('نسكافيه جولد'), findsOneWidget);
        expect(find.text('شاي العروسة'), findsNothing);

        // Filter to outOrNegative -> empty state.
        final outChip = find.byKey(
          const Key('stock_balance_filter_outOrNegative'),
        );
        await tester.ensureVisible(outChip);
        await tester.pumpAndSettle();
        await tester.tap(outChip);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('stock_balance_empty_state')),
          findsOneWidget,
        );

        // Reset to all & search by name.
        final allChip = find.byKey(const Key('stock_balance_filter_all'));
        await tester.ensureVisible(allChip);
        await tester.pumpAndSettle();
        await tester.tap(allChip);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('stock_balance_search_field')),
          'شاي',
        );
        await tester.pumpAndSettle();
        expect(find.text('شاي العروسة'), findsOneWidget);
        expect(find.text('نسكافيه جولد'), findsNothing);

        // Tap product -> opens ProductMovementsScreen!
        await tester.tap(find.byKey(const Key('stock_item_card_$prodA')));
        await tester.pumpAndSettle();

        expect(find.byType(ProductMovementsScreen), findsOneWidget);
        expect(
          find.byKey(const Key('product_movements_header_card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('product_movements_offline_banner')),
          findsOneWidget,
        );
        // Resolved member name + non-empty derived reference on cards:
        expect(
          find.textContaining('المستخدم: محمود أمين المخزن'),
          findsWidgets,
        );
        expect(find.textContaining('المرجع: تالف وهالك #'), findsOneWidget);
        expect(find.textContaining('المرجع: رصيد أول المدة #'), findsOneWidget);

        // Filter by sourceType = WASTE -> only waste movement visible.
        final wasteChip = find.byKey(const Key('movements_type_chip_WASTE'));
        await tester.ensureVisible(wasteChip);
        await tester.pumpAndSettle();
        await tester.tap(wasteChip);
        await tester.pumpAndSettle();
        expect(find.textContaining('المرجع: تالف وهالك #'), findsOneWidget);
        expect(find.textContaining('المرجع: رصيد أول المدة #'), findsNothing);

        // Filter by date preset = today -> empty.
        await tester.tap(find.byKey(const Key('movements_date_chip_today')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('product_movements_empty_state')),
          findsOneWidget,
        );

        // Reset date preset to all & refresh.
        await tester.tap(find.byKey(const Key('movements_date_chip_all')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('product_movements_refresh_button')),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('المرجع: تالف وهالك #'), findsOneWidget);

        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'ProductMovementsScreen renders "—" for legacy/unknown actor, supports '
      'pagination, and displays presentation-layer remote error banner',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await seedDb(db);

        const productItem = ProductStockItem(
          productId: prodB,
          name: 'نسكافيه جولد',
          unitName: 'علبة',
          availableMilli: 2000,
          minStockMilli: 3000,
          costPricePiastres: 9000,
          costValuePiastres: 18000,
        );

        // 1. Online with paginated remote movements + legacy null createdBy.
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('movements_paginated_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              isOnlineProvider.overrideWithValue(true),
              deviceActivationProvider.overrideWith(
                () => _FixedActivationNotifier(
                  DeviceActivationState(
                    status: DeviceActivationStatus.activated,
                    identity: activatedIdentity,
                  ),
                ),
              ),
              stockMovementsRemoteSourceProvider.overrideWithValue(
                const _StubRemoteMovements(
                  pageSize: 1,
                  entries: [
                    StockMovementEntry(
                      id: 'SALE_01J0000000SALE0000000001_1',
                      branchId: branchId,
                      productId: prodB,
                      quantityMilli: -1000,
                      unitCostPiastres: 9000,
                      sourceTypeCode: 'SALE',
                      sourceId: '01J0000000SALE0000000001',
                      lineNo: 1,
                      deviceSeq: 9,
                      occurredAtMs: nowMs + 2000,
                      isLocalPending: false,
                      // Legacy movement without createdBy -> renders '—'
                    ),
                    StockMovementEntry(
                      id: 'PURCHASE_01J0000000PRCH0000000002_1',
                      branchId: branchId,
                      productId: prodB,
                      quantityMilli: 5000,
                      unitCostPiastres: 9000,
                      sourceTypeCode: 'PURCHASE',
                      sourceId: '01J0000000PRCH0000000002',
                      lineNo: 1,
                      deviceSeq: 8,
                      occurredAtMs: nowMs + 1000,
                      isLocalPending: false,
                      createdBy: memberId,
                    ),
                  ],
                ),
              ),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const ProductMovementsScreen(
                branchId: branchId,
                product: productItem,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('المستخدم: —'), findsOneWidget);
        expect(find.text('المرجع: مبيعات #00000001'), findsOneWidget);
        final loadMoreBtn = find.byKey(const Key('movements_load_more_button'));
        await tester.scrollUntilVisible(
          loadMoreBtn,
          200,
          scrollable: find.byType(Scrollable).last,
        );
        expect(loadMoreBtn, findsOneWidget);
        await tester.tap(loadMoreBtn);
        await tester.pumpAndSettle();
        expect(find.text('المرجع: استلام بضاعة #00000002'), findsOneWidget);

        // 2. Remote failure shows presentation-layer error banner.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('movements_error_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              isOnlineProvider.overrideWithValue(true),
              deviceActivationProvider.overrideWith(
                () => _FixedActivationNotifier(
                  DeviceActivationState(
                    status: DeviceActivationStatus.activated,
                    identity: activatedIdentity,
                  ),
                ),
              ),
              stockMovementsRemoteSourceProvider.overrideWithValue(
                const _StubRemoteMovements(throwError: true),
              ),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const ProductMovementsScreen(
                branchId: branchId,
                product: productItem,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('product_movements_remote_error')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'StockBalanceScreen shows permission & unactivated-device guards and '
      'HomeScreen opens StockBalanceScreen when inventory module is active',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);

        // 1. No permission state.
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('no_perm_stock_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              canViewInventoryProvider.overrideWithValue(false),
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
        expect(
          find.byKey(const Key('stock_balance_no_permission')),
          findsOneWidget,
        );

        // 2. Unactivated device state (no branchId -> explicit notice instead
        //    of querying a bogus 'local-branch' ID).
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('unactivated_stock_scope'),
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
              home: const StockBalanceScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('stock_balance_unactivated_state')),
          findsOneWidget,
        );

        // 3. HomeScreen links to StockBalanceScreen.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('home_inventory_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              isOnlineProvider.overrideWithValue(true),
              enabledModulesProvider.overrideWithValue(AppModule.all),
              activeInventoryBranchIdProvider.overrideWithValue(branchId),
              stockMovementsRemoteSourceProvider.overrideWithValue(
                const _StubRemoteMovements(),
              ),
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

        final tile = find.byKey(const Key('home_inventory_stock_tile'));
        await tester.scrollUntilVisible(
          tile,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(tile, findsOneWidget);
        await tester.tap(tile);
        await tester.pumpAndSettle();
        expect(find.byType(StockBalanceScreen), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );
  });
}
