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
import 'package:tashil_erp/core/sync/master_data_client.dart';
import 'package:tashil_erp/core/sync/pull_models.dart';
import 'package:tashil_erp/core/sync/pull_worker.dart';
import 'package:tashil_erp/core/sync/sync_provider.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';
import 'package:tashil_erp/features/pos/data/offer_repository.dart';
import 'package:tashil_erp/features/pos/data/sales_service.dart';
import 'package:tashil_erp/features/pos/domain/cart_models.dart';
import 'package:tashil_erp/features/pos/domain/offer_engine.dart';
import 'package:tashil_erp/features/pos/domain/offer_models.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';
import 'package:tashil_erp/features/pos/domain/sale_receipt_builder.dart';
import 'package:tashil_erp/features/pos/presentation/offers_screen.dart';
import 'package:tashil_erp/features/pos/presentation/pos_invoice_discount_sheet.dart';
import 'package:tashil_erp/features/pos/presentation/pos_line_editor_sheet.dart';
import 'package:tashil_erp/features/pos/presentation/pos_screen.dart';
import 'package:tashil_erp/features/shifts/data/shift_service.dart';

const _nowMs = 1797415200000;
const _dayMs = 86400000;
const _companyId = '01J0000000C0MPANY000000001';
const _branchA = '01J0000000BRANCH0000000001';
const _branchB = '01J0000000BRANCH0000000002';
const _deviceId = '01J0000000DEV1CE0000000001';
const _ownerId = '01J0000000MEMBER0000000001';
const _cashierId = '01J0000000MEMBER0000000002';
const _supervisorId = '01J0000000MEMBER0000000003';
const _supervisorRoleId = '01J0000000R0LE000000000001';
const _catDairy = '01J0000000CAT0000000000001';
const _unitPiece = '01J0000000UN1T000000000001';
const _prodMilk = '01J0000000PR0D000000000001';
const _prodCheese = '01J0000000PR0D000000000002';
const _offerBuy2Get1 = '01J00000000FFER00000000001';
const _offerCatPercent = '01J00000000FFER00000000002';
const _offerFixed = '01J00000000FFER00000000003';

final _testIdentity = DeviceIdentity(
  companyId: _companyId,
  branchId: _branchA,
  branchName: 'فرع المعادي',
  deviceId: _deviceId,
  invoicePrefix: 'D1',
  label: 'SUNMI V3 #1',
  activatedAtMs: _nowMs,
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

class _FakeMasterDataClient implements MasterDataClient {
  final List<Map<String, Object?>> calls = <Map<String, Object?>>[];
  final Map<String, int> _revisions = <String, int>{};
  UpsertMasterException? nextError;

  @override
  Future<UpsertMasterResult> upsert({
    required String collection,
    required String id,
    required Map<String, Object?> data,
    int? expectedRevision,
  }) async {
    final err = nextError;
    if (err != null) {
      nextError = null;
      throw err;
    }
    calls.add(<String, Object?>{
      'collection': collection,
      'id': id,
      'data': data,
      'expectedRevision': expectedRevision,
      'delete': false,
    });
    final nextRev = (_revisions[id] ?? (expectedRevision ?? 0)) + 1;
    _revisions[id] = nextRev;
    return UpsertMasterResult(
      collection: collection,
      id: id,
      revision: nextRev,
      deleted: false,
    );
  }

  @override
  Future<UpsertMasterResult> tombstone({
    required String collection,
    required String id,
    required int expectedRevision,
  }) async {
    final err = nextError;
    if (err != null) {
      nextError = null;
      throw err;
    }
    calls.add(<String, Object?>{
      'collection': collection,
      'id': id,
      'expectedRevision': expectedRevision,
      'delete': true,
    });
    final nextRev = (_revisions[id] ?? expectedRevision) + 1;
    _revisions[id] = nextRev;
    return UpsertMasterResult(
      collection: collection,
      id: id,
      revision: nextRev,
      deleted: true,
    );
  }
}

class _FakeOffersPullSource implements SyncPullSource {
  new(this.docs);
  final List<PullDocument> docs;

  @override
  Future<PullDocument?> fetchCompanyDoc({required String companyId}) async =>
      null;

  @override
  Future<PullDocument?> fetchBranchDoc({
    required String companyId,
    required String branchId,
  }) async => null;

  @override
  Future<PullPage> fetchCollectionPage({
    required String companyId,
    required PullCollectionSpec spec,
    required String branchId,
    required int windowStartUpdatedAtMs,
    required PullCursor? pageAfterCursor,
    required int pageSize,
  }) async {
    if (spec.collection != 'offers') {
      return const PullPage(documents: <PullDocument>[], hasMore: false);
    }
    return PullPage(
      documents: docs,
      hasMore: false,
      lastCursor: docs.isEmpty ? null : docs.last.cursor,
    );
  }
}

Future<({Member owner, Member cashier, Member supervisor, List<Role> roles})>
_seedDb(AppDatabase db) async {
  await db
      .into(db.syncState)
      .insertOnConflictUpdate(
        const SyncStateCompanion(
          key: Value(SyncStateKeys.invoicePrefix),
          value: Value('D1'),
          updatedAt: Value(_nowMs),
        ),
      );
  await db
      .into(db.company)
      .insert(
        CompanyCompanion.insert(
          id: _companyId,
          code: 'TASHIL',
          legalName: 'شركة تسهيل للتجارة',
          tradeName: 'ماركت تسهيل',
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.branches)
      .insert(
        BranchesCompanion.insert(
          id: _branchA,
          name: 'فرع المعادي',
          code: 'MAADI',
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );

  const supervisorRole = Role(
    id: _supervisorRoleId,
    name: 'مشرف مبيعات',
    isSystem: false,
    permissions: [
      AppPermission.posSell,
      AppPermission.posDiscount,
      AppPermission.shiftsOpenClose,
    ],
    maxDiscountBp: 1000, // 10% manual discount cap
    createdAtMs: _nowMs,
    updatedAtMs: _nowMs,
  );
  final roles = <Role>[
    for (final template in kSystemRoles)
      Role.fromSystemTemplate(template, _nowMs),
    supervisorRole,
  ];
  for (final role in roles) {
    await db
        .into(db.roles)
        .insert(
          RolesCompanion.insert(
            id: role.id,
            name: role.name,
            isSystem: Value(role.isSystem),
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

  final pinHash = hashPin('1234', iterations: kMinPinIterations);
  final owner = Member(
    id: _ownerId,
    displayName: 'محمد المدير',
    roleId: SystemRoleId.owner,
    pinHash: pinHash,
    status: MemberStatus.active,
    createdAtMs: _nowMs,
    updatedAtMs: _nowMs,
  );
  final cashier = Member(
    id: _cashierId,
    displayName: 'كريم الكاشير',
    roleId: SystemRoleId.cashier,
    branchIds: const [_branchA],
    pinHash: pinHash,
    status: MemberStatus.active,
    createdAtMs: _nowMs,
    updatedAtMs: _nowMs,
  );
  final supervisor = Member(
    id: _supervisorId,
    displayName: 'طارق المشرف',
    roleId: _supervisorRoleId,
    branchIds: const [_branchA],
    pinHash: pinHash,
    status: MemberStatus.active,
    createdAtMs: _nowMs,
    updatedAtMs: _nowMs,
  );
  for (final m in [owner, cashier, supervisor]) {
    await db
        .into(db.members)
        .insert(
          MembersCompanion.insert(
            id: m.id,
            displayName: m.displayName,
            roleId: m.roleId,
            branchIdsJson: Value(
              m.branchIds.isEmpty ? '[]' : '["${m.branchIds.join('","')}"]',
            ),
            pinHash: Value(m.pinHash),
            revision: 1,
            createdAt: _nowMs,
            updatedAt: _nowMs,
          ),
        );
  }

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
          sellingPrice: 5000, // 50.00 EGP
          costPrice: const Value(3500),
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
          id: _prodCheese,
          name: 'جبنة بيضاء 500 جم',
          categoryId: const Value(_catDairy),
          baseUnitId: _unitPiece,
          sellingPrice: 4000, // 40.00 EGP
          costPrice: const Value(2800),
          allowNegativeStock: const Value(true),
          revision: 1,
          createdAt: _nowMs,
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

  return (owner: owner, cashier: cashier, supervisor: supervisor, roles: roles);
}

Future<void> _pumpApp(
  WidgetTester tester, {
  required AppDatabase db,
  required Member activeMember,
  required List<Member> allMembers,
  required List<Role> roles,
  required MasterDataClient masterClient,
  required Widget home,
}) async {
  tester.view.physicalSize = const Size(360, 780);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  final memberRepo = InMemoryMemberRepository(allMembers);
  final sessionService = MemberSessionService(
    repository: memberRepo,
    lockoutStore: InMemoryPinLockoutStore(),
    now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
    hashIterations: kMinPinIterations,
    pinVerifier: (pin, encoded) async => verifyPin(pin, encoded),
  );

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(
          () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
        ),
        enabledModulesProvider.overrideWithValue(AppModule.all),
        deviceActivationProvider.overrideWith(
          _FixedDeviceActivationNotifier.new,
        ),
        memberRepositoryProvider.overrideWithValue(memberRepo),
        roleRepositoryProvider.overrideWithValue(InMemoryRoleRepository(roles)),
        memberSessionServiceProvider.overrideWithValue(sessionService),
        memberSessionProvider.overrideWith(
          () => _FixedMemberSessionNotifier(activeMember, allMembers),
        ),
        masterDataClientProvider.overrideWithValue(masterClient),
      ],
      child: MaterialApp(
        locale: TashilLocale.arabic,
        supportedLocales: TashilLocale.supported,
        localizationsDelegates: TashilLocale.delegates,
        theme: TashilTheme.light(),
        home: home,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('OfferEngine pure integer math & selection (TAS2-38)', () {
    const buy2Get1 = ScheduledOffer(
      id: _offerBuy2Get1,
      name: 'اشتري 2 والتالت ببلاش',
      kind: OfferKind.buyXGetY,
      targetType: OfferTargetType.product,
      targetId: _prodMilk,
      buyQtyMilli: 2000,
      freeQtyMilli: 1000,
      startsAtMs: _nowMs - _dayMs,
      endsAtMs: _nowMs + _dayMs,
    );

    const catPercent15 = ScheduledOffer(
      id: _offerCatPercent,
      name: 'خصم 15% على الألبان',
      kind: OfferKind.percent,
      targetType: OfferTargetType.category,
      targetId: _catDairy,
      discountBp: 1500,
      startsAtMs: _nowMs - _dayMs,
      endsAtMs: _nowMs + _dayMs,
    );

    const fixed5Egp = ScheduledOffer(
      id: _offerFixed,
      name: 'خصم 5 جنيه على كل عبوة',
      kind: OfferKind.fixedAmount,
      targetType: OfferTargetType.product,
      targetId: _prodCheese,
      branchId: _branchA,
      discountAmountPiastres: 500,
      startsAtMs: _nowMs - _dayMs,
      endsAtMs: _nowMs + _dayMs,
    );

    test('buy 2 get 1 free computes exact integer bundles', () {
      // qty 1 and qty 2 -> 0 free
      expect(
        OfferEngine.computeOfferDiscount(
          offer: buy2Get1,
          unitPrice: 5000,
          quantityMilli: 2000,
          lineGross: 10000,
        ).discountPiastres,
        0,
      );
      // qty 3 -> 1 free (50.00 EGP)
      final q3 = OfferEngine.computeOfferDiscount(
        offer: buy2Get1,
        unitPrice: 5000,
        quantityMilli: 3000,
        lineGross: 15000,
      );
      expect(q3.discountPiastres, 5000);
      expect(q3.freeQuantityMilli, 1000);
      // qty 5 -> still 1 free (50.00 EGP)
      expect(
        OfferEngine.computeOfferDiscount(
          offer: buy2Get1,
          unitPrice: 5000,
          quantityMilli: 5000,
          lineGross: 25000,
        ).discountPiastres,
        5000,
      );
      // qty 6 -> 2 free (100.00 EGP)
      final q6 = OfferEngine.computeOfferDiscount(
        offer: buy2Get1,
        unitPrice: 5000,
        quantityMilli: 6000,
        lineGross: 30000,
      );
      expect(q6.discountPiastres, 10000);
      expect(q6.freeQuantityMilli, 2000);
    });

    test('percent & fixed-amount offers honor schedule window, branch scope, '
        'and best-for-customer selection', () {
      // Outside schedule window -> null
      expect(
        OfferEngine.evaluateBestOffer(
          offers: [catPercent15],
          productId: _prodMilk,
          categoryId: _catDairy,
          unitPrice: 5000,
          quantityMilli: 1000,
          lineGross: 5000,
          nowMs: _nowMs + (2 * _dayMs),
          branchId: _branchA,
        ),
        isNull,
      );

      // Branch-scoped fixed offer applies in branchA but not branchB
      final inA = OfferEngine.evaluateBestOffer(
        offers: [fixed5Egp],
        productId: _prodCheese,
        categoryId: _catDairy,
        unitPrice: 4000,
        quantityMilli: 2500,
        lineGross: 10000,
        nowMs: _nowMs,
        branchId: _branchA,
      );
      expect(inA, isNotNull);
      expect(inA!.discountPiastres, 1250); // 5.00 * 2.5 = 12.50 EGP

      final inB = OfferEngine.evaluateBestOffer(
        offers: [fixed5Egp],
        productId: _prodCheese,
        categoryId: _catDairy,
        unitPrice: 4000,
        quantityMilli: 2500,
        lineGross: 10000,
        nowMs: _nowMs,
        branchId: _branchB,
      );
      expect(inB, isNull);

      // Conflict: at qty 2 on Milk (100 EGP), Buy2Get1 gives 0 while 15%
      // category offer gives 15 EGP -> category offer wins.
      final bestAt2 = OfferEngine.evaluateBestOffer(
        offers: [buy2Get1, catPercent15],
        productId: _prodMilk,
        categoryId: _catDairy,
        unitPrice: 5000,
        quantityMilli: 2000,
        lineGross: 10000,
        nowMs: _nowMs,
        branchId: _branchA,
      );
      expect(bestAt2!.offerId, _offerCatPercent);
      expect(bestAt2.discountPiastres, 1500);

      // At qty 3 on Milk (150 EGP), Buy2Get1 gives 50 EGP > 15% (22.50 EGP) ->
      // Buy2Get1 wins!
      final bestAt3 = OfferEngine.evaluateBestOffer(
        offers: [buy2Get1, catPercent15],
        productId: _prodMilk,
        categoryId: _catDairy,
        unitPrice: 5000,
        quantityMilli: 3000,
        lineGross: 15000,
        nowMs: _nowMs,
        branchId: _branchA,
      );
      expect(bestAt3!.offerId, _offerBuy2Get1);
      expect(bestAt3.discountPiastres, 5000);
    });
  });

  group('SalesService auto-offers, receipt & manual cap (TAS2-38)', () {
    test('cashier sells with automatic Buy-2-Get-1 offer without Manager PIN '
        'and receipt prints offer name + savings', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await _seedDb(db);

      await db
          .into(db.offers)
          .insert(
            OffersCompanion.insert(
              id: _offerBuy2Get1,
              name: 'اشتري 2 والتالت ببلاش',
              kind: 'buy_x_get_y',
              targetType: 'product',
              targetId: _prodMilk,
              buyQtyMilli: const Value(2000),
              freeQtyMilli: const Value(1000),
              startsAt: _nowMs - _dayMs,
              endsAt: _nowMs + _dayMs,
              revision: 1,
              createdAt: _nowMs,
              updatedAt: _nowMs,
            ),
          );

      final shiftService = ShiftService(
        db,
        now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
      );
      final shift = await shiftService.openShift(
        branchId: _branchA,
        deviceId: _deviceId,
        createdBy: _cashierId,
        openingCash: 10000,
      );

      final salesService = SalesService(
        db,
        enabledModules: () => AppModule.all,
        now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
      );

      // Cashier (maxDiscountBp == 0, NO pos.discount) commits 3 units of Milk:
      // 3 × 50 EGP = 150 EGP gross, -50 EGP auto offer = 100 EGP net total.
      final sale = await salesService.commitSale(
        branchId: _branchA,
        deviceId: _deviceId,
        createdBy: _cashierId,
        shiftId: shift.id,
        lines: const [SaleLineInput(productId: _prodMilk, quantityMilli: 3000)],
      );

      expect(sale.subTotal, 15000);
      expect(sale.discount, 5000);
      expect(sale.total, 10000);
      expect(sale.items.single.offerId, _offerBuy2Get1);
      expect(sale.items.single.offerRevision, 1);
      expect(sale.items.single.offerName, 'اشتري 2 والتالت ببلاش');
      expect(sale.items.single.offerDiscount, 5000);
      expect(sale.items.single.lineDiscount, 5000);

      // Receipt shows applied offer name + discount clearly on the line.
      final receipt = buildSaleReceiptDocument(sale: sale);
      expect(receipt.discountPiastres, 5000);
      expect(receipt.lines.single.subtitle, contains('اشتري 2 والتالت ببلاش'));
      expect(receipt.lines.single.subtitle, contains('50.00'));
    });

    test('manual discount cap (maxDiscountBp) is enforced against post-offer '
        'subtotal for supervisor and blocks cashier', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await _seedDb(db);

      // Active 20% offer on Milk (gross 100 EGP -> 20 EGP offer -> 80 EGP
      // post-offer).
      await db
          .into(db.offers)
          .insert(
            OffersCompanion.insert(
              id: _offerCatPercent,
              name: 'عرض الألبان 20%',
              kind: 'percent',
              targetType: 'category',
              targetId: _catDairy,
              discountBp: const Value(2000),
              startsAt: _nowMs - _dayMs,
              endsAt: _nowMs + _dayMs,
              revision: 1,
              createdAt: _nowMs,
              updatedAt: _nowMs,
            ),
          );

      final shiftService = ShiftService(
        db,
        now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
      );
      final shift = await shiftService.openShift(
        branchId: _branchA,
        deviceId: _deviceId,
        createdBy: _supervisorId,
        openingCash: 10000,
      );

      final salesService = SalesService(
        db,
        enabledModules: () => AppModule.all,
        now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
      );

      // Supervisor (maxDiscountBp = 1000 = 10%) applies 8 EGP manual discount
      // on 80 EGP post-offer base (exactly 10%) -> ALLOWED.
      final allowed = await salesService.commitSale(
        branchId: _branchA,
        deviceId: _deviceId,
        createdBy: _supervisorId,
        shiftId: shift.id,
        lines: const [
          SaleLineInput(
            productId: _prodMilk,
            quantityMilli: 2000,
            lineDiscount: 800,
          ),
        ],
      );
      expect(allowed.discount, 2800); // 20 EGP offer + 8 EGP manual
      expect(allowed.total, 7200);
      expect(allowed.items.single.offerDiscount, 2000);

      // Supervisor applies 9 EGP manual discount on 80 EGP post-offer base
      // (11.25% > 10% cap) without manager approval -> REJECTED.
      await expectLater(
        salesService.commitSale(
          branchId: _branchA,
          deviceId: _deviceId,
          createdBy: _supervisorId,
          shiftId: shift.id,
          lines: const [
            SaleLineInput(
              productId: _prodMilk,
              quantityMilli: 2000,
              lineDiscount: 900,
            ),
          ],
        ),
        throwsA(
          isA<SaleException>().having(
            (e) => e.code,
            'code',
            'pos_discount_forbidden',
          ),
        ),
      );

      // Same 9 EGP manual discount WITH owner `approvedBy` -> ALLOWED.
      final overridden = await salesService.commitSale(
        branchId: _branchA,
        deviceId: _deviceId,
        createdBy: _supervisorId,
        approvedBy: _ownerId,
        shiftId: shift.id,
        lines: const [
          SaleLineInput(
            productId: _prodMilk,
            quantityMilli: 2000,
            lineDiscount: 900,
          ),
        ],
      );
      expect(overridden.discount, 2900);
      expect(overridden.total, 7100);
    });

    test('PullWorker syncs offers reference collection with revision-wins and '
        'tombstones', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final spec = kPullCollectionSpecs.firstWhere(
        (s) => s.collection == 'offers',
      );
      final pullV1 = PullWorker(
        db,
        source: _FakeOffersPullSource(const [
          PullDocument(
            id: _offerBuy2Get1,
            revision: 1,
            createdAtMs: _nowMs,
            updatedAtMs: _nowMs,
            data: <String, Object?>{
              'name': 'اشتري 2 والتالت ببلاش',
              'kind': 'buy_x_get_y',
              'targetType': 'product',
              'targetId': _prodMilk,
              'buyQtyMilli': 2000,
              'freeQtyMilli': 1000,
              'startsAt': _nowMs - _dayMs,
              'endsAt': _nowMs + _dayMs,
              'isActive': true,
            },
          ),
        ]),
        now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
      );
      final r1 = await pullV1.pullCollection(
        companyId: _companyId,
        branchId: _branchA,
        deviceId: _deviceId,
        spec: spec,
      );
      expect(r1.appliedCount, 1);
      final row1 = await db.select(db.offers).getSingle();
      expect(row1.name, 'اشتري 2 والتالت ببلاش');
      expect(row1.buyQtyMilli, 2000);
      expect(row1.freeQtyMilli, 1000);

      // Tombstone revision 2 applies cleanly.
      final pullV2 = PullWorker(
        db,
        source: _FakeOffersPullSource(const [
          PullDocument(
            id: _offerBuy2Get1,
            revision: 2,
            createdAtMs: _nowMs,
            updatedAtMs: _nowMs + 1000,
            deletedAtMs: _nowMs + 1000,
            data: <String, Object?>{
              'name': 'اشتري 2 والتالت ببلاش',
              'kind': 'buy_x_get_y',
              'targetType': 'product',
              'targetId': _prodMilk,
              'buyQtyMilli': 2000,
              'freeQtyMilli': 1000,
              'startsAt': _nowMs - _dayMs,
              'endsAt': _nowMs + _dayMs,
              'isActive': false,
            },
          ),
        ]),
        now: () =>
            DateTime.fromMillisecondsSinceEpoch(_nowMs + 2000, isUtc: true),
      );
      final r2 = await pullV2.pullCollection(
        companyId: _companyId,
        branchId: _branchA,
        deviceId: _deviceId,
        spec: spec,
      );
      expect(r2.appliedCount, 1);
      expect(r2.tombstoneCount, 1);
      final row2 = await db.select(db.offers).getSingle();
      expect(row2.deletedAt, _nowMs + 1000);
    });
  });

  group('POS auto-offer badge & OffersScreen management UI (TAS2-38)', () {
    testWidgets('PosScreen automatically applies Buy-2-Get-1 offer when '
        'cashier adds 3 units and shows offer badge in cart', (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
        await db.close();
      });
      final seeded = await _seedDb(db);

      await db
          .into(db.offers)
          .insert(
            OffersCompanion.insert(
              id: _offerBuy2Get1,
              name: 'اشتري 2 والتالت ببلاش',
              kind: 'buy_x_get_y',
              targetType: 'product',
              targetId: _prodMilk,
              buyQtyMilli: const Value(2000),
              freeQtyMilli: const Value(1000),
              startsAt: _nowMs - _dayMs,
              endsAt: _nowMs + _dayMs,
              revision: 1,
              createdAt: _nowMs,
              updatedAt: _nowMs,
            ),
          );

      await _pumpApp(
        tester,
        db: db,
        activeMember: seeded.cashier,
        allMembers: [seeded.owner, seeded.cashier, seeded.supervisor],
        roles: seeded.roles,
        masterClient: _FakeMasterDataClient(),
        home: const PosScreen(),
      );

      // Tap Milk product card 3 times -> triggers Buy-2-Get-1-Free
      // automatically.
      final milkCard = find.byKey(const Key('pos_product_card_$_prodMilk'));
      expect(milkCard, findsOneWidget);
      await tester.tap(milkCard);
      await tester.pumpAndSettle();
      await tester.tap(milkCard);
      await tester.pumpAndSettle();
      await tester.tap(milkCard);
      await tester.pumpAndSettle();

      // Switch to cart tab on 360dp compact viewport.
      await tester.tap(find.textContaining('السلة'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('pos_cart_line_offer_$_prodMilk::base')),
        findsOneWidget,
      );
      expect(find.textContaining('اشتري 2 والتالت ببلاش'), findsOneWidget);
      expect(find.text('خصم العروض التلقائية'), findsOneWidget);
    });

    testWidgets('manager creates Buy-2-Get-1 offer in OffersScreen; cashier '
        'sees read-only list without FAB', (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
        await db.close();
      });
      final seeded = await _seedDb(db);
      final client = _FakeMasterDataClient();

      await _pumpApp(
        tester,
        db: db,
        activeMember: seeded.owner,
        allMembers: [seeded.owner, seeded.cashier, seeded.supervisor],
        roles: seeded.roles,
        masterClient: client,
        home: const OffersScreen(),
      );

      expect(find.byKey(const Key('offers_add_fab')), findsOneWidget);
      await tester.tap(find.byKey(const Key('offers_add_fab')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('offer_name_field')),
        'اشتري 2 والتالت ببلاش',
      );
      await tester.tap(find.text('كمية'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('offer_pick_target_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('offer_pick_product_$_prodMilk')));
      await tester.pumpAndSettle();

      // Owner button rule (`AGENTS.md` Rule #13): picker button stays fixed at
      // 2 words (`اختر صنفاً`) while chosen product name renders beside it.
      expect(
        find.descendant(
          of: find.byKey(const Key('offer_pick_target_button')),
          matching: find.text('اختر صنفاً'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('offer_selected_target_box')),
          matching: find.text('لبن جهينة 1 لتر'),
        ),
        findsOneWidget,
      );

      await tester.ensureVisible(find.byKey(const Key('offer_save_button')));
      await tester.tap(find.byKey(const Key('offer_save_button')));
      await tester.pumpAndSettle();

      expect(client.calls, hasLength(1));
      expect(client.calls.single['collection'], 'offers');
      final savedRows = await db.select(db.offers).get();
      expect(savedRows, hasLength(1));
      expect(savedRows.single.kind, 'buy_x_get_y');
      expect(savedRows.single.buyQtyMilli, 2000);
      expect(savedRows.single.freeQtyMilli, 1000);
      expect(find.text('اشتري 2 والتالت ببلاش'), findsOneWidget);

      // Cashier sees the offer read-only with NO add FAB.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await _pumpApp(
        tester,
        db: db,
        activeMember: seeded.cashier,
        allMembers: [seeded.owner, seeded.cashier, seeded.supervisor],
        roles: seeded.roles,
        masterClient: client,
        home: const OffersScreen(),
      );
      expect(find.byKey(const Key('offers_add_fab')), findsNothing);
      expect(find.text('اشتري 2 والتالت ببلاش'), findsOneWidget);
    });

    test('OfferRepository CRUD, validation, conflict refresh, and '
        'ScheduledOffer model helpers', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await _seedDb(db);
      final client = _FakeMasterDataClient();
      var refreshedCount = 0;
      final repo = OfferRepository(
        db,
        client: client,
        now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
        onAfterMutation: () async => refreshedCount++,
      );

      // Validation checks
      await expectLater(
        repo.createOffer(
          const OfferDraftInput(
            name: '   ',
            kind: OfferKind.percent,
            targetType: OfferTargetType.product,
            targetId: _prodMilk,
            discountBp: 1000,
            startsAtMs: _nowMs,
            endsAtMs: _nowMs + _dayMs,
          ),
        ),
        throwsA(isA<UpsertMasterException>()),
      );
      await expectLater(
        repo.createOffer(
          const OfferDraftInput(
            name: 'bad target',
            kind: OfferKind.percent,
            targetType: OfferTargetType.product,
            targetId: 'not-a-ulid',
            discountBp: 1000,
            startsAtMs: _nowMs,
            endsAtMs: _nowMs + _dayMs,
          ),
        ),
        throwsA(isA<UpsertMasterException>()),
      );
      await expectLater(
        repo.createOffer(
          const OfferDraftInput(
            name: 'bad schedule',
            kind: OfferKind.percent,
            targetType: OfferTargetType.product,
            targetId: _prodMilk,
            discountBp: 1000,
            startsAtMs: _nowMs,
            endsAtMs: _nowMs,
          ),
        ),
        throwsA(isA<UpsertMasterException>()),
      );
      await expectLater(
        repo.createOffer(
          const OfferDraftInput(
            name: 'bad pct',
            kind: OfferKind.percent,
            targetType: OfferTargetType.product,
            targetId: _prodMilk,
            startsAtMs: _nowMs,
            endsAtMs: _nowMs + _dayMs,
          ),
        ),
        throwsA(isA<UpsertMasterException>()),
      );
      await expectLater(
        repo.createOffer(
          const OfferDraftInput(
            name: 'bad fixed',
            kind: OfferKind.fixedAmount,
            targetType: OfferTargetType.product,
            targetId: _prodMilk,
            startsAtMs: _nowMs,
            endsAtMs: _nowMs + _dayMs,
          ),
        ),
        throwsA(isA<UpsertMasterException>()),
      );
      await expectLater(
        repo.createOffer(
          const OfferDraftInput(
            name: 'bad bxgy',
            kind: OfferKind.buyXGetY,
            targetType: OfferTargetType.product,
            targetId: _prodMilk,
            startsAtMs: _nowMs,
            endsAtMs: _nowMs + _dayMs,
          ),
        ),
        throwsA(isA<UpsertMasterException>()),
      );

      // Create percent offer
      final created = await repo.createOffer(
        const OfferDraftInput(
          name: 'خصم 12.5%',
          kind: OfferKind.percent,
          targetType: OfferTargetType.category,
          targetId: _catDairy,
          discountBp: 1250,
          startsAtMs: _nowMs - _dayMs,
          endsAtMs: _nowMs + _dayMs,
        ),
      );
      expect(created.benefitSummaryAr, 'خصم 12.5%');
      expect(created.scheduleStateAt(_nowMs), OfferScheduleState.active);
      expect(
        created.scheduleStateAt(_nowMs - 2 * _dayMs),
        OfferScheduleState.scheduled,
      );
      expect(
        created.scheduleStateAt(_nowMs + 2 * _dayMs),
        OfferScheduleState.expired,
      );
      expect(
        created.copyWith(isActive: false).scheduleStateAt(_nowMs),
        OfferScheduleState.inactive,
      );
      expect(created.toMasterDataJson()['discountBp'], 1250);
      expect(created == created.copyWith(), isTrue);
      expect(created.hashCode, created.copyWith().hashCode);

      // Update to fixed amount
      final updated = await repo.updateOffer(
        existing: created,
        input: const OfferDraftInput(
          name: 'خصم 5 جنيه',
          kind: OfferKind.fixedAmount,
          targetType: OfferTargetType.product,
          targetId: _prodMilk,
          discountAmountPiastres: 500,
          startsAtMs: _nowMs - _dayMs,
          endsAtMs: _nowMs + _dayMs,
        ),
      );
      expect(updated.revision, 2);
      expect(updated.benefitSummaryAr, contains('5.00'));
      expect((await repo.watchOffers().first).single.name, 'خصم 5 جنيه');

      // Conflict triggers refresh
      client.nextError = const UpsertMasterException(
        kind: UpsertMasterErrorKind.revisionConflict,
        code: 'failed-precondition',
        message: 'conflict',
        messageAr: 'تعارض',
      );
      final beforeConflict = refreshedCount;
      await expectLater(
        repo.deleteOffer(updated),
        throwsA(isA<UpsertMasterException>()),
      );
      expect(refreshedCount, beforeConflict + 1);

      // Delete succeeds and tombstones row
      await repo.deleteOffer(updated);
      expect(await repo.watchOffers(branchId: _branchA).first, isEmpty);

      // Tie-breaker: equal discount prefers product over category, then id
      const prodTie = ScheduledOffer(
        id: '01J00000000FFER00000000099',
        name: 'صنف',
        kind: OfferKind.fixedAmount,
        targetType: OfferTargetType.product,
        targetId: _prodMilk,
        discountAmountPiastres: 500,
        startsAtMs: _nowMs - _dayMs,
        endsAtMs: _nowMs + _dayMs,
      );
      const catTie = ScheduledOffer(
        id: '01J00000000FFER00000000001',
        name: 'تصنيف',
        kind: OfferKind.percent,
        targetType: OfferTargetType.category,
        targetId: _catDairy,
        discountBp: 1000,
        startsAtMs: _nowMs - _dayMs,
        endsAtMs: _nowMs + _dayMs,
      );
      final winner = OfferEngine.evaluateBestOffer(
        offers: const [catTie, prodTie],
        productId: _prodMilk,
        categoryId: _catDairy,
        unitPrice: 5000,
        quantityMilli: 1000,
        lineGross: 5000,
        nowMs: _nowMs,
        branchId: _branchA,
      );
      expect(winner!.offerId, prodTie.id);
    });

    testWidgets(
      'OffersScreen filters, category/fixed form paths, edit, delete, and '
      'POS discount sheets show offer banner & manual cap hint',
      (tester) async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(Duration.zero);
          await db.close();
        });
        final seeded = await _seedDb(db);
        final client = _FakeMasterDataClient();

        // Seed 3 offers across active, scheduled, and expired states.
        await db
            .into(db.offers)
            .insert(
              OffersCompanion.insert(
                id: _offerCatPercent,
                name: 'خصم الألبان 15%',
                kind: 'percent',
                targetType: 'category',
                targetId: _catDairy,
                discountBp: const Value(1500),
                startsAt: _nowMs - _dayMs,
                endsAt: _nowMs + _dayMs,
                revision: 1,
                createdAt: _nowMs,
                updatedAt: _nowMs,
              ),
            );
        await db
            .into(db.offers)
            .insert(
              OffersCompanion.insert(
                id: _offerFixed,
                name: 'عرض مجدول',
                kind: 'fixed_amount',
                targetType: 'product',
                targetId: _prodCheese,
                discountAmountPiastres: const Value(500),
                startsAt: _nowMs + _dayMs,
                endsAt: _nowMs + 5 * _dayMs,
                revision: 1,
                createdAt: _nowMs,
                updatedAt: _nowMs,
              ),
            );
        await db
            .into(db.offers)
            .insert(
              OffersCompanion.insert(
                id: _offerBuy2Get1,
                name: 'عرض منتهي',
                kind: 'buy_x_get_y',
                targetType: 'product',
                targetId: _prodMilk,
                buyQtyMilli: const Value(2000),
                freeQtyMilli: const Value(1000),
                startsAt: _nowMs - 5 * _dayMs,
                endsAt: _nowMs - _dayMs,
                revision: 1,
                createdAt: _nowMs,
                updatedAt: _nowMs,
              ),
            );

        await _pumpApp(
          tester,
          db: db,
          activeMember: seeded.owner,
          allMembers: [seeded.owner, seeded.cashier, seeded.supervisor],
          roles: seeded.roles,
          masterClient: client,
          home: const OffersScreen(),
        );

        // Filter chips: active, scheduled, expired, all
        await tester.tap(find.byKey(const Key('offers_filter_active')));
        await tester.pumpAndSettle();
        expect(find.text('خصم الألبان 15%'), findsOneWidget);
        expect(find.text('عرض مجدول'), findsNothing);

        await tester.tap(find.byKey(const Key('offers_filter_scheduled')));
        await tester.pumpAndSettle();
        expect(find.text('عرض مجدول'), findsOneWidget);
        expect(find.text('خصم الألبان 15%'), findsNothing);

        await tester.ensureVisible(
          find.byKey(const Key('offers_filter_expired')),
        );
        await tester.tap(find.byKey(const Key('offers_filter_expired')));
        await tester.pumpAndSettle();
        expect(find.text('عرض منتهي'), findsOneWidget);

        await tester.ensureVisible(find.byKey(const Key('offers_filter_all')));
        await tester.tap(find.byKey(const Key('offers_filter_all')));
        await tester.pumpAndSettle();

        // Tap active offer card -> edit form -> toggle switch + duration ->
        // save update
        await tester.tap(find.byKey(const Key('offer_card_$_offerCatPercent')));
        await tester.pumpAndSettle();
        expect(find.text('تعديل العرض'), findsOneWidget);
        await tester.tap(find.byKey(const Key('offer_duration_30d')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('offer_name_field')),
          'خصم الألبان المحدّث',
        );
        await tester.ensureVisible(find.byKey(const Key('offer_save_button')));
        await tester.tap(find.byKey(const Key('offer_save_button')));
        await tester.pumpAndSettle();
        expect(find.text('خصم الألبان المحدّث'), findsOneWidget);

        // Re-open and delete via confirmation dialog
        await tester.tap(find.byKey(const Key('offer_card_$_offerCatPercent')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('offer_delete_button')),
        );
        await tester.tap(find.byKey(const Key('offer_delete_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('حذف').last);
        await tester.pumpAndSettle();
        expect(find.text('خصم الألبان المحدّث'), findsNothing);

        // Create category percent offer + exercise validation + fixed mode
        await tester.tap(find.byKey(const Key('offers_add_fab')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const Key('offer_save_button')));
        await tester.tap(find.byKey(const Key('offer_save_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('offer_form_error')), findsOneWidget);

        await tester.ensureVisible(find.byKey(const Key('offer_name_field')));
        await tester.enterText(
          find.byKey(const Key('offer_name_field')),
          'خصم 5 جنيه',
        );
        await tester.ensureVisible(find.text('مبلغ'));
        await tester.tap(find.text('مبلغ'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('تصنيف'));
        await tester.tap(find.text('تصنيف'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('offer_pick_target_button')),
        );
        await tester.tap(find.byKey(const Key('offer_pick_target_button')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('offer_pick_category_$_catDairy')),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const Key('offer_save_button')));
        await tester.tap(find.byKey(const Key('offer_save_button')));
        await tester.pumpAndSettle();
        expect(find.text('خصم 5 جنيه'), findsOneWidget);

        // Verify PosLineEditorSheet & PosInvoiceDiscountSheet offer banner &
        // manual discount cap hint (AC #4).
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        const offeredLine = PosCartLine(
          productId: _prodMilk,
          productName: 'لبن جهينة 1 لتر',
          categoryId: _catDairy,
          unitName: 'قطعة',
          unitFactorMilli: 1000,
          quantityMilli: 3000,
          catalogUnitPrice: 5000,
          unitPrice: 5000,
          offerId: _offerBuy2Get1,
          offerName: 'اشتري 2 والتالت ببلاش',
          offerDiscount: 5000,
          vatRateBp: 1400,
        );
        await _pumpApp(
          tester,
          db: db,
          activeMember: seeded.supervisor,
          allMembers: [seeded.owner, seeded.cashier, seeded.supervisor],
          roles: seeded.roles,
          masterClient: client,
          home: const Scaffold(
            body: PosLineEditorSheet(
              line: offeredLine,
              unitChoices: [
                PosUnitChoice(
                  name: 'قطعة',
                  factorMilli: 1000,
                  catalogPricePiastres: 5000,
                ),
              ],
              pricesIncludeVat: true,
              canOverridePrice: false,
              canDiscount: true,
              maxDiscountBp: 1000,
            ),
          ),
        );
        expect(
          find.byKey(const Key('pos_line_editor_offer_banner')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('pos_line_discount_cap_hint')),
          findsOneWidget,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await _pumpApp(
          tester,
          db: db,
          activeMember: seeded.supervisor,
          allMembers: [seeded.owner, seeded.cashier, seeded.supervisor],
          roles: seeded.roles,
          masterClient: client,
          home: const Scaffold(
            body: PosInvoiceDiscountSheet(
              cart: PosCartState(lines: [offeredLine]),
              canDiscount: true,
              maxDiscountBp: 1000,
            ),
          ),
        );
        expect(
          find.byKey(const Key('pos_invoice_discount_cap_hint')),
          findsOneWidget,
        );
      },
    );
  });
}
