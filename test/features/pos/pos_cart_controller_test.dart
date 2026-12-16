import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/arabic_fts.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/scanning/scale_barcode_parser.dart';
import 'package:tashil_erp/core/scanning/scanner_input.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';
import 'package:tashil_erp/features/pos/data/pos_local_store.dart';
import 'package:tashil_erp/features/pos/domain/cart_models.dart';
import 'package:tashil_erp/features/pos/presentation/pos_provider.dart';
import 'package:tashil_erp/features/products/data/product_search_repository.dart';

const _nowMs = 1765792800000;
const _companyId = '01J0000000C0MPANY000000001';
const _branchId = '01J0000000BRANCH0000000001';
const _unitPiece = '01J0000000VN1T000000000001';
const _unitKg = '01J0000000VN1T000000000002';
const _prodMilk = '01J0000000PR0DVCT000000001';
const _prodCheese = '01J0000000PR0DVCT000000002';
const _cartonUnitId = '01J0000000PR0DVN1T00000001';

Future<void> _seedCatalog(AppDatabase db) async {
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
          baseUnitId: _unitPiece,
          sellingPrice: 4500,
          costPrice: const Value(3500),
          vatRateBp: const Value(1400),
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
          baseUnitId: _unitKg,
          sellingPrice: 24000,
          costPrice: const Value(19000),
          vatRateBp: const Value(0),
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
      .into(db.productBarcodes)
      .insert(
        ProductBarcodesCompanion.insert(
          barcode: '6221112223341',
          productId: _prodMilk,
          productUnitId: const Value(_cartonUnitId),
          revision: const Value(1),
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  // Scale barcode lookup prefix+item for weighed cheese (`2012345`).
  await db
      .into(db.productBarcodes)
      .insert(
        ProductBarcodesCompanion.insert(
          barcode: '2012345',
          productId: _prodCheese,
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
  await ProductsFtsIndex(db).rebuildFromProducts();
}

void main() {
  group('Cart discount helpers & math (TAS2-22)', () {
    test(
      'parsePercentToBp handles Western/Arabic digits and rejects > 100%',
      () {
        expect(parsePercentToBp(''), 0);
        expect(parsePercentToBp('10'), 1000);
        expect(parsePercentToBp('7.5'), 750);
        expect(parsePercentToBp('١٢٫٢٥'), 1225);
        expect(parsePercentToBp('100'), 10000);
        expect(parsePercentToBp('100.01'), isNull);
        expect(parsePercentToBp('abc'), isNull);
      },
    );

    test(
      'discountPiastresFromBp & discountBpFromPiastres use integer rounding',
      () {
        expect(discountPiastresFromBp(basePiastres: 10000, rateBp: 1500), 1500);
        expect(discountPiastresFromBp(basePiastres: 333, rateBp: 1000), 33);
        expect(discountPiastresFromBp(basePiastres: 335, rateBp: 1000), 34);
        expect(
          discountBpFromPiastres(grossPiastres: 10000, discountPiastres: 500),
          500,
        );
        expect(
          discountBpFromPiastres(grossPiastres: 10000, discountPiastres: 15000),
          10000,
        );
      },
    );
  });

  group('PosCartController & PosLocalStore (TAS2-22)', () {
    late AppDatabase db;
    late ProductSearchRepository searchRepo;
    late ProviderContainer container;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      await _seedCatalog(db);
      searchRepo = ProductSearchRepository(db);
      container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(
            () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
          ),
        ],
      );
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    test(
      'scanning same barcode twice increments quantity & updates totals',
      () async {
        final controller = container.read(posCartProvider.notifier);
        final event = ScanEvent.fromRaw(
          rawValue: '6221112223334',
          format: ScanFormat.ean13,
          source: ScanSource.keyboardWedge,
          scannedAtMs: _nowMs,
        );

        final first = await controller.addFromScanEvent(
          event,
          searchRepo: searchRepo,
          branchId: _branchId,
        );
        expect(first.found, isTrue);
        expect(first.addResult!.incrementedExisting, isFalse);
        expect(first.addResult!.line.quantityMilli, 1000);

        final second = await controller.addFromScanEvent(
          event,
          searchRepo: searchRepo,
          branchId: _branchId,
        );
        expect(second.found, isTrue);
        expect(second.addResult!.incrementedExisting, isTrue);
        expect(second.addResult!.line.quantityMilli, 2000);

        final state = container.read(posCartProvider);
        expect(state.lineCount, 1);
        expect(state.totals.subTotal, 9000);
        expect(state.totals.total, 9000); // pricesIncludeVat = true
      },
    );

    test(
      'EAN-13 scale weight barcode adds exact fractional kg quantity',
      () async {
        final controller = container.read(posCartProvider.notifier);
        // 20 + 12345 + 01500 + check(8) -> 1.500 kg of cheese @ 240.00 EGP/kg
        final scaleEvent = ScanEvent.fromRaw(
          rawValue: '2012345015008',
          format: ScanFormat.ean13,
          source: ScanSource.camera,
          scannedAtMs: _nowMs,
        );

        final res = await controller.addFromScanEvent(
          scaleEvent,
          searchRepo: searchRepo,
          branchId: _branchId,
        );
        expect(res.found, isTrue);
        expect(res.addResult!.line.productId, _prodCheese);
        expect(res.addResult!.line.quantityMilli, 1500);
        expect(container.read(posCartProvider).totals.total, 36000);

        // Unknown barcode returns notFound cleanly.
        final miss = await controller.addFromScanEvent(
          ScanEvent.fromRaw(
            rawValue: '6229999999999',
            format: ScanFormat.ean13,
            source: ScanSource.keyboardWedge,
            scannedAtMs: _nowMs,
          ),
          searchRepo: searchRepo,
          branchId: _branchId,
        );
        expect(miss.found, isFalse);
      },
    );

    test('EAN-13 scale price barcode charges exact '
        'printed label price', () async {
      final controller = container.read(posCartProvider.notifier);
      // 20 + 12345 + 12000 (120.00 EGP) @ 240.00/kg -> 0.500 kg, exact 12000.
      final priceScaleEvent = ScanEvent.fromRaw(
        rawValue: '2012345120001',
        format: ScanFormat.ean13,
        source: ScanSource.camera,
        scannedAtMs: _nowMs,
        scaleConfig: const ScaleBarcodeConfig(
          valueType: ScaleValueType.price,
          valueDecimals: 2,
        ),
      );

      final res = await controller.addFromScanEvent(
        priceScaleEvent,
        searchRepo: searchRepo,
        branchId: _branchId,
      );
      expect(res.found, isTrue);
      expect(res.addResult!.line.isScalePriceLabel, isTrue);
      expect(res.addResult!.line.scaleLabelPricePiastres, 12000);
      expect(res.addResult!.line.scaleLabelCount, 1);
      expect(res.addResult!.line.quantityMilli, 500);
      expect(res.addResult!.line.unitPrice, 24000);
      expect(res.addResult!.line.priceOverridden, isFalse);
      expect(res.addResult!.line.barcode, '2012345120001');
      expect(container.read(posCartProvider).totals.total, 12000);
      final input1 = res.addResult!.line.toSaleLineInput();
      expect(input1.unitPriceOverride, isNull);
      expect(input1.scaleLabelPricePiastres, 12000);
      expect(input1.scaleLabelCount, 1);

      // Non-divisible label price: 100.01 EGP (10001 piastres) @ 240.00 EGP/kg
      // derives weight 417 milli (0.417 kg) for stock while charging the exact
      // printed sticker price (10001, zero drift).
      controller.clearCart();
      final nonDivisibleEvent = ScanEvent.fromRaw(
        rawValue: '2012345100011',
        format: ScanFormat.ean13,
        source: ScanSource.camera,
        scannedAtMs: _nowMs,
        scaleConfig: const ScaleBarcodeConfig(
          valueType: ScaleValueType.price,
          valueDecimals: 2,
        ),
      );
      final res2 = await controller.addFromScanEvent(
        nonDivisibleEvent,
        searchRepo: searchRepo,
        branchId: _branchId,
      );
      expect(res2.found, isTrue);
      expect(res2.addResult!.line.quantityMilli, 417);
      expect(res2.addResult!.line.unitPrice, 24000);
      expect(res2.addResult!.line.scaleLabelPricePiastres, 10001);
      expect(container.read(posCartProvider).totals.total, 10001);

      // Scanning a second pack of the same product with a different printed
      // sticker price (55.50 EGP = 5550 piastres -> 0.231 kg) keeps both exact
      // label totals and true derived weights.
      final secondPackEvent = ScanEvent.fromRaw(
        rawValue: '2012345055507',
        format: ScanFormat.ean13,
        source: ScanSource.camera,
        scannedAtMs: _nowMs,
        scaleConfig: const ScaleBarcodeConfig(
          valueType: ScaleValueType.price,
          valueDecimals: 2,
        ),
      );
      final res3 = await controller.addFromScanEvent(
        secondPackEvent,
        searchRepo: searchRepo,
        branchId: _branchId,
      );
      expect(res3.found, isTrue);
      expect(res3.addResult!.incrementedExisting, isFalse);
      expect(res3.addResult!.line.quantityMilli, 231);
      expect(container.read(posCartProvider).lineCount, 2);
      expect(container.read(posCartProvider).totals.total, 10001 + 5550);

      // Scanning the identical 100.01 sticker again adds both derived weights
      // (417 + 417 = 834) and both label prices (10001 + 10001 = 20002).
      final res4 = await controller.addFromScanEvent(
        nonDivisibleEvent,
        searchRepo: searchRepo,
        branchId: _branchId,
      );
      expect(res4.found, isTrue);
      expect(res4.addResult!.incrementedExisting, isTrue);
      expect(res4.addResult!.line.quantityMilli, 834);
      expect(res4.addResult!.line.scaleLabelPricePiastres, 20002);
      expect(res4.addResult!.line.scaleLabelCount, 2);
      expect(container.read(posCartProvider).lineCount, 2);
      expect(container.read(posCartProvider).totals.total, 20002 + 5550);

      // Manually editing quantity clears the scale-label lock so totals revert
      // to `qty * unitPrice` instead of keeping a stale sticker price.
      controller.setLineQuantity(res4.addResult!.line.lineKey, 1000);
      final edited = container
          .read(posCartProvider)
          .lines
          .firstWhere((l) => !l.isScalePriceLabel);
      expect(edited.scaleLabelPricePiastres, isNull);
      expect(edited.quantityMilli, 1000);
      expect(edited.lineGross, 24000);
      expect(container.read(posCartProvider).totals.total, 24000 + 5550);
    });

    test('editing unit merges duplicate unit lines and applies discounts & '
        'overrides', () async {
      final controller = container.read(posCartProvider.notifier);
      final pieceEvent = ScanEvent.fromRaw(
        rawValue: '6221112223334',
        format: ScanFormat.ean13,
        source: ScanSource.keyboardWedge,
        scannedAtMs: _nowMs,
      );
      final cartonEvent = ScanEvent.fromRaw(
        rawValue: '6221112223341',
        format: ScanFormat.ean13,
        source: ScanSource.keyboardWedge,
        scannedAtMs: _nowMs,
      );
      await controller.addFromScanEvent(
        pieceEvent,
        searchRepo: searchRepo,
        branchId: _branchId,
      );
      await controller.addFromScanEvent(
        cartonEvent,
        searchRepo: searchRepo,
        branchId: _branchId,
      );
      expect(container.read(posCartProvider).lineCount, 2);

      // Switch piece row to carton -> merges into existing carton row (qty 2).
      controller.updateLine(
        lineKey: buildPosCartLineKey(_prodMilk, null),
        productUnitId: _cartonUnitId,
        unitName: 'كرتونة 12',
        unitFactorMilli: 12000,
        quantityMilli: 1000,
        catalogUnitPrice: 50000,
        unitPrice: 48000,
        lineDiscount: 2000,
        approvedBy: '01J0000000MANAGER000000001',
        approvedByName: 'أحمد المدير',
      );

      var state = container.read(posCartProvider);
      expect(state.lineCount, 1);
      expect(state.lines.single.quantityMilli, 2000);
      // Merged row uses the edited unitPrice across the combined quantity.
      expect(state.lines.single.unitPrice, 48000);
      expect(state.lines.single.priceOverridden, isTrue);
      expect(state.lines.single.lineDiscount, 2000);
      expect(state.approvedBy, '01J0000000MANAGER000000001');

      // Apply invoice discount and check totals & SaleLineInput conversion.
      controller.setInvoiceDiscount(3000);
      state = container.read(posCartProvider);
      expect(state.totals.subTotal, 96000);
      expect(state.totals.discount, 5000);
      expect(state.totals.total, 91000);

      final saleInputs = state.toSaleLineInputs();
      expect(saleInputs, hasLength(1));
      expect(saleInputs.single.unitPriceOverride, 48000);
      expect(saleInputs.single.lineDiscount, 2000);

      // Removing the line clears discounts & approval cleanly.
      controller.removeLine(state.lines.single.lineKey);
      state = container.read(posCartProvider);
      expect(state.isEmpty, isTrue);
      expect(state.invoiceDiscount, 0);
      expect(state.approvedBy, isNull);
    });

    test(
      'PosLocalStore persists favorites & held carts locally without touching '
      'outbox',
      () async {
        final store = PosLocalStore(
          db,
          now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
        );

        expect(await store.toggleFavorite(_prodMilk), isTrue);
        expect(await store.toggleFavorite(_prodCheese), isTrue);
        expect(await store.readFavoriteProductIds(), [_prodCheese, _prodMilk]);

        // Hydrate pinned favorites in exact order via ProductSearchRepository.
        final favHits = await searchRepo.getProductsByIds(
          await store.readFavoriteProductIds(),
          branchId: _branchId,
        );
        expect(favHits.map((h) => h.productId).toList(), [
          _prodCheese,
          _prodMilk,
        ]);

        expect(await store.toggleFavorite(_prodCheese), isFalse);
        expect(await store.readFavoriteProductIds(), [_prodMilk]);

        // Hold cart and restore it.
        final controller = container.read(posCartProvider.notifier);
        await controller.addFromScanEvent(
          ScanEvent.fromRaw(
            rawValue: '6221112223334',
            format: ScanFormat.ean13,
            source: ScanSource.keyboardWedge,
            scannedAtMs: _nowMs,
          ),
          searchRepo: searchRepo,
          branchId: _branchId,
        );
        controller.setCustomer(
          const PosCartCustomer(
            id: '01J0000000CVST0MER00000001',
            name: 'عميل مميز',
            phone: '01012345678',
          ),
        );

        final held = controller.buildHeldCart(
          id: '01J0000000HELDCART00000001',
          branchId: _branchId,
          createdAtMs: _nowMs,
        );
        await store.saveHeldCart(held);
        controller.clearCart();
        expect(container.read(posCartProvider).isEmpty, isTrue);
        expect(container.read(posCartProvider).customer.id, kCashCustomerId);

        final stored = await store.readHeldCarts(branchId: _branchId);
        expect(stored, hasLength(1));
        expect(stored.single.customer.name, 'عميل مميز');
        expect(stored.single.totalPiastres, 4500);

        controller.restoreHeldCart(stored.single);
        expect(container.read(posCartProvider).lineCount, 1);
        expect(container.read(posCartProvider).customer.name, 'عميل مميز');

        await store.deleteHeldCart(held.id);
        expect(await store.readHeldCarts(branchId: _branchId), isEmpty);

        // Held carts & favorites MUST NEVER create sync_outbox rows.
        final outboxCount = await db.select(db.syncOutbox).get();
        expect(outboxCount, isEmpty);
      },
    );

    test('controller handles notes, customer reset, VAT toggle, qty clamping, '
        'and model equality', () async {
      final controller = container.read(posCartProvider.notifier)
        ..syncCompanySettings(pricesIncludeVat: false, defaultVatRateBp: 1400);
      expect(container.read(posCartProvider).pricesIncludeVat, isFalse);

      final event = ScanEvent.fromRaw(
        rawValue: '6221112223334',
        format: ScanFormat.ean13,
        source: ScanSource.keyboardWedge,
        scannedAtMs: _nowMs,
      );
      await controller.addFromScanEvent(
        event,
        searchRepo: searchRepo,
        branchId: _branchId,
      );

      // VAT-exclusive 45.00 + 14% VAT (6.30) = 51.30 EGP.
      expect(container.read(posCartProvider).totals.tax, 630);
      expect(container.read(posCartProvider).totals.total, 5130);

      controller.setNotes('  توصيل سريع  ');
      expect(container.read(posCartProvider).notes, 'توصيل سريع');
      controller.setNotes('   ');
      expect(container.read(posCartProvider).notes, isNull);

      const vip = PosCartCustomer(
        id: '01J0000000CVST0MER00000001',
        name: 'عميل مميز',
        phone: '01012345678',
      );
      const vipCopy = PosCartCustomer(
        id: '01J0000000CVST0MER00000001',
        name: 'عميل مميز',
        phone: '01012345678',
      );
      expect(vip, equals(vipCopy));
      expect(vip.hashCode, equals(vipCopy.hashCode));
      controller.setCustomer(vip);
      expect(container.read(posCartProvider).customer.isCashCustomer, isFalse);
      controller.resetCustomerToCash();
      expect(container.read(posCartProvider).customer.isCashCustomer, isTrue);

      // Line quantity clamping & <= 0 removal.
      final lineKey = buildPosCartLineKey(_prodMilk, null);
      controller
        ..updateLine(
          lineKey: lineKey,
          quantityMilli: 2000,
          unitPrice: 4500,
          lineDiscount: 6000,
        )
        ..setLineQuantity(lineKey, 1000);
      // Line discount clamps from 6000 down to lineGross 4500.
      expect(container.read(posCartProvider).lines.single.lineDiscount, 4500);
      final lineA = container.read(posCartProvider).lines.single;
      final lineB = PosCartLine.fromJson(lineA.toJson());
      expect(lineA, equals(lineB));
      expect(lineA.hashCode, equals(lineB.hashCode));

      controller.setLineQuantity(lineKey, 0);
      expect(container.read(posCartProvider).isEmpty, isTrue);
    });
  });
}
