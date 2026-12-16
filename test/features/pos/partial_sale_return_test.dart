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
import 'package:tashil_erp/core/printing/receipt_document.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/core/printing/receipt_renderer.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';
import 'package:tashil_erp/features/pos/data/sales_service.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';
import 'package:tashil_erp/features/pos/domain/sale_receipt_builder.dart';
import 'package:tashil_erp/features/pos/presentation/pos_provider.dart';
import 'package:tashil_erp/features/pos/presentation/sales_history_screen.dart';

// 2026-12-16 10:00 UTC => 12:00 Cairo => businessDay 20261216.
const _todayMs = 1797415200000;
// 2026-12-15 10:00 UTC => 12:00 Cairo => businessDay 20261215.
const _yesterdayMs = 1797328800000;
const _companyId = '01J0000000C0MPANY000000001';
const _branchId = '01J0000000BRANCH0000000001';
const _deviceId = '01J0000000DEV1CE0000000001';
const _shiftId = '01J0000000SH1FT00000000001';
const _activeShiftId = '01J0000000SH1FT00000000002';
const _ownerId = '01J0000000MEMBER0000000001';
const _cashierId = '01J0000000MEMBER0000000002';
const _unitPiece = '01J0000000VN1T000000000001';
const _prodMilk = '01J0000000PR0DVCT000000001';
const _prodJuice = '01J0000000PR0DVCT000000002';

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

Future<({Member owner, Member cashier, List<Role> roles, CommittedSale sale})>
_seedDb(AppDatabase db) async {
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
          createdAt: _todayMs,
          updatedAt: _todayMs,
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
          createdAt: _todayMs,
          updatedAt: _todayMs,
        ),
      );
  await db
      .into(db.syncState)
      .insert(
        SyncStateCompanion.insert(
          key: SyncStateKeys.invoicePrefix,
          value: 'D1',
          updatedAt: _todayMs,
        ),
        mode: InsertMode.insertOrReplace,
      );

  final roles = <Role>[
    for (final template in kSystemRoles)
      Role.fromSystemTemplate(template, _todayMs),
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
            createdAt: _todayMs,
            updatedAt: _todayMs,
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
    createdAtMs: _todayMs,
    updatedAtMs: _todayMs,
  );
  final cashier = Member(
    id: _cashierId,
    displayName: 'كريم الكاشير',
    roleId: SystemRoleId.cashier,
    branchIds: const [_branchId],
    pinHash: cashierPinHash,
    status: MemberStatus.active,
    createdAtMs: _todayMs,
    updatedAtMs: _todayMs,
  );
  for (final m in [owner, cashier]) {
    await db
        .into(db.members)
        .insert(
          MembersCompanion.insert(
            id: m.id,
            displayName: m.displayName,
            roleId: m.roleId,
            branchIdsJson: const Value('["$_branchId"]'),
            pinHash: Value(m.pinHash),
            revision: 1,
            createdAt: _todayMs,
            updatedAt: _todayMs,
          ),
        );
  }

  await db
      .into(db.shifts)
      .insert(
        ShiftsCompanion.insert(
          id: _shiftId,
          branchId: _branchId,
          deviceId: _deviceId,
          deviceSeq: 0,
          deviceTime: _yesterdayMs,
          businessDay: '20261215',
          createdBy: _cashierId,
          payloadHash: 'seed_shift_hash_1',
          cashierName: cashier.displayName,
          openingCash: 0,
        ),
      );
  await db
      .into(db.shifts)
      .insert(
        ShiftsCompanion.insert(
          id: _activeShiftId,
          branchId: _branchId,
          deviceId: _deviceId,
          deviceSeq: 0,
          deviceTime: _todayMs,
          businessDay: '20261216',
          createdBy: _cashierId,
          payloadHash: 'seed_shift_hash_2',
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
          revision: 1,
          createdAt: _todayMs,
          updatedAt: _todayMs,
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
          vatRateBp: const Value(1400),
          trackStock: const Value(true),
          revision: 1,
          createdAt: _todayMs,
          updatedAt: _todayMs,
        ),
      );
  await db
      .into(db.products)
      .insert(
        ProductsCompanion.insert(
          id: _prodJuice,
          name: 'عصير مانجو 1 لتر',
          baseUnitId: _unitPiece,
          sellingPrice: 3000,
          costPrice: const Value(2000),
          vatRateBp: const Value(1400),
          trackStock: const Value(true),
          revision: 1,
          createdAt: _todayMs,
          updatedAt: _todayMs,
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
          createdAt: _todayMs,
          updatedAt: _todayMs,
        ),
      );
  for (final pid in [_prodMilk, _prodJuice]) {
    await db
        .into(db.stockSnapshot)
        .insert(
          StockSnapshotCompanion.insert(
            branchId: _branchId,
            productId: pid,
            quantityMilli: const Value(20000),
            updatedAt: _todayMs,
          ),
        );
  }

  final service = SalesService(
    db,
    enabledModules: () => AppModule.all,
    now: () => DateTime.fromMillisecondsSinceEpoch(_todayMs, isUtc: true),
  );
  final sale = await service.commitSale(
    branchId: _branchId,
    deviceId: _deviceId,
    createdBy: _cashierId,
    customerId: kCashCustomerId,
    shiftId: _shiftId,
    lines: const <SaleLineInput>[
      SaleLineInput(productId: _prodMilk, quantityMilli: 3000),
      SaleLineInput(productId: _prodJuice, quantityMilli: 2000),
    ],
    payments: const <SalePaymentInput>[
      SalePaymentInput(method: SalePaymentMethod.cash, amount: 20000),
    ],
  );

  return (owner: owner, cashier: cashier, roles: roles, sale: sale);
}

Future<void> _pumpHistoryApp(
  WidgetTester tester, {
  required AppDatabase db,
  required Member activeMember,
  required List<Member> allMembers,
  required List<Role> roles,
  required FakeReceiptPrinter printer,
  required _StubReceiptRenderer renderer,
  String? activeShiftId,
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
    now: () => DateTime.fromMillisecondsSinceEpoch(_todayMs, isUtc: true),
    hashIterations: kMinPinIterations,
    pinVerifier: (pin, encoded) async => verifyPin(pin, encoded),
  );

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(
          () => DateTime.fromMillisecondsSinceEpoch(_todayMs, isUtc: true),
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
        if (activeShiftId != null)
          activeShiftIdProvider.overrideWithValue(activeShiftId),
        receiptPrinterProvider.overrideWithValue(printer),
        receiptRendererProvider.overrideWithValue(renderer),
      ],
      child: MaterialApp(
        locale: TashilLocale.arabic,
        supportedLocales: TashilLocale.supported,
        localizationsDelegates: TashilLocale.delegates,
        theme: TashilTheme.light(),
        home: const SalesHistoryScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('SalesService.createPartialReturn (TAS2-34)', () {
    late AppDatabase db;
    late SalesService service;
    late CommittedSale sale;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      final seeded = await _seedDb(db);
      sale = seeded.sale;
      service = SalesService(
        db,
        enabledModules: () => AppModule.all,
        now: () => DateTime.fromMillisecondsSinceEpoch(_todayMs, isUtc: true),
      );
    });

    tearDown(() async {
      await db.close();
    });

    test('commits partial return 1 of 3 then remaining 2 of 3 with zero-drift '
        'pro-rata math, SALE_RETURN stock movements, outbox, and blocks '
        'over-return', () async {
      // Original sale: 3x Milk @ 45.00 = 135.00 (13500) + 2x Juice @ 30.00.
      final milkLine = sale.items.first;
      expect(milkLine.quantityMilli, 3000);
      expect(milkLine.lineTotal, 13500);

      final first = await service.createPartialReturn(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _ownerId,
        saleId: sale.id,
        lines: const <SaleReturnLineInput>[
          SaleReturnLineInput(saleLineNo: 1, quantityMilli: 1000),
        ],
        reason: 'منتج تالف',
      );

      expect(first.kind, SaleReturnKind.partialReturn);
      expect(first.returnNo, 'D1-20261216-R-0002');
      expect(first.total, 4500);
      expect(first.items, hasLength(1));
      expect(first.items.first.saleLineNo, 1);
      expect(first.items.first.quantityMilli, 1000);
      expect(first.items.first.baseQuantityMilli, 1000);

      // Original sale stays immutable and unvoided.
      final reloadedSale = await service.getSaleById(sale.id);
      expect(reloadedSale, isNotNull);
      expect(reloadedSale!.isVoided, isFalse);
      expect(reloadedSale.total, sale.total);

      // Positive SALE_RETURN stock movement written atomically.
      final movements =
          await (db.select(db.localStockMovements)..where(
                (t) =>
                    t.sourceType.equals('SALE_RETURN') &
                    t.sourceId.equals(first.id),
              ))
              .get();
      expect(movements, hasLength(1));
      expect(movements.first.productId, _prodMilk);
      expect(movements.first.quantityMilli, 1000);

      // Sync outbox contains 1 saleReturns row for the partial return.
      final outbox =
          await (db.select(db.syncOutbox)..where(
                (t) =>
                    t.collection.equals('saleReturns') &
                    t.docId.equals(first.id),
              ))
              .get();
      expect(outbox, hasLength(1));

      // Second partial return takes the remaining 2 of 3 items cleanly.
      final second = await service.createPartialReturn(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _ownerId,
        saleId: sale.id,
        lines: const <SaleReturnLineInput>[
          SaleReturnLineInput(saleLineNo: 1, quantityMilli: 2000),
        ],
        reason: 'تغيير رأي',
      );

      expect(second.total, 9000);
      // Automatically links to the active open shift (never null or closed
      // shift, TAS2-35 AC #4).
      expect(second.shiftId, _activeShiftId);
      // Zero-drift across cumulative partial returns.
      expect(first.total + second.total, milkLine.lineTotal);
      expect(first.tax + second.tax, milkLine.lineTax);
      expect(first.subTotal + second.subTotal, milkLine.lineNet);
      expect(second.refunds.single.method, SalePaymentMethod.cash);
      expect(second.refunds.single.amount, 9000);

      // Attempting to return even 1 more unit must fail.
      await expectLater(
        service.createPartialReturn(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _ownerId,
          saleId: sale.id,
          lines: const <SaleReturnLineInput>[
            SaleReturnLineInput(saleLineNo: 1, quantityMilli: 1000),
          ],
          reason: 'محاولة زائدة',
        ),
        throwsA(
          isA<SaleException>().having(
            (e) => e.code,
            'code',
            'return_qty_exceeded',
          ),
        ),
      );
    });

    test(
      'refunds strictly by original payment methods (card, wallet, and '
      'split-tender cash+card) and persists explicit shiftId in outbox',
      () async {
        // 1) Card-only sale: partial return MUST refund as card, never cash.
        final cardSale = await service.commitSale(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _cashierId,
          customerId: kCashCustomerId,
          shiftId: _shiftId,
          lines: const <SaleLineInput>[
            SaleLineInput(productId: _prodMilk, quantityMilli: 2000),
          ],
          payments: const <SalePaymentInput>[
            SalePaymentInput(
              method: SalePaymentMethod.card,
              amount: 9000,
              reference: 'AUTH-99',
            ),
          ],
        );
        final cardReturn = await service.createPartialReturn(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _ownerId,
          saleId: cardSale.id,
          shiftId: _activeShiftId,
          lines: const <SaleReturnLineInput>[
            SaleReturnLineInput(saleLineNo: 1, quantityMilli: 1000),
          ],
          reason: 'منتج تالف',
        );
        expect(cardReturn.shiftId, _activeShiftId);
        expect(cardReturn.refundMethod, SalePaymentMethod.card);
        expect(cardReturn.refunds, hasLength(1));
        expect(cardReturn.refunds.single.method, SalePaymentMethod.card);
        expect(cardReturn.refunds.single.amount, 4500);
        expect(cardReturn.refunds.single.reference, 'AUTH-99');

        final outboxRow = await (db.select(
          db.syncOutbox,
        )..where((t) => t.docId.equals(cardReturn.id))).getSingle();
        final payload =
            jsonDecode(outboxRow.payloadJson) as Map<String, dynamic>;
        expect(payload['shiftId'], _activeShiftId);
        expect(payload['refundMethod'], 'card');

        // 2) Split-tender sale (100 EGP cash + 95 EGP card = 195 EGP).
        final splitSale = await service.commitSale(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _cashierId,
          customerId: kCashCustomerId,
          shiftId: _shiftId,
          lines: const <SaleLineInput>[
            SaleLineInput(productId: _prodMilk, quantityMilli: 3000),
            SaleLineInput(productId: _prodJuice, quantityMilli: 2000),
          ],
          payments: const <SalePaymentInput>[
            SalePaymentInput(method: SalePaymentMethod.cash, amount: 10000),
            SalePaymentInput(
              method: SalePaymentMethod.card,
              amount: 9500,
              reference: 'VISA-42',
            ),
          ],
        );

        // 1st return: 3x Milk = 135 EGP -> 100 EGP cash + 35 EGP card.
        final splitRet1 = await service.createPartialReturn(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _ownerId,
          saleId: splitSale.id,
          shiftId: _activeShiftId,
          lines: const <SaleReturnLineInput>[
            SaleReturnLineInput(saleLineNo: 1, quantityMilli: 3000),
          ],
          reason: 'منتج تالف',
        );
        expect(splitRet1.refunds, hasLength(2));
        expect(splitRet1.refunds[0].method, SalePaymentMethod.cash);
        expect(splitRet1.refunds[0].amount, 10000);
        expect(splitRet1.refunds[1].method, SalePaymentMethod.card);
        expect(splitRet1.refunds[1].amount, 3500);
        expect(splitRet1.refunds[1].reference, 'VISA-42');

        // 2nd return: 2x Juice = 60 EGP -> remaining 60 EGP card ONLY (0 cash).
        final splitRet2 = await service.createPartialReturn(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _ownerId,
          saleId: splitSale.id,
          shiftId: _activeShiftId,
          lines: const <SaleReturnLineInput>[
            SaleReturnLineInput(saleLineNo: 2, quantityMilli: 2000),
          ],
          reason: 'تغيير رأي',
        );
        expect(splitRet2.refunds, hasLength(1));
        expect(splitRet2.refunds.single.method, SalePaymentMethod.card);
        expect(splitRet2.refunds.single.amount, 6000);
        expect(splitRet2.refunds.single.reference, 'VISA-42');
      },
    );

    test('enforces pos.refund permission (cashier blocked without approvedBy, '
        'allowed with manager override) and supports restock=false', () async {
      await expectLater(
        service.createPartialReturn(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _cashierId,
          saleId: sale.id,
          lines: const <SaleReturnLineInput>[
            SaleReturnLineInput(saleLineNo: 2, quantityMilli: 1000),
          ],
          reason: 'صنف خطأ',
        ),
        throwsA(
          isA<SaleException>().having(
            (e) => e.code,
            'code',
            'pos_refund_forbidden',
          ),
        ),
      );

      final approved = await service.createPartialReturn(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _cashierId,
        approvedBy: _ownerId,
        saleId: sale.id,
        lines: const <SaleReturnLineInput>[
          SaleReturnLineInput(saleLineNo: 2, quantityMilli: 1000),
        ],
        reason: 'صنف تالف غير قابل للبيع',
        restock: false,
      );

      expect(approved.approvedBy, _ownerId);
      expect(approved.restock, isFalse);

      final movements = await (db.select(
        db.localStockMovements,
      )..where((t) => t.sourceId.equals(approved.id))).get();
      expect(movements, isEmpty);
    });

    test('blocks partial return on an already voided sale', () async {
      await service.voidSale(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _ownerId,
        saleId: sale.id,
        reason: 'إلغاء كامل',
      );

      await expectLater(
        service.createPartialReturn(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _ownerId,
          saleId: sale.id,
          lines: const <SaleReturnLineInput>[
            SaleReturnLineInput(saleLineNo: 1, quantityMilli: 1000),
          ],
          reason: 'مرتجع بعد الإلغاء',
        ),
        throwsA(
          isA<SaleException>().having(
            (e) => e.code,
            'code',
            'sale_already_voided',
          ),
        ),
      );
    });

    test(
      'enforces open shift on voids and partial returns (rejects missing or '
      'closed shift, and auto-links active shift when shiftId is omitted)',
      () async {
        // Close both seeded shifts so NO shift is open on the device.
        for (final sid in [_shiftId, _activeShiftId]) {
          await db
              .into(db.shiftCloses)
              .insert(
                ShiftClosesCompanion.insert(
                  id: sid,
                  branchId: _branchId,
                  deviceId: _deviceId,
                  deviceSeq: 0,
                  deviceTime: _todayMs + 1000,
                  businessDay: '20261216',
                  createdBy: _cashierId,
                  payloadHash: 'close_$sid',
                  shiftId: sid,
                  openingCash: 0,
                  expectedCash: 0,
                  countedCash: 0,
                  difference: 0,
                ),
              );
        }

        // 1) Void with no open shift -> shift_required.
        await expectLater(
          service.voidSale(
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _ownerId,
            saleId: sale.id,
            reason: 'إلغاء بدون وردية',
          ),
          throwsA(
            isA<SaleException>().having(
              (e) => e.code,
              'code',
              'shift_required',
            ),
          ),
        );

        // 2) Partial return with no open shift -> shift_required.
        await expectLater(
          service.createPartialReturn(
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _ownerId,
            saleId: sale.id,
            lines: const <SaleReturnLineInput>[
              SaleReturnLineInput(saleLineNo: 1, quantityMilli: 1000),
            ],
            reason: 'مرتجع بدون وردية',
          ),
          throwsA(
            isA<SaleException>().having(
              (e) => e.code,
              'code',
              'shift_required',
            ),
          ),
        );

        // 3) Void and partial return against an explicit closed shift ->
        //    shift_closed.
        await expectLater(
          service.voidSale(
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _ownerId,
            saleId: sale.id,
            shiftId: _activeShiftId,
            reason: 'إلغاء على وردية مغلقة',
          ),
          throwsA(
            isA<SaleException>().having((e) => e.code, 'code', 'shift_closed'),
          ),
        );
        await expectLater(
          service.createPartialReturn(
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _ownerId,
            saleId: sale.id,
            shiftId: _activeShiftId,
            lines: const <SaleReturnLineInput>[
              SaleReturnLineInput(saleLineNo: 1, quantityMilli: 1000),
            ],
            reason: 'مرتجع على وردية مغلقة',
          ),
          throwsA(
            isA<SaleException>().having((e) => e.code, 'code', 'shift_closed'),
          ),
        );

        // 4) Open a fresh shift -> omitting shiftId auto-links the open shift
        //    for both partial return and void (on a fresh sale).
        const freshShiftId = '01J0000000SH1FT00000000003';
        await db
            .into(db.shifts)
            .insert(
              ShiftsCompanion.insert(
                id: freshShiftId,
                branchId: _branchId,
                deviceId: _deviceId,
                deviceSeq: 0,
                deviceTime: _todayMs + 2000,
                businessDay: '20261216',
                createdBy: _cashierId,
                payloadHash: 'fresh_shift_hash',
                cashierName: 'كريم الكاشير',
                openingCash: 10000,
              ),
            );

        final ret = await service.createPartialReturn(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _ownerId,
          saleId: sale.id,
          lines: const <SaleReturnLineInput>[
            SaleReturnLineInput(saleLineNo: 1, quantityMilli: 1000),
          ],
          reason: 'مرتجع مع وردية مفتوحة',
        );
        expect(ret.shiftId, freshShiftId);

        final freshSale = await service.commitSale(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _cashierId,
          lines: const <SaleLineInput>[
            SaleLineInput(productId: _prodMilk, quantityMilli: 1000),
          ],
          payments: const <SalePaymentInput>[
            SalePaymentInput(method: SalePaymentMethod.cash, amount: 4500),
          ],
        );
        final voided = await service.voidSale(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _ownerId,
          saleId: freshSale.id,
          reason: 'إلغاء مع وردية مفتوحة',
        );
        expect(voided.shiftId, freshShiftId);
      },
    );

    test(
      'buildSaleReturnReceiptDocument formats 58mm return & copy receipts',
      () async {
        final cardSale = await service.commitSale(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _cashierId,
          customerId: kCashCustomerId,
          lines: const <SaleLineInput>[
            SaleLineInput(productId: _prodMilk, quantityMilli: 2000),
          ],
          payments: const <SalePaymentInput>[
            SalePaymentInput(
              method: SalePaymentMethod.card,
              amount: 9000,
              reference: 'AUTH-99',
            ),
          ],
        );
        final ret = await service.createPartialReturn(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _ownerId,
          saleId: cardSale.id,
          lines: const <SaleReturnLineInput>[
            SaleReturnLineInput(saleLineNo: 1, quantityMilli: 1000),
          ],
          reason: 'منتج تالف',
        );

        final originalDoc = buildSaleReturnReceiptDocument(
          saleReturn: ret,
          cashierName: 'محمد المدير',
        );
        expect(originalDoc.bannerText, 'إيصال مرتجع');
        expect(originalDoc.invoiceNo, ret.returnNo);
        expect(originalDoc.storeSubtitle, contains(cardSale.invoiceNo));
        expect(originalDoc.totalPiastres, 4500);
        expect(originalDoc.footer, contains('منتج تالف'));
        expect(originalDoc.footer, contains('AUTH-99'));
        expect(
          originalDoc.qrData,
          'tashil://ret/${ret.returnNo}?sale=${cardSale.invoiceNo}&total=4500',
        );

        final copyDoc = buildSaleReturnReceiptDocument(
          saleReturn: ret,
          isCopy: true,
        );
        expect(copyDoc.bannerText, 'نسخة — إيصال مرتجع');
      },
    );
  });

  group('SaleReturnScreen & SalesHistoryScreen integration (TAS2-34)', () {
    testWidgets(
      'manager performs partial return of 1 of 3 items, prints return receipt, '
      'and SalesHistoryScreen updates daily returns & net total',
      (tester) async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(Duration.zero);
          await db.close();
        });
        final seeded = await _seedDb(db);
        final printer = FakeReceiptPrinter();
        final renderer = _StubReceiptRenderer();

        await _pumpHistoryApp(
          tester,
          db: db,
          activeMember: seeded.owner,
          allMembers: [seeded.owner, seeded.cashier],
          roles: seeded.roles,
          printer: printer,
          renderer: renderer,
          activeShiftId: _activeShiftId,
        );

        // Open sale details sheet and launch partial return screen.
        await tester.tap(
          find.byKey(Key('sale_history_card_${seeded.sale.id}')),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('sale_detail_return_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('sale_return_screen')), findsOneWidget);

        // Step line 1 (Milk) from 0 -> 1 (out of 3).
        await tester.tap(find.byKey(const Key('sale_return_inc_1')));
        await tester.pumpAndSettle();
        expect(
          tester.widget<Text>(find.byKey(const Key('sale_return_qty_1'))).data,
          '1',
        );

        // Submitting without reason shows validation error.
        await tester.tap(find.byKey(const Key('sale_return_confirm_button')));
        await tester.pumpAndSettle();
        expect(find.text('سبب المرتجع مطلوب.'), findsOneWidget);

        // Tap quick reason chip and confirm.
        await tester.ensureVisible(find.text('منتج تالف'));
        await tester.tap(find.text('منتج تالف'));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('sale_return_confirm_button')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('sale_return_completed_screen')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('sale_return_print_printed')),
          findsOneWidget,
        );
        expect(printer.printedBitmaps, hasLength(1));
        expect(renderer.renderedDocs.single.bannerText, 'إيصال مرتجع');

        // Close completed screen -> back to SaleDetailsPanel -> close sheet.
        await tester.tap(find.byKey(const Key('sale_return_done_button')));
        await tester.pumpAndSettle();

        // Linked return appears in SaleDetailsPanel with active shiftId and
        // copy-reprint button.
        final committedReturns = await tester.runAsync(
          () => SalesService(db).getReturnsForSale(seeded.sale.id),
        );
        expect(committedReturns, hasLength(1));
        expect(committedReturns!.single.shiftId, _activeShiftId);
        final returnId = committedReturns.single.id;
        final reprintBtn = find.byKey(Key('sale_return_reprint_$returnId'));
        await tester.ensureVisible(reprintBtn);
        await tester.tap(reprintBtn);
        await tester.pumpAndSettle();
        expect(printer.printedBitmaps, hasLength(2));
        expect(renderer.renderedDocs.last.bannerText, 'نسخة — إيصال مرتجع');

        // Dismiss sheet and verify daily summary bar reflects the return.
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('sales_history_returns_summary')),
          findsOneWidget,
        );
        expect(find.text('المرتجعات (1)'), findsOneWidget);
        // Sale total = 195.00 EGP, Return = 45.00 EGP -> Net = 150.00 EGP.
        expect(
          find.descendant(
            of: find.byKey(const Key('sales_history_net_total')),
            matching: find.textContaining('150.00'),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'commit-then-print safety: outOfPaper print failure keeps return saved '
      'and reprint succeeds without duplicating sale_returns',
      (tester) async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(Duration.zero);
          await db.close();
        });
        final seeded = await _seedDb(db);
        final printer = FakeReceiptPrinter()
          ..simulatedStatus = ReceiptPrinterStatus.outOfPaper;
        final renderer = _StubReceiptRenderer();

        await _pumpHistoryApp(
          tester,
          db: db,
          activeMember: seeded.owner,
          allMembers: [seeded.owner, seeded.cashier],
          roles: seeded.roles,
          printer: printer,
          renderer: renderer,
          activeShiftId: _activeShiftId,
        );

        await tester.tap(
          find.byKey(Key('sale_history_card_${seeded.sale.id}')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('sale_detail_return_button')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('sale_return_inc_1')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('صنف خطأ'));
        await tester.tap(find.text('صنف خطأ'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('sale_return_confirm_button')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('sale_return_print_failed')),
          findsOneWidget,
        );
        expect(printer.printedBitmaps, isEmpty);

        // Fix paper and reprint — must not duplicate sale_returns.
        printer.simulatedStatus = ReceiptPrinterStatus.ready;
        await tester.tap(find.byKey(const Key('sale_return_reprint_button')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('sale_return_print_printed')),
          findsOneWidget,
        );
        expect(printer.printedBitmaps, hasLength(1));

        final rows = await tester.runAsync(
          () => SalesService(db).getReturnsForSale(seeded.sale.id),
        );
        expect(rows, hasLength(1));
      },
    );

    testWidgets(
      'cashier requires Manager PIN Override to commit a partial return',
      (tester) async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(Duration.zero);
          await db.close();
        });
        final seeded = await _seedDb(db);
        final printer = FakeReceiptPrinter();
        final renderer = _StubReceiptRenderer();

        await _pumpHistoryApp(
          tester,
          db: db,
          activeMember: seeded.cashier,
          allMembers: [seeded.owner, seeded.cashier],
          roles: seeded.roles,
          printer: printer,
          renderer: renderer,
        );

        await tester.tap(
          find.byKey(Key('sale_history_card_${seeded.sale.id}')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('sale_detail_return_button')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('sale_return_inc_2')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('تغيير رأي'));
        await tester.tap(find.text('تغيير رأي'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('sale_return_confirm_button')));
        await tester.pumpAndSettle();

        // Manager PIN override dialog opens for cashier.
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

        expect(
          find.byKey(const Key('sale_return_completed_screen')),
          findsOneWidget,
        );
        final rows = await tester.runAsync(
          () => SalesService(db).getReturnsForSale(seeded.sale.id),
        );
        expect(rows, hasLength(1));
        expect(rows!.single.createdBy, _cashierId);
        expect(rows.single.approvedBy, _ownerId);
        expect(rows.single.total, 3000);
      },
    );

    testWidgets(
      'scanning receipt QR opens an older invoice for partial return, refunds '
      'by original wallet method, and hides return button once fully returned',
      (tester) async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(Duration.zero);
          await db.close();
        });
        final seeded = await _seedDb(db);

        // Seed a yesterday wallet-paid invoice so scanning its QR from the
        // default "اليوم" tab must auto-switch to "الكل" and find it.
        final yesterdayService = SalesService(
          db,
          enabledModules: () => AppModule.all,
          now: () =>
              DateTime.fromMillisecondsSinceEpoch(_yesterdayMs, isUtc: true),
        );
        final oldWalletSale = await yesterdayService.commitSale(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _cashierId,
          customerId: kCashCustomerId,
          shiftId: _shiftId,
          lines: const <SaleLineInput>[
            SaleLineInput(productId: _prodJuice, quantityMilli: 1000),
          ],
          payments: const <SalePaymentInput>[
            SalePaymentInput(
              method: SalePaymentMethod.wallet,
              amount: 3000,
              reference: 'InstaPay',
            ),
          ],
        );

        final printer = FakeReceiptPrinter();
        final renderer = _StubReceiptRenderer();

        await _pumpHistoryApp(
          tester,
          db: db,
          activeMember: seeded.owner,
          allMembers: [seeded.owner, seeded.cashier],
          roles: seeded.roles,
          printer: printer,
          renderer: renderer,
          activeShiftId: _activeShiftId,
        );

        // Enter scanned receipt QR payload in search field.
        final qrPayload =
            'tashil://inv/${oldWalletSale.invoiceNo}?total=${oldWalletSale.total}';
        await tester.enterText(
          find.byKey(const Key('sales_history_search_field')),
          qrPayload,
        );
        await tester.pumpAndSettle();

        // Card appears -> open details -> open partial return screen.
        final oldCard = find.byKey(
          Key('sale_history_card_${oldWalletSale.id}'),
        );
        expect(oldCard, findsOneWidget);
        await tester.tap(oldCard);
        await tester.pumpAndSettle();

        final returnBtn = find.byKey(const Key('sale_detail_return_button'));
        expect(returnBtn, findsOneWidget);
        await tester.tap(returnBtn);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('sale_return_screen')), findsOneWidget);
        expect(
          find.byKey(const Key('sale_return_refund_breakdown')),
          findsOneWidget,
        );
        expect(find.textContaining('محفظة · InstaPay'), findsOneWidget);

        // Return full remaining qty (1 of 1) and commit.
        await tester.tap(find.byKey(const Key('sale_return_max_1')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('منتج تالف'));
        await tester.tap(find.text('منتج تالف'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('sale_return_confirm_button')));
        await tester.pumpAndSettle();

        // Persisted return uses active shiftId and original wallet method.
        final committed = await tester.runAsync(
          () => SalesService(db).getReturnsForSale(oldWalletSale.id),
        );
        expect(committed, hasLength(1));
        expect(committed!.single.shiftId, _activeShiftId);
        expect(committed.single.refundMethod, SalePaymentMethod.wallet);
        expect(
          committed.single.refunds.single.method,
          SalePaymentMethod.wallet,
        );
        expect(committed.single.refunds.single.reference, 'InstaPay');

        // Return to SaleDetailsPanel -> button hidden since 0 qty remains.
        await tester.tap(find.byKey(const Key('sale_return_done_button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('sale_detail_return_button')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'void and partial return entry points prompt OpenShiftSheet when no '
      'shift is open',
      (tester) async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(Duration.zero);
          await db.close();
        });
        final seeded = await _seedDb(db);
        // Close both seeded shifts so no shift is open.
        for (final sid in [_shiftId, _activeShiftId]) {
          await db
              .into(db.shiftCloses)
              .insert(
                ShiftClosesCompanion.insert(
                  id: sid,
                  branchId: _branchId,
                  deviceId: _deviceId,
                  deviceSeq: 0,
                  deviceTime: _todayMs + 1000,
                  businessDay: '20261216',
                  createdBy: _cashierId,
                  payloadHash: 'close_$sid',
                  shiftId: sid,
                  openingCash: 0,
                  expectedCash: 0,
                  countedCash: 0,
                  difference: 0,
                ),
              );
        }

        final printer = FakeReceiptPrinter();
        final renderer = _StubReceiptRenderer();
        await _pumpHistoryApp(
          tester,
          db: db,
          activeMember: seeded.owner,
          allMembers: [seeded.owner, seeded.cashier],
          roles: seeded.roles,
          printer: printer,
          renderer: renderer,
        );

        await tester.tap(
          find.byKey(Key('sale_history_card_${seeded.sale.id}')),
        );
        await tester.pumpAndSettle();

        // Tapping "مرتجع جزئي" with no open shift opens OpenShiftSheet.
        await tester.tap(find.byKey(const Key('sale_detail_return_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('open_shift_sheet')), findsOneWidget);

        // Dismiss OpenShiftSheet without opening -> tapping "إلغاء فاتورة"
        // also opens OpenShiftSheet.
        Navigator.of(tester.element(find.byKey(const Key('open_shift_sheet'))))
            .pop();
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('sale_detail_void_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('open_shift_sheet')), findsOneWidget);
      },
    );
  });
}
