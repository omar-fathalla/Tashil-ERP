import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/outbox_writer.dart';
import 'package:tashil_erp/core/database/stock_reader.dart';
import 'package:tashil_erp/core/database/sync_state_keys.dart';
import 'package:tashil_erp/core/errors.dart';
import 'package:tashil_erp/core/sync/push_worker.dart';
import 'package:tashil_erp/core/sync/sync_models.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';
import 'package:tashil_erp/features/pos/data/sales_service.dart';
import 'package:tashil_erp/features/pos/domain/sale_models.dart';

const String _companyId = '01J0000000C0MPANY000000001';
const String _branchId = '01J0000000BRANCH0000000001';
const String _deviceId = '01J0000000DEV1CE0000000001';
const String _ownerId = '01J0000000MEMBER0000000001';
const String _managerId = '01J0000000MEMBER0000000002';
const String _cashierId = '01J0000000MEMBER0000000003';
const String _storekeeperId = '01J0000000MEMBER0000000004';
const String _unitPiece = '01J000000000000000000000U1';
const String _prodMilk = '01J0000000PR0DVCT000000001';
const String _prodRice = '01J0000000PR0DVCT000000002';
const String _prodService = '01J0000000PR0DVCT000000003';
const String _prodStrict = '01J0000000PR0DVCT000000004';
const String _cartonUnitId = '01J0000000PR0DVN1T00000001';
const String _customerId = '01J0000000CVST0MR000000001';
// 2026-12-16T10:00:00.000Z => 2026-12-16 12:00 Africa/Cairo => businessDay 20261216
const int _day1Ms = 1797415200000;
// 2026-12-17T10:00:00.000Z => businessDay 20261217
const int _day2Ms = 1797501600000;

class _FakePushTransport implements SyncPushTransport {
  const new(this._handler);

  final SyncPushResponse Function(SyncPushRequest req) _handler;

  @override
  Future<SyncPushResponse> pushBatch(SyncPushRequest request) async =>
      _handler(request);
}

Future<void> _seedPosFixture(AppDatabase db) async {
  await db
      .into(db.company)
      .insert(
        CompanyCompanion.insert(
          id: _companyId,
          code: 'TSH-POS',
          legalName: 'شركة تسهيل للتجارة',
          tradeName: 'تسهيل ماركت',
          pricesIncludeVat: const Value(true),
          defaultVatRateBp: const Value(1400),
          createdAt: _day1Ms,
          updatedAt: _day1Ms,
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
          createdAt: _day1Ms,
          updatedAt: _day1Ms,
        ),
      );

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
            createdAt: _day1Ms,
            updatedAt: _day1Ms,
          ),
        );
  }

  for (final m in const <(String, String, String)>[
    (_ownerId, 'أحمد المالك', SystemRoleId.owner),
    (_managerId, 'سارة المديرة', SystemRoleId.manager),
    (_cashierId, 'محمود الكاشير', SystemRoleId.cashier),
    (_storekeeperId, 'كريم أمين المخزن', SystemRoleId.storekeeper),
  ]) {
    await db
        .into(db.members)
        .insert(
          MembersCompanion.insert(
            id: m.$1,
            displayName: m.$2,
            roleId: m.$3,
            branchIdsJson: const Value('["$_branchId"]'),
            status: const Value('active'),
            revision: 1,
            createdAt: _day1Ms,
            updatedAt: _day1Ms,
          ),
        );
  }

  await db
      .into(db.shifts)
      .insert(
        ShiftsCompanion.insert(
          id: '01J0000000SH1FT00000000001',
          branchId: _branchId,
          deviceId: _deviceId,
          deviceSeq: 0,
          deviceTime: _day1Ms,
          businessDay: '20261216',
          createdBy: _cashierId,
          payloadHash: 'seed_shift_hash',
          cashierName: 'كاشير',
          openingCash: 0,
        ),
      );

  await db
      .into(db.units)
      .insert(
        UnitsCompanion.insert(
          id: _unitPiece,
          name: 'قطعة',
          etaUnitCode: const Value('EA'),
          revision: 1,
          createdAt: _day1Ms,
          updatedAt: _day1Ms,
        ),
      );

  // Milk: selling 1500 (15.00 EGP), cost 1000 (10.00 EGP),
  // allowNegativeStock=true.
  await db
      .into(db.products)
      .insert(
        ProductsCompanion.insert(
          id: _prodMilk,
          name: 'لبن جهينة 1 لتر',
          baseUnitId: _unitPiece,
          sellingPrice: 1500,
          costPrice: const Value(1000),
          vatRateBp: const Value(1400),
          etaItemType: const Value('GS1'),
          etaItemCode: const Value('6221155012345'),
          etaTaxType: const Value('T1'),
          etaTaxSubtype: const Value('V009'),
          allowNegativeStock: const Value(true),
          revision: 1,
          createdAt: _day1Ms,
          updatedAt: _day1Ms,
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
          sellingPrice: const Value(17000),
        ),
      );

  // Rice: selling 3500, cost 2800, 0% VAT, allowNegativeStock=false
  await db
      .into(db.products)
      .insert(
        ProductsCompanion.insert(
          id: _prodRice,
          name: 'أرز مصري 1 كجم',
          baseUnitId: _unitPiece,
          sellingPrice: 3500,
          costPrice: const Value(2800),
          vatRateBp: const Value(0),
          allowNegativeStock: const Value(false),
          revision: 1,
          createdAt: _day1Ms,
          updatedAt: _day1Ms,
        ),
      );

  // Service item: trackStock=false
  await db
      .into(db.products)
      .insert(
        ProductsCompanion.insert(
          id: _prodService,
          name: 'توصيل منزلي',
          baseUnitId: _unitPiece,
          sellingPrice: 2000,
          costPrice: const Value(0),
          vatRateBp: const Value(0),
          trackStock: const Value(false),
          revision: 1,
          createdAt: _day1Ms,
          updatedAt: _day1Ms,
        ),
      );

  // Strict stock item: allowNegativeStock=false, starting stock 2 units
  await db
      .into(db.products)
      .insert(
        ProductsCompanion.insert(
          id: _prodStrict,
          name: 'زيت عباد الشمس',
          baseUnitId: _unitPiece,
          sellingPrice: 6000,
          costPrice: const Value(5000),
          vatRateBp: const Value(1400),
          allowNegativeStock: const Value(false),
          revision: 1,
          createdAt: _day1Ms,
          updatedAt: _day1Ms,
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
          createdAt: _day1Ms,
          updatedAt: _day1Ms,
        ),
      );
  await db
      .into(db.customers)
      .insert(
        CustomersCompanion.insert(
          id: _customerId,
          name: 'شركة النور للتجارة',
          phone: '01012345678',
          buyerType: const Value('B'),
          taxId: const Value('123456789'),
          creditLimit: const Value(500000),
          revision: 1,
          createdAt: _day1Ms,
          updatedAt: _day1Ms,
        ),
      );

  // Seed reserved device invoice prefix in sync_state (`sync-strategy §2.1`).
  await db
      .into(db.syncState)
      .insert(
        SyncStateCompanion.insert(
          key: SyncStateKeys.invoicePrefix,
          value: 'POS1',
          updatedAt: _day1Ms,
        ),
      );

  // Seed opening stock snapshots: 30 milk, 10 rice, 2 strict oil
  for (final s in const <(String, int)>[
    (_prodMilk, 30000),
    (_prodRice, 10000),
    (_prodStrict, 2000),
  ]) {
    await db
        .into(db.stockSnapshot)
        .insert(
          StockSnapshotCompanion.insert(
            branchId: _branchId,
            productId: s.$1,
            quantityMilli: Value(s.$2),
            appliedSeq: const Value(0),
            revision: const Value(1),
            updatedAt: _day1Ms,
          ),
        );
  }
}

void main() {
  group('SalesService (TAS2-21)', () {
    test('commits sale with VAT-inclusive rounding, line + invoice discounts, '
        'full immutable snapshots, carton conversion, and monotonic '
        '{prefix}-{yyyyMMdd}-{seq} numbering across days', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await _seedPosFixture(db);

      var currentMs = _day1Ms;
      final service = SalesService(
        db,
        now: () => DateTime.fromMillisecondsSinceEpoch(currentMs, isUtc: true),
      );
      final stockReader = StockReader(db);

      // Branch override price for carton of milk = 16500 (beats 17000 product
      // unit price per core-schema §3.6).
      await db
          .into(db.productBranchPrices)
          .insert(
            ProductBranchPricesCompanion.insert(
              id: '${_branchId}_${_prodMilk}_$_cartonUnitId',
              branchId: _branchId,
              productId: _prodMilk,
              productUnitId: const Value(_cartonUnitId),
              sellingPrice: 16500,
              revision: 1,
              createdAt: _day1Ms,
              updatedAt: _day1Ms,
            ),
          );

      // Manager sells 1 carton milk (16500, 14% inclusive, lineDiscount 500 ->
      // preNet 16000) + 2 rice (3500*2 = 7000, 0% VAT) + 1 service (2000),
      // plus invoiceDiscount 1000. Customer pays 25000 cash -> changeDue.
      final sale1 = await service.commitSale(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _managerId,
        customerId: _customerId,
        invoiceDiscount: 1000,
        lines: const <SaleLineInput>[
          SaleLineInput(
            productId: _prodMilk,
            productUnitId: _cartonUnitId,
            barcode: '6221155012345',
            quantityMilli: 1000,
            lineDiscount: 500,
          ),
          SaleLineInput(productId: _prodRice, quantityMilli: 2000),
          SaleLineInput(productId: _prodService, quantityMilli: 1000),
        ],
        payments: const <SalePaymentInput>[
          SalePaymentInput(method: SalePaymentMethod.cash, amount: 25000),
        ],
      );

      // Invoice numbering: POS1-20261216-0001
      expect(sale1.invoiceNo, 'POS1-20261216-0001');
      expect(sale1.businessDay, '20261216');
      expect(sale1.deviceSeq, 1);
      expect(sale1.pricesIncludeVat, isTrue);

      // Totals: gross = 16500 + 7000 + 2000 = 25500; discount = 500 + 1000 =
      // 1500; total (VAT-inclusive) = 24000; paid 25000 -> changeDue = 1000.
      expect(sale1.subTotal, 25500);
      expect(sale1.discount, 1500);
      expect(sale1.invoiceDiscount, 1000);
      expect(sale1.total, 24000);
      expect(sale1.paidTotal, 25000);
      expect(sale1.changeDue, 1000);
      expect(sale1.tax, sale1.items.fold<int>(0, (sum, l) => sum + l.lineTax));
      expect(sale1.tax, greaterThan(0));

      // Verify line 1 snapshot (carton of 12, branch unit price 16500, base
      // unit cost 1000, sale unit cost 12000, ETA codes).
      final milkLine = sale1.items[0];
      expect(milkLine.productName, 'لبن جهينة 1 لتر');
      expect(milkLine.unitName, 'كرتونة 12');
      expect(milkLine.unitFactorMilli, 12000);
      expect(milkLine.baseQuantityMilli, 12000);
      expect(milkLine.unitPrice, 16500);
      expect(milkLine.unitCost, 1000);
      expect(milkLine.costPrice, 12000);
      expect(milkLine.etaUnitCode, 'EA');
      expect(milkLine.etaItemCode, '6221155012345');
      expect(milkLine.etaTaxType, 'T1');
      expect(milkLine.etaTaxSubtype, 'V009');

      // Buyer snapshot captured.
      expect(sale1.customerName, 'شركة النور للتجارة');
      expect(sale1.buyerSnapshot?.buyerType, 'B');
      expect(sale1.buyerSnapshot?.taxId, '123456789');

      // Stock decreased: milk 30000 -> 18000 (12 base units), rice 10000 ->
      // 8000 (2 base units); service (trackStock=false) wrote NO movement.
      expect(
        await stockReader.available(branchId: _branchId, productId: _prodMilk),
        18000,
      );
      expect(
        await stockReader.available(branchId: _branchId, productId: _prodRice),
        8000,
      );
      final moves = await db.select(db.localStockMovements).get();
      expect(moves, hasLength(2));
      expect(moves.every((m) => m.sourceType == 'SALE'), isTrue);

      // Mutate product name, sellingPrice, costPrice, and customer name AFTER
      // commit -> stored sale snapshot MUST remain completely unchanged!
      await (db.update(
        db.products,
      )..where((t) => t.id.equals(_prodMilk))).write(
        const ProductsCompanion(
          name: Value('اسم جديد بعد البيع'),
          sellingPrice: Value(9999),
          costPrice: Value(8888),
        ),
      );
      await (db.update(db.customers)..where((t) => t.id.equals(_customerId)))
          .write(const CustomersCompanion(name: Value('اسم عميل جديد')));

      final reloaded = await service.getSaleById(sale1.id);
      expect(reloaded, isNotNull);
      expect(reloaded!.items[0].productName, 'لبن جهينة 1 لتر');
      expect(reloaded.items[0].unitPrice, 16500);
      expect(reloaded.items[0].unitCost, 1000);
      expect(reloaded.items[0].costPrice, 12000);
      expect(reloaded.customerName, 'شركة النور للتجارة');

      // Advance to next calendar day (20261217): monotonic deviceSeq NEVER
      // resets to 0001 -> POS1-20261217-0002!
      currentMs = _day2Ms;
      final sale2 = await service.commitSale(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _cashierId,
        lines: const <SaleLineInput>[
          SaleLineInput(productId: _prodRice, quantityMilli: 1000),
        ],
      );
      expect(sale2.invoiceNo, 'POS1-20261217-0002');
      expect(sale2.deviceSeq, 2);
      expect(sale2.customerId, kCashCustomerId);
      expect(sale2.customerName, kCashCustomerName);

      // Outbox hash chain stays 100% valid across both sales.
      final chain = await OutboxWriter(db).verifyHashChain();
      expect(chain.isValid, isTrue, reason: chain.failureReason);
    });

    test('rejects insufficient stock atomically with full rollback when any '
        'line fails, while allowNegativeStock=true commits with warning '
        'flag (TAS2-21 AC #3)', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await _seedPosFixture(db);

      final service = SalesService(
        db,
        now: () => DateTime.fromMillisecondsSinceEpoch(_day1Ms, isUtc: true),
      );
      final stockReader = StockReader(db);

      // Line 1 (milk: 1 of 30 available) would succeed, Line 2 (strict oil:
      // requesting 3 when only 2 available, allowNegativeStock=false) fails ->
      // ENTIRE invoice MUST roll back with zero rows written!
      await expectLater(
        service.commitSale(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _cashierId,
          lines: const <SaleLineInput>[
            SaleLineInput(productId: _prodMilk, quantityMilli: 1000),
            SaleLineInput(productId: _prodStrict, quantityMilli: 3000),
          ],
        ),
        throwsA(isA<InsufficientStockException>()),
      );

      expect(await db.select(db.sales).get(), isEmpty);
      expect(await db.select(db.localStockMovements).get(), isEmpty);
      expect(await db.select(db.syncOutbox).get(), isEmpty);
      expect(
        await stockReader.available(branchId: _branchId, productId: _prodMilk),
        30000,
      );

      // Two separate lines of the same strict product (1.5 + 1.0 = 2.5 > 2.0)
      // MUST also be aggregated and rejected atomically!
      await expectLater(
        service.commitSale(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _cashierId,
          lines: const <SaleLineInput>[
            SaleLineInput(productId: _prodStrict, quantityMilli: 1500),
            SaleLineInput(productId: _prodStrict, quantityMilli: 1000),
          ],
        ),
        throwsA(isA<InsufficientStockException>()),
      );
      expect(await db.select(db.sales).get(), isEmpty);

      // Explicit strictNoNegativeStock: true rejects even a product with
      // allowNegativeStock == true.
      await expectLater(
        service.commitSale(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _cashierId,
          strictNoNegativeStock: true,
          lines: const <SaleLineInput>[
            SaleLineInput(productId: _prodMilk, quantityMilli: 35000),
          ],
        ),
        throwsA(isA<InsufficientStockException>()),
      );
      expect(await db.select(db.sales).get(), isEmpty);

      // Product with allowNegativeStock == true commits and flags
      // negativeStockProductIds so POS UI can warn the cashier.
      final oversold = await service.commitSale(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _cashierId,
        lines: const <SaleLineInput>[
          SaleLineInput(productId: _prodMilk, quantityMilli: 35000),
        ],
      );
      expect(oversold.negativeStockProductIds, contains(_prodMilk));
      expect(
        await stockReader.available(branchId: _branchId, productId: _prodMilk),
        -5000,
      );
    });

    test('enforces role boundaries: cashier can sell at catalog price but '
        'cannot discount, override price, or void without manager '
        'approvedBy', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await _seedPosFixture(db);

      final service = SalesService(
        db,
        now: () => DateTime.fromMillisecondsSinceEpoch(_day1Ms, isUtc: true),
      );

      // Storekeeper cannot sell.
      await expectLater(
        service.commitSale(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _storekeeperId,
          lines: const <SaleLineInput>[
            SaleLineInput(productId: _prodRice, quantityMilli: 1000),
          ],
        ),
        throwsA(
          isA<SaleException>().having(
            (e) => e.code,
            'code',
            'pos_sell_forbidden',
          ),
        ),
      );

      // Cashier CANNOT apply line discount without manager override.
      await expectLater(
        service.commitSale(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _cashierId,
          lines: const <SaleLineInput>[
            SaleLineInput(
              productId: _prodRice,
              quantityMilli: 1000,
              lineDiscount: 100,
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

      // Cashier CANNOT apply invoice discount without manager override.
      await expectLater(
        service.commitSale(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _cashierId,
          invoiceDiscount: 200,
          lines: const <SaleLineInput>[
            SaleLineInput(productId: _prodRice, quantityMilli: 1000),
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

      // Cashier CANNOT override price without manager override.
      await expectLater(
        service.commitSale(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _cashierId,
          lines: const <SaleLineInput>[
            SaleLineInput(
              productId: _prodRice,
              quantityMilli: 1000,
              unitPriceOverride: 3000,
            ),
          ],
        ),
        throwsA(
          isA<SaleException>().having(
            (e) => e.code,
            'code',
            'pos_price_override_forbidden',
          ),
        ),
      );

      // Cashier WITH manager approvedBy CAN commit discounted + overridden
      // sale.
      final approvedSale = await service.commitSale(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _cashierId,
        approvedBy: _managerId,
        invoiceDiscount: 100,
        lines: const <SaleLineInput>[
          SaleLineInput(
            productId: _prodRice,
            quantityMilli: 1000,
            unitPriceOverride: 3000,
            lineDiscount: 100,
          ),
        ],
      );
      expect(approvedSale.approvedBy, _managerId);
      expect(approvedSale.total, 2800);
      expect(approvedSale.items.single.priceOverridden, isTrue);

      // Cashier CANNOT void without manager override.
      await expectLater(
        service.voidSale(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _cashierId,
          saleId: approvedSale.id,
          reason: 'خطأ في السعر',
        ),
        throwsA(
          isA<SaleException>().having(
            (e) => e.code,
            'code',
            'pos_cancel_forbidden',
          ),
        ),
      );

      // Cashier WITH manager approvedBy CAN void.
      final voidDoc = await service.voidSale(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _cashierId,
        approvedBy: _managerId,
        saleId: approvedSale.id,
        reason: 'خطأ في السعر',
      );
      expect(voidDoc.approvedBy, _managerId);
      expect(voidDoc.kind, SaleReturnKind.voidSale);
      expect(voidDoc.returnNo, 'POS1-20261216-R-0002');
    });

    test('voidSale writes immutable sale_returns + SALE_RETURN movement '
        'without deleting sales, blocks double-void, mirrors PushWorker ACK, '
        'and ignores rejected voids (TAS2-21 AC #4)', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await _seedPosFixture(db);

      final service = SalesService(
        db,
        now: () => DateTime.fromMillisecondsSinceEpoch(_day1Ms, isUtc: true),
      );
      final stockReader = StockReader(db);

      final sale = await service.commitSale(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _cashierId,
        lines: const <SaleLineInput>[
          SaleLineInput(productId: _prodRice, quantityMilli: 4000),
          SaleLineInput(productId: _prodService, quantityMilli: 1000),
        ],
      );
      expect(
        await stockReader.available(branchId: _branchId, productId: _prodRice),
        6000,
      );

      final voidDoc = await service.voidSale(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _ownerId,
        saleId: sale.id,
        reason: 'العميل تراجع عن الشراء',
      );

      // Original sale still exists untouched; derived isVoided == true.
      final reloaded = await service.getSaleById(sale.id);
      expect(reloaded, isNotNull);
      expect(reloaded!.isVoided, isTrue);
      expect(reloaded.voidId, voidDoc.id);
      expect(reloaded.voidReason, 'العميل تراجع عن الشراء');
      expect(reloaded.total, sale.total);

      // Stock restored 6000 -> 10000 via positive SALE_RETURN movement.
      expect(
        await stockReader.available(branchId: _branchId, productId: _prodRice),
        10000,
      );
      final returnMoves = await (db.select(
        db.localStockMovements,
      )..where((t) => t.sourceType.equals('SALE_RETURN'))).get();
      expect(returnMoves, hasLength(1));
      expect(returnMoves.single.quantityMilli, 4000);
      expect(returnMoves.single.sourceId, voidDoc.id);

      // Double-void blocked!
      await expectLater(
        service.voidSale(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _ownerId,
          saleId: sale.id,
          reason: 'إلغاء مكرر',
        ),
        throwsA(
          isA<SaleException>().having(
            (e) => e.code,
            'code',
            'sale_already_voided',
          ),
        ),
      );

      // PushWorker ACK mirrors sync_status = 'synced' on sales & sale_returns.
      final worker = PushWorker(
        db,
        transport: _FakePushTransport(
          (req) => SyncPushResponse(
            serverTimeMs: _day1Ms + 5000,
            clockOffsetMs: 0,
            clockSkew: false,
            deviceStatus: 'active',
            lastAckedSeq: req.items.last.seq,
            results: [
              for (final item in req.items)
                SyncPushItemResult(
                  seq: item.seq,
                  status: SyncPushItemStatus.created,
                ),
            ],
          ),
        ),
        now: () => DateTime.fromMillisecondsSinceEpoch(_day1Ms + 5000),
      );
      await worker.pushOnce();
      expect((await service.getSaleById(sale.id))?.syncStatus, 'synced');
      expect(
        (await service.getSaleReturnById(voidDoc.id))?.syncStatus,
        'synced',
      );

      // Also verify restock: false voids without restoring stock, and a
      // server-rejected void does not mark sale voided or restore stock.
      final sale2 = await service.commitSale(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _cashierId,
        lines: const <SaleLineInput>[
          SaleLineInput(productId: _prodRice, quantityMilli: 2000),
        ],
      );
      expect(
        await stockReader.available(branchId: _branchId, productId: _prodRice),
        8000,
      );
      final rejectedVoid = await service.voidSale(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _ownerId,
        saleId: sale2.id,
        reason: 'مرتجع سيفشل على الخادم',
      );
      expect(
        await stockReader.available(branchId: _branchId, productId: _prodRice),
        10000,
      );

      final rejectWorker = PushWorker(
        db,
        transport: _FakePushTransport(
          (req) => SyncPushResponse(
            serverTimeMs: _day1Ms + 9000,
            clockOffsetMs: 0,
            clockSkew: false,
            deviceStatus: 'active',
            lastAckedSeq: req.items.first.seq,
            results: [
              for (final item in req.items)
                if (item.collection == 'saleReturns')
                  SyncPushItemResult(
                    seq: item.seq,
                    status: SyncPushItemStatus.failed,
                    reason: 'pos_cancel_forbidden',
                  )
                else
                  SyncPushItemResult(
                    seq: item.seq,
                    status: SyncPushItemStatus.created,
                  ),
            ],
          ),
        ),
        now: () => DateTime.fromMillisecondsSinceEpoch(_day1Ms + 9000),
      );
      await rejectWorker.pushOnce();

      // Rejected void is excluded from isVoided & StockReader immediately!
      expect((await service.getSaleById(sale2.id))?.isVoided, isFalse);
      expect(
        await stockReader.available(branchId: _branchId, productId: _prodRice),
        8000,
      );
      final loadedRejected = await service.getSaleReturnById(rejectedVoid.id);
      expect(loadedRejected?.hasSyncError, isTrue);
      expect(loadedRejected?.syncErrorReason, 'pos_cancel_forbidden');

      // Retrying void with restock: false succeeds and leaves stock at 8000.
      final retryVoid = await service.voidSale(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _ownerId,
        saleId: sale2.id,
        reason: 'إعادة إلغاء بدون إرجاع مخزون',
        restock: false,
      );
      expect(retryVoid.restock, isFalse);
      expect((await service.getSaleById(sale2.id))?.isVoided, isTrue);
      expect(
        await stockReader.available(branchId: _branchId, productId: _prodRice),
        8000,
      );
    });

    test('requires reserved sync_state.invoice_prefix, mirrors split-payment '
        'refunds minus changeDue on void, and blocks voiding failed sales '
        '(TAS2-21 review findings)', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await _seedPosFixture(db);

      final service = SalesService(
        db,
        now: () => DateTime.fromMillisecondsSinceEpoch(_day1Ms, isUtc: true),
      );

      // 1) Missing sync_state.invoice_prefix throws missing_invoice_prefix.
      await (db.delete(
        db.syncState,
      )..where((t) => t.key.equals(SyncStateKeys.invoicePrefix))).go();
      await expectLater(
        service.commitSale(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _cashierId,
          lines: const <SaleLineInput>[
            SaleLineInput(productId: _prodRice, quantityMilli: 1000),
          ],
        ),
        throwsA(
          isA<SaleException>().having(
            (e) => e.code,
            'code',
            'missing_invoice_prefix',
          ),
        ),
      );

      // Restore device's reserved prefix (`D7`) -> invoiceNo uses `D7`, never
      // a hard-coded default.
      await db
          .into(db.syncState)
          .insert(
            SyncStateCompanion.insert(
              key: SyncStateKeys.invoicePrefix,
              value: 'D7',
              updatedAt: _day1Ms,
            ),
          );

      // 2) Split-payment sale: 2 rice (7000) + 1 service (2000) + 1000 = 10000
      //    (actually 3 rice = 10500), paid 6000 card + 5000 cash -> change 500.
      const closedShiftId = '01J0000000SH1FT00000000001';
      final splitSale = await service.commitSale(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _cashierId,
        shiftId: closedShiftId,
        lines: const <SaleLineInput>[
          SaleLineInput(productId: _prodRice, quantityMilli: 3000),
        ],
        payments: const <SalePaymentInput>[
          SalePaymentInput(method: SalePaymentMethod.card, amount: 6000),
          SalePaymentInput(method: SalePaymentMethod.cash, amount: 5000),
        ],
      );
      expect(splitSale.invoiceNo, 'D7-20261216-0001');
      expect(splitSale.total, 10500);
      expect(splitSale.paidTotal, 11000);
      expect(splitSale.changeDue, 500);

      // Close the original shift and open a new active shift on the device so
      // voidSale links to the CURRENT open shift (never the closed shift!).
      const nextOpenShiftId = '01J0000000SH1FT00000000002';
      await db
          .into(db.shiftCloses)
          .insert(
            ShiftClosesCompanion.insert(
              id: closedShiftId,
              branchId: _branchId,
              deviceId: _deviceId,
              deviceSeq: 0,
              deviceTime: _day1Ms + 1000,
              businessDay: '20261216',
              createdBy: _cashierId,
              payloadHash: 'seed_close_hash',
              shiftId: closedShiftId,
              openingCash: 0,
              expectedCash: 4500,
              countedCash: 4500,
              difference: 0,
            ),
          );
      await db
          .into(db.shifts)
          .insert(
            ShiftsCompanion.insert(
              id: nextOpenShiftId,
              branchId: _branchId,
              deviceId: _deviceId,
              deviceSeq: 0,
              deviceTime: _day1Ms + 2000,
              businessDay: '20261216',
              createdBy: _cashierId,
              payloadHash: 'seed_shift_hash_2',
              cashierName: 'كاشير',
              openingCash: 0,
            ),
          );

      // Void mirrors exact net split: 6000 card + 4500 cash (5000 - 500 change)
      // == 10500 total, and links to the active open shift (never closed).
      final splitVoid = await service.voidSale(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _ownerId,
        saleId: splitSale.id,
        reason: 'إلغاء فاتورة مقسمة',
      );
      expect(splitVoid.returnNo, 'D7-20261216-R-0002');
      expect(splitVoid.shiftId, nextOpenShiftId);
      expect(splitVoid.shiftId, isNot(closedShiftId));
      expect(splitVoid.refunds, hasLength(2));
      expect(splitVoid.refunds[0].method, SalePaymentMethod.card);
      expect(splitVoid.refunds[0].amount, 6000);
      expect(splitVoid.refunds[1].method, SalePaymentMethod.cash);
      expect(splitVoid.refunds[1].amount, 4500);
      expect(
        splitVoid.refunds.fold<int>(0, (sum, r) => sum + r.amount),
        splitSale.total,
      );

      // Reload from Drift verifies refundsJson round-trips cleanly.
      final reloadedVoid = await service.getSaleReturnById(splitVoid.id);
      expect(reloadedVoid?.refunds, hasLength(2));
      expect(reloadedVoid?.refunds[1].amount, 4500);

      // 3) Voiding a server-rejected (`failed`) sale is blocked locally.
      final failedSale = await service.commitSale(
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _cashierId,
        lines: const <SaleLineInput>[
          SaleLineInput(productId: _prodRice, quantityMilli: 1000),
        ],
      );
      await (db.update(db.sales)..where((t) => t.id.equals(failedSale.id)))
          .write(const SalesCompanion(syncStatus: Value('failed')));
      await expectLater(
        service.voidSale(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _ownerId,
          saleId: failedSale.id,
          reason: 'محاولة إلغاء فاتورة مرفوضة',
        ),
        throwsA(
          isA<SaleException>().having(
            (e) => e.code,
            'code',
            'sale_sync_failed',
          ),
        ),
      );
    });

    test(
      'cashier without pos.price_override commits price-embedded scale '
      'barcode sale at exact label price and deducts derived weight stock',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await _seedPosFixture(db);
        final service = SalesService(
          db,
          now: () => DateTime.fromMillisecondsSinceEpoch(_day1Ms, isUtc: true),
        );

        const cheeseId = '01J0000000PR0DVCT000000009';
        const kgUnitId = '01J000000000000000000000U9';
        await db
            .into(db.units)
            .insert(
              UnitsCompanion.insert(
                id: kgUnitId,
                name: 'كجم',
                decimals: const Value(3),
                revision: 1,
                createdAt: _day1Ms,
                updatedAt: _day1Ms,
              ),
            );
        await db
            .into(db.products)
            .insert(
              ProductsCompanion.insert(
                id: cheeseId,
                name: 'جبنة رومي قديم',
                baseUnitId: kgUnitId,
                sellingPrice: 24000,
                costPrice: const Value(19000),
                vatRateBp: const Value(0),
                isWeighed: const Value(true),
                revision: 1,
                createdAt: _day1Ms,
                updatedAt: _day1Ms,
              ),
            );
        await db
            .into(db.productBarcodes)
            .insert(
              ProductBarcodesCompanion.insert(
                barcode: '2012345',
                productId: cheeseId,
                revision: const Value(1),
                createdAt: _day1Ms,
                updatedAt: _day1Ms,
              ),
            );
        await db
            .into(db.stockSnapshot)
            .insert(
              StockSnapshotCompanion.insert(
                branchId: _branchId,
                productId: cheeseId,
                quantityMilli: const Value(5000),
                updatedAt: _day1Ms,
              ),
            );

        // 1) Cashier (NO pos.price_override, NO approvedBy) sells 100.01 EGP
        //    sticker (`2012345100011`) -> exact total 10001, stock delta -417!
        final sale = await service.commitSale(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _cashierId,
          lines: const <SaleLineInput>[
            SaleLineInput(
              productId: cheeseId,
              quantityMilli: 417,
              barcode: '2012345100011',
              scaleLabelPricePiastres: 10001,
              scaleLabelCount: 1,
            ),
          ],
          payments: const <SalePaymentInput>[
            SalePaymentInput(method: SalePaymentMethod.cash, amount: 10001),
          ],
        );

        expect(sale.subTotal, 10001);
        expect(sale.total, 10001);
        expect(sale.items.single.unitPrice, 24000);
        expect(sale.items.single.quantityMilli, 417);
        expect(sale.items.single.baseQuantityMilli, 417);
        expect(sale.items.single.lineGross, 10001);
        expect(sale.items.single.lineTotal, 10001);
        expect(sale.items.single.priceOverridden, isFalse);
        expect(sale.items.single.scaleLabelPricePiastres, 10001);
        expect(sale.items.single.scaleLabelCount, 1);

        final movements = await (db.select(
          db.localStockMovements,
        )..where((t) => t.sourceId.equals(sale.id))).get();
        expect(movements, hasLength(1));
        expect(movements.single.productId, cheeseId);
        expect(movements.single.quantityMilli, -417);
        expect(
          await StockReader(db)
              .available(branchId: _branchId, productId: cheeseId),
          5000 - 417,
        );

        // 2) Two identical 100.01 stickers on one line -> 20002 total, -834 kg.
        final dupSale = await service.commitSale(
          branchId: _branchId,
          deviceId: _deviceId,
          createdBy: _cashierId,
          lines: const <SaleLineInput>[
            SaleLineInput(
              productId: cheeseId,
              quantityMilli: 834,
              barcode: '2012345100011',
              scaleLabelPricePiastres: 20002,
              scaleLabelCount: 2,
            ),
          ],
        );
        expect(dupSale.total, 20002);
        expect(
          await StockReader(db)
              .available(branchId: _branchId, productId: cheeseId),
          5000 - 417 - 834,
        );

        // 3) Rejects forged/tampered scale label price, wrong product, or
        //    wrong derived weight.
        await expectLater(
          service.commitSale(
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _cashierId,
            lines: const <SaleLineInput>[
              SaleLineInput(
                productId: cheeseId,
                quantityMilli: 417,
                barcode: '2012345100011',
                scaleLabelPricePiastres: 5000,
              ),
            ],
          ),
          throwsA(
            isA<SaleException>().having(
              (e) => e.code,
              'code',
              'scale_label_price_mismatch',
            ),
          ),
        );
        await expectLater(
          service.commitSale(
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _cashierId,
            lines: const <SaleLineInput>[
              SaleLineInput(
                productId: _prodMilk,
                quantityMilli: 417,
                barcode: '2012345100011',
                scaleLabelPricePiastres: 10001,
              ),
            ],
          ),
          throwsA(
            isA<SaleException>().having(
              (e) => e.code,
              'code',
              'scale_label_not_weighed',
            ),
          ),
        );
        await expectLater(
          service.commitSale(
            branchId: _branchId,
            deviceId: _deviceId,
            createdBy: _cashierId,
            lines: const <SaleLineInput>[
              SaleLineInput(
                productId: cheeseId,
                quantityMilli: 1000,
                barcode: '2012345100011',
                scaleLabelPricePiastres: 10001,
              ),
            ],
          ),
          throwsA(
            isA<SaleException>().having(
              (e) => e.code,
              'code',
              'scale_label_quantity_mismatch',
            ),
          ),
        );
      },
    );
  });
}
