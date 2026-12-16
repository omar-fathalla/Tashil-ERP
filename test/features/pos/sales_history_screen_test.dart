import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/member_repository.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/member_session_service.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/pin_hasher.dart';
import 'package:tashil_erp/core/auth/role.dart';
import 'package:tashil_erp/core/auth/role_repository.dart';
import 'package:tashil_erp/core/auth/roles_permissions_provider.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/database/sync_state_keys.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/printing/fake_receipt_printer.dart';
import 'package:tashil_erp/core/printing/printing_provider.dart';
import 'package:tashil_erp/core/printing/receipt_document.dart';
import 'package:tashil_erp/core/printing/receipt_renderer.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';
import 'package:tashil_erp/features/pos/data/sales_service.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';
import 'package:tashil_erp/features/pos/presentation/sales_history_screen.dart';

// 2026-12-16 10:00 UTC => 12:00 Cairo => businessDay 20261216
const _todayMs = 1797415200000;
// 2026-12-15 10:00 UTC => 12:00 Cairo => businessDay 20261215
const _yesterdayMs = 1797328800000;
const _companyId = '01J0000000C0MPANY000000001';
const _branchId = '01J0000000BRANCH0000000001';
const _deviceId = '01J0000000DEV1CE0000000001';
const _ownerId = '01J0000000MEMBER0000000001';
const _cashierId = '01J0000000MEMBER0000000002';
const _unitPiece = '01J0000000VN1T000000000001';
const _prodMilk = '01J0000000PR0DVCT000000001';

final _testIdentity = DeviceIdentity(
  companyId: _companyId,
  branchId: _branchId,
  branchName: 'فرع المعادي',
  deviceId: _deviceId,
  invoicePrefix: 'D1',
  label: 'SUNMI V3 #1',
  activatedAtMs: _todayMs,
);

class _FixedDeviceActivationNotifier extends DeviceActivationNotifier {
  @override
  DeviceActivationState build() =>
      DeviceActivationState.fromIdentity(_testIdentity);
}

class _FixedMemberSessionNotifier extends MemberSessionNotifier {
  new(this._member, this._allMembers);
  final Member _member;
  final List<Member> _allMembers;

  @override
  MemberSessionState build() => MemberSessionState(
    members: _allMembers,
    activeMember: _member,
    selectedMemberId: _member.id,
    deviceActivated: true,
    isLoading: false,
  );
}

class _StubReceiptRenderer extends ReceiptRenderer {
  final List<ReceiptDocument> renderedDocs = <ReceiptDocument>[];

  @override
  Future<ReceiptRasterResult> renderDocument(
    ReceiptDocument document, {
    double width = 384,
    double pixelRatio = 1.0,
    ThemeData? theme,
  }) async {
    renderedDocs.add(document);
    return ReceiptRasterResult(
      pngBytes: Uint8List.fromList(<int>[137, 80, 78, 71]),
      widthPx: 384,
      heightPx: 480,
      renderDuration: const Duration(milliseconds: 5),
    );
  }
}

Future<
  ({
    Member owner,
    Member cashier,
    List<Role> roles,
    CommittedSale yesterdaySale,
    CommittedSale todaySale,
  })
>
_seedSalesHistoryDb(AppDatabase db) async {
  await db
      .into(db.company)
      .insert(
        CompanyCompanion.insert(
          id: _companyId,
          code: 'TASHIL',
          legalName: 'شركة تسهيل للتجارة',
          tradeName: 'ماركت تسهيل',
          pricesIncludeVat: const Value(true),
          defaultVatRateBp: const Value(1400),
          createdAt: _yesterdayMs,
          updatedAt: _yesterdayMs,
        ),
      );
  await db
      .into(db.branches)
      .insert(
        BranchesCompanion.insert(
          id: _branchId,
          name: 'فرع المعادي',
          code: 'MAADI',
          revision: 1,
          createdAt: _yesterdayMs,
          updatedAt: _yesterdayMs,
        ),
      );
  await db
      .into(db.syncState)
      .insert(
        SyncStateCompanion.insert(
          key: SyncStateKeys.invoicePrefix,
          value: 'D1',
          updatedAt: _yesterdayMs,
        ),
        mode: InsertMode.insertOrReplace,
      );

  final roles = <Role>[
    for (final template in kSystemRoles)
      Role.fromSystemTemplate(template, _yesterdayMs),
  ];
  for (final role in kSystemRoles) {
    await db
        .into(db.roles)
        .insert(
          RolesCompanion.insert(
            id: role.id,
            name: role.name,
            isSystem: const Value(true),
            permissionsJson: Value(
              '[${role.permissions.map((p) => '"$p"').join(',')}]',
            ),
            maxDiscountBp: Value(role.maxDiscountBp),
            revision: 1,
            createdAt: _yesterdayMs,
            updatedAt: _yesterdayMs,
          ),
        );
  }

  final ownerPinHash = hashPin('1234', iterations: kMinPinIterations);
  final cashierPinHash = hashPin('5678', iterations: kMinPinIterations);
  final owner = Member(
    id: _ownerId,
    displayName: 'محمد المدير',
    roleId: SystemRoleId.owner,
    branchIds: const [_branchId],
    pinHash: ownerPinHash,
    status: MemberStatus.active,
    createdAtMs: _yesterdayMs,
    updatedAtMs: _yesterdayMs,
  );
  final cashier = Member(
    id: _cashierId,
    displayName: 'كريم الكاشير',
    roleId: SystemRoleId.cashier,
    branchIds: const [_branchId],
    pinHash: cashierPinHash,
    status: MemberStatus.active,
    createdAtMs: _yesterdayMs,
    updatedAtMs: _yesterdayMs,
  );
  await db
      .into(db.members)
      .insert(
        MembersCompanion.insert(
          id: owner.id,
          displayName: owner.displayName,
          roleId: owner.roleId,
          branchIdsJson: const Value('["$_branchId"]'),
          pinHash: Value(ownerPinHash),
          revision: 1,
          createdAt: _yesterdayMs,
          updatedAt: _yesterdayMs,
        ),
      );
  await db
      .into(db.members)
      .insert(
        MembersCompanion.insert(
          id: cashier.id,
          displayName: cashier.displayName,
          roleId: cashier.roleId,
          branchIdsJson: const Value('["$_branchId"]'),
          pinHash: Value(cashierPinHash),
          revision: 1,
          createdAt: _yesterdayMs,
          updatedAt: _yesterdayMs,
        ),
      );

  await db
      .into(db.shifts)
      .insert(
        ShiftsCompanion.insert(
          id: '01J0000000SH1FT00000000001',
          branchId: _branchId,
          deviceId: _deviceId,
          deviceSeq: 0,
          deviceTime: _yesterdayMs,
          businessDay: '20261215',
          createdBy: _cashierId,
          payloadHash: 'seed_shift_hash',
          cashierName: cashier.displayName,
          openingCash: 0,
        ),
      );

  await db
      .into(db.units)
      .insert(
        UnitsCompanion.insert(
          id: _unitPiece,
          name: 'قطعة',
          decimals: const Value(0),
          revision: 1,
          createdAt: _yesterdayMs,
          updatedAt: _yesterdayMs,
        ),
      );
  await db
      .into(db.products)
      .insert(
        ProductsCompanion.insert(
          id: _prodMilk,
          name: 'لبن جهينة 1 لتر',
          baseUnitId: _unitPiece,
          sellingPrice: 4500,
          costPrice: const Value(3500),
          allowNegativeStock: const Value(true),
          revision: 1,
          createdAt: _yesterdayMs,
          updatedAt: _yesterdayMs,
        ),
      );
  await db
      .into(db.customers)
      .insert(
        CustomersCompanion.insert(
          id: kCashCustomerId,
          name: kCashCustomerName,
          phone: '',
          revision: 1,
          createdAt: _yesterdayMs,
          updatedAt: _yesterdayMs,
        ),
      );

  final yesterdayService = SalesService(
    db,
    enabledModules: () => AppModule.all,
    now: () => DateTime.fromMillisecondsSinceEpoch(_yesterdayMs, isUtc: true),
  );
  final yesterdaySale = await yesterdayService.commitSale(
    branchId: _branchId,
    deviceId: _deviceId,
    createdBy: _cashierId,
    lines: const <SaleLineInput>[
      SaleLineInput(productId: _prodMilk, quantityMilli: 1000),
    ],
    payments: const <SalePaymentInput>[
      SalePaymentInput(method: SalePaymentMethod.cash, amount: 5000),
    ],
  );

  final todayService = SalesService(
    db,
    enabledModules: () => AppModule.all,
    now: () => DateTime.fromMillisecondsSinceEpoch(_todayMs, isUtc: true),
  );
  final todaySale = await todayService.commitSale(
    branchId: _branchId,
    deviceId: _deviceId,
    createdBy: _cashierId,
    lines: const <SaleLineInput>[
      SaleLineInput(productId: _prodMilk, quantityMilli: 2000),
    ],
    payments: const <SalePaymentInput>[
      SalePaymentInput(
        method: SalePaymentMethod.wallet,
        amount: 9000,
        reference: 'InstaPay',
      ),
    ],
  );

  return (
    owner: owner,
    cashier: cashier,
    roles: roles,
    yesterdaySale: yesterdaySale,
    todaySale: todaySale,
  );
}

Widget _buildHistoryHarness({
  required AppDatabase db,
  required Member activeMember,
  required List<Member> allMembers,
  required List<Role> roles,
  required _StubReceiptRenderer renderer,
  required FakeReceiptPrinter printer,
}) {
  final memberRepo = InMemoryMemberRepository(allMembers);
  final sessionService = MemberSessionService(
    repository: memberRepo,
    lockoutStore: InMemoryPinLockoutStore(),
    now: () => DateTime.fromMillisecondsSinceEpoch(_todayMs, isUtc: true),
    hashIterations: kMinPinIterations,
    pinVerifier: (pin, encoded) async => verifyPin(pin, encoded),
  );

  return ProviderScope(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      clockProvider.overrideWithValue(
        () => DateTime.fromMillisecondsSinceEpoch(_todayMs, isUtc: true),
      ),
      enabledModulesProvider.overrideWithValue(AppModule.all),
      deviceActivationProvider.overrideWith(_FixedDeviceActivationNotifier.new),
      memberRepositoryProvider.overrideWithValue(memberRepo),
      roleRepositoryProvider.overrideWithValue(InMemoryRoleRepository(roles)),
      sensitiveAuditRepositoryProvider.overrideWithValue(
        InMemorySensitiveAuditRepository(),
      ),
      memberSessionServiceProvider.overrideWithValue(sessionService),
      memberSessionProvider.overrideWith(
        () => _FixedMemberSessionNotifier(activeMember, allMembers),
      ),
      receiptRendererProvider.overrideWithValue(renderer),
      receiptPrinterProvider.overrideWithValue(printer),
    ],
    child: MaterialApp(
      locale: TashilLocale.arabic,
      supportedLocales: TashilLocale.supported,
      localizationsDelegates: TashilLocale.delegates,
      theme: TashilTheme.light(),
      home: const SalesHistoryScreen(),
    ),
  );
}

Future<void> _disposeTree(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(Duration.zero);
}

void main() {
  group('SalesService.extractInvoiceNoFromQuery', () {
    test('extracts invoice number from raw text and receipt QR URIs', () {
      expect(SalesService.extractInvoiceNoFromQuery('  D1-0001  '), 'D1-0001');
      expect(
        SalesService.extractInvoiceNoFromQuery(
          'tashil://inv/POS1-20261216-0042?id=01J&total=20000',
        ),
        'POS1-20261216-0042',
      );
      expect(SalesService.extractInvoiceNoFromQuery('   '), '');
    });
  });

  group('SalesHistoryScreen (TAS2-25)', () {
    testWidgets(
      'shows today invoices by default, filters by range and invoice number, '
      'and reprints an old invoice with نسخة watermark',
      (tester) async {
        tester.view.physicalSize = const Size(720, 1600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final seeded = await _seedSalesHistoryDb(db);
        final renderer = _StubReceiptRenderer();
        final printer = FakeReceiptPrinter();

        await tester.pumpWidget(
          _buildHistoryHarness(
            db: db,
            activeMember: seeded.cashier,
            allMembers: [seeded.owner, seeded.cashier],
            roles: seeded.roles,
            renderer: renderer,
            printer: printer,
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        // Default `اليوم` shows today's sale and excludes yesterday's sale.
        expect(
          find.byKey(Key('sale_history_card_${seeded.todaySale.id}')),
          findsOneWidget,
        );
        expect(
          find.byKey(Key('sale_history_card_${seeded.yesterdaySale.id}')),
          findsNothing,
        );

        // Switch to `الكل` -> reveals both invoices, then back to `اليوم`.
        await tester.tap(find.text('الكل'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(Key('sale_history_card_${seeded.yesterdaySale.id}')),
          findsOneWidget,
        );
        await tester.tap(find.text('اليوم'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(Key('sale_history_card_${seeded.yesterdaySale.id}')),
          findsNothing,
        );

        // Entering yesterday's QR URI while on `اليوم` auto-switches to `الكل`
        // and resolves yesterday's invoice directly via SQL WHERE before LIMIT.
        await tester.enterText(
          find.byKey(const Key('sales_history_search_field')),
          'tashil://inv/${seeded.yesterdaySale.invoiceNo}?total=4500',
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(Key('sale_history_card_${seeded.yesterdaySale.id}')),
          findsOneWidget,
        );
        expect(
          find.byKey(Key('sale_history_card_${seeded.todaySale.id}')),
          findsNothing,
        );

        // SQL WHERE applies before LIMIT (limit: 1 still finds older sale).
        final limitedSearch = await tester.runAsync(
          () => SalesService(db)
              .watchSales(
                branchId: _branchId,
                searchQuery: seeded.yesterdaySale.invoiceNo,
                limit: 1,
              )
              .first,
        );
        expect(limitedSearch, hasLength(1));
        expect(limitedSearch!.single.id, seeded.yesterdaySale.id);

        // Tap old invoice -> opens details -> tap `إعادة طباعة` -> copy print!
        await tester.tap(
          find.byKey(Key('sale_history_card_${seeded.yesterdaySale.id}')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('sale_details_panel')), findsOneWidget);

        await tester.tap(find.byKey(const Key('sale_detail_reprint_button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('sale_receipt_preview_sheet')),
          findsOneWidget,
        );
        expect(find.text('*** نسخة ***'), findsOneWidget);

        await tester.tap(find.byKey(const Key('receipt_preview_print_button')));
        await tester.pumpAndSettle();
        expect(printer.printedBitmaps, hasLength(1));
        expect(renderer.renderedDocs.single.bannerText, 'نسخة');
        // Original sales table untouched (still 2 rows).
        expect(await db.select(db.sales).get(), hasLength(2));

        await _disposeTree(tester);
      },
    );

    testWidgets(
      'manager voids invoice with mandatory reason via SalesService.voidSale '
      'and restores stock without mutating sales',
      (tester) async {
        tester.view.physicalSize = const Size(720, 1600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final seeded = await _seedSalesHistoryDb(db);
        final renderer = _StubReceiptRenderer();
        final printer = FakeReceiptPrinter();

        await tester.pumpWidget(
          _buildHistoryHarness(
            db: db,
            activeMember: seeded.owner,
            allMembers: [seeded.owner, seeded.cashier],
            roles: seeded.roles,
            renderer: renderer,
            printer: printer,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(Key('sale_history_card_${seeded.todaySale.id}')),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('sale_detail_void_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('sale_void_dialog')), findsOneWidget);

        // Submitting empty reason is blocked.
        await tester.tap(find.byKey(const Key('sale_void_confirm_button')));
        await tester.pumpAndSettle();
        expect(find.text('سبب إلغاء الفاتورة مطلوب.'), findsOneWidget);

        // Tap quick reason chip `خطأ إدخال` and confirm void.
        await tester.tap(find.text('خطأ إدخال'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('sale_void_confirm_button')));
        await tester.pumpAndSettle();

        // Immutable `sale_returns` (kind='void') written + positive restock.
        final returns = await db.select(db.saleReturns).get();
        expect(returns, hasLength(1));
        expect(returns.first.kind, 'void');
        expect(returns.first.saleId, seeded.todaySale.id);
        expect(returns.first.reason, 'خطأ إدخال');
        expect(returns.first.restock, isTrue);

        final movements = await db.select(db.localStockMovements).get();
        final restockMov = movements.where(
          (m) => m.sourceType == 'SALE_RETURN',
        );
        expect(restockMov, hasLength(1));
        expect(restockMov.first.quantityMilli, 2000);

        // Live details sheet shows voided banner & hides void button.
        expect(
          find.byKey(const Key('sale_detail_voided_banner')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('sale_detail_void_button')), findsNothing);

        await _disposeTree(tester);
      },
    );

    testWidgets(
      'cashier cannot self-void and must authenticate via Manager PIN Override',
      (tester) async {
        tester.view.physicalSize = const Size(720, 1600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final seeded = await _seedSalesHistoryDb(db);
        final renderer = _StubReceiptRenderer();
        final printer = FakeReceiptPrinter();

        await tester.pumpWidget(
          _buildHistoryHarness(
            db: db,
            activeMember: seeded.cashier,
            allMembers: [seeded.owner, seeded.cashier],
            roles: seeded.roles,
            renderer: renderer,
            printer: printer,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(Key('sale_history_card_${seeded.todaySale.id}')),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('sale_detail_void_button')));
        await tester.pumpAndSettle();

        // Manager PIN Override dialog opens; void dialog is NOT open yet!
        expect(find.byKey(const Key('sale_void_dialog')), findsNothing);
        expect(
          find.byKey(const Key('manager_pin_override_dialog')),
          findsOneWidget,
        );

        // Authorize with Owner PIN (1234).
        await tester.enterText(
          find.byKey(const Key('override_pin_field')),
          '1234',
        );
        await tester.tap(find.byKey(const Key('override_confirm_button')));
        await tester.pumpAndSettle();

        // Now Void dialog opens; enter reason and confirm.
        expect(find.byKey(const Key('sale_void_dialog')), findsOneWidget);
        await tester.enterText(
          find.byKey(const Key('sale_void_reason_field')),
          'تراجع العميل',
        );
        await tester.tap(find.byKey(const Key('sale_void_confirm_button')));
        await tester.pumpAndSettle();

        final returns = await db.select(db.saleReturns).get();
        expect(returns, hasLength(1));
        expect(returns.first.approvedBy, _ownerId);
        expect(returns.first.createdBy, _cashierId);
        expect(returns.first.reason, 'تراجع العميل');

        await _disposeTree(tester);
      },
    );

    testWidgets('wide 900dp layout renders master-detail side by side', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1800, 1200);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final seeded = await _seedSalesHistoryDb(db);

      await tester.pumpWidget(
        _buildHistoryHarness(
          db: db,
          activeMember: seeded.owner,
          allMembers: [seeded.owner, seeded.cashier],
          roles: seeded.roles,
          renderer: _StubReceiptRenderer(),
          printer: FakeReceiptPrinter(),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(
        find.byKey(Key('sale_history_card_${seeded.todaySale.id}')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('sale_details_panel')), findsOneWidget);

      await _disposeTree(tester);
    });
  });
}
