import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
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
import 'package:tashil_erp/core/database/arabic_fts.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/database/sync_state_keys.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/printing/printing_provider.dart';
import 'package:tashil_erp/core/printing/receipt_document.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/core/printing/receipt_renderer.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';
import 'package:tashil_erp/features/pos/domain/cart_models.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';
import 'package:tashil_erp/features/pos/presentation/pos_payment_screen.dart';
import 'package:tashil_erp/features/pos/presentation/pos_provider.dart';
import 'package:tashil_erp/features/pos/presentation/pos_screen.dart';

const _nowMs = 1765879200000; // 2026-12-16 10:00 UTC
const _companyId = '01J0000000C0MPANY000000001';
const _branchId = '01J0000000BRANCH0000000001';
const _deviceId = '01J0000000DEV1CE0000000001';
const _cashierId = '01J0000000MEMBER0000000002';
const _unitPiece = '01J0000000VN1T000000000001';
const _prodMilk = '01J0000000PR0DVCT000000001';
const _prodBread = '01J0000000PR0DVCT000000002';

final _testIdentity = DeviceIdentity(
  companyId: _companyId,
  branchId: _branchId,
  branchName: 'فرع المعادي',
  deviceId: _deviceId,
  invoicePrefix: 'D1',
  label: 'SUNMI V3 #1',
  activatedAtMs: _nowMs,
);

class _StubDeviceActivationNotifier extends DeviceActivationNotifier {
  new(this._state);
  final DeviceActivationState _state;

  @override
  DeviceActivationState build() => _state;
}

class _StubMemberSessionNotifier extends MemberSessionNotifier {
  new(this._state);
  final MemberSessionState _state;

  @override
  MemberSessionState build() => _state;
}

class _RecordingReceiptRenderer extends ReceiptRenderer {
  final List<ReceiptDocument> renderedDocuments = <ReceiptDocument>[];
  bool failNextRender = false;

  @override
  Future<ReceiptRasterResult> renderDocument(
    ReceiptDocument document, {
    double width = 384,
    double pixelRatio = 1.0,
    ThemeData? theme,
  }) async {
    if (failNextRender) {
      throw StateError('Simulated receipt raster failure');
    }
    renderedDocuments.add(document);
    return ReceiptRasterResult(
      pngBytes: Uint8List.fromList(<int>[137, 80, 78, 71]),
      widthPx: 384,
      heightPx: 420,
      renderDuration: const Duration(milliseconds: 5),
    );
  }
}

class _StubReceiptPrinter implements ReceiptPrinter {
  bool failNextPrint = false;
  ReceiptPrinterStatus failStatus = ReceiptPrinterStatus.outOfPaper;
  int printCount = 0;
  int feedCount = 0;
  int cutCount = 0;

  @override
  Future<ReceiptPrinterStatus> status() async =>
      failNextPrint ? failStatus : ReceiptPrinterStatus.ready;

  @override
  Future<void> printBitmap(Uint8List pngBytes) async {
    if (failNextPrint) {
      throw PrinterException(status: failStatus, messageAr: failStatus.labelAr);
    }
    printCount++;
  }

  @override
  Future<void> feed({int lines = 3}) async {
    feedCount++;
  }

  @override
  Future<void> cut() async {
    cutCount++;
  }
}

Future<({Member cashier, List<Role> roles})> _seedPaymentDb(
  AppDatabase db,
) async {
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
          createdAt: _nowMs,
          updatedAt: _nowMs,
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
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.syncState)
      .insert(
        SyncStateCompanion.insert(
          key: SyncStateKeys.invoicePrefix,
          value: 'D1',
          updatedAt: _nowMs,
        ),
        mode: InsertMode.insertOrReplace,
      );

  final roles = <Role>[
    for (final template in kSystemRoles)
      Role.fromSystemTemplate(template, _nowMs),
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
            createdAt: _nowMs,
            updatedAt: _nowMs,
          ),
        );
  }

  final pinHash = hashPin('5678', iterations: kMinPinIterations);
  final cashier = Member(
    id: _cashierId,
    displayName: 'كريم الكاشير',
    roleId: SystemRoleId.cashier,
    branchIds: const [_branchId],
    pinHash: pinHash,
    status: MemberStatus.active,
    createdAtMs: _nowMs,
    updatedAtMs: _nowMs,
  );
  await db
      .into(db.members)
      .insert(
        MembersCompanion.insert(
          id: cashier.id,
          displayName: cashier.displayName,
          roleId: cashier.roleId,
          branchIdsJson: const Value('["$_branchId"]'),
          pinHash: Value(pinHash),
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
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
          deviceTime: _nowMs,
          businessDay: '20261216',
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
          createdAt: _nowMs,
          updatedAt: _nowMs,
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
          minStockMilli: const Value(5000),
          allowNegativeStock: const Value(true),
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.products)
      .insert(
        ProductsCompanion.insert(
          id: _prodBread,
          name: 'خبز بلدي كيس',
          baseUnitId: _unitPiece,
          sellingPrice: 3000,
          costPrice: const Value(2000),
          minStockMilli: const Value(5000),
          allowNegativeStock: const Value(true),
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.stockSnapshot)
      .insert(
        StockSnapshotCompanion.insert(
          branchId: _branchId,
          productId: _prodMilk,
          quantityMilli: const Value(20000),
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.stockSnapshot)
      .insert(
        StockSnapshotCompanion.insert(
          branchId: _branchId,
          productId: _prodBread,
          quantityMilli: const Value(0),
          updatedAt: _nowMs,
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
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );

  await ProductsFtsIndex(db).rebuildFromProducts();
  return (cashier: cashier, roles: roles);
}

PosCartState _sampleCart({bool includeOutOfStockBread = false}) {
  return PosCartState(
    lines: <PosCartLine>[
      const PosCartLine(
        productId: _prodMilk,
        productName: 'لبن جهينة 1 لتر',
        unitName: 'قطعة',
        unitFactorMilli: 1000,
        quantityMilli: 2000, // 90.00 EGP
        catalogUnitPrice: 4500,
        unitPrice: 4500,
        vatRateBp: 1400,
        availableStockMilli: 20000,
      ),
      if (includeOutOfStockBread)
        const PosCartLine(
          productId: _prodBread,
          productName: 'خبز بلدي كيس',
          unitName: 'قطعة',
          unitFactorMilli: 1000,
          quantityMilli: 1000, // 30.00 EGP (stock goes -1)
          catalogUnitPrice: 3000,
          unitPrice: 3000,
          vatRateBp: 1400,
          availableStockMilli: 0,
        ),
    ],
  );
}

Widget _buildPaymentHarness({
  required AppDatabase db,
  required Member cashier,
  required List<Role> roles,
  required _RecordingReceiptRenderer renderer,
  required _StubReceiptPrinter printer,
  required Widget home,
  Override? receiptPrinterOverride,
}) {
  final memberRepo = InMemoryMemberRepository([cashier]);
  final roleRepo = InMemoryRoleRepository(roles);
  final sessionService = MemberSessionService(
    repository: memberRepo,
    lockoutStore: InMemoryPinLockoutStore(),
    now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
    hashIterations: kMinPinIterations,
    pinVerifier: (pin, encoded) async => verifyPin(pin, encoded),
  );

  return ProviderScope(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      clockProvider.overrideWithValue(
        () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
      ),
      enabledModulesProvider.overrideWithValue(AppModule.all),
      memberRepositoryProvider.overrideWithValue(memberRepo),
      roleRepositoryProvider.overrideWithValue(roleRepo),
      memberSessionServiceProvider.overrideWithValue(sessionService),
      deviceActivationProvider.overrideWith(
        () => _StubDeviceActivationNotifier(
          DeviceActivationState.fromIdentity(_testIdentity),
        ),
      ),
      memberSessionProvider.overrideWith(
        () => _StubMemberSessionNotifier(
          MemberSessionState(
            members: [cashier],
            activeMember: cashier,
            selectedMemberId: cashier.id,
            deviceActivated: true,
            isLoading: false,
          ),
        ),
      ),
      receiptRendererProvider.overrideWithValue(renderer),
      receiptPrinterOverride ??
          receiptPrinterProvider.overrideWithValue(printer),
    ],
    child: MaterialApp(
      locale: TashilLocale.arabic,
      supportedLocales: TashilLocale.supported,
      localizationsDelegates: TashilLocale.delegates,
      theme: TashilTheme.light(),
      home: home,
    ),
  );
}

Future<void> _disposeTree(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(Duration.zero);
}

void main() {
  group('PosPaymentScreen (TAS2-23)', () {
    testWidgets(
      'cash quick-denomination (200 EGP) computes change, commits sale + '
      'movements + outbox, clears cart, and prints receipt on SUNMI V3 360dp',
      (tester) async {
        tester.view.physicalSize = const Size(720, 1600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final seeded = await _seedPaymentDb(db);
        final renderer = _RecordingReceiptRenderer();
        final printer = _StubReceiptPrinter();

        CommittedSale? completedSale;
        final cart = _sampleCart(); // 90.00 EGP

        await tester.pumpWidget(
          _buildPaymentHarness(
            db: db,
            cashier: seeded.cashier,
            roles: seeded.roles,
            renderer: renderer,
            printer: printer,
            home: PosPaymentScreen(
              cart: cart,
              onSaleCompleted: (sale) => completedSale = sale,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('pos_payment_screen')), findsOneWidget);

        // Tap quick denomination 200 EGP on a 90.00 EGP invoice -> 110 change.
        await tester.tap(find.byKey(const Key('pos_quick_denom_200')));
        await tester.pumpAndSettle();

        expect(find.text('200.00 ج.م'), findsOneWidget);
        expect(find.text('110.00 ج.م'), findsOneWidget);

        // One-tap Commit & Print (`حفظ وطباعة`).
        await tester.tap(find.byKey(const Key('pos_commit_and_print_button')));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(completedSale, isNotNull);
        expect(completedSale!.total, 9000);
        expect(completedSale!.paidTotal, 20000);
        expect(completedSale!.changeDue, 11000);

        // Verify Drift atomic persistence: 1 sale + 1 movement + 1 outbox row.
        final salesRows = await db.select(db.sales).get();
        final movRows = await db.select(db.localStockMovements).get();
        final outboxRows = await db.select(db.syncOutbox).get();
        expect(salesRows, hasLength(1));
        expect(movRows, hasLength(1));
        expect(movRows.first.quantityMilli, -2000);
        expect(outboxRows, hasLength(1));

        // Verify thermal print ran once with exact change (non-copy receipt).
        expect(printer.printCount, 1);
        expect(printer.cutCount, 1);
        expect(renderer.renderedDocuments, hasLength(1));
        expect(renderer.renderedDocuments.first.changePiastres, 11000);
        expect(renderer.renderedDocuments.first.bannerText, isNull);

        // Verify post-commit screen shows invoice no, change, printed status.
        expect(
          find.byKey(const Key('pos_payment_completed_screen')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('pos_print_status_printed')),
          findsOneWidget,
        );
        expect(find.text('110.00 ج.م'), findsOneWidget);

        // Tapping `إعادة طباعة` prints a copy receipt without duplicating sale.
        await tester.tap(find.byKey(const Key('pos_reprint_button')));
        await tester.pumpAndSettle();
        expect(printer.printCount, 2);
        expect(renderer.renderedDocuments, hasLength(2));
        expect(renderer.renderedDocuments.last.bannerText, 'نسخة');
        expect(await db.select(db.sales).get(), hasLength(1));

        await _disposeTree(tester);
      },
    );

    testWidgets(
      'wallet payment (Vodafone Cash + reference) records wallet tender with '
      'negative-stock warning and no external integration',
      (tester) async {
        tester.view.physicalSize = const Size(720, 1600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final seeded = await _seedPaymentDb(db);
        final renderer = _RecordingReceiptRenderer();
        final printer = _StubReceiptPrinter();

        CommittedSale? completedSale;
        // 90 + 30 = 120.00 EGP; bread has 0 stock (allowNegativeStock=true).
        final cart = _sampleCart(includeOutOfStockBread: true);

        await tester.pumpWidget(
          _buildPaymentHarness(
            db: db,
            cashier: seeded.cashier,
            roles: seeded.roles,
            renderer: renderer,
            printer: printer,
            home: PosPaymentScreen(
              cart: cart,
              onSaleCompleted: (sale) => completedSale = sale,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Switch to Wallet (`محفظة`) -> select `فودافون كاش` + ref.
        await tester.tap(find.text('محفظة'));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('pos_wallet_vodafoneCash')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('pos_payment_reference_field')),
          '9912',
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('pos_commit_and_print_button')));
        await tester.pumpAndSettle();

        expect(completedSale, isNotNull);
        expect(completedSale!.total, 12000);
        expect(completedSale!.changeDue, 0);
        expect(completedSale!.payments, hasLength(1));
        expect(completedSale!.payments.first.method, SalePaymentMethod.wallet);
        expect(completedSale!.payments.first.amount, 12000);
        expect(completedSale!.payments.first.reference, 'فودافون كاش · 9912');
        expect(completedSale!.negativeStockProductIds, contains(_prodBread));
        expect(
          find.byKey(const Key('pos_completed_negative_stock_warning')),
          findsOneWidget,
        );

        await _disposeTree(tester);
      },
    );

    testWidgets(
      'split payment (50 EGP Card + 100 EGP Cash on 90 EGP invoice) commits '
      'both tenders with 60 EGP change due on wide layout',
      (tester) async {
        tester.view.physicalSize = const Size(1800, 1200);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final seeded = await _seedPaymentDb(db);
        final renderer = _RecordingReceiptRenderer();
        final printer = _StubReceiptPrinter();

        CommittedSale? completedSale;

        await tester.pumpWidget(
          _buildPaymentHarness(
            db: db,
            cashier: seeded.cashier,
            roles: seeded.roles,
            renderer: renderer,
            printer: printer,
            home: PosPaymentScreen(
              cart: _sampleCart(), // 90.00 EGP
              onSaleCompleted: (sale) => completedSale = sale,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Select Card (`بطاقة`), tap 50 EGP preset, and lock partial tender.
        await tester.tap(find.text('بطاقة'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('pos_quick_denom_50')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('pos_add_split_tender_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('pos_split_tenders_list')), findsOneWidget);

        // Auto-switched to Cash (40 EGP remaining); tap 100 EGP -> 60 change.
        await tester.tap(find.byKey(const Key('pos_quick_denom_100')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('pos_commit_and_print_button')));
        await tester.pumpAndSettle();

        expect(completedSale, isNotNull);
        expect(completedSale!.payments, hasLength(2));
        expect(completedSale!.payments[0].method, SalePaymentMethod.card);
        expect(completedSale!.payments[0].amount, 5000);
        expect(completedSale!.payments[1].method, SalePaymentMethod.cash);
        expect(completedSale!.payments[1].amount, 10000);
        expect(completedSale!.changeDue, 6000);

        await _disposeTree(tester);
      },
    );

    testWidgets(
      'Commit, then print: printer out-of-paper keeps sale saved, shows error, '
      'and reprint succeeds without duplicating the sale',
      (tester) async {
        tester.view.physicalSize = const Size(720, 1600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final seeded = await _seedPaymentDb(db);
        final renderer = _RecordingReceiptRenderer();
        final printer = _StubReceiptPrinter()..failNextPrint = true;

        await tester.pumpWidget(
          _buildPaymentHarness(
            db: db,
            cashier: seeded.cashier,
            roles: seeded.roles,
            renderer: renderer,
            printer: printer,
            home: PosPaymentScreen(cart: _sampleCart()),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('pos_commit_and_print_button')));
        await tester.pumpAndSettle();

        // Sale is committed once even though print failed!
        expect(await db.select(db.sales).get(), hasLength(1));
        expect(printer.printCount, 0);
        expect(
          find.byKey(const Key('pos_print_status_failed')),
          findsOneWidget,
        );
        expect(find.textContaining('نفاد الورق'), findsOneWidget);

        // Cashier loads new paper roll and taps `إعادة طباعة`.
        printer.failNextPrint = false;
        await tester.tap(find.byKey(const Key('pos_reprint_button')));
        await tester.pumpAndSettle();

        expect(printer.printCount, 1);
        expect(
          find.byKey(const Key('pos_print_status_printed')),
          findsOneWidget,
        );
        // Still original receipt (first successful print) & still 1 sale row!
        expect(renderer.renderedDocuments.last.bannerText, isNull);
        expect(await db.select(db.sales).get(), hasLength(1));

        await _disposeTree(tester);
      },
    );

    testWidgets(
      'PosScreen default checkout opens PosPaymentScreen, commits, clears '
      'cart, and returns to empty catalog on New Sale',
      (tester) async {
        tester.view.physicalSize = const Size(720, 1600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final seeded = await _seedPaymentDb(db);
        final renderer = _RecordingReceiptRenderer();
        final printer = _StubReceiptPrinter();

        await tester.pumpWidget(
          _buildPaymentHarness(
            db: db,
            cashier: seeded.cashier,
            roles: seeded.roles,
            renderer: renderer,
            printer: printer,
            home: const PosScreen(),
          ),
        );
        await tester.pumpAndSettle();

        // Tap Milk in catalog to add to cart (45.00 EGP).
        await tester.tap(find.byKey(const Key('pos_product_card_$_prodMilk')));
        await tester.pumpAndSettle();

        // Tap Pay (`دفع`) -> navigates directly to PosPaymentScreen.
        await tester.tap(find.text('دفع'));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('pos_payment_screen')), findsOneWidget);

        // Tap 50 EGP quick bill -> 5.00 EGP change, then Commit & Print.
        await tester.tap(find.byKey(const Key('pos_quick_denom_50')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('pos_commit_and_print_button')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('pos_payment_completed_screen')),
          findsOneWidget,
        );
        expect(await db.select(db.sales).get(), hasLength(1));

        // Tap `بيع جديد` -> returns to PosScreen with an empty cart.
        await tester.tap(find.byKey(const Key('pos_new_sale_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('pos_screen')), findsOneWidget);
        final container = ProviderScope.containerOf(
          tester.element(find.byKey(const Key('pos_screen'))),
        );
        expect(container.read(posCartProvider).isEmpty, isTrue);

        await _disposeTree(tester);
      },
    );

    testWidgets(
      'keypad digits, decimal, backspace, exact button, split remove, '
      'non-cash overpayment error, and stock error keep cart intact',
      (tester) async {
        tester.view.physicalSize = const Size(720, 1600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final seeded = await _seedPaymentDb(db);
        // Mark bread strict no negative stock so commit throws
        // InsufficientStockException.
        await (db.update(db.products)..where((t) => t.id.equals(_prodBread)))
            .write(const ProductsCompanion(allowNegativeStock: Value(false)));

        final renderer = _RecordingReceiptRenderer();
        final printer = _StubReceiptPrinter();

        await tester.pumpWidget(
          _buildPaymentHarness(
            db: db,
            cashier: seeded.cashier,
            roles: seeded.roles,
            renderer: renderer,
            printer: printer,
            home: PosPaymentScreen(
              cart: _sampleCart(includeOutOfStockBread: true), // 120.00 EGP
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Type 50.5 on NumericKeypad -> partial tender, add split, then remove.
        await tester.tap(find.text('5'));
        await tester.pump();
        await tester.tap(find.text('0'));
        await tester.pump();
        await tester.tap(find.text('.'));
        await tester.pump();
        await tester.tap(find.text('5'));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('pos_add_split_tender_button')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('pos_add_split_tender_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('pos_split_remove_0')), findsOneWidget);

        await tester.tap(find.byKey(const Key('pos_split_remove_0')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('pos_split_tenders_list')), findsNothing);

        // Switch to Wallet & overpay via keypad -> validation error banner.
        await tester.tap(find.text('محفظة'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('0'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('2'));
        await tester.pump();
        await tester.tap(find.text('0'));
        await tester.pump();
        await tester.tap(find.text('0'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('pos_payment_error_banner')),
          findsOneWidget,
        );

        // Tap `مضبوط` exact button -> resolves error and enables submit.
        await tester.ensureVisible(
          find.byKey(const Key('pos_quick_exact_button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('pos_quick_exact_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('pos_payment_error_banner')), findsNothing);

        // Backspace & restore via exact button.
        await tester.ensureVisible(find.byIcon(Icons.backspace_outlined));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.backspace_outlined));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('pos_quick_exact_button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('pos_quick_exact_button')));
        await tester.pumpAndSettle();

        // Commit fails on strict stock -> shows error banner, no sale written.
        await tester.tap(find.byKey(const Key('pos_commit_and_print_button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('pos_payment_error_banner')),
          findsOneWidget,
        );
        expect(await db.select(db.sales).get(), isEmpty);

        await _disposeTree(tester);
      },
    );

    testWidgets(
      'post-commit callback failure never shows save error, clears cart, and '
      'shows completed screen so sale can never be duplicated',
      (tester) async {
        tester.view.physicalSize = const Size(720, 1600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final seeded = await _seedPaymentDb(db);
        final renderer = _RecordingReceiptRenderer();
        final printer = _StubReceiptPrinter();

        await tester.pumpWidget(
          _buildPaymentHarness(
            db: db,
            cashier: seeded.cashier,
            roles: seeded.roles,
            renderer: renderer,
            printer: printer,
            home: PosPaymentScreen(
              cart: _sampleCart(),
              onSaleCompleted: (_) =>
                  throw StateError('Simulated post-commit listener failure'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Populate cart provider to verify it is cleared after commit.
        final container = ProviderScope.containerOf(
          tester.element(find.byKey(const Key('pos_payment_screen'))),
        );
        container
            .read(posCartProvider.notifier)
            .setCustomer(PosCartCustomer.cashCustomer);

        await tester.tap(find.byKey(const Key('pos_commit_and_print_button')));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const Key('pos_payment_completed_screen')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('pos_payment_screen')), findsNothing);
        expect(find.textContaining('تعذّر حفظ الفاتورة'), findsNothing);
        expect(find.byKey(const Key('pos_reprint_button')), findsOneWidget);
        expect(container.read(posCartProvider).isEmpty, isTrue);
        expect(await db.select(db.sales).get(), hasLength(1));

        await _disposeTree(tester);
      },
    );

    testWidgets(
      'synchronous receipt-build exception leaves printing state via finally, '
      'unlocks PopScope and buttons, and keeps sale saved',
      (tester) async {
        tester.view.physicalSize = const Size(720, 1600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final seeded = await _seedPaymentDb(db);
        final renderer = _RecordingReceiptRenderer();
        final printer = _StubReceiptPrinter();

        await tester.pumpWidget(
          _buildPaymentHarness(
            db: db,
            cashier: seeded.cashier,
            roles: seeded.roles,
            renderer: renderer,
            printer: printer,
            receiptPrinterOverride: receiptPrinterProvider.overrideWith(
              (_) => throw StateError('Simulated printer provider crash'),
            ),
            home: PosPaymentScreen(cart: _sampleCart()),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('pos_commit_and_print_button')));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        // Sale committed once and screen is NOT stuck in `printing`.
        expect(await db.select(db.sales).get(), hasLength(1));
        expect(
          find.byKey(const Key('pos_payment_completed_screen')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('pos_print_status_printing')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('pos_print_status_failed')),
          findsOneWidget,
        );
        expect(find.textContaining('تعذّر حفظ الفاتورة'), findsNothing);

        // Both action buttons and PopScope must be unlocked.
        final reprintBtn = tester.widget<OutlinedButton>(
          find.byKey(const Key('pos_reprint_button')),
        );
        final newSaleBtn = tester.widget<FilledButton>(
          find.byKey(const Key('pos_new_sale_button')),
        );
        final popScope = tester.widget<PopScope>(find.byType(PopScope).first);
        expect(reprintBtn.onPressed, isNotNull);
        expect(newSaleBtn.onPressed, isNotNull);
        expect(popScope.canPop, isTrue);

        await _disposeTree(tester);
      },
    );

    testWidgets(
      'non-PrinterException during render leaves printing state and allows '
      'clean reprint without duplicating sale',
      (tester) async {
        tester.view.physicalSize = const Size(720, 1600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final seeded = await _seedPaymentDb(db);
        final renderer = _RecordingReceiptRenderer()..failNextRender = true;
        final printer = _StubReceiptPrinter();

        await tester.pumpWidget(
          _buildPaymentHarness(
            db: db,
            cashier: seeded.cashier,
            roles: seeded.roles,
            renderer: renderer,
            printer: printer,
            home: PosPaymentScreen(cart: _sampleCart()),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('pos_commit_and_print_button')));
        await tester.pumpAndSettle();

        expect(await db.select(db.sales).get(), hasLength(1));
        expect(printer.printCount, 0);
        expect(
          find.byKey(const Key('pos_print_status_printing')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('pos_print_status_failed')),
          findsOneWidget,
        );

        // Renderer recovers -> tapping `إعادة طباعة` prints without duplicate!
        renderer.failNextRender = false;
        await tester.tap(find.byKey(const Key('pos_reprint_button')));
        await tester.pumpAndSettle();

        expect(printer.printCount, 1);
        expect(
          find.byKey(const Key('pos_print_status_printed')),
          findsOneWidget,
        );
        expect(await db.select(db.sales).get(), hasLength(1));

        await _disposeTree(tester);
      },
    );

    testWidgets('PosScreen clears active barcode-scan SnackBar before pushing '
        'PosPaymentScreen so Commit & Print CTA is never obscured (TAS2-103)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(720, 1600);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final seeded = await _seedPaymentDb(db);
      const testBarcode = '6221155000014';
      await db
          .into(db.productBarcodes)
          .insert(
            ProductBarcodesCompanion.insert(
              barcode: testBarcode,
              productId: _prodMilk,
              revision: const Value(1),
              createdAt: _nowMs,
              updatedAt: _nowMs,
            ),
          );
      final renderer = _RecordingReceiptRenderer();
      final printer = _StubReceiptPrinter();

      await tester.pumpWidget(
        _buildPaymentHarness(
          db: db,
          cashier: seeded.cashier,
          roles: seeded.roles,
          renderer: renderer,
          printer: printer,
          home: const PosScreen(),
        ),
      );
      await tester.pumpAndSettle();

      // Scan barcode -> displays scan confirmation SnackBar at bottom.
      final searchField = find.byKey(const Key('pos_search_field'));
      await tester.enterText(searchField, testBarcode);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(SnackBar), findsOneWidget);

      // Immediately tap Pay while SnackBar is still visible -> PosScreen
      // clears snackbars before pushing PosPaymentScreen.
      await tester.tap(find.byKey(const Key('pos_pay_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('pos_payment_screen')), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);

      // Commit & Print CTA receives pointer hit cleanly with zero overlap.
      await tester.tap(find.byKey(const Key('pos_quick_exact_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pos_commit_and_print_button')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('pos_payment_completed_screen')),
        findsOneWidget,
      );
      expect(await db.select(db.sales).get(), hasLength(1));

      await _disposeTree(tester);
    });
  });
}
