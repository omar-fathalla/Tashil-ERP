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
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/role.dart';
import 'package:tashil_erp/core/auth/role_repository.dart';
import 'package:tashil_erp/core/auth/roles_permissions_provider.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/database/stock_reader.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/sync/sync_provider.dart';
import 'package:tashil_erp/features/products/presentation/product_form_screen.dart';
import 'package:tashil_erp/features/receiving/data/purchase_service.dart';
import 'package:tashil_erp/features/receiving/domain/purchase_models.dart';
import 'package:tashil_erp/features/receiving/presentation/receiving_invoice_screen.dart';

const _nowMs = 1765792800000;
const _companyId = '01J0000000C0MPANY000000001';
const _branchId = '01J0000000BRANCH0000000001';
const _deviceId = '01J0000000DEV1CE0000000001';
const _ownerId = '01J0000000MEMBER0000000001';
const _cashierId = '01J0000000MEMBER0000000002';
const _unitPiece = '01J0000000VN1T000000000001';
const _prodMilk = '01J0000000PR0DVCT000000001';
const _cartonUnitId = '01J0000000PR0DVN1T00000001';
const _cartonBarcode = '6221112223334';
const _unknownBarcode = '6229998887776';

final _testIdentity = DeviceIdentity(
  companyId: _companyId,
  branchId: _branchId,
  branchName: 'الفرع الرئيسي',
  deviceId: _deviceId,
  invoicePrefix: 'D1',
  label: 'SUNMI V3 #1',
  activatedAtMs: _nowMs,
);

Future<void> _seedDb(AppDatabase db) async {
  await db
      .into(db.company)
      .insert(
        CompanyCompanion.insert(
          id: _companyId,
          code: 'TASHIL',
          legalName: 'شركة تسهيل للتجارة',
          tradeName: 'تسهيل',
          pricesIncludeVat: const Value(false),
          defaultVatRateBp: const Value(0),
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
          costPrice: const Value(1000),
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
          isDefaultPurchase: const Value(true),
        ),
      );
  await db
      .into(db.productBarcodes)
      .insert(
        ProductBarcodesCompanion.insert(
          barcode: _cartonBarcode,
          productId: _prodMilk,
          productUnitId: const Value(_cartonUnitId),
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
          quantityMilli: const Value(12000),
          appliedSeq: const Value(0),
          revision: const Value(1),
          updatedAt: _nowMs,
        ),
      );
}

class _FixedDeviceActivationNotifier extends DeviceActivationNotifier {
  new(this._state);
  final DeviceActivationState _state;

  @override
  DeviceActivationState build() => _state;
}

class _FixedMemberSessionNotifier extends MemberSessionNotifier {
  new(this._member);
  final Member _member;

  @override
  MemberSessionState build() => MemberSessionState(activeMember: _member);
}

Widget _buildHost({
  required AppDatabase db,
  required Member member,
  required List<Role> roles,
  ReceivingBarcodeScanCallback? onScanBarcode,
}) {
  final roleRepo = InMemoryRoleRepository(roles);
  final memberRepo = InMemoryMemberRepository(<Member>[member]);

  return ProviderScope(
    key: UniqueKey(),
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      clockProvider.overrideWithValue(
        () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
      ),
      isOnlineProvider.overrideWithValue(false),
      enabledModulesProvider.overrideWithValue(const <String>{
        AppModule.core,
        AppModule.products,
        AppModule.inventory,
        AppModule.parties,
        AppModule.receiving,
      }),
      deviceActivationProvider.overrideWith(
        () => _FixedDeviceActivationNotifier(
          DeviceActivationState.fromIdentity(_testIdentity),
        ),
      ),
      roleRepositoryProvider.overrideWithValue(roleRepo),
      memberRepositoryProvider.overrideWithValue(memberRepo),
      memberSessionProvider.overrideWith(
        () => _FixedMemberSessionNotifier(member),
      ),
    ],
    child: MaterialApp(
      locale: TashilLocale.arabic,
      supportedLocales: TashilLocale.supported,
      localizationsDelegates: TashilLocale.delegates,
      theme: TashilTheme.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(size: const Size(360, 780)),
        child: Directionality(textDirection: TextDirection.rtl, child: child!),
      ),
      home: ReceivingInvoiceScreen(onScanBarcode: onScanBarcode),
    ),
  );
}

const _ownerMember = Member(
  id: _ownerId,
  displayName: 'أحمد المدير',
  roleId: SystemRoleId.owner,
  status: MemberStatus.active,
  createdAtMs: _nowMs,
  updatedAtMs: _nowMs,
);

const _cashierMember = Member(
  id: _cashierId,
  displayName: 'سارة كاشير',
  roleId: SystemRoleId.cashier,
  status: MemberStatus.active,
  createdAtMs: _nowMs,
  updatedAtMs: _nowMs,
);

final _defaultRoles = <Role>[
  Role(
    id: SystemRoleId.owner,
    name: 'المالك',
    permissions: AppPermission.all.toList(),
    maxDiscountBp: 10000,
    isSystem: true,
    createdAtMs: _nowMs,
    updatedAtMs: _nowMs,
  ),
  const Role(
    id: SystemRoleId.cashier,
    name: 'كاشير',
    permissions: <String>[AppPermission.posSell],
    maxDiscountBp: 500,
    isSystem: true,
    createdAtMs: _nowMs,
    updatedAtMs: _nowMs,
  ),
];

void main() {
  group('ReceivingInvoiceScreen (SUNMI V3 360dp RTL, TAS2-19)', () {
    testWidgets(
      'scans carton barcode, previews weighted average cost, reviews totals, '
      'and commits purchase with free-text supplier & invoice #',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await _seedDb(db);

        await tester.pumpWidget(
          _buildHost(db: db, member: _ownerMember, roles: _defaultRoles),
        );
        await tester.pumpAndSettle();

        // Enter free-text supplier name and supplier invoice number.
        await tester.enterText(
          find.byKey(const Key('receiving_supplier_name_field')),
          'شركة الألبان الحديثة',
        );
        await tester.enterText(
          find.byKey(const Key('receiving_supplier_invoice_field')),
          'INV-2026-44',
        );

        // Scan carton barcode via manual barcode lookup button.
        await tester.enterText(
          find.byKey(const Key('receiving_barcode_field')),
          _cartonBarcode,
        );
        await tester.ensureVisible(
          find.byKey(const Key('receiving_lookup_barcode_button')),
        );
        await tester.tap(
          find.byKey(const Key('receiving_lookup_barcode_button')),
        );
        await tester.pumpAndSettle();

        // Line editor sheet opens with carton unit pre-selected!
        expect(
          find.byKey(const Key('receiving_line_editor_sheet')),
          findsOneWidget,
        );
        await tester.enterText(
          find.byKey(const Key('receiving_line_qty_field')),
          '1',
        );
        await tester.enterText(
          find.byKey(const Key('receiving_line_cost_field')),
          '192',
        );
        await tester.pumpAndSettle();

        // Live preview: 1 carton = 12 base units, WAC = (12*1000 + 12*1600)/24 = 13.00 ج.م
        final baseQtyText = tester.widget<Text>(
          find.byKey(const Key('receiving_line_base_qty_preview')),
        );
        expect(baseQtyText.data, '12 قطعة');
        final wacText = tester.widget<Text>(
          find.byKey(const Key('receiving_line_wac_preview')),
        );
        expect(wacText.data, contains('13.00'));

        await tester.tap(find.byKey(const Key('receiving_line_save_button')));
        await tester.pumpAndSettle();

        // Line added & footer shows 192.00 ج.م.
        expect(find.byKey(const Key('receiving_line_card_0')), findsOneWidget);
        final footerTotalText = tester.widget<Text>(
          find.byKey(const Key('receiving_footer_total')),
        );
        expect(footerTotalText.data, contains('192.00'));

        // Tap review & save -> opens totals review dialog before saving!
        await tester.tap(
          find.byKey(const Key('receiving_review_submit_button')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('receiving_review_dialog')),
          findsOneWidget,
        );
        expect(find.text('شركة الألبان الحديثة'), findsWidgets);
        expect(
          find.byKey(const Key('receiving_review_total_value')),
          findsOneWidget,
        );

        // Confirm commit!
        await tester.tap(
          find.byKey(const Key('receiving_review_confirm_button')),
        );
        await tester.pumpAndSettle();

        // Verify Drift purchases, local_stock_movements (+12 base units), and
        // outbox!
        final purchases = await db.select(db.purchases).get();
        expect(purchases, hasLength(1));
        expect(purchases.single.purchaseNo, 'PUR-D1-00001');
        expect(purchases.single.supplierName, 'شركة الألبان الحديثة');
        expect(purchases.single.supplierInvoiceNo, 'INV-2026-44');
        expect(purchases.single.total, 19200);

        final stockReader = StockReader(db);
        expect(
          await stockReader.available(
            branchId: _branchId,
            productId: _prodMilk,
          ),
          24000,
        );
        final outbox = await db.select(db.syncOutbox).get();
        expect(outbox, hasLength(1));
        expect(outbox.single.collection, 'purchases');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'unknown barcode shows inline quick-add button, opens ProductFormScreen '
      'offline with barcode prefilled, and adds newly created product',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await _seedDb(db);

        await tester.pumpWidget(
          _buildHost(db: db, member: _ownerMember, roles: _defaultRoles),
        );
        await tester.pumpAndSettle();

        // Look up an unregistered barcode.
        await tester.enterText(
          find.byKey(const Key('receiving_barcode_field')),
          _unknownBarcode,
        );
        await tester.ensureVisible(
          find.byKey(const Key('receiving_lookup_barcode_button')),
        );
        await tester.tap(
          find.byKey(const Key('receiving_lookup_barcode_button')),
        );
        await tester.pumpAndSettle();

        // Inline not-found card with "إضافة صنف" button appears.
        expect(
          find.byKey(const Key('receiving_barcode_not_found_card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('receiving_quick_add_product_button')),
          findsOneWidget,
        );

        // Tap "إضافة صنف" -> opens ProductFormScreen with barcode prefilled!
        await tester.ensureVisible(
          find.byKey(const Key('receiving_quick_add_product_button')),
        );
        await tester.tap(
          find.byKey(const Key('receiving_quick_add_product_button')),
        );
        await tester.pumpAndSettle();

        // Fill minimal required fields (name + selling price), verify prefilled
        // barcode tile exists, and save offline!
        final productFormScrollable = find
            .descendant(
              of: find.byType(ProductFormScreen),
              matching: find.byType(Scrollable),
            )
            .first;
        await tester.enterText(
          find.byKey(const Key('product_form_name_field')),
          'بسكويت أولكر شوكولاتة',
        );
        await tester.scrollUntilVisible(
          find.byKey(const Key('product_form_price_field')),
          200,
          scrollable: productFormScrollable,
        );
        await tester.enterText(
          find.byKey(const Key('product_form_price_field')),
          '15',
        );
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(const Key('product_form_barcode_tile_$_unknownBarcode')),
          200,
          scrollable: productFormScrollable,
        );
        expect(
          find.byKey(const Key('product_form_barcode_tile_$_unknownBarcode')),
          findsOneWidget,
        );
        await tester.scrollUntilVisible(
          find.byKey(const Key('product_form_save_button')),
          200,
          scrollable: productFormScrollable,
        );
        await tester.ensureVisible(
          find.byKey(const Key('product_form_save_button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('product_form_save_button')));
        await tester.pumpAndSettle();

        // Returns to ReceivingInvoiceScreen and automatically opens the line
        // editor sheet for the newly created product!
        expect(
          find.byKey(const Key('receiving_line_editor_sheet')),
          findsOneWidget,
        );
        expect(find.text('بسكويت أولكر شوكولاتة'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('receiving_line_qty_field')),
          '5',
        );
        await tester.enterText(
          find.byKey(const Key('receiving_line_cost_field')),
          '10',
        );
        await tester.tap(find.byKey(const Key('receiving_line_save_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('receiving_line_card_0')), findsOneWidget);
        expect(find.text('بسكويت أولكر شوكولاتة'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets('blocks cashier lacking receiving.create permission', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await _seedDb(db);

      await tester.pumpWidget(
        _buildHost(db: db, member: _cashierMember, roles: _defaultRoles),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('receiving_forbidden_view')), findsOneWidget);
      expect(
        find.byKey(const Key('receiving_review_submit_button')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    });

    testWidgets(
      'saves and resumes local draft without touching outbox or stock',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await _seedDb(db);

        await tester.pumpWidget(
          _buildHost(db: db, member: _ownerMember, roles: _defaultRoles),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('receiving_supplier_name_field')),
          'مورد المسودة',
        );
        await tester.tap(find.byKey(const Key('receiving_save_draft_button')));
        await tester.pumpAndSettle();

        final drafts = await db.select(db.purchaseDrafts).get();
        expect(drafts, hasLength(1));
        expect(await db.select(db.syncOutbox).get(), isEmpty);
        expect(await db.select(db.localStockMovements).get(), isEmpty);

        // Clear supplier field, open drafts sheet, and resume the draft!
        await tester.enterText(
          find.byKey(const Key('receiving_supplier_name_field')),
          '',
        );
        await tester.tap(find.byKey(const Key('receiving_drafts_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('receiving_drafts_sheet')), findsOneWidget);
        expect(find.text('مورد المسودة'), findsOneWidget);

        await tester.tap(
          find.byKey(Key('receiving_draft_resume_${drafts.single.id}')),
        );
        await tester.pumpAndSettle();
        expect(find.text('مورد المسودة'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'warns user when resuming a draft that references missing products',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await _seedDb(db);

        // Seed a draft containing one valid product and one missing product.
        final draft =
            await PurchaseService(
              db,
              now: () =>
                  DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
            ).saveDraft(
              branchId: _branchId,
              createdBy: _ownerId,
              supplierName: 'مورد مسودة ناقصة',
              lines: const <PurchaseDraftLine>[
                PurchaseDraftLine(
                  productId: _prodMilk,
                  productName: 'لبن جهينة 1 لتر',
                  unitName: 'قطعة',
                  unitFactorMilli: 1000,
                  quantityMilli: 2000,
                  purchaseUnitCost: 1000,
                ),
                PurchaseDraftLine(
                  productId: '01J0000000PR0DVCT999999999',
                  productName: 'صنف محذوف تجريبي',
                  unitName: 'قطعة',
                  unitFactorMilli: 1000,
                  quantityMilli: 1000,
                  purchaseUnitCost: 500,
                ),
              ],
            );

        await tester.pumpWidget(
          _buildHost(db: db, member: _ownerMember, roles: _defaultRoles),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('receiving_drafts_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(Key('receiving_draft_resume_${draft.id}')));
        await tester.pumpAndSettle();

        // Missing line explicitly reported in error banner at top of screen,
        // and valid line is loaded in the list below.
        expect(find.byKey(const Key('receiving_error_banner')), findsOneWidget);
        expect(find.textContaining('صنف محذوف تجريبي'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.byKey(const Key('receiving_line_card_0')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.byKey(const Key('receiving_line_card_0')), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );
  });
}
