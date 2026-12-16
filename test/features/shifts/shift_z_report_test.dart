import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/auth/drift_role_store.dart';
import 'package:tashil_erp/core/auth/manager_approval_proof.dart';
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
import 'package:tashil_erp/core/design/widgets/z_report_preview.dart';
import 'package:tashil_erp/core/printing/fake_receipt_printer.dart';
import 'package:tashil_erp/core/printing/printing_provider.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/core/printing/receipt_renderer.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';
import 'package:tashil_erp/features/pos/data/sales_service.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';
import 'package:tashil_erp/features/settings/data/local_settings_repository.dart';
import 'package:tashil_erp/features/shifts/data/shift_service.dart';
import 'package:tashil_erp/features/shifts/data/shift_z_report_printer_service.dart';
import 'package:tashil_erp/features/shifts/domain/shift_models.dart';
import 'package:tashil_erp/features/shifts/presentation/shift_screen.dart';

const _nowMs = 1797415200000;
const _companyId = '01J0000000C0MPANY000000001';
const _branchId = '01J0000000BRANCH0000000001';
const _deviceId = '01J0000000DEV1CE0000000001';
const _ownerId = '01J0000000MEMBER0000000001';
const _cashierId = '01J0000000MEMBER0000000002';
const _cashier2Id = '01J0000000MEMBER0000000003';
const _unitPiece = '01J0000000UN1T000000000001';
const _prodMilk = '01J0000000PR0D000000000001';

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

class _InstantReceiptRenderer extends ReceiptRenderer {
  new([this.renderedWidgets]);

  final List<Widget>? renderedWidgets;

  @override
  Future<ReceiptRasterResult> renderWidget(
    Widget widget, {
    double width = 384,
    double pixelRatio = 1.0,
    ThemeData? theme,
  }) async {
    renderedWidgets?.add(widget);
    return ReceiptRasterResult(
      pngBytes: Uint8List.fromList(const <int>[0x89, 0x50, 0x4E, 0x47]),
      widthPx: width.toInt(),
      heightPx: 500,
      renderDuration: Duration.zero,
    );
  }
}

/// Fake printer whose [printBitmap] succeeds, while a configurable post-print
/// step ([feed] or [cut]) throws [PrinterException] once.
class _PostBitmapFailReceiptPrinter extends FakeReceiptPrinter {
  new({this.failFeedOnce = false, this.failCutOnce = false});

  bool failFeedOnce;
  bool failCutOnce;

  @override
  Future<void> feed({int lines = 3}) async {
    if (failFeedOnce) {
      failFeedOnce = false;
      throw const PrinterException(
        status: ReceiptPrinterStatus.error,
        messageAr: 'تعذّر سحب الورق بعد الطباعة.',
      );
    }
    await super.feed(lines: lines);
  }

  @override
  Future<void> cut() async {
    if (failCutOnce) {
      failCutOnce = false;
      throw const PrinterException(
        status: ReceiptPrinterStatus.error,
        messageAr: 'تعذّر قص الورق بعد الطباعة.',
      );
    }
    await super.cut();
  }
}

Future<({Member owner, Member cashier, Member cashier2, List<Role> roles})>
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
          id: _branchId,
          name: 'فرع المعادي',
          code: 'MAADI',
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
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

  final ownerPinHash = hashPin('1234', iterations: kMinPinIterations);
  final ownerParams = generatePinApprovalParams(iterations: kMinPinIterations);
  final cashierPinHash = hashPin('5678', iterations: kMinPinIterations);
  final cashierParams = generatePinApprovalParams(
    iterations: kMinPinIterations,
  );

  final owner = Member(
    id: _ownerId,
    displayName: 'محمد المدير',
    roleId: SystemRoleId.owner,
    branchIds: const [_branchId],
    pinHash: ownerPinHash,
    pinApprovalParams: ownerParams,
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
    pinApprovalParams: cashierParams,
    status: MemberStatus.active,
    createdAtMs: _nowMs,
    updatedAtMs: _nowMs,
  );
  final cashier2 = Member(
    id: _cashier2Id,
    displayName: 'أحمد الكاشير',
    roleId: SystemRoleId.cashier,
    branchIds: const [_branchId],
    pinHash: cashierPinHash,
    pinApprovalParams: cashierParams,
    status: MemberStatus.active,
    createdAtMs: _nowMs,
    updatedAtMs: _nowMs,
  );
  for (final m in [owner, cashier, cashier2]) {
    await db
        .into(db.members)
        .insert(
          MembersCompanion.insert(
            id: m.id,
            displayName: m.displayName,
            roleId: m.roleId,
            branchIdsJson: const Value('["$_branchId"]'),
            pinHash: Value(m.pinHash),
            pinApprovalParams: Value(m.pinApprovalParams),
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
          sellingPrice: 5000, // 50.00 EGP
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

  return (owner: owner, cashier: cashier, cashier2: cashier2, roles: roles);
}

Future<void> _pumpShiftApp(
  WidgetTester tester, {
  required AppDatabase db,
  required Member activeMember,
  required List<Member> allMembers,
  required List<Role> roles,
  required FakeReceiptPrinter printer,
  required Widget home,
  ReceiptRenderer? renderer,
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
  final auditRepo = DriftSensitiveAuditRepository(
    db,
    branchId: () => _branchId,
    deviceId: () => _deviceId,
    now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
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
        sensitiveAuditRepositoryProvider.overrideWithValue(auditRepo),
        memberSessionServiceProvider.overrideWithValue(sessionService),
        pinApprovalKeyDeriverProvider.overrideWithValue(
          (pin, params) async => derivePinApprovalKey(pin, params),
        ),
        memberSessionProvider.overrideWith(
          () => _FixedMemberSessionNotifier(activeMember, allMembers),
        ),
        receiptRendererProvider.overrideWithValue(
          renderer ?? _InstantReceiptRenderer(),
        ),
        receiptPrinterProvider.overrideWithValue(printer),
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
  group('ShiftZReportData & ShiftZReportPrinterService (TAS2-45)', () {
    testWidgets('aggregates sales by method, discounts, returns, expenses, '
        'cash in/out, expected/counted/diff and prints 384px Z-Report + copy', (
      tester,
    ) async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final seeded = await _seedDb(db);
      final shiftService = ShiftService(
        db,
        now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
      );
      final salesService = SalesService(
        db,
        enabledModules: () => AppModule.all,
        now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
      );

      // 1) Open shift with 500 EGP float.
      final shift = await shiftService.openShift(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _cashierId,
        openingCash: 50000,
      );

      // 2) Sale 1: 3x 50 EGP = 150 EGP with 10 EGP invoice discount -> 140 EGP
      //    paid 200 EGP cash (60 EGP change -> net cash 140 EGP).
      final sale1 = await salesService.commitSale(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _ownerId,
        shiftId: shift.id,
        invoiceDiscount: 1000,
        lines: const <SaleLineInput>[
          SaleLineInput(productId: _prodMilk, quantityMilli: 3000),
        ],
        payments: const <SalePaymentInput>[
          SalePaymentInput(method: SalePaymentMethod.cash, amount: 20000),
        ],
      );

      // 3) Sale 2: 2x 50 EGP = 100 EGP paid split (60 card + 40 wallet).
      await salesService.commitSale(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _cashierId,
        shiftId: shift.id,
        lines: const <SaleLineInput>[
          SaleLineInput(productId: _prodMilk, quantityMilli: 2000),
        ],
        payments: const <SalePaymentInput>[
          SalePaymentInput(method: SalePaymentMethod.card, amount: 6000),
          SalePaymentInput(method: SalePaymentMethod.wallet, amount: 4000),
        ],
      );

      // 4) Partial return on Sale 1: return 1 unit (~46.67 EGP cash refund).
      final ret = await salesService.createPartialReturn(
        saleId: sale1.id,
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _ownerId,
        shiftId: shift.id,
        reason: 'تالف',
        lines: const <SaleReturnLineInput>[
          SaleReturnLineInput(saleLineNo: 1, quantityMilli: 1000),
        ],
      );

      // 5) Manual cash-in 200 EGP + cash-out 100 EGP (with manager PIN key).
      await shiftService.recordCashMovement(
        shiftId: shift.id,
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _cashierId,
        type: CashMovementType.cashIn,
        amount: 20000,
        reason: 'فكة للدرج',
      );
      final ownerKey = derivePinApprovalKey(
        '1234',
        seeded.owner.pinApprovalParams!,
      )!;
      await shiftService.recordCashMovement(
        shiftId: shift.id,
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _cashierId,
        approvedBy: _ownerId,
        managerApproval: ManagerPinVerification(
          approverMemberId: _ownerId,
          approverName: seeded.owner.displayName,
          approvalKeyB64: ownerKey,
          verifiedAtMs: _nowMs,
          expiresAtMs: _nowMs + kManagerApprovalTtlMs,
        ),
        type: CashMovementType.cashOut,
        amount: 10000,
        reason: 'توريد للمالك',
      );

      // 6) Close shift with 5.00 EGP shortage.
      final liveSummary = await shiftService.getShiftCashSummary(shift.id);
      final expected = liveSummary.expectedCash;
      expect(expected, 50000 + 14000 - ret.total + 20000 - 10000);

      final closed = await shiftService.closeShift(
        shiftId: shift.id,
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _ownerId,
        countedCash: expected - 500,
        notes: 'عجز 5 جنيه',
      );

      // 7) Print original Z-Report and reprint copy on FakeReceiptPrinter.
      final printer = FakeReceiptPrinter();
      final printerService = ShiftZReportPrinterService(
        shiftService: shiftService,
        settingsRepository: DriftLocalSettingsRepository(db),
        renderer: const ReceiptRenderer(),
        printer: printer,
      );

      final firstResult = await tester.runAsync(
        () => printerService.printZReport(closed),
      );
      expect(firstResult!.isPrinted, isTrue);
      expect(firstResult.isCopy, isFalse);
      expect(firstResult.metrics!.widthPx, ReceiptRenderer.expectedWidthPx);
      expect(printer.printedBitmaps, hasLength(1));

      final report = firstResult.report!;
      expect(report.storeName, 'ماركت تسهيل');
      expect(report.closedByName, 'محمد المدير');
      expect(report.summary.salesCount, 2);
      expect(report.summary.cashSalesNet, 14000);
      expect(report.summary.cardSales, 6000);
      expect(report.summary.walletSales, 4000);
      expect(report.summary.creditSales, 0);
      expect(report.summary.grossSales, 24000);
      expect(report.summary.discountsTotal, 1000);
      expect(report.summary.returnsCount, 1);
      expect(report.summary.cashRefunds, ret.total);
      expect(report.summary.cashIn, 20000);
      expect(report.summary.cashOut, 10000);
      expect(report.summary.cashExpenses, 0);
      expect(report.expectedCash, expected);
      expect(report.countedCash, expected - 500);
      expect(report.difference, -500);
      expect(report.movements, hasLength(2));

      // Reprint with `نسخة` watermark without duplicating shift_closes.
      final copyResult = await tester.runAsync(
        () => printerService.reprintZReportByShiftId(closed.id),
      );
      expect(copyResult!.isPrinted, isTrue);
      expect(copyResult.isCopy, isTrue);
      expect(copyResult.report!.isCopy, isTrue);
      expect(printer.printedBitmaps, hasLength(2));
      expect(await db.select(db.shiftCloses).get(), hasLength(1));

      // Hardware failure (out of paper) returns clean Arabic error without
      // throwing or losing the closed shift.
      printer.simulatedStatus = ReceiptPrinterStatus.outOfPaper;
      final failedResult = await tester.runAsync(
        () => printerService.reprintZReportByShiftId(closed.id),
      );
      expect(failedResult!.isFailed, isTrue);
      expect(failedResult.bitmapSent, isFalse);
      expect(failedResult.printerStatus, ReceiptPrinterStatus.outOfPaper);
      expect(failedResult.errorMessageAr, isNotEmpty);
      expect(printer.printedBitmaps, hasLength(2));
    });

    test('marks original as printed once printBitmap succeeds so retry after '
        'cut/feed failure always prints a COPY (نسخة)', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await _seedDb(db);
      final shiftService = ShiftService(
        db,
        now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
      );

      final shift = await shiftService.openShift(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _cashierId,
        openingCash: 25000,
      );
      final closed = await shiftService.closeShift(
        shiftId: shift.id,
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _cashierId,
        countedCash: 25000,
      );

      final rendered = <Widget>[];
      final printer = _PostBitmapFailReceiptPrinter(failCutOnce: true);
      final printerService = ShiftZReportPrinterService(
        shiftService: shiftService,
        settingsRepository: DriftLocalSettingsRepository(db),
        renderer: _InstantReceiptRenderer(rendered),
        printer: printer,
      );

      // First attempt: printBitmap succeeds, cut() throws -> failed with
      // bitmapSent == true and original marked as printed.
      final first = await printerService.printZReport(closed);
      expect(first.isFailed, isTrue);
      expect(first.bitmapSent, isTrue);
      expect(first.isCopy, isFalse);
      expect(printerService.hasSentOriginalForShift(closed.id), isTrue);
      expect(printer.printedBitmaps, hasLength(1));
      expect((rendered.single as ShiftZReportPreview).isCopy, isFalse);

      // Retry without passing isCopy -> service automatically forces COPY
      // watermark ('نسخة'), never printing a second original.
      final retry = await printerService.printZReport(closed);
      expect(retry.isPrinted, isTrue);
      expect(retry.bitmapSent, isTrue);
      expect(retry.isCopy, isTrue);
      expect(retry.report!.isCopy, isTrue);
      expect(printer.printedBitmaps, hasLength(2));
      expect((rendered[1] as ShiftZReportPreview).isCopy, isTrue);

      // Also verify feed() failure after printBitmap marks original printed.
      final rendered2 = <Widget>[];
      final feedFailPrinter = _PostBitmapFailReceiptPrinter(failFeedOnce: true);
      final printerService2 = ShiftZReportPrinterService(
        shiftService: shiftService,
        settingsRepository: DriftLocalSettingsRepository(db),
        renderer: _InstantReceiptRenderer(rendered2),
        printer: feedFailPrinter,
      );
      final firstFeedFail = await printerService2.printZReport(closed);
      expect(firstFeedFail.isFailed, isTrue);
      expect(firstFeedFail.bitmapSent, isTrue);
      expect(firstFeedFail.isCopy, isFalse);
      final secondFeedOk = await printerService2.printZReport(closed);
      expect(secondFeedOk.isPrinted, isTrue);
      expect(secondFeedOk.isCopy, isTrue);
      expect((rendered2[1] as ShiftZReportPreview).isCopy, isTrue);
    });
  });

  group('Z-Report auto-print on close & Manager past shifts UI (TAS2-45)', () {
    testWidgets(
      'closing a shift commits first, auto-prints Z-Report, and allows clean '
      'reprint (Commit, then print)',
      (tester) async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(Duration.zero);
          await db.close();
        });
        final seeded = await _seedDb(db);
        final shiftService = ShiftService(
          db,
          now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
        );
        final openShift = await shiftService.openShift(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _cashierId,
          openingCash: 20000,
        );
        final printer = FakeReceiptPrinter();

        await _pumpShiftApp(
          tester,
          db: db,
          activeMember: seeded.cashier,
          allMembers: [seeded.owner, seeded.cashier, seeded.cashier2],
          roles: seeded.roles,
          printer: printer,
          home: CloseShiftScreen(shift: openShift),
        );

        // Enter 200 EGP counted cash and confirm close.
        await tester.ensureVisible(find.text('2'));
        await tester.tap(find.text('2'));
        await tester.ensureVisible(find.text('0'));
        await tester.tap(find.text('0'));
        await tester.tap(find.text('0'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('close_shift_confirm_button')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('close_shift_completed_screen')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('close_shift_printed_banner')),
          findsOneWidget,
        );
        expect(printer.printedBitmaps, hasLength(1));

        // Tap reprint button -> prints a second (copy) bitmap without
        // duplicating shift_closes.
        await tester.tap(find.byKey(const Key('close_shift_reprint_z_button')));
        await tester.pumpAndSettle();
        expect(printer.printedBitmaps, hasLength(2));
        expect(await db.select(db.shiftCloses).get(), hasLength(1));
      },
    );

    testWidgets(
      'printer failure on shift close never loses or duplicates close and '
      'allows retry once paper is restored (Commit, then print)',
      (tester) async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(Duration.zero);
          await db.close();
        });
        final seeded = await _seedDb(db);
        final shiftService = ShiftService(
          db,
          now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
        );
        final openShift = await shiftService.openShift(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _cashierId,
          openingCash: 20000,
        );
        final printer = FakeReceiptPrinter(
          simulatedStatus: ReceiptPrinterStatus.outOfPaper,
        );

        final rendered = <Widget>[];
        await _pumpShiftApp(
          tester,
          db: db,
          activeMember: seeded.cashier,
          allMembers: [seeded.owner, seeded.cashier, seeded.cashier2],
          roles: seeded.roles,
          printer: printer,
          renderer: _InstantReceiptRenderer(rendered),
          home: CloseShiftScreen(shift: openShift),
        );

        await tester.tap(find.byKey(const Key('close_shift_confirm_button')));
        await tester.pumpAndSettle();

        // Shift close is safely committed in Drift despite printer error.
        expect(await db.select(db.shiftCloses).get(), hasLength(1));
        expect(
          find.byKey(const Key('close_shift_print_error_banner')),
          findsOneWidget,
        );
        expect(printer.printedBitmaps, isEmpty);
        // Pre-print failure -> original was never printed, button stays
        // `طباعة Z`.
        expect(find.text('طباعة Z'), findsOneWidget);

        // Restore paper and retry -> prints original (isCopy == false) cleanly
        // with still only 1 close.
        printer.simulatedStatus = ReceiptPrinterStatus.ready;
        await tester.tap(find.byKey(const Key('close_shift_reprint_z_button')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('close_shift_printed_banner')),
          findsOneWidget,
        );
        expect(find.text('تمت طباعة تقرير Z بنجاح.'), findsOneWidget);
        expect(printer.printedBitmaps, hasLength(1));
        expect((rendered.single as ShiftZReportPreview).isCopy, isFalse);
        expect(await db.select(db.shiftCloses).get(), hasLength(1));
      },
    );

    testWidgets('post-print cut failure marks original as printed so retry on '
        'CloseShiftScreen prints as a COPY (نسخة)', (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
        await db.close();
      });
      final seeded = await _seedDb(db);
      final shiftService = ShiftService(
        db,
        now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
      );
      final openShift = await shiftService.openShift(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _cashierId,
        openingCash: 20000,
      );
      final printer = _PostBitmapFailReceiptPrinter(failCutOnce: true);
      final rendered = <Widget>[];

      await _pumpShiftApp(
        tester,
        db: db,
        activeMember: seeded.cashier,
        allMembers: [seeded.owner, seeded.cashier, seeded.cashier2],
        roles: seeded.roles,
        printer: printer,
        renderer: _InstantReceiptRenderer(rendered),
        home: CloseShiftScreen(shift: openShift),
      );

      await tester.tap(find.byKey(const Key('close_shift_confirm_button')));
      await tester.pumpAndSettle();

      // Bitmap was already sent before cut() threw -> error banner shown,
      // button flips to `إعادة الطباعة`, and 1 original bitmap was sent.
      expect(
        find.byKey(const Key('close_shift_print_error_banner')),
        findsOneWidget,
      );
      expect(find.text('إعادة الطباعة'), findsOneWidget);
      expect(printer.printedBitmaps, hasLength(1));
      expect((rendered.single as ShiftZReportPreview).isCopy, isFalse);

      // Retry prints a watermarked COPY ('نسخة'), never a second original.
      await tester.tap(find.byKey(const Key('close_shift_reprint_z_button')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('close_shift_printed_banner')),
        findsOneWidget,
      );
      expect(find.text('تمت طباعة نسخة تقرير Z.'), findsOneWidget);
      expect(printer.printedBitmaps, hasLength(2));
      expect((rendered[1] as ShiftZReportPreview).isCopy, isTrue);
      expect(await db.select(db.shiftCloses).get(), hasLength(1));
    });

    testWidgets('manager sees all cashiers shifts, filters by variance, opens '
        'Z-Report + 58mm preview, and reprints; cashier sees own only', (
      tester,
    ) async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
        await db.close();
      });
      final seeded = await _seedDb(db);
      var clockMs = _nowMs;
      final shiftService = ShiftService(
        db,
        now: () => DateTime.fromMillisecondsSinceEpoch(clockMs, isUtc: true),
      );

      // Shift 1 (cashier 1) closed with -10 EGP shortage.
      final s1 = await shiftService.openShift(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _cashierId,
        openingCash: 50000,
      );
      clockMs += 3600000;
      await shiftService.closeShift(
        shiftId: s1.id,
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _cashierId,
        countedCash: 49000,
      );

      // Shift 2 (cashier 2) closed exact (0 variance).
      clockMs += 3600000;
      final s2 = await shiftService.openShift(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _cashier2Id,
        openingCash: 30000,
      );
      clockMs += 3600000;
      await shiftService.closeShift(
        shiftId: s2.id,
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _cashier2Id,
        countedCash: 30000,
      );

      // 1) Manager/owner sees BOTH cashiers' closed shifts and filter chips.
      final printer = FakeReceiptPrinter();
      await _pumpShiftApp(
        tester,
        db: db,
        activeMember: seeded.owner,
        allMembers: [seeded.owner, seeded.cashier, seeded.cashier2],
        roles: seeded.roles,
        printer: printer,
        home: const ShiftScreen(),
      );

      expect(find.byKey(const Key('shift_history_filters')), findsOneWidget);
      expect(find.byKey(Key('closed_shift_card_${s1.id}')), findsOneWidget);
      expect(find.byKey(Key('closed_shift_card_${s2.id}')), findsOneWidget);

      // Filter to shortage only -> only s1 remains.
      await tester.tap(find.byKey(const Key('shift_filter_shortage')));
      await tester.pumpAndSettle();
      expect(find.byKey(Key('closed_shift_card_${s1.id}')), findsOneWidget);
      expect(find.byKey(Key('closed_shift_card_${s2.id}')), findsNothing);

      // Tap s1 card -> opens ShiftZReportScreen with full breakdown + 58mm
      // preview toggle + reprint button.
      await tester.tap(find.byKey(Key('closed_shift_card_${s1.id}')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('shift_z_report_screen')), findsOneWidget);
      expect(find.byKey(const Key('z_report_breakdown_cards')), findsOneWidget);

      // Switch to 58mm thermal preview and check copy watermark.
      await tester.tap(find.text('معاينة 58mm'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('z_report_preview_root')), findsOneWidget);
      expect(find.byKey(const Key('z_report_copy_banner')), findsOneWidget);

      // Tap `طباعة نسخة` -> prints 1 bitmap.
      await tester.tap(find.byKey(const Key('z_report_reprint_button')));
      await tester.pumpAndSettle();
      expect(printer.printedBitmaps, hasLength(1));

      // 2) Cashier 1 sees ONLY their own closed shift (s1), not s2.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await _pumpShiftApp(
        tester,
        db: db,
        activeMember: seeded.cashier,
        allMembers: [seeded.owner, seeded.cashier, seeded.cashier2],
        roles: seeded.roles,
        printer: printer,
        home: const ShiftScreen(),
      );
      expect(find.byKey(const Key('shift_history_filters')), findsNothing);
      expect(find.byKey(Key('closed_shift_card_${s1.id}')), findsOneWidget);
      expect(find.byKey(Key('closed_shift_card_${s2.id}')), findsNothing);
    });
  });
}
