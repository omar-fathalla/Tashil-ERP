import 'dart:convert';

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
import 'package:tashil_erp/core/printing/receipt_renderer.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';
import 'package:tashil_erp/features/pos/data/sales_service.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';
import 'package:tashil_erp/features/pos/presentation/pos_screen.dart';
import 'package:tashil_erp/features/shifts/data/shift_service.dart';
import 'package:tashil_erp/features/shifts/domain/shift_models.dart';
import 'package:tashil_erp/features/shifts/presentation/shift_screen.dart';

// 2026-12-16 10:00 UTC => 12:00 Cairo => businessDay 20261216.
const _nowMs = 1797415200000;
const _companyId = '01J0000000C0MPANY000000001';
const _branchId = '01J0000000BRANCH0000000001';
const _deviceId = '01J0000000DEV1CE0000000001';
const _ownerId = '01J0000000MEMBER0000000001';
const _cashierId = '01J0000000MEMBER0000000002';
const _storekeeperId = '01J0000000MEMBER0000000003';
const _unitPiece = '01J0000000VN1T000000000001';
const _prodMilk = '01J0000000PR0DVCT000000001';

final _testIdentity = DeviceIdentity(
  companyId: _companyId,
  branchId: _branchId,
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

Future<({Member owner, Member cashier, List<Role> roles})> _seedShiftDb(
  AppDatabase db, {
  int maxOfflineHours = 24,
}) async {
  await db
      .into(db.company)
      .insert(
        CompanyCompanion.insert(
          id: _companyId,
          code: 'TASHIL',
          legalName: 'شركة تسهيل للتجارة',
          tradeName: 'ماركت تسهيل',
          maxOfflineHours: Value(maxOfflineHours),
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

  final pinHash = hashPin('1234', iterations: kMinPinIterations);
  final owner = Member(
    id: _ownerId,
    displayName: 'محمد المدير',
    roleId: SystemRoleId.owner,
    branchIds: const [_branchId],
    pinHash: pinHash,
    status: MemberStatus.active,
    createdAtMs: _nowMs,
    updatedAtMs: _nowMs,
  );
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
  final storekeeper = Member(
    id: _storekeeperId,
    displayName: 'سامي المخزن',
    roleId: SystemRoleId.storekeeper,
    branchIds: const [_branchId],
    pinHash: pinHash,
    status: MemberStatus.active,
    createdAtMs: _nowMs,
    updatedAtMs: _nowMs,
  );

  for (final m in [owner, cashier, storekeeper]) {
    await db
        .into(db.members)
        .insert(
          MembersCompanion.insert(
            id: m.id,
            displayName: m.displayName,
            roleId: m.roleId,
            branchIdsJson: const Value('["$_branchId"]'),
            pinHash: Value(pinHash),
            revision: 1,
            createdAt: _nowMs,
            updatedAt: _nowMs,
          ),
        );
  }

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
          sellingPrice: 5000,
          costPrice: const Value(3500),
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

  return (owner: owner, cashier: cashier, roles: roles);
}

class _InstantReceiptRenderer extends ReceiptRenderer {
  const new();

  @override
  Future<ReceiptRasterResult> renderWidget(
    Widget widget, {
    double width = 384,
    double pixelRatio = 1.0,
    ThemeData? theme,
  }) async => ReceiptRasterResult(
    pngBytes: Uint8List.fromList(const <int>[0x89, 0x50, 0x4E, 0x47]),
    widthPx: width.toInt(),
    heightPx: 500,
    renderDuration: Duration.zero,
  );
}

Future<void> _pumpApp(
  WidgetTester tester, {
  required AppDatabase db,
  required Member activeMember,
  required List<Member> allMembers,
  required List<Role> roles,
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
        sensitiveAuditRepositoryProvider.overrideWithValue(
          InMemorySensitiveAuditRepository(),
        ),
        memberSessionServiceProvider.overrideWithValue(sessionService),
        memberSessionProvider.overrideWith(
          () => _FixedMemberSessionNotifier(activeMember, allMembers),
        ),
        receiptRendererProvider.overrideWithValue(
          const _InstantReceiptRenderer(),
        ),
        receiptPrinterProvider.overrideWithValue(FakeReceiptPrinter()),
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
  group('ShiftService & SalesService shift enforcement (TAS2-35)', () {
    late AppDatabase db;
    late ShiftService shiftService;
    late SalesService salesService;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      await _seedShiftDb(db);
      shiftService = ShiftService(
        db,
        now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
      );
      salesService = SalesService(
        db,
        enabledModules: () => AppModule.all,
        now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
      );
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'blocks selling without an open shift, opens shift atomically, links '
      'sales & returns, computes exact drawer expectedCash ignoring card, '
      'closes offline with denominations & variance, and blocks closed sales',
      () async {
        // 1) Cannot sell without an open shift (AC #2).
        await expectLater(
          salesService.commitSale(
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _cashierId,
            lines: const <SaleLineInput>[
              SaleLineInput(productId: _prodMilk, quantityMilli: 1000),
            ],
            payments: const <SalePaymentInput>[
              SalePaymentInput(method: SalePaymentMethod.cash, amount: 5000),
            ],
          ),
          throwsA(
            isA<SaleException>().having(
              (e) => e.code,
              'code',
              'shift_required',
            ),
          ),
        );

        // 2) Storekeeper without shifts.open_close cannot open a shift.
        await expectLater(
          shiftService.openShift(
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _storekeeperId,
            openingCash: 50000,
          ),
          throwsA(
            isA<ShiftException>().having(
              (e) => e.code,
              'code',
              'shifts_open_close_forbidden',
            ),
          ),
        );

        // 3) Cashier opens shift with 500.00 EGP (50000 piastres) float.
        final opened = await shiftService.openShift(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _cashierId,
          openingCash: 50000,
          notes: 'بداية الوردية الصباحية',
        );
        expect(opened.isOpen, isTrue);
        expect(opened.openingCash, 50000);
        expect(opened.openSyncStatus, 'pending');

        // Outbox has 1 'shifts' doc.
        final openOutbox = await (db.select(
          db.syncOutbox,
        )..where((t) => t.collection.equals('shifts'))).get();
        expect(openOutbox, hasLength(1));
        expect(openOutbox.single.docId, opened.id);

        // Cannot open a second concurrent shift on the same device.
        await expectLater(
          shiftService.openShift(
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _cashierId,
            openingCash: 10000,
          ),
          throwsA(
            isA<ShiftException>().having(
              (e) => e.code,
              'code',
              'shift_already_open',
            ),
          ),
        );

        // 4) Cash sale (3x Milk = 150.00 EGP, paid 200.00 -> 50.00 change ->
        //    net cash +150.00 EGP) + Card sale (2x Milk = 100.00 EGP, 0 cash).
        final cashSale = await salesService.commitSale(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _cashierId,
          shiftId: opened.id,
          lines: const <SaleLineInput>[
            SaleLineInput(productId: _prodMilk, quantityMilli: 3000),
          ],
          payments: const <SalePaymentInput>[
            SalePaymentInput(method: SalePaymentMethod.cash, amount: 20000),
          ],
        );
        expect(cashSale.shiftId, opened.id);

        final cardSale = await salesService.commitSale(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _cashierId,
          shiftId: opened.id,
          lines: const <SaleLineInput>[
            SaleLineInput(productId: _prodMilk, quantityMilli: 2000),
          ],
          payments: const <SalePaymentInput>[
            SalePaymentInput(method: SalePaymentMethod.card, amount: 10000),
          ],
        );
        expect(cardSale.shiftId, opened.id);

        // Partial return of 1 Milk from cashSale (-50.00 EGP cash from drawer)
        // and 1 Milk from cardSale (-50.00 EGP card, 0 from drawer!).
        await salesService.createPartialReturn(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _ownerId,
          saleId: cashSale.id,
          shiftId: opened.id,
          lines: const <SaleReturnLineInput>[
            SaleReturnLineInput(saleLineNo: 1, quantityMilli: 1000),
          ],
          reason: 'منتج تالف',
        );
        await salesService.createPartialReturn(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _ownerId,
          saleId: cardSale.id,
          shiftId: opened.id,
          lines: const <SaleReturnLineInput>[
            SaleReturnLineInput(saleLineNo: 1, quantityMilli: 1000),
          ],
          reason: 'تغيير رأي',
        );

        // Expected cash = 500.00 (opening) + 150.00 (cash sales net) -
        //                 50.00 (cash refund) = 600.00 EGP (60000 piastres).
        final summary = await shiftService.getShiftCashSummary(opened.id);
        expect(summary.openingCash, 50000);
        expect(summary.cashSalesNet, 15000);
        expect(summary.cardSales, 10000);
        expect(summary.cashRefunds, 5000);
        expect(summary.cardRefunds, 5000);
        expect(summary.expectedCash, 60000);

        // 5) Close offline with Egyptian banknotes totaling 580.00 EGP
        //    -> shortage (عجز) of -20.00 EGP (-2000 piastres).
        final closed = await shiftService.closeShift(
          shiftId: opened.id,
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _cashierId,
          countedCash: 58000,
          denominations: const <int, int>{
            20000: 2, // 400 EGP
            10000: 1, // 100 EGP
            5000: 1, // 50 EGP
            2000: 1, // 20 EGP
            1000: 1, // 10 EGP -> 580 EGP total
          },
          notes: 'عجز 20 جنيه',
        );
        expect(closed.isClosed, isTrue);
        expect(closed.expectedCash, 60000);
        expect(closed.countedCash, 58000);
        expect(closed.difference, -2000);
        expect(closed.closeSyncStatus, 'pending');
        expect(closed.denominations[20000], 2);

        // Outbox has immutable shiftCloses/{shiftId}.
        final closeOutbox = await (db.select(
          db.syncOutbox,
        )..where((t) => t.collection.equals('shiftCloses'))).getSingle();
        expect(closeOutbox.docId, opened.id);
        final closePayload =
            jsonDecode(closeOutbox.payloadJson) as Map<String, dynamic>;
        expect(closePayload['expectedCash'], 60000);
        expect(closePayload['countedCash'], 58000);
        expect(closePayload['difference'], -2000);

        // Cannot close the same shift twice.
        await expectLater(
          shiftService.closeShift(
            shiftId: opened.id,
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _cashierId,
            countedCash: 58000,
          ),
          throwsA(
            isA<ShiftException>().having(
              (e) => e.code,
              'code',
              'shift_already_closed',
            ),
          ),
        );

        // Cannot sell against the now-closed shift.
        await expectLater(
          salesService.commitSale(
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _cashierId,
            shiftId: opened.id,
            lines: const <SaleLineInput>[
              SaleLineInput(productId: _prodMilk, quantityMilli: 1000),
            ],
            payments: const <SalePaymentInput>[
              SalePaymentInput(method: SalePaymentMethod.cash, amount: 5000),
            ],
          ),
          throwsA(
            isA<SaleException>().having((e) => e.code, 'code', 'shift_closed'),
          ),
        );
      },
    );

    test(
      'blocks opening a new shift when last_pull_at exceeds maxOfflineHours',
      () async {
        // Set last_pull_at to 25 hours ago (company.maxOfflineHours = 24).
        const twentyFiveHoursAgoMs = _nowMs - (25 * 3600 * 1000);
        await db
            .into(db.syncState)
            .insert(
              SyncStateCompanion.insert(
                key: SyncStateKeys.lastPullAt,
                value: '$twentyFiveHoursAgoMs',
                updatedAt: twentyFiveHoursAgoMs,
              ),
              mode: InsertMode.insertOrReplace,
            );

        await expectLater(
          shiftService.openShift(
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _cashierId,
            openingCash: 50000,
          ),
          throwsA(
            isA<ShiftException>().having(
              (e) => e.code,
              'code',
              'offline_sync_required',
            ),
          ),
        );
      },
    );
  });

  group('ShiftScreen & PosScreen shift gate UI (360dp RTL, TAS2-35)', () {
    testWidgets(
      'PosScreen shows no-shift banner and lets cashier open a shift directly',
      (tester) async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(Duration.zero);
          await db.close();
        });
        final seeded = await _seedShiftDb(db);

        await _pumpApp(
          tester,
          db: db,
          activeMember: seeded.cashier,
          allMembers: [seeded.owner, seeded.cashier],
          roles: seeded.roles,
          home: const PosScreen(),
        );

        expect(find.byKey(const Key('pos_no_shift_banner')), findsOneWidget);

        await tester.tap(find.byKey(const Key('pos_open_shift_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('open_shift_sheet')), findsOneWidget);

        // Pick 500 EGP preset and confirm.
        await tester.tap(find.byKey(const Key('open_shift_preset_50000')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('open_shift_confirm_button')),
        );
        await tester.tap(find.byKey(const Key('open_shift_confirm_button')));
        await tester.pumpAndSettle();

        // Banner disappears once shift is open.
        expect(find.byKey(const Key('pos_no_shift_banner')), findsNothing);
        final active = await tester.runAsync(
          () =>
              ShiftService(db)
                  .getActiveShift(branchId: _branchId, deviceId: _deviceId),
        );
        expect(active, isNotNull);
        expect(active!.openingCash, 50000);
      },
    );

    testWidgets(
      'ShiftScreen opens shift, shows live expected cash, and closes via '
      'Egyptian banknote denomination counter computing overage',
      (tester) async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(Duration.zero);
          await db.close();
        });
        final seeded = await _seedShiftDb(db);

        await _pumpApp(
          tester,
          db: db,
          activeMember: seeded.cashier,
          allMembers: [seeded.owner, seeded.cashier],
          roles: seeded.roles,
          home: const ShiftScreen(),
        );

        expect(find.byKey(const Key('no_open_shift_card')), findsOneWidget);

        // Open shift with 200 EGP float.
        await tester.tap(find.byKey(const Key('open_shift_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('open_shift_preset_20000')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('open_shift_confirm_button')),
        );
        await tester.tap(find.byKey(const Key('open_shift_confirm_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('active_shift_card')), findsOneWidget);

        // Start closing shift and switch to denomination counter.
        await tester.tap(find.byKey(const Key('close_shift_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('close_shift_screen')), findsOneWidget);

        await tester.tap(find.byKey(const Key('close_shift_denom_toggle')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('close_shift_denoms_card')),
          findsOneWidget,
        );

        // Count 1x 200 EGP + 1x 10 EGP = 210 EGP -> +10.00 EGP overage (زيادة).
        await tester.tap(find.byKey(const Key('denom_inc_20000')));
        await tester.pumpAndSettle();
        final tenBtn = find.byKey(const Key('denom_inc_1000'));
        await tester.ensureVisible(tenBtn);
        await tester.tap(tenBtn);
        await tester.pumpAndSettle();

        expect(find.text('زيادة في الدرج'), findsOneWidget);

        await tester.tap(find.byKey(const Key('close_shift_confirm_button')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('close_shift_completed_screen')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('close_shift_done_button')));
        await tester.pumpAndSettle();

        // Back on ShiftScreen: no open shift + closed shift appears in history.
        expect(find.byKey(const Key('no_open_shift_card')), findsOneWidget);
        expect(find.textContaining('زيادة 10.00'), findsOneWidget);
      },
    );
  });
}
