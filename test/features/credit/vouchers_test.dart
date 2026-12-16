import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/role.dart';
import 'package:tashil_erp/core/auth/roles_permissions_provider.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/database/sync_state_keys.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/printing/printing_provider.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/core/printing/receipt_renderer.dart';
import 'package:tashil_erp/features/credit/data/party_balance_calculator.dart';
import 'package:tashil_erp/features/credit/data/voucher_printer_service.dart';
import 'package:tashil_erp/features/credit/data/voucher_service.dart';
import 'package:tashil_erp/features/credit/domain/voucher_models.dart';
import 'package:tashil_erp/features/credit/presentation/vouchers_screen.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';
import 'package:tashil_erp/features/settings/data/local_settings_repository.dart';
import 'package:tashil_erp/features/settings/presentation/settings_provider.dart';
import 'package:tashil_erp/features/shifts/data/shift_service.dart';

const String _companyId = '01J0000000C0MPANY000000001';
const String _branchId = '01J0000000BRANCH0000000001';
const String _deviceId = '01J0000000DEV1CE0000000001';
const String _collectorId = '01J0000000MEMBER0000000001';
const String _noPermId = '01J0000000MEMBER0000000002';
const String _customerId = '01J0000000CVST0MER00000001';
const String _supplierId = '01J0000000SVPP71ER00000001';
const int _fixedNowMs = 1765879200000;

class _StaticActivationNotifier extends DeviceActivationNotifier {
  new(this._state);
  final DeviceActivationState _state;

  @override
  DeviceActivationState build() => _state;
}

class _StaticSessionNotifier extends MemberSessionNotifier {
  new(this._state);
  final MemberSessionState _state;

  @override
  MemberSessionState build() => _state;
}

class _FakeRenderer extends ReceiptRenderer {
  int renderCount = 0;

  @override
  Future<ReceiptRasterResult> renderWidget(
    Widget widget, {
    double width = 384,
    double pixelRatio = 1.0,
    ThemeData? theme,
  }) async {
    renderCount++;
    return ReceiptRasterResult(
      pngBytes: Uint8List.fromList(<int>[137, 80, 78, 71]),
      widthPx: width.round(),
      heightPx: 120,
      renderDuration: const Duration(milliseconds: 2),
    );
  }
}

class _FakePrinter implements ReceiptPrinter {
  ReceiptPrinterStatus nextStatus = ReceiptPrinterStatus.ready;
  int printedCount = 0;

  @override
  Future<ReceiptPrinterStatus> status() async => nextStatus;

  @override
  Future<void> printBitmap(Uint8List pngBytes) async {
    printedCount++;
  }

  @override
  Future<void> feed({int lines = 3}) async {}

  @override
  Future<void> cut() async {}
}

Future<AppDatabase> _seedDb() async {
  final db = AppDatabase(NativeDatabase.memory());
  await db
      .into(db.company)
      .insert(
        CompanyCompanion.insert(
          id: _companyId,
          code: 'TST',
          legalName: 'شركة تسهيل للتجارة',
          tradeName: 'متجر تسهيل',
          createdAt: _fixedNowMs,
          updatedAt: _fixedNowMs,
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
          createdAt: _fixedNowMs,
          updatedAt: _fixedNowMs,
        ),
      );
  await db
      .into(db.syncState)
      .insertOnConflictUpdate(
        SyncStateCompanion.insert(
          key: SyncStateKeys.invoicePrefix,
          value: 'D1',
          updatedAt: _fixedNowMs,
        ),
      );
  await db
      .into(db.syncState)
      .insertOnConflictUpdate(
        SyncStateCompanion.insert(
          key: SyncStateKeys.lastPullAt,
          value: '$_fixedNowMs',
          updatedAt: _fixedNowMs,
        ),
      );
  await db
      .into(db.roles)
      .insert(
        RolesCompanion.insert(
          id: 'collector',
          name: 'محصّل',
          permissionsJson: Value(
            jsonEncode(<String>[
              AppPermission.shiftsOpenClose,
              AppPermission.creditCollect,
            ]),
          ),
          revision: 1,
          createdAt: _fixedNowMs,
          updatedAt: _fixedNowMs,
        ),
      );
  await db
      .into(db.roles)
      .insert(
        RolesCompanion.insert(
          id: 'viewer',
          name: 'مراقب',
          permissionsJson: Value(jsonEncode(<String>[AppPermission.posSell])),
          revision: 1,
          createdAt: _fixedNowMs,
          updatedAt: _fixedNowMs,
        ),
      );
  await db
      .into(db.members)
      .insert(
        MembersCompanion.insert(
          id: _collectorId,
          displayName: 'أحمد المحصّل',
          roleId: 'collector',
          branchIdsJson: Value(jsonEncode(<String>[_branchId])),
          revision: 1,
          createdAt: _fixedNowMs,
          updatedAt: _fixedNowMs,
        ),
      );
  await db
      .into(db.members)
      .insert(
        MembersCompanion.insert(
          id: _noPermId,
          displayName: 'موظف بدون صلاحية',
          roleId: 'viewer',
          branchIdsJson: Value(jsonEncode(<String>[_branchId])),
          revision: 1,
          createdAt: _fixedNowMs,
          updatedAt: _fixedNowMs,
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
          createdAt: _fixedNowMs,
          updatedAt: _fixedNowMs,
        ),
      );
  await db
      .into(db.customers)
      .insert(
        CustomersCompanion.insert(
          id: _customerId,
          name: 'شركة النور للتجارة',
          phone: '01012345678',
          creditLimit: const Value(50000),
          revision: 1,
          createdAt: _fixedNowMs,
          updatedAt: _fixedNowMs,
        ),
      );
  await db
      .into(db.suppliers)
      .insert(
        SuppliersCompanion.insert(
          id: _supplierId,
          name: 'مورد الجملة الرئيسي',
          phone: '01122334455',
          revision: 1,
          createdAt: _fixedNowMs,
          updatedAt: _fixedNowMs,
        ),
      );
  // Seed initial balances: customer owes 200 EGP (+20000),
  // we owe supplier 500 EGP (-50000).
  await db
      .into(db.partyBalances)
      .insert(
        PartyBalancesCompanion.insert(
          id: 'customer_$_customerId',
          partyType: 'customer',
          partyId: _customerId,
          balance: const Value(20000),
          appliedSeq: const Value(0),
          revision: const Value(1),
          updatedAt: _fixedNowMs,
        ),
      );
  await db
      .into(db.partyBalances)
      .insert(
        PartyBalancesCompanion.insert(
          id: 'supplier_$_supplierId',
          partyType: 'supplier',
          partyId: _supplierId,
          balance: const Value(-50000),
          appliedSeq: const Value(0),
          revision: const Value(1),
          updatedAt: _fixedNowMs,
        ),
      );
  return db;
}

void main() {
  group('VoucherService, shift drawer & ledger integration (TAS2-46)', () {
    late AppDatabase db;
    late VoucherService voucherService;
    late ShiftService shiftService;
    late PartyBalanceCalculator balanceCalc;

    setUp(() async {
      db = await _seedDb();
      DateTime clock() =>
          DateTime.fromMillisecondsSinceEpoch(_fixedNowMs, isUtc: true);
      voucherService = VoucherService(db, now: clock);
      shiftService = ShiftService(db, now: clock);
      balanceCalc = PartyBalanceCalculator(db);
    });

    tearDown(() async {
      await db.close();
    });

    test('cash vouchers require an open shift, update shift expectedCash and '
        'party balances, and support immutable voiding', () async {
      // 1) Cash voucher without an open shift is rejected.
      await expectLater(
        () => voucherService.commitVoucher(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _collectorId,
          kind: VoucherKind.receipt,
          partyId: _customerId,
          amount: 5000,
          method: VoucherPaymentMethod.cash,
        ),
        throwsA(
          isA<VoucherException>().having(
            (e) => e.code,
            'code',
            'no_open_shift',
          ),
        ),
      );

      // 2) Non-cash (bank) voucher works even without an open shift!
      final bankReceipt = await voucherService.commitVoucher(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _collectorId,
        kind: VoucherKind.receipt,
        partyId: _customerId,
        amount: 5000, // 50 EGP bank transfer
        method: VoucherPaymentMethod.bank,
        reference: 'TXN-991',
      );
      expect(bankReceipt.shiftId, isNull);
      expect(bankReceipt.balanceBefore, 20000);
      expect(bankReceipt.balanceAfter, 15000);
      expect(
        await balanceCalc.getEffectiveBalance(PartyKind.customer, _customerId),
        15000,
      );

      // 3) Open shift with 100 EGP opening cash.
      final shift = await shiftService.openShift(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _collectorId,
        openingCash: 10000,
      );

      // 4) Cash receipt from customer (+100 EGP to drawer, -100 EGP receivable)
      final cashReceipt = await voucherService.commitVoucher(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _collectorId,
        kind: VoucherKind.receipt,
        partyId: _customerId,
        amount: 10000,
        method: VoucherPaymentMethod.cash,
        note: 'دفعة جزئية',
      );
      expect(cashReceipt.shiftId, shift.id);
      expect(cashReceipt.voucherNo, startsWith('RCV-D1-'));
      expect(cashReceipt.balanceBefore, 15000);
      expect(cashReceipt.balanceAfter, 5000);

      // 5) Cash payment to supplier (-150 EGP drawer, +150 EGP supplier)
      final cashPayment = await voucherService.commitVoucher(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _collectorId,
        kind: VoucherKind.payment,
        partyId: _supplierId,
        amount: 15000,
        method: VoucherPaymentMethod.cash,
      );
      expect(cashPayment.shiftId, shift.id);
      expect(cashPayment.voucherNo, startsWith('PAY-D1-'));
      expect(cashPayment.balanceBefore, -50000);
      expect(cashPayment.balanceAfter, -35000);

      // Shift expectedCash = 10000 + 10000 - 15000 = 5000
      final summary1 = await shiftService.getShiftCashSummary(shift.id);
      expect(summary1.cashVoucherReceipts, 10000);
      expect(summary1.cashVoucherPayments, 15000);
      expect(summary1.voucherReceiptsCount, 1);
      expect(summary1.voucherPaymentsCount, 1);
      expect(summary1.expectedCash, 5000);

      // 6) Void cashReceipt immutably -> restores customer balance to 15000
      //    and shifts expectedCash down by 10000 (5000 -> -5000).
      final voidDoc = await voucherService.voidVoucher(
        voucherId: cashReceipt.id,
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _collectorId,
        reason: 'إدخال بالخطأ',
      );
      expect(voidDoc.isVoid, isTrue);
      expect(voidDoc.voidOfId, cashReceipt.id);
      expect(
        await balanceCalc.getEffectiveBalance(PartyKind.customer, _customerId),
        15000,
      );

      final summary2 = await shiftService.getShiftCashSummary(shift.id);
      expect(summary2.expectedCash, -5000);

      // Double-void blocked
      await expectLater(
        () => voucherService.voidVoucher(
          voucherId: cashReceipt.id,
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _collectorId,
          reason: 'محاولة ثانية',
        ),
        throwsA(
          isA<VoucherException>().having(
            (e) => e.code,
            'code',
            'already_voided',
          ),
        ),
      );

      // Outbox rows enqueued for all 4 vouchers
      final outboxRows = await (db.select(
        db.syncOutbox,
      )..where((t) => t.collection.equals('vouchers'))).get();
      expect(outboxRows, hasLength(4));
    });

    test('enforces credit.collect RBAC and rejects cash_customer', () async {
      await expectLater(
        () => voucherService.commitVoucher(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _noPermId,
          kind: VoucherKind.receipt,
          partyId: _customerId,
          amount: 1000,
          method: VoucherPaymentMethod.bank,
        ),
        throwsA(
          isA<VoucherException>().having(
            (e) => e.code,
            'code',
            'credit_collect_forbidden',
          ),
        ),
      );

      await expectLater(
        () => voucherService.commitVoucher(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _collectorId,
          kind: VoucherKind.receipt,
          partyId: kCashCustomerId,
          amount: 1000,
          method: VoucherPaymentMethod.bank,
        ),
        throwsA(
          isA<VoucherException>().having(
            (e) => e.code,
            'code',
            'cash_customer_not_allowed',
          ),
        ),
      );
    });

    test(
      'VoucherPrinterService prints 58mm slip and handles out-of-paper cleanly',
      () async {
        final renderer = _FakeRenderer();
        final printer = _FakePrinter();
        final service = VoucherPrinterService(
          renderer: renderer,
          printer: printer,
        );

        final v = await voucherService.commitVoucher(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _collectorId,
          kind: VoucherKind.receipt,
          partyId: _customerId,
          amount: 5000,
          method: VoucherPaymentMethod.bank,
        );

        final ok = await service.printVoucher(v);
        expect(ok.succeeded, isTrue);
        expect(renderer.renderCount, 1);
        expect(printer.printedCount, 1);

        printer.nextStatus = ReceiptPrinterStatus.outOfPaper;
        final fail = await service.printVoucher(v, isCopy: true);
        expect(fail.succeeded, isFalse);
        expect(fail.printerStatus, ReceiptPrinterStatus.outOfPaper);
      },
    );
  });

  group('VouchersScreen widget tests (360dp RTL, TAS2-46)', () {
    late AppDatabase db;

    setUp(() async {
      db = await _seedDb();
      final shiftService = ShiftService(
        db,
        now: () =>
            DateTime.fromMillisecondsSinceEpoch(_fixedNowMs, isUtc: true),
      );
      await shiftService.openShift(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _collectorId,
        openingCash: 10000,
      );
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets(
      'collects full customer balance, prints 58mm receipt, and enforces RBAC',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final identity = DeviceIdentity(
          companyId: _companyId,
          branchId: _branchId,
          deviceId: _deviceId,
          invoicePrefix: 'D1',
          label: 'SUNMI V3',
          activatedAtMs: _fixedNowMs,
        );
        const collector = Member(
          id: _collectorId,
          displayName: 'أحمد المحصّل',
          roleId: 'collector',
          status: MemberStatus.active,
          createdAtMs: _fixedNowMs,
          updatedAtMs: _fixedNowMs,
          branchIds: <String>[_branchId],
        );
        const collectorRole = Role(
          id: 'collector',
          name: 'محصّل',
          isSystem: false,
          permissions: <String>[AppPermission.creditCollect],
          maxDiscountBp: 0,
          createdAtMs: _fixedNowMs,
          updatedAtMs: _fixedNowMs,
        );
        final renderer = _FakeRenderer();
        final printer = _FakePrinter();
        final settingsRepo = InMemoryLocalSettingsRepository();
        addTearDown(settingsRepo.dispose);

        // 1) Role without credit.collect sees forbidden message
        const noPermRole = Role(
          id: 'viewer',
          name: 'مراقب',
          isSystem: false,
          permissions: <String>[AppPermission.posSell],
          maxDiscountBp: 0,
          createdAtMs: _fixedNowMs,
          updatedAtMs: _fixedNowMs,
        );
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey<String>('vouchers_forbidden_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              enabledModulesProvider.overrideWithValue(AppModule.all),
              deviceActivationProvider.overrideWith(
                () => _StaticActivationNotifier(
                  DeviceActivationState.fromIdentity(identity),
                ),
              ),
              memberSessionProvider.overrideWith(
                () => _StaticSessionNotifier(
                  const MemberSessionState(activeMember: collector),
                ),
              ),
              activeMemberRoleProvider.overrideWith((ref) async => noPermRole),
            ],
            child: MaterialApp(
              theme: TashilTheme.light(),
              home: const Directionality(
                textDirection: TextDirection.rtl,
                child: VouchersScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('vouchers_forbidden_message')),
          findsOneWidget,
        );

        // 2) Authorized collector collects full customer balance & prints slip
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey<String>('vouchers_allowed_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              enabledModulesProvider.overrideWithValue(AppModule.all),
              localSettingsRepositoryProvider.overrideWithValue(settingsRepo),
              receiptRendererProvider.overrideWithValue(renderer),
              receiptPrinterProvider.overrideWithValue(printer),
              deviceActivationProvider.overrideWith(
                () => _StaticActivationNotifier(
                  DeviceActivationState.fromIdentity(identity),
                ),
              ),
              memberSessionProvider.overrideWith(
                () => _StaticSessionNotifier(
                  const MemberSessionState(activeMember: collector),
                ),
              ),
              activeMemberRoleProvider.overrideWith(
                (ref) async => collectorRole,
              ),
            ],
            child: MaterialApp(
              theme: TashilTheme.light(),
              home: const Directionality(
                textDirection: TextDirection.rtl,
                child: VouchersScreen(
                  initialPartyId: _customerId,
                  initialPartyName: 'شركة النور للتجارة',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('شركة النور للتجارة'), findsOneWidget);
        expect(
          find.byKey(const Key('voucher_fill_full_balance_button')),
          findsOneWidget,
        );

        // Tap "تحصيل كامل" -> fills 200 EGP
        await tester.tap(
          find.byKey(const Key('voucher_fill_full_balance_button')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('voucher_projected_balance_banner')),
          findsOneWidget,
        );

        // Scroll to & tap "حفظ وطباعة"
        await tester.scrollUntilVisible(
          find.byKey(const Key('voucher_commit_button')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.byKey(const Key('voucher_commit_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('voucher_result_banner')), findsOneWidget);
        expect(printer.printedCount, 1);

        // Customer balance is now 0
        final newBal = await PartyBalanceCalculator(db)
            .getEffectiveBalance(PartyKind.customer, _customerId);
        expect(newBal, 0);

        // Open 58mm receipt preview sheet and reprint from preview
        await tester.scrollUntilVisible(
          find.byKey(const Key('voucher_result_preview_button')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(
          find.byKey(const Key('voucher_result_preview_button')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('voucher_receipt_preview')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const Key('voucher_preview_reprint_button')),
        );
        await tester.pumpAndSettle();
        expect(printer.printedCount, 2);

        // Switch to supplier payment ("سداد مورد"), pick supplier, pay via bank
        await tester.scrollUntilVisible(
          find.byKey(const Key('voucher_kind_selector')),
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('سداد مورد'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('voucher_pick_party_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('مورد الجملة الرئيسي'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('voucher_amount_field')),
          '100',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('بنك'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('voucher_reference_field')),
          'BNK-77',
        );
        await tester.enterText(
          find.byKey(const Key('voucher_note_field')),
          'تحويل بنكي للمورد',
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.byKey(const Key('voucher_commit_button')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.byKey(const Key('voucher_commit_button')));
        await tester.pumpAndSettle();

        expect(printer.printedCount, 3);
        final suppBal = await PartyBalanceCalculator(db)
            .getEffectiveBalance(PartyKind.supplier, _supplierId);
        expect(suppBal, -40000); // -50000 + 10000 = -40000

        // Open preview from result banner and void the supplier voucher via UI
        await tester.scrollUntilVisible(
          find.byKey(const Key('voucher_result_preview_button')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(
          find.byKey(const Key('voucher_result_preview_button')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('voucher_preview_void_button')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('voucher_preview_void_button')));
        await tester.pumpAndSettle();

        // Empty reason shows inline validation error
        await tester.tap(find.byKey(const Key('voucher_void_confirm_button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('voucher_void_error_text')),
          findsOneWidget,
        );

        // Enter valid reason and confirm immutable void
        await tester.enterText(
          find.byKey(const Key('voucher_void_reason_field')),
          'خطأ في التحويل',
        );
        await tester.tap(find.byKey(const Key('voucher_void_confirm_button')));
        await tester.pumpAndSettle();

        final restoredSuppBal = await PartyBalanceCalculator(db)
            .getEffectiveBalance(PartyKind.supplier, _supplierId);
        expect(restoredSuppBal, -50000);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
      },
    );

    test('VoucherService validates edge errors and VoucherPrinterService loads '
        'company profile', () async {
      final service = VoucherService(db);
      final disabledService = VoucherService(
        db,
        enabledModules: () => const <String>{AppModule.core},
      );

      await expectLater(
        () => service.commitVoucher(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _collectorId,
          kind: VoucherKind.receipt,
          partyId: _customerId,
          amount: 0,
          method: VoucherPaymentMethod.cash,
        ),
        throwsA(
          isA<VoucherException>().having(
            (e) => e.code,
            'code',
            'invalid_amount',
          ),
        ),
      );
      await expectLater(
        () => disabledService.commitVoucher(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _collectorId,
          kind: VoucherKind.receipt,
          partyId: _customerId,
          amount: 1000,
          method: VoucherPaymentMethod.bank,
        ),
        throwsA(
          isA<VoucherException>().having(
            (e) => e.code,
            'code',
            'credit_module_disabled',
          ),
        ),
      );
      await expectLater(
        () => service.voidVoucher(
          voucherId: '01J0000000N0TV0VCH00000001',
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _collectorId,
          reason: '   ',
        ),
        throwsA(
          isA<VoucherException>().having(
            (e) => e.code,
            'code',
            'reason_required',
          ),
        ),
      );
      await expectLater(
        () => service.voidVoucher(
          voucherId: '01J0000000N0TV0VCH00000001',
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _collectorId,
          reason: 'سبب صحيح',
        ),
        throwsA(
          isA<VoucherException>().having(
            (e) => e.code,
            'code',
            'voucher_not_found',
          ),
        ),
      );

      final v = await service.commitVoucher(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _collectorId,
        kind: VoucherKind.payment,
        partyId: _supplierId,
        amount: 2500,
        method: VoucherPaymentMethod.wallet,
        reference: 'W-1',
        note: 'محفظة',
      );
      final settingsRepo = DriftLocalSettingsRepository(db);
      final printerSvc = VoucherPrinterService(
        renderer: _FakeRenderer(),
        printer: _FakePrinter(),
        settingsRepository: settingsRepo,
      );
      final doc = await printerSvc.buildDocument(v, isCopy: true);
      expect(doc.storeName, 'متجر تسهيل');
      expect(doc.branchName, 'الفرع الرئيسي');
      expect(doc.isCopy, isTrue);
      expect(v.ledgerDelta, 2500);

      // Voiding a voucher from another branch is rejected (`branch_mismatch`)
      // even for a company-wide owner.
      const ownerId = '01J00000000WNER00000000099';
      await db
          .into(db.members)
          .insert(
            MembersCompanion.insert(
              id: ownerId,
              displayName: 'مالك الشركة',
              roleId: 'owner',
              branchIdsJson: const Value('[]'),
              revision: 1,
              createdAt: 1797415200000,
              updatedAt: 1797415200000,
            ),
          );
      const otherBranchId = '01J0000000BRANCH0000000099';
      await expectLater(
        () => service.voidVoucher(
          voucherId: v.id,
          branchId: otherBranchId,
          deviceId: _deviceId,
          createdBy: ownerId,
          reason: 'فرع مختلف',
        ),
        throwsA(
          isA<VoucherException>().having(
            (e) => e.code,
            'code',
            'branch_mismatch',
          ),
        ),
      );
    });
  });
}
