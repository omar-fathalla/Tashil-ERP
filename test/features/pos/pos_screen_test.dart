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
import 'package:tashil_erp/core/database/arabic_fts.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';
import 'package:tashil_erp/features/pos/domain/cart_models.dart';
import 'package:tashil_erp/features/pos/presentation/pos_screen.dart';

const _nowMs = 1765792800000;
const _companyId = '01J0000000C0MPANY000000001';
const _branchId = '01J0000000BRANCH0000000001';
const _deviceId = '01J0000000DEV1CE0000000001';
const _ownerId = '01J0000000MEMBER0000000001';
const _cashierId = '01J0000000MEMBER0000000002';
const _catDairy = '01J0000000CATEG0RY00000001';
const _unitPiece = '01J0000000VN1T000000000001';
const _unitKg = '01J0000000VN1T000000000002';
const _prodMilk = '01J0000000PR0DVCT000000001';
const _prodCheese = '01J0000000PR0DVCT000000002';
const _cartonUnitId = '01J0000000PR0DVN1T00000001';
const _customerVipId = '01J0000000CVST0MER00000001';

final _testIdentity = DeviceIdentity(
  companyId: _companyId,
  branchId: _branchId,
  branchName: 'الفرع الرئيسي',
  deviceId: _deviceId,
  invoicePrefix: 'D1',
  label: 'SUNMI V3 #1',
  activatedAtMs: _nowMs,
);

Future<({Member owner, Member cashier, List<Role> roles})> _seedPosDb(
  AppDatabase db,
) async {
  await db
      .into(db.company)
      .insert(
        CompanyCompanion.insert(
          id: _companyId,
          code: 'TASHIL',
          legalName: 'شركة تسهيل للتجارة',
          tradeName: 'تسهيل',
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
          name: 'الفرع الرئيسي',
          code: 'MAIN',
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );

  // Seed system roles & members (owner with PIN 1234 + cashier with PIN 5678).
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

  final ownerPinHash = hashPin('1234', iterations: kMinPinIterations);
  final cashierPinHash = hashPin('5678', iterations: kMinPinIterations);
  final owner = Member(
    id: _ownerId,
    displayName: 'محمد المالك',
    roleId: SystemRoleId.owner,
    branchIds: const [_branchId],
    pinHash: ownerPinHash,
    status: MemberStatus.active,
    createdAtMs: _nowMs,
    updatedAtMs: _nowMs,
  );
  final cashier = Member(
    id: _cashierId,
    displayName: 'كريم الكاشير',
    roleId: SystemRoleId.cashier,
    branchIds: const [_branchId],
    pinHash: cashierPinHash,
    status: MemberStatus.active,
    createdAtMs: _nowMs,
    updatedAtMs: _nowMs,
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
          createdAt: _nowMs,
          updatedAt: _nowMs,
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
      .into(db.categories)
      .insert(
        CategoriesCompanion.insert(
          id: _catDairy,
          name: 'ألبان وأجبان',
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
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
      .into(db.units)
      .insert(
        UnitsCompanion.insert(
          id: _unitKg,
          name: 'كجم',
          decimals: const Value(3),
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
          categoryId: const Value(_catDairy),
          baseUnitId: _unitPiece,
          sellingPrice: 4500,
          costPrice: const Value(3500),
          minStockMilli: const Value(5000),
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.products)
      .insert(
        ProductsCompanion.insert(
          id: _prodCheese,
          name: 'جبنة رومي قديم',
          categoryId: const Value(_catDairy),
          baseUnitId: _unitKg,
          sellingPrice: 24000,
          costPrice: const Value(19000),
          isWeighed: const Value(true),
          minStockMilli: const Value(2000),
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.productUnits)
      .insert(
        ProductUnitsCompanion.insert(
          id: _cartonUnitId,
          productId: _prodMilk,
          name: 'كرتونة 12',
          factorMilli: 12000,
          sellingPrice: const Value(50000),
        ),
      );
  await db
      .into(db.productBarcodes)
      .insert(
        ProductBarcodesCompanion.insert(
          barcode: '6221112223334',
          productId: _prodMilk,
          revision: const Value(1),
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
          productId: _prodCheese,
          quantityMilli: const Value(10000),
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
  await db
      .into(db.customers)
      .insert(
        CustomersCompanion.insert(
          id: _customerVipId,
          name: 'أحمد حسن',
          phone: '01012345678',
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );

  await ProductsFtsIndex(db).rebuildFromProducts();
  return (owner: owner, cashier: cashier, roles: roles);
}

class _FixedDeviceActivationNotifier extends DeviceActivationNotifier {
  @override
  DeviceActivationState build() =>
      DeviceActivationState.fromIdentity(_testIdentity);
}

class _FixedMemberSessionNotifier extends MemberSessionNotifier {
  new(this._member);

  final Member _member;

  @override
  MemberSessionState build() => MemberSessionState(activeMember: _member);
}

Widget _buildTestApp({
  required AppDatabase db,
  required Member member,
  required List<Member> allMembers,
  required List<Role> roles,
  Future<void> Function(BuildContext, PosCartState)? onCheckout,
}) {
  final memberRepo = InMemoryMemberRepository(allMembers);
  final sessionService = MemberSessionService(
    repository: memberRepo,
    lockoutStore: InMemoryPinLockoutStore(),
    now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
    pinVerifier: (pin, encoded) async => verifyPin(pin, encoded),
  );
  return ProviderScope(
    key: UniqueKey(),
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      clockProvider.overrideWithValue(
        () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
      ),
      deviceActivationProvider.overrideWith(_FixedDeviceActivationNotifier.new),
      roleRepositoryProvider.overrideWithValue(InMemoryRoleRepository(roles)),
      sensitiveAuditRepositoryProvider.overrideWithValue(
        InMemorySensitiveAuditRepository(),
      ),
      memberRepositoryProvider.overrideWithValue(memberRepo),
      memberSessionServiceProvider.overrideWithValue(sessionService),
      memberSessionProvider.overrideWith(
        () => _FixedMemberSessionNotifier(member),
      ),
      enabledModulesProvider.overrideWithValue(const <String>{
        AppModule.core,
        AppModule.pos,
        AppModule.products,
        AppModule.inventory,
        AppModule.parties,
      }),
    ],
    child: MaterialApp(
      locale: TashilLocale.arabic,
      supportedLocales: TashilLocale.supported,
      localizationsDelegates: TashilLocale.delegates,
      theme: TashilTheme.light(),
      home: PosScreen(onCheckout: onCheckout),
    ),
  );
}

Future<void> _disposeTree(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(Duration.zero);
}

void main() {
  group('PosScreen SUNMI V3 360x780 RTL widget tests (TAS2-22)', () {
    late AppDatabase db;
    late Member owner;
    late Member cashier;
    late List<Role> roles;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      final seeded = await _seedPosDb(db);
      owner = seeded.owner;
      cashier = seeded.cashier;
      roles = seeded.roles;
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets(
      'quick-pick add, duplicate tap increments qty, favorites filter, '
      'barcode search submit, and always-visible total',
      (tester) async {
        tester.view.physicalSize = const Size(720, 1600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.reset);

        PosCartState? checkoutCart;
        await tester.pumpWidget(
          _buildTestApp(
            db: db,
            member: cashier,
            allMembers: [owner, cashier],
            roles: roles,
            onCheckout: (_, cart) async => checkoutCart = cart,
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('pos_checkout_bar')), findsOneWidget);
        expect(find.text('0.00 ج.م'), findsOneWidget);

        // Tap Milk twice -> qty increments to x2 and total updates to 90.00.
        final milkCard = find.byKey(const Key('pos_product_card_$_prodMilk'));
        expect(milkCard, findsOneWidget);
        await tester.tap(milkCard);
        await tester.pumpAndSettle();
        expect(find.text('45.00 ج.م'), findsWidgets);

        await tester.tap(milkCard);
        await tester.pumpAndSettle();
        expect(find.text('×2'), findsOneWidget);
        expect(find.text('90.00 ج.م'), findsOneWidget);

        // Pin Cheese as favorite and filter by المفضلة.
        await tester.tap(find.byKey(const Key('pos_fav_toggle_$_prodCheese')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('pos_filter_favorites')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('pos_product_card_$_prodCheese')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('pos_product_card_$_prodMilk')),
          findsNothing,
        );

        // Submit barcode in search field -> increments Milk to x3 (135.00).
        await tester.enterText(
          find.byKey(const Key('pos_search_field')),
          '6221112223334',
        );
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        expect(find.text('135.00 ج.م'), findsOneWidget);

        // Tap Pay CTA -> invokes onCheckout with exact cart state.
        await tester.tap(find.byKey(const Key('pos_pay_button')));
        await tester.pumpAndSettle();
        expect(checkoutCart, isNotNull);
        expect(checkoutCart!.lines.single.quantityMilli, 3000);
        expect(checkoutCart!.totals.total, 13500);

        await _disposeTree(tester);
      },
    );

    testWidgets(
      'cashier can edit decimal kg qty & delete line, but price/discount '
      'require Manager PIN Override',
      (tester) async {
        tester.view.physicalSize = const Size(720, 1600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          _buildTestApp(
            db: db,
            member: cashier,
            allMembers: [owner, cashier],
            roles: roles,
          ),
        );
        await tester.pumpAndSettle();

        // Add weighed Cheese (240.00 / kg).
        await tester.tap(
          find.byKey(const Key('pos_product_card_$_prodCheese')),
        );
        await tester.pumpAndSettle();

        // Switch to Cart tab.
        await tester.tap(find.text('السلة (1)'));
        await tester.pumpAndSettle();

        final lineKey = buildPosCartLineKey(_prodCheese, null);
        await tester.tap(find.text('جبنة رومي قديم'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('pos_line_editor_sheet')), findsOneWidget);

        // Cashier sees lock + موافقة مدير buttons for price and discount.
        expect(
          find.byKey(const Key('pos_unlock_price_button')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('pos_unlock_line_discount_button')),
          findsOneWidget,
        );

        // Edit decimal qty to 1.5 kg -> 360.00 EGP.
        await tester.tap(find.byKey(const Key('pos_quick_qty_1500')));
        await tester.pumpAndSettle();

        // Unlock unit price via Manager PIN Override (owner PIN = 1234).
        await tester.tap(find.byKey(const Key('pos_unlock_price_button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('manager_pin_override_dialog')),
          findsOneWidget,
        );
        await tester.enterText(
          find.byKey(const Key('override_pin_field')),
          '1234',
        );
        await tester.tap(find.byKey(const Key('override_confirm_button')));
        await tester.pumpAndSettle();

        // Now price field is unlocked -> set unit price to 200.00 EGP/kg.
        await tester.enterText(
          find.byKey(const Key('pos_line_price_field')),
          '200',
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('pos_line_save_button')),
        );
        await tester.tap(find.byKey(const Key('pos_line_save_button')));
        await tester.pumpAndSettle();

        // 1.5 kg x 200.00 = 300.00 EGP, with manager approval badge visible.
        expect(find.text('300.00 ج.م'), findsWidgets);
        expect(find.textContaining('اعتماد المدير'), findsOneWidget);

        // Delete line via trash icon -> cart returns to 0.00.
        await tester.tap(find.byKey(Key('pos_cart_delete_$lineKey')));
        await tester.pumpAndSettle();
        expect(find.text('السلة فارغة'), findsOneWidget);
        expect(find.text('0.00 ج.م'), findsOneWidget);

        await _disposeTree(tester);
      },
    );

    testWidgets(
      'owner can apply line & invoice discounts directly, pick customer, '
      'and hold/restore cart',
      (tester) async {
        tester.view.physicalSize = const Size(720, 1600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          _buildTestApp(
            db: db,
            member: owner,
            allMembers: [owner, cashier],
            roles: roles,
          ),
        );
        await tester.pumpAndSettle();

        // Add Milk (45.00 x 2 = 90.00).
        final milkCard = find.byKey(const Key('pos_product_card_$_prodMilk'));
        await tester.tap(milkCard);
        await tester.pumpAndSettle();
        await tester.tap(milkCard);
        await tester.pumpAndSettle();

        // Pick VIP customer via PartyPickerSheet.
        await tester.tap(find.byKey(const Key('pos_customer_chip')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('party_picker_customer_$_customerVipId')),
        );
        await tester.pumpAndSettle();
        expect(find.text('أحمد حسن'), findsOneWidget);

        // Apply 10.00 EGP invoice discount directly as owner (90 - 10 = 80).
        await tester.tap(find.byKey(const Key('pos_invoice_discount_chip')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('pos_invoice_discount_sheet')),
          findsOneWidget,
        );
        await tester.enterText(
          find.byKey(const Key('pos_invoice_discount_amount_field')),
          '10',
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('pos_invoice_discount_apply_button')),
        );
        await tester.pumpAndSettle();
        expect(find.text('80.00 ج.م'), findsOneWidget);

        // Hold cart locally -> active cart clears to 0.00.
        final holdChip = find.byKey(const Key('pos_hold_cart_chip'));
        await tester.ensureVisible(holdChip);
        await tester.pumpAndSettle();
        await tester.tap(holdChip);
        await tester.pumpAndSettle();
        expect(find.text('0.00 ج.م'), findsOneWidget);

        // Open held carts sheet & restore -> 80.00 & customer restored!
        await tester.tap(find.byKey(const Key('pos_held_carts_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('pos_held_carts_sheet')), findsOneWidget);
        await tester.tap(find.text('استرجاع'));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const Key('pos_checkout_bar')),
            matching: find.text('80.00 ج.م'),
          ),
          findsOneWidget,
        );
        expect(find.text('أحمد حسن'), findsOneWidget);

        await _disposeTree(tester);
      },
    );

    testWidgets(
      'expanded 900dp layout shows two-pane catalog + cart side-by-side and '
      'cashier invoice discount requires Manager PIN Override',
      (tester) async {
        tester.view.physicalSize = const Size(1800, 1200);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          _buildTestApp(
            db: db,
            member: cashier,
            allMembers: [owner, cashier],
            roles: roles,
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        // Both catalog grid AND cart pane visible simultaneously on wide
        // screens.
        expect(find.byKey(const Key('pos_product_grid')), findsOneWidget);
        expect(find.text('السلة فارغة'), findsOneWidget);

        // Tap Milk (45.00 x 2 = 90.00).
        final milkCard = find.byKey(const Key('pos_product_card_$_prodMilk'));
        await tester.tap(milkCard);
        await tester.pumpAndSettle();
        await tester.tap(milkCard);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('pos_cart_list')), findsOneWidget);

        // Cashier opens invoice discount sheet and chooses 10% preset.
        await tester.tap(find.byKey(const Key('pos_invoice_discount_chip')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('نسبة'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('pos_invoice_discount_preset_1000')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('pos_invoice_discount_apply_button')),
        );
        await tester.pumpAndSettle();

        // Manager PIN Override dialog MUST appear for cashier!
        expect(
          find.byKey(const Key('manager_pin_override_dialog')),
          findsOneWidget,
        );
        await tester.enterText(
          find.byKey(const Key('override_pin_field')),
          '1234',
        );
        await tester.tap(find.byKey(const Key('override_confirm_button')));
        await tester.pumpAndSettle();

        // 90.00 - 10% (9.00) = 81.00 EGP.
        expect(
          find.descendant(
            of: find.byKey(const Key('pos_checkout_bar')),
            matching: find.text('81.00 ج.م'),
          ),
          findsOneWidget,
        );

        await _disposeTree(tester);
      },
    );

    testWidgets(
      'owner edits unit choice, +/- qty, percentage line discount, validation '
      'errors, overflow menu clear, category filter, and held cart deletion',
      (tester) async {
        tester.view.physicalSize = const Size(720, 1600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          _buildTestApp(
            db: db,
            member: owner,
            allMembers: [owner, cashier],
            roles: roles,
          ),
        );
        await tester.pumpAndSettle();

        // Filter by category chip & test search clear button.
        final categoryChip = find.byKey(
          const Key('pos_filter_category_$_catDairy'),
        );
        await tester.ensureVisible(categoryChip);
        await tester.pumpAndSettle();
        await tester.tap(categoryChip);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('pos_search_field')),
          'لبن',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('pos_search_clear_button')));
        await tester.pumpAndSettle();

        // Add Milk and switch to Cart tab.
        await tester.tap(find.byKey(const Key('pos_product_card_$_prodMilk')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('السلة (1)'));
        await tester.pumpAndSettle();

        // Increment qty via inline QtyStepper on the cart row (1 -> 2).
        final lineKey = buildPosCartLineKey(_prodMilk, null);
        await tester.tap(
          find.descendant(
            of: find.byKey(Key('pos_cart_stepper_$lineKey')),
            matching: find.byIcon(Icons.add),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const Key('pos_checkout_bar')),
            matching: find.text('90.00 ج.م'),
          ),
          findsOneWidget,
        );

        // Open line editor -> test validation error (fractional on whole unit),
        // switch unit to Carton 12 (500.00), step qty with +/-, and apply 10%
        // line discount.
        await tester.tap(find.text('لبن جهينة 1 لتر'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('pos_line_qty_field')),
          '1.5',
        );
        await tester.ensureVisible(
          find.byKey(const Key('pos_line_save_button')),
        );
        await tester.tap(find.byKey(const Key('pos_line_save_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('pos_line_editor_error')), findsOneWidget);

        // Select Carton 12 unit chip (price switches to 500.00) and reset qty
        // via +/- buttons to 1.
        await tester.ensureVisible(
          find.byKey(const Key('pos_unit_choice_$_cartonUnitId')),
        );
        await tester.tap(
          find.byKey(const Key('pos_unit_choice_$_cartonUnitId')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('pos_line_qty_field')),
          '2',
        );
        await tester.tap(find.byKey(const Key('pos_line_qty_minus_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('pos_line_qty_plus_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('pos_line_qty_minus_button')));
        await tester.pumpAndSettle();

        // Switch line discount to % mode and pick 10% preset
        // (50.00 off 500.00).
        await tester.ensureVisible(
          find.byKey(const Key('pos_line_discount_mode_group')),
        );
        await tester.tap(find.text('نسبة'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('pos_line_discount_preset_1000')),
        );
        await tester.tap(
          find.byKey(const Key('pos_line_discount_preset_1000')),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('pos_line_save_button')),
        );
        await tester.tap(find.byKey(const Key('pos_line_save_button')));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const Key('pos_checkout_bar')),
            matching: find.text('450.00 ج.م'),
          ),
          findsOneWidget,
        );

        // Hold cart via overflow menu, then delete the held cart in sheet.
        await tester.tap(find.byKey(const Key('pos_overflow_menu_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('تعليق السلة'));
        await tester.pumpAndSettle();

        // Empty cart shows تصفح الأصناف button.
        expect(
          find.byKey(const Key('pos_empty_browse_button')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('pos_held_carts_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('حذف'));
        await tester.pumpAndSettle();

        // Browse back, add Milk, and clear cart via overflow menu + dialog.
        await tester.tap(find.byKey(const Key('pos_empty_browse_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('pos_product_card_$_prodMilk')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('pos_overflow_menu_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('مسح السلة'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('مسح'));
        await tester.pumpAndSettle();
        expect(find.text('0.00 ج.م'), findsOneWidget);

        await _disposeTree(tester);
      },
    );
  });
}
