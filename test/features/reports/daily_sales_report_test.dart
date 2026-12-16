import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/role.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/daily_sales_report_preview.dart';
import 'package:tashil_erp/core/printing/printing_provider.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/core/printing/receipt_renderer.dart';
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/features/home/home_screen.dart';
import 'package:tashil_erp/features/reports/data/daily_sales_report_printer_service.dart';
import 'package:tashil_erp/features/reports/data/daily_sales_report_service.dart';
import 'package:tashil_erp/features/reports/domain/daily_sales_report_models.dart';
import 'package:tashil_erp/features/reports/presentation/daily_sales_report_provider.dart';
import 'package:tashil_erp/features/reports/presentation/daily_sales_report_screen.dart';
import 'package:tashil_erp/features/settings/data/local_settings_repository.dart';

const _companyId = '01J0000000C0MPANY000000001';
const _branchId = '01J0000000BRANCH0000000001';
const _otherBranchId = '01J0000000BRANCH0000000002';
const _deviceId = '01J0000000DEV1CE0000000001';
const _cashierAId = '01J0000000MEMBER0000000001';
const _cashierBId = '01J0000000MEMBER0000000002';
const _prodId = '01J0000000PR0DVCT000000001';
const _fixedNowMs = 1797415200000; // 2026-12-16T10:00:00Z -> 2026-12-16 Cairo

class _FakeServerFetcher implements ServerDailySummaryFetcher {
  new(this.snapshot);

  ServerDailySummarySnapshot snapshot;
  int fetchCount = 0;

  @override
  Future<ServerDailySummarySnapshot> fetchRange({
    required String companyId,
    required String branchId,
    required String fromBusinessDay,
    required String toBusinessDay,
  }) async {
    fetchCount++;
    return snapshot;
  }
}

class _FakeRenderer extends ReceiptRenderer {
  int renderCount = 0;

  @override
  Future<ReceiptRasterResult> renderWidget(
    Widget widget, {
    double width = TashilSizes.receiptDots,
    double pixelRatio = 1.0,
    ThemeData? theme,
  }) async {
    renderCount++;
    return ReceiptRasterResult(
      pngBytes: Uint8List.fromList(<int>[1, 2, 3, 4]),
      widthPx: width.round(),
      heightPx: 640,
      renderDuration: const Duration(milliseconds: 12),
    );
  }
}

class _FakePrinter implements ReceiptPrinter {
  new();

  ReceiptPrinterStatus nextStatus = ReceiptPrinterStatus.ready;
  bool throwOnStatus = false;
  int printCalls = 0;
  int feedCalls = 0;
  int cutCalls = 0;

  @override
  Future<ReceiptPrinterStatus> status() async {
    if (throwOnStatus) throw StateError('disconnected');
    return nextStatus;
  }

  @override
  Future<void> printBitmap(Uint8List pngBytes) async {
    printCalls++;
  }

  @override
  Future<void> feed({int lines = 3}) async {
    feedCalls++;
  }

  @override
  Future<void> cut() async {
    cutCalls++;
  }
}

class _StaticActivationNotifier extends DeviceActivationNotifier {
  new(this._initial);

  final DeviceActivationState _initial;

  @override
  DeviceActivationState build() => _initial;
}

class _StaticSessionNotifier extends MemberSessionNotifier {
  new(this._initial);

  final MemberSessionState _initial;

  @override
  MemberSessionState build() => _initial;
}

Future<void> _seedSampleDay(AppDatabase db) async {
  await db
      .into(db.company)
      .insert(
        CompanyCompanion.insert(
          id: _companyId,
          code: 'NILE01',
          legalName: 'شركة النيل للتجارة',
          tradeName: 'ماركت النيل',
          createdAt: _fixedNowMs,
          updatedAt: _fixedNowMs,
        ),
      );
  await db
      .into(db.branches)
      .insert(
        BranchesCompanion.insert(
          id: _branchId,
          name: 'فرع المعادي',
          code: 'MAAD',
          revision: 1,
          createdAt: _fixedNowMs,
          updatedAt: _fixedNowMs,
        ),
      );
  await db
      .into(db.members)
      .insert(
        MembersCompanion.insert(
          id: _cashierAId,
          displayName: 'كريم الكاشير',
          roleId: 'cashier',
          revision: 1,
          createdAt: _fixedNowMs,
          updatedAt: _fixedNowMs,
        ),
      );
  await db
      .into(db.members)
      .insert(
        MembersCompanion.insert(
          id: _cashierBId,
          displayName: 'سارة المدير',
          roleId: 'manager',
          revision: 1,
          createdAt: _fixedNowMs,
          updatedAt: _fixedNowMs,
        ),
      );

  // Sale 1 (20261216, synced): 3 units @ 5700 = 17100, tax 2100,
  // cash 20000 w/ 2900 change -> net cash 17100, COGS 9000.
  await db
      .into(db.sales)
      .insert(
        SalesCompanion.insert(
          id: '01J0000000SALE000000000001',
          invoiceNo: 'D1-20261216-0001',
          branchId: _branchId,
          deviceId: _deviceId,
          deviceSeq: 1,
          deviceTime: _fixedNowMs,
          businessDay: '20261216',
          createdBy: _cashierAId,
          customerName: 'عميل نقدي',
          subTotal: 17100,
          tax: const Value(2100),
          total: 17100,
          paidTotal: 20000,
          changeDue: const Value(2900),
          itemsJson: jsonEncode([
            {
              'lineNo': 1,
              'productId': _prodId,
              'quantityMilli': 3000,
              'baseQuantityMilli': 3000,
              'unitPrice': 5700,
              'unitCost': 3000,
            },
          ]),
          paymentsJson: jsonEncode([
            {'lineNo': 1, 'method': 'cash', 'amount': 20000},
          ]),
          lineCount: 1,
          payloadHash: 'hash_sale_1',
          syncStatus: const Value('synced'),
        ),
      );

  // Sale 2 (20261216, pending): 2 units @ 5700 = 11400, discount 1140 -> 10260,
  // tax 1260, split 6000 card + 4260 wallet, COGS 6000 (costPrice fallback).
  await db
      .into(db.sales)
      .insert(
        SalesCompanion.insert(
          id: '01J0000000SALE000000000002',
          invoiceNo: 'D1-20261216-0002',
          branchId: _branchId,
          deviceId: _deviceId,
          deviceSeq: 2,
          deviceTime: _fixedNowMs + 60000,
          businessDay: '20261216',
          createdBy: _cashierBId,
          customerName: 'عميل نقدي',
          subTotal: 11400,
          discount: const Value(1140),
          tax: const Value(1260),
          total: 10260,
          paidTotal: 10260,
          itemsJson: jsonEncode([
            {
              'lineNo': 1,
              'productId': _prodId,
              'quantityMilli': 2000,
              'costPrice': 3000,
            },
          ]),
          paymentsJson: jsonEncode([
            {'lineNo': 1, 'method': 'card', 'amount': 6000},
            {'lineNo': 2, 'method': 'wallet', 'amount': 4260},
          ]),
          lineCount: 1,
          payloadHash: 'hash_sale_2',
          syncStatus: const Value('pending'),
        ),
      );

  // Sale 3 (20261216, FAILED sync -> must be excluded!)
  await db
      .into(db.sales)
      .insert(
        SalesCompanion.insert(
          id: '01J0000000SALE000000000003',
          invoiceNo: 'D1-20261216-0003',
          branchId: _branchId,
          deviceId: _deviceId,
          deviceSeq: 3,
          deviceTime: _fixedNowMs + 120000,
          businessDay: '20261216',
          createdBy: _cashierAId,
          customerName: 'عميل نقدي',
          subTotal: 99900,
          total: 99900,
          paidTotal: 99900,
          itemsJson: '[]',
          paymentsJson: '[]',
          lineCount: 1,
          payloadHash: 'hash_sale_3',
          syncStatus: const Value('failed'),
        ),
      );

  // Sale 4 (20261215 yesterday, credit 5000, COGS 2000)
  await db
      .into(db.sales)
      .insert(
        SalesCompanion.insert(
          id: '01J0000000SALE000000000004',
          invoiceNo: 'D1-20261215-0001',
          branchId: _branchId,
          deviceId: _deviceId,
          deviceSeq: 4,
          deviceTime: _fixedNowMs - 86400000,
          businessDay: '20261215',
          createdBy: _cashierAId,
          customerName: 'عميل آجل',
          subTotal: 5000,
          total: 5000,
          paidTotal: 5000,
          itemsJson: jsonEncode([
            {
              'lineNo': 1,
              'productId': _prodId,
              'quantityMilli': 1000,
              'baseQuantityMilli': 1000,
              'unitCost': 2000,
            },
          ]),
          paymentsJson: jsonEncode([
            {'lineNo': 1, 'method': 'credit', 'amount': 5000},
          ]),
          lineCount: 1,
          payloadHash: 'hash_sale_4',
          syncStatus: const Value('synced'),
        ),
      );

  // Other branch sale on 20261216 -> must be excluded from _branchId!
  await db
      .into(db.sales)
      .insert(
        SalesCompanion.insert(
          id: '01J0000000SALE000000000005',
          invoiceNo: 'D2-20261216-0001',
          branchId: _otherBranchId,
          deviceId: _deviceId,
          deviceSeq: 5,
          deviceTime: _fixedNowMs,
          businessDay: '20261216',
          createdBy: _cashierAId,
          customerName: 'عميل نقدي',
          subTotal: 50000,
          total: 50000,
          paidTotal: 50000,
          itemsJson: '[]',
          paymentsJson: '[]',
          lineCount: 1,
          payloadHash: 'hash_sale_5',
          syncStatus: const Value('synced'),
        ),
      );

  // Return 1 (20261216, partial return, restock: true, cash refund 5700,
  // tax 700, recovered COGS 3000)
  await db
      .into(db.saleReturns)
      .insert(
        SaleReturnsCompanion.insert(
          id: '01J0000000RETV000000000001',
          returnNo: 'D1-20261216-R-0006',
          saleId: '01J0000000SALE000000000001',
          invoiceNo: 'D1-20261216-0001',
          branchId: _branchId,
          deviceId: _deviceId,
          deviceSeq: 6,
          deviceTime: _fixedNowMs + 180000,
          businessDay: '20261216',
          createdBy: _cashierAId,
          kind: 'return',
          customerName: 'عميل نقدي',
          reason: 'مرتجع جزئي',
          refundMethod: const Value('cash'),
          refundsJson: Value(
            jsonEncode([
              {'lineNo': 1, 'method': 'cash', 'amount': 5700},
            ]),
          ),
          subTotal: 5700,
          tax: const Value(700),
          total: 5700,
          itemsJson: jsonEncode([
            {
              'lineNo': 1,
              'productId': _prodId,
              'quantityMilli': 1000,
              'baseQuantityMilli': 1000,
              'unitCost': 3000,
              'restock': true,
            },
          ]),
          lineCount: 1,
          payloadHash: 'hash_ret_1',
          syncStatus: const Value('synced'),
        ),
      );

  // Return 2 (20261216, void, restock: false damaged -> does NOT recover COGS)
  await db
      .into(db.saleReturns)
      .insert(
        SaleReturnsCompanion.insert(
          id: '01J0000000RETV000000000002',
          returnNo: 'D1-20261216-R-0007',
          saleId: '01J0000000SALE000000000002',
          invoiceNo: 'D1-20261216-0002',
          branchId: _branchId,
          deviceId: _deviceId,
          deviceSeq: 7,
          deviceTime: _fixedNowMs + 240000,
          businessDay: '20261216',
          createdBy: _cashierBId,
          kind: 'void',
          restock: const Value(false),
          customerName: 'عميل نقدي',
          reason: 'تالف',
          refundMethod: const Value('wallet'),
          refundsJson: const Value('[]'),
          subTotal: 1140,
          tax: const Value(140),
          total: 1140,
          itemsJson: jsonEncode([
            {
              'lineNo': 1,
              'productId': _prodId,
              'quantityMilli': 1000,
              'baseQuantityMilli': 1000,
              'unitCost': 3000,
              'restock': false,
            },
          ]),
          lineCount: 1,
          payloadHash: 'hash_ret_2',
          syncStatus: const Value('synced'),
        ),
      );
}

void main() {
  group('DailySalesReportService & models (TAS2-26)', () {
    late AppDatabase db;
    late DailySalesReportService service;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      service = DailySalesReportService(db);
      await _seedSampleDay(db);
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'computes exact integer piastre totals matching server formulas',
      () async {
        final report = await service.getReport(
          branchId: _branchId,
          fromBusinessDay: '20261216',
          toBusinessDay: '20261216',
        );

        expect(report.isSingleDay, isTrue);
        expect(report.salesCount, 2);
        expect(report.returnsCount, 2);
        expect(report.voidsCount, 1);
        expect(report.partialReturnsCount, 1);
        expect(report.grossTotal, 28500);
        expect(report.discountsTotal, 1140);
        expect(report.salesTaxTotal, 3360);
        expect(report.returnsTaxTotal, 840);
        expect(report.taxTotal, 2520);
        expect(report.salesTotal, 27360);
        expect(report.returnsTotal, 6840);
        expect(report.voidsTotal, 1140);
        expect(report.partialReturnsTotal, 5700);
        expect(report.netSalesTotal, 20520);
        expect(report.netRevenueExVat, 18000);
        expect(report.salesCostTotal, 15000);
        expect(report.returnsCostTotal, 3000);
        expect(report.costTotal, 12000);
        expect(report.grossProfit, 6000);
        expect(report.pendingSyncCount, 1);

        expect(
          report.byPayment,
          const DailySalesPaymentBreakdown(
            cash: 11400,
            card: 6000,
            wallet: 3120,
          ),
        );
        expect(report.byCashier, hasLength(2));
        expect(report.byCashier.first.memberName, 'كريم الكاشير');
        expect(report.byCashier.first.netSalesTotal, 11400);
        expect(report.byCashier.last.memberName, 'سارة المدير');
        expect(report.byCashier.last.netSalesTotal, 9120);
      },
    );

    test(
      'supports multi-day ranges, reversed normalization, and helpers',
      () async {
        final range = await service.getReport(
          branchId: _branchId,
          fromBusinessDay: '20261216',
          toBusinessDay: '20261215',
        );
        expect(range.fromBusinessDay, '20261215');
        expect(range.toBusinessDay, '20261216');
        expect(range.isSingleDay, isFalse);
        expect(range.salesCount, 3);
        expect(range.byPayment.credit, 5000);
        expect(range.netSalesTotal, 25520);
        expect(enumerateBusinessDays('20261215', '20261216'), [
          '20261215',
          '20261216',
        ]);
        expect(formatBusinessDayDisplay('20261216'), '2026-12-16');
      },
    );

    test(
      'prints 58mm slip and handles printer hardware errors gracefully',
      () async {
        final renderer = _FakeRenderer();
        final printer = _FakePrinter();
        final settingsRepo = DriftLocalSettingsRepository(db);
        final printerService = DailySalesReportPrinterService(
          settingsRepository: settingsRepo,
          renderer: renderer,
          printer: printer,
          now: () =>
              DateTime.fromMillisecondsSinceEpoch(_fixedNowMs, isUtc: true),
        );

        final report = await service.getReport(
          branchId: _branchId,
          fromBusinessDay: '20261216',
          toBusinessDay: '20261216',
        );

        final ok = await printerService.printReport(
          report: report,
          branchId: _branchId,
          printedByName: 'سارة المدير',
          includeProfit: true,
        );
        expect(ok.isPrinted, isTrue);
        expect(ok.document?.storeName, 'ماركت النيل');
        expect(ok.document?.branchName, 'فرع المعادي');
        expect(renderer.renderCount, 1);
        expect(printer.printCalls, 1);
        expect(printer.feedCalls, 1);
        expect(printer.cutCalls, 1);

        printer.nextStatus = ReceiptPrinterStatus.outOfPaper;
        final noPaper = await printerService.printReport(
          report: report,
          branchId: _branchId,
        );
        expect(noPaper.isFailed, isTrue);
        expect(noPaper.errorMessageAr, contains('الورق'));

        printer.nextStatus = ReceiptPrinterStatus.coverOpen;
        final cover = await printerService.printReport(
          report: report,
          branchId: _branchId,
        );
        expect(cover.isFailed, isTrue);
        expect(cover.errorMessageAr, contains('غطاء'));

        printer.throwOnStatus = true;
        final offline = await printerService.printReport(
          report: report,
          branchId: _branchId,
        );
        expect(offline.isFailed, isTrue);
        expect(offline.printerStatus, ReceiptPrinterStatus.offline);
      },
    );
  });

  group('DailySalesReportScreen widget tests (360dp RTL, TAS2-26)', () {
    late AppDatabase db;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      await _seedSampleDay(db);
    });

    tearDown(() async {
      await db.close();
    });

    Widget buildApp({
      required bool canViewProfit,
      required ServerDailySummarySnapshot serverSnapshot,
      required _FakePrinter printer,
      required _FakeRenderer renderer,
      Set<String> enabledModules = const <String>{
        AppModule.core,
        AppModule.pos,
        AppModule.reports,
      },
    }) {
      final identity = DeviceIdentity(
        companyId: _companyId,
        branchId: _branchId,
        deviceId: _deviceId,
        invoicePrefix: 'D1',
        label: 'SUNMI V3',
        activatedAtMs: _fixedNowMs,
      );
      final fetcher = _FakeServerFetcher(serverSnapshot);

      return ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          enabledModulesProvider.overrideWithValue(enabledModules),
          deviceActivationProvider.overrideWith(
            () => _StaticActivationNotifier(
              DeviceActivationState.fromIdentity(identity),
            ),
          ),
          memberSessionProvider.overrideWith(
            () => _StaticSessionNotifier(
              const MemberSessionState(
                activeMember: Member(
                  id: _cashierBId,
                  displayName: 'سارة المدير',
                  roleId: 'manager',
                  status: MemberStatus.active,
                  createdAtMs: _fixedNowMs,
                  updatedAtMs: _fixedNowMs,
                  branchIds: <String>[_branchId],
                ),
              ),
            ),
          ),
          canViewSalesReportsProvider.overrideWithValue(true),
          canViewProfitReportsProvider.overrideWithValue(canViewProfit),
          serverDailySummaryFetcherProvider.overrideWithValue(fetcher),
          receiptPrinterProvider.overrideWithValue(printer),
          receiptRendererProvider.overrideWithValue(renderer),
        ],
        child: MaterialApp(
          theme: TashilTheme.light(),
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: DailySalesReportScreen(
              now: () =>
                  DateTime.fromMillisecondsSinceEpoch(_fixedNowMs, isUtc: true),
            ),
          ),
        ),
      );
    }

    testWidgets(
      'renders offline totals, server match row, profit, presets & print',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final printer = _FakePrinter();
        final renderer = _FakeRenderer();
        const matchedServer = ServerDailySummarySnapshot(
          status: ServerDailySummaryStatus.loaded,
          daysCount: 1,
          salesCount: 2,
          returnsCount: 2,
          grossTotal: 28500,
          discountsTotal: 1140,
          taxTotal: 2520,
          salesTotal: 27360,
          returnsTotal: 6840,
          netSalesTotal: 20520,
          costTotal: 12000,
          grossProfit: 6000,
          byPayment: DailySalesPaymentBreakdown(
            cash: 11400,
            card: 6000,
            wallet: 3120,
          ),
        );

        await tester.pumpWidget(
          buildApp(
            canViewProfit: true,
            serverSnapshot: matchedServer,
            printer: printer,
            renderer: renderer,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('تقرير مبيعات اليوم'), findsOneWidget);
        expect(
          find.byKey(const Key('daily_report_totals_card')),
          findsOneWidget,
        );
        expect(find.text('205.20 ج.م'), findsWidgets);
        expect(find.text('2'), findsWidgets);

        expect(
          find.byKey(const Key('daily_report_server_card')),
          findsOneWidget,
        );
        expect(find.text('مطابق مع أرقام الجهاز بالكامل.'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.byKey(const Key('daily_report_profit_card')),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          find.byKey(const Key('daily_report_profit_card')),
          findsOneWidget,
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('daily_report_gross_profit_value')),
              )
              .data,
          '60.00 ج.م',
        );

        await tester.scrollUntilVisible(
          find.byKey(const Key('daily_report_cashiers_card')),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('كريم الكاشير'), findsOneWidget);
        expect(find.text('سارة المدير'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.byKey(const Key('daily_report_preview_btn')),
          -250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('daily_report_preview_btn')));
        await tester.pumpAndSettle();
        expect(find.byType(DailySalesReportPreview), findsOneWidget);
        await tester.tap(
          find.byKey(const Key('daily_report_preview_close_button')),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('daily_report_print_btn')));
        await tester.pumpAndSettle();
        expect(printer.printCalls, 1);
        expect(find.text('تمت طباعة تقرير المبيعات بنجاح.'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('أمس'),
          -250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('أمس'));
        await tester.pumpAndSettle();
        expect(find.textContaining('2026-12-15'), findsOneWidget);
        expect(find.text('50.00 ج.م'), findsWidgets);

        final buttonTexts = tester.widgetList<Text>(
          find.descendant(
            of: find.byWidgetPredicate(
              (w) => w is ButtonStyleButton || w is SegmentedButton,
            ),
            matching: find.byType(Text),
          ),
        );
        for (final t in buttonTexts) {
          final label = (t.data ?? '').trim();
          expect(label.contains('\n'), isFalse);
          expect(label.split(RegExp(r'\s+')).length, lessThanOrEqualTo(2));
          expect(t.maxLines, 1);
          expect(t.softWrap, isFalse);
        }

        // Flush Drift StreamQueryStore 0ms dispose timer cleanly.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
      },
    );

    testWidgets(
      'hides server row when unavailable and hides profit without permission',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          buildApp(
            canViewProfit: false,
            serverSnapshot: const ServerDailySummarySnapshot.unavailable(),
            printer: _FakePrinter(),
            renderer: _FakeRenderer(),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('daily_report_totals_card')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('daily_report_server_card')), findsNothing);
        expect(find.byKey(const Key('daily_report_profit_card')), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
      },
    );

    testWidgets('hides report tile and blocks screen for pos.cancel without '
        'reports.view_sales', (tester) async {
      const voidOnlyRole = Role(
        id: 'supervisor_void_only',
        name: 'مشرف إلغاء فقط',
        isSystem: false,
        permissions: <String>[AppPermission.posSell, AppPermission.posCancel],
        maxDiscountBp: 500,
        createdAtMs: _fixedNowMs,
        updatedAtMs: _fixedNowMs,
      );
      const member = Member(
        id: _cashierBId,
        displayName: 'مشرف بدون تقارير',
        roleId: 'supervisor_void_only',
        status: MemberStatus.active,
        createdAtMs: _fixedNowMs,
        updatedAtMs: _fixedNowMs,
        branchIds: <String>[_branchId],
      );
      final identity = DeviceIdentity(
        companyId: _companyId,
        branchId: _branchId,
        deviceId: _deviceId,
        invoicePrefix: 'D1',
        label: 'SUNMI V3',
        activatedAtMs: _fixedNowMs,
      );

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey<String>('void_only_home'),
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            enabledModulesProvider.overrideWithValue(const <String>{
              AppModule.core,
              AppModule.pos,
              AppModule.reports,
            }),
            deviceActivationProvider.overrideWith(
              () => _StaticActivationNotifier(
                DeviceActivationState.fromIdentity(identity),
              ),
            ),
            memberSessionProvider.overrideWith(
              () => _StaticSessionNotifier(
                const MemberSessionState(activeMember: member),
              ),
            ),
            activeMemberRoleProvider.overrideWith((ref) async => voidOnlyRole),
          ],
          child: MaterialApp(
            theme: TashilTheme.light(),
            home: const Directionality(
              textDirection: TextDirection.rtl,
              child: HomeScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tile MUST be hidden when role only has pos.cancel
      // (no reports.view_sales).
      expect(
        find.byKey(const Key('home_daily_sales_report_tile')),
        findsNothing,
      );

      // Direct screen mount also shows forbidden message (defense in depth)
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey<String>('void_only_screen'),
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            enabledModulesProvider.overrideWithValue(const <String>{
              AppModule.core,
              AppModule.pos,
              AppModule.reports,
            }),
            deviceActivationProvider.overrideWith(
              () => _StaticActivationNotifier(
                DeviceActivationState.fromIdentity(identity),
              ),
            ),
            memberSessionProvider.overrideWith(
              () => _StaticSessionNotifier(
                const MemberSessionState(activeMember: member),
              ),
            ),
            activeMemberRoleProvider.overrideWith((ref) async => voidOnlyRole),
          ],
          child: MaterialApp(
            theme: TashilTheme.light(),
            home: const Directionality(
              textDirection: TextDirection.rtl,
              child: DailySalesReportScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('daily_report_forbidden_message')),
        findsOneWidget,
      );

      // Role WITH reports.view_sales sees the tile
      const reportRole = Role(
        id: 'reports_viewer',
        name: 'مشرف تقارير',
        isSystem: false,
        permissions: <String>[AppPermission.reportsViewSales],
        maxDiscountBp: 0,
        createdAtMs: _fixedNowMs,
        updatedAtMs: _fixedNowMs,
      );
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey<String>('reports_viewer_home'),
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            enabledModulesProvider.overrideWithValue(const <String>{
              AppModule.core,
              AppModule.pos,
              AppModule.reports,
            }),
            deviceActivationProvider.overrideWith(
              () => _StaticActivationNotifier(
                DeviceActivationState.fromIdentity(identity),
              ),
            ),
            memberSessionProvider.overrideWith(
              () => _StaticSessionNotifier(
                const MemberSessionState(
                  activeMember: Member(
                    id: _cashierBId,
                    displayName: 'مشرف تقارير',
                    roleId: 'reports_viewer',
                    status: MemberStatus.active,
                    createdAtMs: _fixedNowMs,
                    updatedAtMs: _fixedNowMs,
                    branchIds: <String>[_branchId],
                  ),
                ),
              ),
            ),
            activeMemberRoleProvider.overrideWith((ref) async => reportRole),
          ],
          child: MaterialApp(
            theme: TashilTheme.light(),
            home: const Directionality(
              textDirection: TextDirection.rtl,
              child: HomeScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('home_daily_sales_report_tile')),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
    });
  });
}
