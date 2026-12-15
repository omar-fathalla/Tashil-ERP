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
import 'package:tashil_erp/features/inventory/presentation/inventory_operations_screen.dart';
import 'package:tashil_erp/features/inventory/presentation/inventory_provider.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_balance_screen.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_count_session_screen.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_ledger_provider.dart';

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
  const catDrinks = '01J0000000CAT0000000000001';
  const catSnacks = '01J0000000CAT0000000000002';
  const unitId = '01J0000000VN1T000000000001';
  const prodCola = '01J0000000PR0DVCT100000001';
  const prodJuice = '01J0000000PR0DVCT200000002';
  const prodChips = '01J0000000PR0DVCT300000003';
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
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            id: catDrinks,
            name: 'مشروبات',
            revision: 1,
            createdAt: nowMs,
            updatedAt: nowMs,
          ),
        );
    await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            id: catSnacks,
            name: 'مقرمشات',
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
            displayName: 'خالد أمين المخزن',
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
            id: prodCola,
            name: 'كولا 330 مل',
            categoryId: const Value(catDrinks),
            baseUnitId: unitId,
            sellingPrice: 1500,
            costPrice: const Value(1000),
            revision: 1,
            createdAt: nowMs,
            updatedAt: nowMs,
          ),
        );
    await db
        .into(db.products)
        .insert(
          ProductsCompanion.insert(
            id: prodJuice,
            name: 'عصير تفاح',
            categoryId: const Value(catDrinks),
            baseUnitId: unitId,
            sellingPrice: 2000,
            costPrice: const Value(1500),
            revision: 1,
            createdAt: nowMs,
            updatedAt: nowMs,
          ),
        );
    await db
        .into(db.products)
        .insert(
          ProductsCompanion.insert(
            id: prodChips,
            name: 'شيبسي عائلي',
            categoryId: const Value(catSnacks),
            baseUnitId: unitId,
            sellingPrice: 1200,
            costPrice: const Value(800),
            revision: 1,
            createdAt: nowMs,
            updatedAt: nowMs,
          ),
        );

    await db
        .into(db.productBarcodes)
        .insert(
          ProductBarcodesCompanion.insert(
            barcode: '6221111111111',
            productId: prodCola,
            revision: const Value(1),
            createdAt: nowMs,
            updatedAt: nowMs,
          ),
        );
    await db
        .into(db.productBarcodes)
        .insert(
          ProductBarcodesCompanion.insert(
            barcode: '6222222222222',
            productId: prodJuice,
            revision: const Value(1),
            createdAt: nowMs,
            updatedAt: nowMs,
          ),
        );
    await db
        .into(db.productBarcodes)
        .insert(
          ProductBarcodesCompanion.insert(
            barcode: '6223333333333',
            productId: prodChips,
            revision: const Value(1),
            createdAt: nowMs,
            updatedAt: nowMs,
          ),
        );

    // Seed initial stock snapshot: Cola = 5, Juice = 3, Chips = 10.
    await db
        .into(db.stockSnapshot)
        .insert(
          StockSnapshotCompanion.insert(
            branchId: branchId,
            productId: prodCola,
            quantityMilli: const Value(5000),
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
            productId: prodJuice,
            quantityMilli: const Value(3000),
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
            productId: prodChips,
            quantityMilli: const Value(10000),
            appliedSeq: const Value(1),
            revision: const Value(1),
            updatedAt: nowMs,
          ),
        );

    await ProductsFtsIndex(db).rebuildFromProducts();
  }

  group('InventoryOperationsScreen & StockCountSessionScreen (SUNMI V3 360dp '
      'RTL, TAS2-37)', () {
    testWidgets(
      'runs partial category barcode stock count -> variance review -> posts '
      'COUNT movements only for diffs and deletes draft',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await seedDb(db);

        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('count_flow_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              documentCommitterProvider.overrideWithValue(
                DocumentCommitter(db),
              ),
              isOnlineProvider.overrideWithValue(false),
              canViewInventoryProvider.overrideWithValue(true),
              canCountInventoryProvider.overrideWithValue(true),
              canAdjustInventoryProvider.overrideWithValue(true),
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
              home: const InventoryOperationsScreen(
                branchId: branchId,
                deviceId: deviceId,
                actorMemberId: memberId,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('count_drafts_empty_state')),
          findsOneWidget,
        );

        // 1. Create a partial count scoped to 'مشروبات'.
        await tester.tap(find.byKey(const Key('start_new_count_button')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('new_count_scope_cat_$catDrinks')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('new_count_create_button')));
        await tester.pumpAndSettle();

        expect(find.byType(StockCountSessionScreen), findsOneWidget);
        expect(find.text('جرد جزئي: مشروبات'), findsOneWidget);

        // Out-of-category barcode (Chips) is rejected cleanly.
        await tester.enterText(
          find.byKey(const Key('stock_count_barcode_field')),
          '6223333333333',
        );
        await tester.tap(
          find.byKey(const Key('stock_count_barcode_submit_button')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('stock_count_status_banner')),
          findsOneWidget,
        );
        expect(find.textContaining('لا ينتمي إلى التصنيف'), findsOneWidget);

        // Scan Cola barcode -> increments to 1, then set exact count to 3
        // (expected 5 -> diff -2, value -20.00 EGP).
        await tester.enterText(
          find.byKey(const Key('stock_count_barcode_field')),
          '6221111111111',
        );
        await tester.tap(
          find.byKey(const Key('stock_count_barcode_submit_button')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('draft_count_item_$prodCola')),
          findsOneWidget,
        );

        // Tap qty button to enter exact 3.
        await tester.tap(find.byKey(const Key('draft_item_qty_$prodCola')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('stock_count_exact_qty_field')),
          '3',
        );
        await tester.tap(find.byKey(const Key('stock_count_exact_qty_save')));
        await tester.pumpAndSettle();

        // Scan Juice barcode 3 times (expected 3 -> diff 0, NO movement!).
        await tester.enterText(
          find.byKey(const Key('stock_count_barcode_field')),
          '6222222222222',
        );
        await tester.tap(
          find.byKey(const Key('stock_count_barcode_submit_button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('draft_item_inc_$prodJuice')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('draft_item_inc_$prodJuice')));
        await tester.pumpAndSettle();

        // Draft must NOT have written any outbox or local movement yet!
        expect(await db.select(db.syncOutbox).get(), isEmpty);
        expect(await db.select(db.localStockMovements).get(), isEmpty);

        // 2. Open Variance Review screen and verify exact variance preview.
        await tester.tap(find.byKey(const Key('stock_count_review_button')));
        await tester.pumpAndSettle();
        expect(find.byType(StockCountReviewScreen), findsOneWidget);
        expect(
          find.byKey(const Key('stock_count_review_summary')),
          findsOneWidget,
        );
        expect(find.textContaining('بفروقات: 1'), findsOneWidget);
        expect(find.text('-20.00 ج.م'), findsWidgets);
        expect(
          find.textContaining('مطابق — لن يتم تسجيل حركة'),
          findsOneWidget,
        );

        // 3. Post final stock count.
        await tester.enterText(
          find.byKey(const Key('stock_count_review_notes_field')),
          'جرد المشروبات الشهري',
        );
        await tester.tap(
          find.byKey(const Key('stock_count_confirm_post_button')),
        );
        await tester.pumpAndSettle();

        // Verify immutable stock_counts, single COUNT movement, and no draft.
        final counts = await db.select(db.stockCounts).get();
        expect(counts, hasLength(1));
        expect(counts.single.diffLineCount, 1);
        expect(counts.single.totalDiffValuePiastres, -2000);

        final moves = await db.select(db.localStockMovements).get();
        expect(moves, hasLength(1));
        expect(moves.single.productId, prodCola);
        expect(moves.single.sourceType, 'COUNT');
        expect(moves.single.quantityMilli, -2000);
        expect(moves.single.createdBy, memberId);

        expect(await db.select(db.stockCountDrafts).get(), isEmpty);

        // Automatically lands on Adjustments Report showing the posted count.
        expect(
          find.byKey(const Key('adjustments_report_summary_card')),
          findsOneWidget,
        );
        expect(
          find.byKey(Key('report_doc_card_${counts.single.id}')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'commits manual stock waste & opening balance and displays them in the '
      'Adjustments Report with filter chips and line detail sheet',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await seedDb(db);

        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('waste_opening_report_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              documentCommitterProvider.overrideWithValue(
                DocumentCommitter(db),
              ),
              isOnlineProvider.overrideWithValue(false),
              canViewInventoryProvider.overrideWithValue(true),
              canCountInventoryProvider.overrideWithValue(true),
              canAdjustInventoryProvider.overrideWithValue(true),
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
              home: const InventoryOperationsScreen(
                branchId: branchId,
                deviceId: deviceId,
                actorMemberId: memberId,
                initialTab: InventoryOpsTab.waste,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Select expired waste reason, add Cola qty 2 (cost = 20.00 EGP).
        await tester.tap(find.byKey(const Key('waste_reason_chip_expired')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('waste_add_product_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('product_search_hit_$prodCola')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('waste_line_qty_field')),
          '2',
        );
        await tester.tap(find.byKey(const Key('waste_line_qty_confirm')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('waste_draft_line_$prodCola')),
          findsOneWidget,
        );
        await tester.enterText(
          find.byKey(const Key('waste_notes_field')),
          'انتهاء صلاحية دفعة قديمة',
        );
        await tester.ensureVisible(
          find.byKey(const Key('stock_waste_submit_button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('stock_waste_submit_button')));
        await tester.pumpAndSettle();

        final wastes = await db.select(db.stockWaste).get();
        expect(wastes, hasLength(1));
        expect(wastes.single.reason, 'expired');
        expect(wastes.single.totalCostPiastres, 2000);

        // 2. Switch to Opening Balance tab and commit Juice qty 4 @ 15.00 EGP.
        await tester.tap(
          find.descendant(
            of: find.byKey(const Key('inventory_ops_tab_group')),
            matching: find.text('أول المدة'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('opening_add_product_button')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('product_search_hit_$prodJuice')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('opening_line_qty_field')),
          '4',
        );
        await tester.tap(find.byKey(const Key('opening_line_confirm')));
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const Key('opening_balance_submit_button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('opening_balance_submit_button')),
        );
        await tester.pumpAndSettle();

        final openings = await db.select(db.openingBalances).get();
        expect(openings, hasLength(1));

        // 3. Report tab shows both documents, filters cleanly, and opens sheet.
        expect(
          find.byKey(Key('report_doc_card_${wastes.single.id}')),
          findsOneWidget,
        );
        expect(
          find.byKey(Key('report_doc_card_${openings.single.id}')),
          findsOneWidget,
        );
        expect(find.textContaining('خالد أمين المخزن'), findsWidgets);

        await tester.tap(find.byKey(const Key('report_filter_chip_waste')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(Key('report_doc_card_${wastes.single.id}')),
          findsOneWidget,
        );
        expect(
          find.byKey(Key('report_doc_card_${openings.single.id}')),
          findsNothing,
        );

        await tester.tap(
          find.byKey(Key('report_doc_card_${wastes.single.id}')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('adjustment_report_detail_sheet')),
          findsOneWidget,
        );
        expect(find.text('انتهاء صلاحية دفعة قديمة'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'enforces permission & unactivated-device guards and links from '
      'HomeScreen and StockBalanceScreen',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);

        // 1. No inventory permissions at all.
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('ops_no_perm'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              canViewInventoryProvider.overrideWithValue(false),
              canCountInventoryProvider.overrideWithValue(false),
              canAdjustInventoryProvider.overrideWithValue(false),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const InventoryOperationsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('inventory_ops_no_permission')),
          findsOneWidget,
        );

        // 2. Unactivated device guard.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('ops_unactivated'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              documentCommitterProvider.overrideWithValue(
                DocumentCommitter(db),
              ),
              isOnlineProvider.overrideWithValue(false),
              canViewInventoryProvider.overrideWithValue(true),
              canCountInventoryProvider.overrideWithValue(true),
              canAdjustInventoryProvider.overrideWithValue(true),
              activeInventoryBranchIdProvider.overrideWithValue(null),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const InventoryOperationsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('inventory_ops_unactivated_state')),
          findsOneWidget,
        );

        // 3. StockBalanceScreen AppBar action -> InventoryOperationsScreen.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('balance_to_ops'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              documentCommitterProvider.overrideWithValue(
                DocumentCommitter(db),
              ),
              isOnlineProvider.overrideWithValue(false),
              canViewInventoryProvider.overrideWithValue(true),
              canCountInventoryProvider.overrideWithValue(true),
              canAdjustInventoryProvider.overrideWithValue(true),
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
        await tester.tap(
          find.byKey(const Key('stock_balance_operations_button')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(InventoryOperationsScreen), findsOneWidget);

        // 4. HomeScreen tile -> InventoryOperationsScreen.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('home_to_ops'),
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
        final tile = find.byKey(const Key('home_inventory_operations_tile'));
        await tester.scrollUntilVisible(
          tile,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(tile);
        await tester.pumpAndSettle();
        expect(find.byType(InventoryOperationsScreen), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );
  });
}
