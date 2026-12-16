import 'dart:convert';
import 'dart:io';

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
import 'package:tashil_erp/core/auth/roles_permissions_provider.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/database/sync_state_keys.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/printing/printing_provider.dart';
import 'package:tashil_erp/core/printing/receipt_printer.dart';
import 'package:tashil_erp/core/printing/receipt_renderer.dart';
import 'package:tashil_erp/core/sync/pull_models.dart';
import 'package:tashil_erp/core/sync/pull_worker.dart';
import 'package:tashil_erp/features/credit/data/party_balance_calculator.dart';
import 'package:tashil_erp/features/credit/domain/credit_models.dart';
import 'package:tashil_erp/features/parties/data/parties_repository.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';
import 'package:tashil_erp/features/pos/data/sales_service.dart';
import 'package:tashil_erp/features/pos/domain/cart_models.dart';
import 'package:tashil_erp/features/pos/domain/payment_models.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';
import 'package:tashil_erp/features/pos/presentation/pos_payment_screen.dart';
import 'package:tashil_erp/features/receiving/data/purchase_service.dart';
import 'package:tashil_erp/features/receiving/domain/purchase_models.dart';
import 'package:tashil_erp/features/settings/data/local_settings_repository.dart';
import 'package:tashil_erp/features/settings/domain/local_settings_model.dart';
import 'package:tashil_erp/features/settings/presentation/settings_provider.dart';
import 'package:tashil_erp/features/shifts/data/shift_service.dart';

const String _companyId = '01J0000000C0MPANY000000001';
const String _branchId = '01J0000000BRANCH0000000001';
const String _deviceId = '01J0000000DEV1CE0000000001';
const String _cashierId = '01J0000000MEMBER0000000001';
const String _managerId = '01J0000000MEMBER0000000002';
const String _customerId = '01J0000000CVST0MER00000001';
const String _cashOnlyCustomerId = '01J0000000CVST0MER00000002';
const String _supplierId = '01J0000000SVPP71ER00000001';
const String _unitId = '01J0000000VN1T000000000001';
const String _productId = '01J0000000PR0DVCT000000001';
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

class _FakePullSource implements SyncPullSource {
  new(this._pages);
  final Map<String, List<PullDocument>> _pages;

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
    if (pageAfterCursor != null) {
      return const PullPage(documents: <PullDocument>[], hasMore: false);
    }
    return PullPage(
      documents: _pages[spec.collection] ?? const <PullDocument>[],
      hasMore: false,
    );
  }
}

class _InstantReceiptRenderer extends ReceiptRenderer {
  @override
  Future<ReceiptRasterResult> renderWidget(
    Widget widget, {
    double width = 384,
    double pixelRatio = 1.0,
    ThemeData? theme,
  }) async {
    return ReceiptRasterResult(
      pngBytes: Uint8List.fromList(<int>[137, 80, 78, 71]),
      widthPx: width.round(),
      heightPx: 40,
      renderDuration: const Duration(milliseconds: 1),
    );
  }
}

class _OkPrinter implements ReceiptPrinter {
  @override
  Future<ReceiptPrinterStatus> status() async => ReceiptPrinterStatus.ready;

  @override
  Future<void> printBitmap(Uint8List pngBytes) async {}

  @override
  Future<void> feed({int lines = 3}) async {}

  @override
  Future<void> cut() async {}
}

Future<AppDatabase> _seedDatabase() async {
  final db = AppDatabase(NativeDatabase.memory());

  await db
      .into(db.company)
      .insert(
        CompanyCompanion.insert(
          id: _companyId,
          code: 'TST',
          legalName: 'شركة تسهيل للاختبار',
          tradeName: 'متجر تسهيل',
          pricesIncludeVat: const Value(true),
          defaultVatRateBp: const Value(0),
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
          id: 'cashier',
          name: 'كاشير',
          permissionsJson: Value(
            jsonEncode(<String>[
              AppPermission.posSell,
              AppPermission.posRefund,
              AppPermission.posCancel,
              AppPermission.shiftsOpenClose,
              AppPermission.creditSellOnCredit,
              AppPermission.receivingCreate,
            ]),
          ),
          maxDiscountBp: const Value(1000),
          revision: 1,
          createdAt: _fixedNowMs,
          updatedAt: _fixedNowMs,
        ),
      );
  await db
      .into(db.roles)
      .insert(
        RolesCompanion.insert(
          id: 'owner',
          name: 'المالك',
          isSystem: const Value(true),
          permissionsJson: Value(jsonEncode(AppPermission.all.toList())),
          maxDiscountBp: const Value(10000),
          revision: 1,
          createdAt: _fixedNowMs,
          updatedAt: _fixedNowMs,
        ),
      );
  await db
      .into(db.members)
      .insert(
        MembersCompanion.insert(
          id: _cashierId,
          displayName: 'أحمد الكاشير',
          roleId: 'cashier',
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
          id: _managerId,
          displayName: 'محمد المدير',
          roleId: 'owner',
          branchIdsJson: const Value('[]'),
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
          creditLimit: const Value(0),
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
          creditLimit: const Value(10000), // 100.00 EGP limit
          revision: 1,
          createdAt: _fixedNowMs,
          updatedAt: _fixedNowMs,
        ),
      );
  await db
      .into(db.customers)
      .insert(
        CustomersCompanion.insert(
          id: _cashOnlyCustomerId,
          name: 'عميل نقدي مسجل',
          phone: '01099999999',
          creditLimit: const Value(0),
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
  await db
      .into(db.units)
      .insert(
        UnitsCompanion.insert(
          id: _unitId,
          name: 'قطعة',
          revision: 1,
          createdAt: _fixedNowMs,
          updatedAt: _fixedNowMs,
        ),
      );
  await db
      .into(db.products)
      .insert(
        ProductsCompanion.insert(
          id: _productId,
          name: 'أرز مصري 1 كجم',
          baseUnitId: _unitId,
          sellingPrice: 10000, // 100.00 EGP
          costPrice: const Value(7000),
          trackStock: const Value(true),
          allowNegativeStock: const Value(true),
          revision: 1,
          createdAt: _fixedNowMs,
          updatedAt: _fixedNowMs,
        ),
      );

  return db;
}

void main() {
  group('Shared test vectors (shared/test-vectors/credit-ledger.json)', () {
    final raw = File('shared/test-vectors/credit-ledger.json')
        .readAsStringSync();
    final vectors = jsonDecode(raw) as Map<String, Object?>;

    test('matches every credit limit evaluation boundary case', () {
      final cases = vectors['creditLimitCases']! as List<Object?>;
      expect(cases, isNotEmpty);
      for (final rawCase in cases) {
        final c = rawCase! as Map<String, Object?>;
        final label = c['label']! as String;
        final eval = evaluateCreditLimit(
          currentBalance: c['currentBalance']! as int,
          newCreditAmount: c['newCreditAmount']! as int,
          creditLimit: c['creditLimit']! as int,
        );
        expect(
          eval.projectedBalance,
          c['expectedProjectedBalance'],
          reason: label,
        );
        expect(eval.isOverLimit, c['expectedIsOverLimit'], reason: label);
        expect(eval.exceededBy, c['expectedExceededBy'], reason: label);
      }
    });

    test('matches customer & supplier ledger extraction & offline cutoff', () {
      final custScenario =
          vectors['customerLedgerScenario']! as Map<String, Object?>;
      final entries = custScenario['entries']! as List<Object?>;
      var running = 0;
      for (final rawItem in entries) {
        final item = rawItem! as Map<String, Object?>;
        final collection = item['collection']! as String;
        final data = item['data']! as Map<String, Object?>;
        final expected = item['expectedEntry'] as Map<String, Object?>?;
        var delta = 0;
        if (collection == 'sales') {
          delta = extractCreditAmountFromTenderList(data['payments']);
        } else if (collection == 'saleReturns') {
          delta = -extractCreditAmountFromRefundsJson(
            jsonEncode(data['refunds'] ?? const <Object?>[]),
            refundMethod: (data['refundMethod'] as String?) ?? 'cash',
            total: (data['total'] as int?) ?? 0,
          );
        } else if (collection == 'vouchers') {
          final amount = (data['amount'] as int?) ?? 0;
          final voidOfId = data['voidOfId'] as String?;
          final isVoid = voidOfId != null && voidOfId.trim().isNotEmpty;
          delta = isVoid ? amount : -amount;
        }
        expect(
          delta,
          expected == null ? 0 : expected['deltaBalance']! as int,
          reason: item['label']! as String,
        );
        running += delta;
      }
      expect(running, custScenario['expectedFinalBalance']);

      final cutoff =
          custScenario['offlineCutoffCheck']! as Map<String, Object?>;
      final cachedAppliedSeq = cutoff['cachedAppliedSeq']! as int;
      var effective = cutoff['cachedServerBalance']! as int;
      for (final rawItem in entries) {
        final item = rawItem! as Map<String, Object?>;
        if ((item['deviceSeq']! as int) <= cachedAppliedSeq) continue;
        final collection = item['collection']! as String;
        final data = item['data']! as Map<String, Object?>;
        if (collection == 'sales') {
          effective += extractCreditAmountFromTenderList(data['payments']);
        } else if (collection == 'saleReturns') {
          effective -= extractCreditAmountFromRefundsJson(
            jsonEncode(data['refunds'] ?? const <Object?>[]),
            refundMethod: (data['refundMethod'] as String?) ?? 'cash',
            total: (data['total'] as int?) ?? 0,
          );
        } else if (collection == 'vouchers') {
          final amount = (data['amount'] as int?) ?? 0;
          final voidOfId = data['voidOfId'] as String?;
          final isVoid = voidOfId != null && voidOfId.trim().isNotEmpty;
          effective += isVoid ? amount : -amount;
        }
      }
      expect(effective, cutoff['expectedEffectiveBalance']);
    });

    test('formats unambiguous Arabic directional balance summaries', () {
      expect(
        formatPartyBalanceSummaryAr(
          kind: PartyKind.customer,
          balancePiastres: 15000,
        ),
        'عليه 150.00 ج.م',
      );
      expect(
        formatPartyBalanceSummaryAr(
          kind: PartyKind.customer,
          balancePiastres: -5000,
        ),
        'له 50.00 ج.م',
      );
      expect(
        formatPartyBalanceSummaryAr(
          kind: PartyKind.supplier,
          balancePiastres: -50000,
        ),
        'له 500.00 ج.م',
      );
      expect(
        formatPartyBalanceSummaryAr(
          kind: PartyKind.supplier,
          balancePiastres: 0,
        ),
        'متوازن (0.00 ج.م)',
      );
    });
  });

  group('Offline PartyBalanceCalculator, PullWorker & Sales/Purchase credit '
      '(TAS2-39)', () {
    late AppDatabase db;
    late SalesService salesService;
    late PurchaseService purchaseService;
    late ShiftService shiftService;
    late PartiesRepository partiesRepo;
    late PartyBalanceCalculator calculator;

    setUp(() async {
      db = await _seedDatabase();
      DateTime fixedClock() =>
          DateTime.fromMillisecondsSinceEpoch(_fixedNowMs, isUtc: true);
      salesService = SalesService(db, now: fixedClock);
      purchaseService = PurchaseService(db, now: fixedClock);
      shiftService = ShiftService(db, now: fixedClock);
      partiesRepo = PartiesRepository(db, now: fixedClock);
      calculator = PartyBalanceCalculator(db);

      await shiftService.openShift(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _cashierId,
        openingCash: 10000,
      );
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'computes customer & supplier balances from local credit docs and avoids '
      'double-counting after PullWorker updates appliedSeq',
      () async {
        // 1) Partial credit sale: 60 EGP cash + 40 EGP credit
        // (within 100 EGP limit).
        final sale1 = await salesService.commitSale(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _cashierId,
          customerId: _customerId,
          lines: const <SaleLineInput>[
            SaleLineInput(productId: _productId, quantityMilli: 1000),
          ],
          payments: const <SalePaymentInput>[
            SalePaymentInput(method: SalePaymentMethod.cash, amount: 6000),
            SalePaymentInput(method: SalePaymentMethod.credit, amount: 4000),
          ],
        );

        expect(
          await calculator.getEffectiveBalance(PartyKind.customer, _customerId),
          4000,
        );
        final custView1 = await partiesRepo.getCustomerById(_customerId);
        expect(custView1?.balancePiastres, 4000);

        // 2) Full credit purchase for supplier (200 EGP payable -> -20000)
        final pur1 = await purchaseService.commitPurchase(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _cashierId,
          supplierId: _supplierId,
          paymentMethod: PurchasePaymentMethod.credit,
          lines: const <PurchaseLineInput>[
            PurchaseLineInput(
              productId: _productId,
              quantityMilli: 2000,
              purchaseUnitCost: 10000,
            ),
          ],
        );

        expect(
          await calculator.getEffectiveBalance(PartyKind.supplier, _supplierId),
          -20000,
        );
        final suppView1 = await partiesRepo.getSupplierById(_supplierId);
        expect(suppView1?.balancePiastres, -20000);

        // 3) PullWorker applies projected partyBalances with lastSeqByDevice
        //    covering sale1 & pur1 -> effective balance MUST stay identical
        //    (no double-counting!).
        final pullWorker = PullWorker(
          db,
          source: _FakePullSource(<String, List<PullDocument>>{
            'partyBalances': <PullDocument>[
              PullDocument(
                id: 'customer_$_customerId',
                revision: 1,
                createdAtMs: _fixedNowMs,
                updatedAtMs: _fixedNowMs + 1000,
                data: <String, Object?>{
                  'partyType': 'customer',
                  'partyId': _customerId,
                  'balance': 4000,
                  'lastSeqByDevice': <String, Object?>{
                    _deviceId: sale1.deviceSeq,
                  },
                },
              ),
              PullDocument(
                id: 'supplier_$_supplierId',
                revision: 1,
                createdAtMs: _fixedNowMs,
                updatedAtMs: _fixedNowMs + 1000,
                data: <String, Object?>{
                  'partyType': 'supplier',
                  'partyId': _supplierId,
                  'balance': -20000,
                  'lastSeqByDevice': <String, Object?>{
                    _deviceId: pur1.deviceSeq,
                  },
                },
              ),
            ],
          }),
          now: () => DateTime.fromMillisecondsSinceEpoch(
            _fixedNowMs + 2000,
            isUtc: true,
          ),
        );
        await pullWorker.pullAll(
          companyId: _companyId,
          branchId: _branchId,
          deviceId: _deviceId,
          enabledModules: AppModule.all,
        );

        expect(
          await calculator.getEffectiveBalance(PartyKind.customer, _customerId),
          4000,
        );
        expect(
          await calculator.getEffectiveBalance(PartyKind.supplier, _supplierId),
          -20000,
        );

        // 4) Void sale1 (mixed cash + credit) -> reduces customer balance to 0
        await salesService.voidSale(
          saleId: sale1.id,
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _cashierId,
          reason: 'إلغاء فاتورة آجل',
        );
        expect(
          await calculator.getEffectiveBalance(PartyKind.customer, _customerId),
          0,
        );

        // 5) Credit purchase without registered supplier is rejected
        await expectLater(
          () => purchaseService.commitPurchase(
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _cashierId,
            supplierName: 'مورد غير مسجل',
            paymentMethod: PurchasePaymentMethod.credit,
            lines: const <PurchaseLineInput>[
              PurchaseLineInput(
                productId: _productId,
                quantityMilli: 1000,
                purchaseUnitCost: 5000,
              ),
            ],
          ),
          throwsA(isA<PurchaseException>()),
        );
      },
    );

    test(
      'enforces customer credit limit: warns by default, blocks when setting '
      'enabled unless manager approves',
      () async {
        // Customer has 100 EGP limit. Sell 80 EGP credit (within limit).
        await salesService.commitSale(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _cashierId,
          customerId: _customerId,
          lines: const <SaleLineInput>[
            SaleLineInput(productId: _productId, quantityMilli: 1000),
          ],
          payments: const <SalePaymentInput>[
            SalePaymentInput(method: SalePaymentMethod.cash, amount: 2000),
            SalePaymentInput(method: SalePaymentMethod.credit, amount: 8000),
          ],
        );

        // Next 30 EGP credit -> projected 110 EGP > 100 EGP limit.
        // Without allowOverCreditLimit: throws credit_limit_warning.
        await expectLater(
          () => salesService.commitSale(
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _cashierId,
            customerId: _customerId,
            lines: const <SaleLineInput>[
              SaleLineInput(productId: _productId, quantityMilli: 1000),
            ],
            payments: const <SalePaymentInput>[
              SalePaymentInput(method: SalePaymentMethod.cash, amount: 7000),
              SalePaymentInput(method: SalePaymentMethod.credit, amount: 3000),
            ],
          ),
          throwsA(
            isA<SaleException>().having(
              (e) => e.code,
              'code',
              'credit_limit_warning',
            ),
          ),
        );

        // With blockOverCreditLimit: true and no approver ->
        // credit_limit_exceeded.
        await expectLater(
          () => salesService.commitSale(
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _cashierId,
            customerId: _customerId,
            blockOverCreditLimit: true,
            allowOverCreditLimit: true,
            lines: const <SaleLineInput>[
              SaleLineInput(productId: _productId, quantityMilli: 1000),
            ],
            payments: const <SalePaymentInput>[
              SalePaymentInput(method: SalePaymentMethod.cash, amount: 7000),
              SalePaymentInput(method: SalePaymentMethod.credit, amount: 3000),
            ],
          ),
          throwsA(
            isA<SaleException>().having(
              (e) => e.code,
              'code',
              'credit_limit_exceeded',
            ),
          ),
        );

        // Warn mode confirmed (allowOverCreditLimit: true) -> commits cleanly!
        await salesService.commitSale(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _cashierId,
          customerId: _customerId,
          allowOverCreditLimit: true,
          lines: const <SaleLineInput>[
            SaleLineInput(productId: _productId, quantityMilli: 1000),
          ],
          payments: const <SalePaymentInput>[
            SalePaymentInput(method: SalePaymentMethod.cash, amount: 7000),
            SalePaymentInput(method: SalePaymentMethod.credit, amount: 3000),
          ],
        );
        expect(
          await calculator.getEffectiveBalance(PartyKind.customer, _customerId),
          11000,
        );

        // Block mode WITH manager approver -> commits cleanly!
        await salesService.commitSale(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _cashierId,
          customerId: _customerId,
          approvedBy: _managerId,
          blockOverCreditLimit: true,
          lines: const <SaleLineInput>[
            SaleLineInput(productId: _productId, quantityMilli: 1000),
          ],
          payments: const <SalePaymentInput>[
            SalePaymentInput(method: SalePaymentMethod.credit, amount: 10000),
          ],
        );
        expect(
          await calculator.getEffectiveBalance(PartyKind.customer, _customerId),
          21000,
        );
      },
    );
  });

  group('PosPaymentScreen credit & partial-credit UI (360dp RTL, TAS2-39)', () {
    late AppDatabase db;

    setUp(() async {
      db = await _seedDatabase();
      final shiftService = ShiftService(
        db,
        now: () =>
            DateTime.fromMillisecondsSinceEpoch(_fixedNowMs, isUtc: true),
      );
      await shiftService.openShift(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _cashierId,
        openingCash: 10000,
      );
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets(
      'requires customer for credit/partial credit and warns on over-limit sale',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        const cart = PosCartState(
          lines: <PosCartLine>[
            PosCartLine(
              productId: _productId,
              productName: 'أرز مصري 1 كجم',
              unitName: 'قطعة',
              unitFactorMilli: 1000,
              quantityMilli: 2000, // 200.00 EGP > 100.00 EGP limit
              catalogUnitPrice: 10000,
              unitPrice: 10000,
              vatRateBp: 0,
            ),
          ],
        );

        final identity = DeviceIdentity(
          companyId: _companyId,
          branchId: _branchId,
          deviceId: _deviceId,
          invoicePrefix: 'D1',
          label: 'SUNMI V3',
          activatedAtMs: _fixedNowMs,
        );
        const member = Member(
          id: _cashierId,
          displayName: 'أحمد الكاشير',
          roleId: 'cashier',
          status: MemberStatus.active,
          createdAtMs: _fixedNowMs,
          updatedAtMs: _fixedNowMs,
          branchIds: <String>[_branchId],
        );
        final settingsRepo = InMemoryLocalSettingsRepository(
          initialSettings: const LocalDeviceSettings(autoPrintReceipt: false),
        );
        addTearDown(settingsRepo.dispose);

        CommittedSale? completed;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              enabledModulesProvider.overrideWithValue(AppModule.all),
              localSettingsRepositoryProvider.overrideWithValue(settingsRepo),
              receiptRendererProvider.overrideWithValue(
                _InstantReceiptRenderer(),
              ),
              receiptPrinterProvider.overrideWithValue(_OkPrinter()),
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
            ],
            child: MaterialApp(
              theme: TashilTheme.light(),
              home: Directionality(
                textDirection: TextDirection.rtl,
                child: PosPaymentScreen(
                  cart: cart,
                  onSaleCompleted: (s) => completed = s,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1) Enter 50 EGP cash then tap "باقي آجل" (50 cash + 150 credit).
        await tester.tap(find.text('50'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('pos_add_partial_credit_button')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const Key('pos_add_partial_credit_button')),
        );
        await tester.pumpAndSettle();

        // Cash customer -> customer picker prompt visible & submit disabled
        expect(
          find.byKey(const Key('pos_credit_customer_card')),
          findsOneWidget,
        );
        expect(find.text('اختر عميلاً للبيع الآجل'), findsOneWidget);

        // 2) Pick registered customer via PartyPickerSheet
        await tester.tap(
          find.byKey(const Key('pos_credit_pick_customer_button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('شركة النور للتجارة'));
        await tester.pumpAndSettle();

        // Over-limit warning banner visible (150 EGP credit > 100 EGP limit)
        expect(
          find.byKey(const Key('pos_credit_over_limit_banner')),
          findsOneWidget,
        );

        // 3) Tap commit -> opens warning dialog -> tap متابعة -> commits!
        await tester.tap(find.byKey(const Key('pos_commit_and_print_button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('pos_credit_limit_warning_dialog')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const Key('pos_credit_limit_continue_button')),
        );
        await tester.pumpAndSettle();

        expect(completed, isNotNull);
        expect(completed!.customerId, _customerId);
        expect(completed!.payments, hasLength(2));
        expect(completed!.payments[0].method, SalePaymentMethod.cash);
        expect(completed!.payments[0].amount, 5000);
        expect(completed!.payments[1].method, SalePaymentMethod.credit);
        expect(completed!.payments[1].amount, 15000);

        // Customer offline ledger balance immediately updated to +15000!
        final bal = await PartyBalanceCalculator(db)
            .getEffectiveBalance(PartyKind.customer, _customerId);
        expect(bal, 15000);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
      },
    );

    testWidgets(
      'blocks over-limit sale when blockOverCreditLimit setting is enabled',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        const cart = PosCartState(
          customer: PosCartCustomer(
            id: _cashOnlyCustomerId,
            name: 'عميل نقدي مسجل',
            phone: '01099999999',
          ),
          lines: <PosCartLine>[
            PosCartLine(
              productId: _productId,
              productName: 'أرز مصري 1 كجم',
              unitName: 'قطعة',
              unitFactorMilli: 1000,
              quantityMilli: 1000,
              catalogUnitPrice: 10000,
              unitPrice: 10000,
              vatRateBp: 0,
            ),
          ],
        );

        final identity = DeviceIdentity(
          companyId: _companyId,
          branchId: _branchId,
          deviceId: _deviceId,
          invoicePrefix: 'D1',
          label: 'SUNMI V3',
          activatedAtMs: _fixedNowMs,
        );
        const member = Member(
          id: _cashierId,
          displayName: 'أحمد الكاشير',
          roleId: 'cashier',
          status: MemberStatus.active,
          createdAtMs: _fixedNowMs,
          updatedAtMs: _fixedNowMs,
          branchIds: <String>[_branchId],
        );
        final settingsRepo = InMemoryLocalSettingsRepository(
          initialSettings: const LocalDeviceSettings(
            autoPrintReceipt: false,
            blockOverCreditLimit: true,
          ),
        );
        addTearDown(settingsRepo.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              enabledModulesProvider.overrideWithValue(AppModule.all),
              localSettingsRepositoryProvider.overrideWithValue(settingsRepo),
              receiptRendererProvider.overrideWithValue(
                _InstantReceiptRenderer(),
              ),
              receiptPrinterProvider.overrideWithValue(_OkPrinter()),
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
            ],
            child: MaterialApp(
              theme: TashilTheme.light(),
              home: const Directionality(
                textDirection: TextDirection.rtl,
                child: PosPaymentScreen(cart: cart),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Switch to credit ("آجل") -> submit -> opens hard-block dialog
        await tester.tap(find.text('آجل'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('pos_commit_and_print_button')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('pos_credit_limit_block_dialog')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('pos_credit_limit_override_button')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const Key('pos_credit_limit_block_close_button')),
        );
        await tester.pumpAndSettle();

        // No sale committed
        final sales = await db.select(db.sales).get();
        expect(sales, isEmpty);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
      },
    );
  });

  group('PosPaymentState partial credit helper', () {
    test(
      'addCurrentTenderWithRemainingCredit splits partial cash + credit',
      () {
        var state = PosPaymentState.initial(totalPiastres: 10000);
        state = state.applyQuickAmount(5000);
        state = state.addCurrentTenderWithRemainingCredit();

        expect(state.committedTenders, hasLength(1));
        expect(state.committedTenders.first.method, SalePaymentMethod.cash);
        expect(state.committedTenders.first.amountPiastres, 5000);
        expect(state.activeMethod, SalePaymentMethod.credit);
        expect(state.activeAmountPiastres, 5000);
        expect(state.creditPaidTotalPiastres, 5000);
        expect(state.hasCreditTender, isTrue);
        expect(state.canSubmit, isTrue);
      },
    );
  });
}
