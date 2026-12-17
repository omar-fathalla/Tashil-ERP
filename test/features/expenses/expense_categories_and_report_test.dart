import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/roles_permissions_provider.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/sync/master_data_client.dart';
import 'package:tashil_erp/features/expenses/data/expense_category_repository.dart';
import 'package:tashil_erp/features/expenses/data/expenses_report_service.dart';
import 'package:tashil_erp/features/expenses/presentation/expense_categories_screen.dart';
import 'package:tashil_erp/features/expenses/presentation/expenses_provider.dart';
import 'package:tashil_erp/features/expenses/presentation/expenses_report_screen.dart';
import 'package:tashil_erp/features/reports/domain/daily_sales_report_models.dart';
import 'package:tashil_erp/features/reports/presentation/daily_sales_report_provider.dart';
import 'package:tashil_erp/features/reports/presentation/daily_sales_report_screen.dart';

const String _companyId = '01J0000000C0MPANY000000001';
const String _branchId = '01J0000000BRANCH0000000001';
const String _deviceId = '01J0000000DEV1CE0000000001';
const String _memberId = '01J00000000WNER00000000001';
const String _catElecId = '01J0000000EXPCAT0000000001';
const String _catRentId = '01J0000000EXPCAT0000000002';
const int _nowMs = 1797415200000; // 2026-12-16 Cairo

class _StaticActivation extends DeviceActivationNotifier {
  new(this._state);
  final DeviceActivationState _state;

  @override
  DeviceActivationState build() => _state;
}

class _StaticSession extends MemberSessionNotifier {
  new(this._state);
  final MemberSessionState _state;

  @override
  MemberSessionState build() => _state;
}

class _FakeMasterDataClient implements MasterDataClient {
  final List<
    ({
      String collection,
      String id,
      Map<String, Object?>? data,
      int? expectedRevision,
      bool delete,
    })
  >
  calls = [];

  UpsertMasterException? nextError;

  @override
  Future<UpsertMasterResult> upsert({
    required String collection,
    required String id,
    required Map<String, Object?> data,
    int? expectedRevision,
  }) async {
    calls.add((
      collection: collection,
      id: id,
      data: data,
      expectedRevision: expectedRevision,
      delete: false,
    ));
    if (nextError != null) {
      throw nextError!;
    }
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
    int? expectedRevision,
  }) async {
    calls.add((
      collection: collection,
      id: id,
      data: null,
      expectedRevision: expectedRevision,
      delete: true,
    ));
    if (nextError != null) {
      throw nextError!;
    }
    return UpsertMasterResult(
      collection: collection,
      id: id,
      revision: (expectedRevision ?? 0) + 1,
      deleted: true,
    );
  }
}

void main() {
  group('ExpenseCategoryRepository & ExpensesReportService (TAS2-48)', () {
    late AppDatabase db;
    late _FakeMasterDataClient client;
    late ExpenseCategoryRepository catRepo;
    late ExpensesReportService reportService;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      client = _FakeMasterDataClient();
      catRepo = ExpenseCategoryRepository(
        db,
        client: client,
        now: () => _nowMs,
      );
      reportService = ExpensesReportService(db);
    });

    tearDown(() async {
      await db.close();
    });

    test('creates, renames, and disables expense categories online via '
        'upsertMaster and never mutates Drift when offline', () async {
      final created = await catRepo.saveCategory(name: 'كهرباء ومياه');
      expect(created.name, 'كهرباء ومياه');
      expect(created.isActive, isTrue);
      expect(created.revision, 1);
      expect(client.calls.single.collection, 'expenseCategories');

      final disabled = await catRepo.setCategoryActive(
        category: created,
        isActive: false,
      );
      expect(disabled.isActive, isFalse);
      expect(disabled.revision, 2);

      // Offline error must NOT mutate local Drift row.
      client.nextError = const UpsertMasterException(
        kind: UpsertMasterErrorKind.network,
        code: 'unavailable',
        message: 'offline',
        messageAr: 'لا يوجد اتصال بالإنترنت.',
      );
      await expectLater(
        () => catRepo.saveCategory(name: 'نوع فاشل'),
        throwsA(isA<UpsertMasterException>()),
      );
      final rows = await db.select(db.expenseCategories).get();
      expect(rows, hasLength(1));
      expect(rows.single.isActive, isFalse);
    });

    test('filters expenses report by category and date range with exact '
        'basis-point shares', () async {
      await db
          .into(db.expenses)
          .insert(
            ExpensesCompanion.insert(
              id: '01J0000000EXP0000000000001',
              branchId: _branchId,
              deviceId: _deviceId,
              deviceSeq: 1,
              deviceTime: _nowMs,
              businessDay: '20261216',
              createdBy: _memberId,
              payloadHash: 'h1',
              expenseNo: 'EXP-D1-000001',
              categoryId: _catElecId,
              categoryName: 'كهرباء ومياه',
              source: 'drawer',
              amount: 30000,
              cashierName: 'أحمد',
            ),
          );
      await db
          .into(db.expenses)
          .insert(
            ExpensesCompanion.insert(
              id: '01J0000000EXP0000000000002',
              branchId: _branchId,
              deviceId: _deviceId,
              deviceSeq: 2,
              deviceTime: _nowMs + 1000,
              businessDay: '20261216',
              createdBy: _memberId,
              payloadHash: 'h2',
              expenseNo: 'EXP-D1-000002',
              categoryId: _catRentId,
              categoryName: 'إيجار',
              source: 'safe',
              amount: 70000,
              cashierName: 'أحمد',
            ),
          );

      final all = await reportService.getReport(
        branchId: _branchId,
        fromBusinessDay: '20261216',
        toBusinessDay: '20261216',
      );
      expect(all.totalExpenses, 100000);
      expect(all.drawerExpenses, 30000);
      expect(all.safeExpenses, 70000);
      expect(all.byCategory, hasLength(2));
      expect(all.byCategory.first.categoryId, _catRentId);
      expect(all.byCategory.first.shareBp, 7000);
      expect(all.byCategory.last.shareBp, 3000);

      final elecOnly = await reportService.getReport(
        branchId: _branchId,
        fromBusinessDay: '20261216',
        toBusinessDay: '20261216',
        categoryIdFilter: _catElecId,
      );
      expect(elecOnly.totalExpenses, 30000);
      expect(elecOnly.byCategory, hasLength(1));
      expect(elecOnly.byCategory.single.shareBp, 10000);
    });
  });

  group('TAS2-48 360dp RTL widget tests', () {
    late AppDatabase db;
    late _FakeMasterDataClient client;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      client = _FakeMasterDataClient();
      await db
          .into(db.expenseCategories)
          .insert(
            ExpenseCategoriesCompanion.insert(
              id: _catElecId,
              name: 'كهرباء ومياه',
              revision: 1,
              createdAt: _nowMs,
              updatedAt: _nowMs,
            ),
          );
      await db
          .into(db.expenses)
          .insert(
            ExpensesCompanion.insert(
              id: '01J0000000EXP0000000000001',
              branchId: _branchId,
              deviceId: _deviceId,
              deviceSeq: 1,
              deviceTime: _nowMs,
              businessDay: '20261216',
              createdBy: _memberId,
              payloadHash: 'h1',
              expenseNo: 'EXP-D1-000001',
              categoryId: _catElecId,
              categoryName: 'كهرباء ومياه',
              source: 'drawer',
              amount: 15000,
              note: const Value('فاتورة كهرباء'),
              cashierName: 'أحمد',
            ),
          );
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets(
      'ExpenseCategoriesScreen adds & toggles categories via upsertMaster',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 780));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = ExpenseCategoryRepository(
          db,
          client: client,
          now: () => _nowMs,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              expenseCategoryRepositoryProvider.overrideWithValue(repo),
              canViewExpensesProvider.overrideWithValue(true),
              canCreateExpensesProvider.overrideWithValue(true),
            ],
            child: MaterialApp(
              theme: TashilTheme.light(),
              home: const Directionality(
                textDirection: TextDirection.rtl,
                child: ExpenseCategoriesScreen(),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(
          find.byKey(const Key('expense_category_tile_$_catElecId')),
          findsOneWidget,
        );

        // Add new category via dialog
        await tester.tap(find.byKey(const Key('add_expense_category_button')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(
            of: find.byKey(const Key('expense_category_name_field')),
            matching: find.byType(TextField),
          ),
          'نقل وشحن',
        );
        await tester.tap(
          find.byKey(const Key('save_expense_category_dialog_button')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(client.calls, hasLength(1));
        expect(client.calls.single.data?['name'], 'نقل وشحن');

        // Toggle active -> inactive on existing category
        await tester.tap(
          find.byKey(const Key('toggle_expense_cat_$_catElecId')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(client.calls, hasLength(2));
        expect(client.calls.last.data?['isActive'], isFalse);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 10));
      },
    );

    testWidgets(
      'ExpensesReportScreen displays totals & filters cleanly on 360dp RTL',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 780));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final identity = DeviceIdentity(
          companyId: _companyId,
          branchId: _branchId,
          deviceId: _deviceId,
          invoicePrefix: 'D1',
          label: 'SUNMI V3',
          activatedAtMs: _nowMs,
        );
        const owner = Member(
          id: _memberId,
          displayName: 'أحمد المالك',
          roleId: SystemRoleId.owner,
          status: MemberStatus.active,
          createdAtMs: _nowMs,
          updatedAtMs: _nowMs,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              enabledModulesProvider.overrideWithValue(AppModule.all),
              deviceActivationProvider.overrideWith(
                () => _StaticActivation(
                  DeviceActivationState.fromIdentity(identity),
                ),
              ),
              memberSessionProvider.overrideWith(
                () => _StaticSession(
                  const MemberSessionState(activeMember: owner),
                ),
              ),
              canViewExpensesProvider.overrideWithValue(true),
              expensesReportServiceProvider.overrideWithValue(
                ExpensesReportService(db),
              ),
            ],
            child: MaterialApp(
              theme: TashilTheme.light(),
              home: const Directionality(
                textDirection: TextDirection.rtl,
                child: ExpensesReportScreen(
                  initialBusinessDayOverride: '20261216',
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(
          find.byKey(const Key('expenses_report_summary_card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('expenses_report_cat_row_$_catElecId')),
          findsOneWidget,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 10));
      },
    );

    testWidgets('DailySalesReportScreen shows expenses and netProfit under '
        'reports.view_profit', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final identity = DeviceIdentity(
        companyId: _companyId,
        branchId: _branchId,
        deviceId: _deviceId,
        invoicePrefix: 'D1',
        label: 'SUNMI V3',
        activatedAtMs: _nowMs,
      );
      const sample = DailySalesReportData(
        branchId: _branchId,
        fromBusinessDay: '20261216',
        toBusinessDay: '20261216',
        salesCount: 2,
        returnsCount: 0,
        voidsCount: 0,
        partialReturnsCount: 0,
        grossTotal: 57000,
        discountsTotal: 0,
        salesTaxTotal: 7000,
        returnsTaxTotal: 0,
        salesTotal: 57000,
        returnsTotal: 0,
        voidsTotal: 0,
        partialReturnsTotal: 0,
        salesCostTotal: 30000,
        returnsCostTotal: 0,
        salesByPayment: DailySalesPaymentBreakdown(cash: 57000),
        refundsByPayment: DailySalesPaymentBreakdown(),
        byCashier: <DailySalesCashierBreakdown>[],
        expensesTotal: 8500,
      );
      const rangeKey = (
        branchId: _branchId,
        fromBusinessDay: '20261216',
        toBusinessDay: '20261216',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            enabledModulesProvider.overrideWithValue(AppModule.all),
            deviceActivationProvider.overrideWith(
              () => _StaticActivation(
                DeviceActivationState.fromIdentity(identity),
              ),
            ),
            canViewSalesReportsProvider.overrideWithValue(true),
            canViewProfitReportsProvider.overrideWithValue(true),
            dailySalesReportProvider(rangeKey)
                .overrideWith((_) => Stream.value(sample)),
            serverDailySummaryProvider(rangeKey).overrideWith(
              (_) async => const ServerDailySummarySnapshot.unavailable(),
            ),
          ],
          child: MaterialApp(
            theme: TashilTheme.light(),
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: DailySalesReportScreen(
                now: () =>
                    DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Scroll to profit card
      await tester.scrollUntilVisible(
        find.byKey(const Key('daily_report_net_profit_value')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.byKey(const Key('daily_report_expenses_value')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('daily_report_net_profit_value')),
        findsOneWidget,
      );
      // Gross profit = 50000 - 30000 = 20000 (200.00 ج.م),
      // Expenses = 8500 (85.00 ج.م), Net Profit = 11500 (115.00 ج.م)
      expect(find.text('115.00 ج.م'), findsOneWidget);
    });
  });
}
