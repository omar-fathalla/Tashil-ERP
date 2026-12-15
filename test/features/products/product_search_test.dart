import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/arabic_fts.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/database/stock_reader.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/pricing/price_resolver.dart';
import 'package:tashil_erp/features/products/data/product_search_repository.dart';
import 'package:tashil_erp/features/products/domain/product_search_models.dart';
import 'package:tashil_erp/features/products/presentation/product_search_screen.dart';

const _nowMs = 1700000000000;
const _branchA = '01J0000000BRANCH000000000A';
const _branchB = '01J0000000BRANCH000000000B';
const _catDairy = '01J0000000CAT0000000000001';
const _catGrocery = '01J0000000CAT0000000000002';
const _unitPiece = '01J0000000UNIT000000000001';
const _unitKg = '01J0000000UNIT000000000002';

Future<void> _seedSampleCatalog(AppDatabase db) async {
  final fts = ProductsFtsIndex(db);
  await db
      .into(db.categories)
      .insert(
        CategoriesCompanion.insert(
          id: _catDairy,
          name: 'ألبان',
          sortOrder: const Value(1),
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.categories)
      .insert(
        CategoriesCompanion.insert(
          id: _catGrocery,
          name: 'بقالة',
          sortOrder: const Value(2),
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

  // Product 1: Arabic name with hamza/taa marbuta/diacritics, packaging unit,
  // branch override, low stock.
  const p1 = '01J0000000PROD000000000001';
  await db
      .into(db.products)
      .insert(
        ProductsCompanion.insert(
          id: p1,
          name: 'أَلبان جُهَينَة 1 لتر',
          nameEn: const Value('Juhayna Milk 1L'),
          categoryId: const Value(_catDairy),
          baseUnitId: _unitPiece,
          sku: const Value('MLK-001'),
          sellingPrice: 3500,
          minStockMilli: const Value(5000),
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await fts.upsertProduct(
    productId: p1,
    name: 'أَلبان جُهَينَة 1 لتر',
    nameEn: 'Juhayna Milk 1L',
    sku: 'MLK-001',
  );
  const p1Carton = '01J0000000PUNIT00000000001';
  await db
      .into(db.productUnits)
      .insert(
        ProductUnitsCompanion.insert(
          id: p1Carton,
          productId: p1,
          name: 'كرتونة 12',
          factorMilli: 12000,
          sellingPrice: const Value(40000),
          isDefaultPurchase: const Value(true),
        ),
      );
  const p1Pack = '01J0000000PUNIT00000000002';
  await db
      .into(db.productUnits)
      .insert(
        ProductUnitsCompanion.insert(
          id: p1Pack,
          productId: p1,
          name: 'باكت 6',
          factorMilli: 6000,
        ),
      );
  await db
      .into(db.productBarcodes)
      .insert(
        ProductBarcodesCompanion.insert(
          barcode: '6221000000001',
          productId: p1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.productBarcodes)
      .insert(
        ProductBarcodesCompanion.insert(
          barcode: '6221000000012',
          productId: p1,
          productUnitId: const Value(p1Carton),
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.productBarcodes)
      .insert(
        ProductBarcodesCompanion.insert(
          barcode: '6221000000006',
          productId: p1,
          productUnitId: const Value(p1Pack),
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  // Tombstoned barcode must never match.
  await db
      .into(db.productBarcodes)
      .insert(
        ProductBarcodesCompanion.insert(
          barcode: '6221000999999',
          productId: p1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
          deletedAt: const Value(_nowMs + 1000),
        ),
      );
  // Branch A overrides base price (3800) & carton price (41500).
  await db
      .into(db.productBranchPrices)
      .insert(
        ProductBranchPricesCompanion.insert(
          id: '${_branchA}_${p1}_base',
          branchId: _branchA,
          productId: p1,
          sellingPrice: 3800,
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.productBranchPrices)
      .insert(
        ProductBranchPricesCompanion.insert(
          id: '${_branchA}_${p1}_$p1Carton',
          branchId: _branchA,
          productId: p1,
          productUnitId: const Value(p1Carton),
          sellingPrice: 41500,
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  // Stock snapshot = 6 pieces (appliedSeq = 10) + already-folded seq 9 (-1)
  // + unsynced seq 11 (-2) => available = 4 (<= minStock 5 => low stock).
  await db
      .into(db.stockSnapshot)
      .insert(
        StockSnapshotCompanion.insert(
          branchId: _branchA,
          productId: p1,
          quantityMilli: const Value(6000),
          appliedSeq: const Value(10),
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.localStockMovements)
      .insert(
        LocalStockMovementsCompanion.insert(
          id: '01J0000000MOV0000000000009',
          branchId: _branchA,
          productId: p1,
          quantityMilli: -1000,
          sourceType: 'SALE',
          sourceId: '01J0000000SALE000000000009',
          lineNo: 1,
          deviceSeq: 9,
          deviceTime: _nowMs,
        ),
      );
  await db
      .into(db.localStockMovements)
      .insert(
        LocalStockMovementsCompanion.insert(
          id: '01J0000000MOV0000000000011',
          branchId: _branchA,
          productId: p1,
          quantityMilli: -2000,
          sourceType: 'SALE',
          sourceId: '01J0000000SALE000000000011',
          lineNo: 1,
          deviceSeq: 11,
          deviceTime: _nowMs + 1000,
        ),
      );

  // Product 2: Grocery item with alef maqsura (ى) and weighed unit.
  const p2 = '01J0000000PROD000000000002';
  await db
      .into(db.products)
      .insert(
        ProductsCompanion.insert(
          id: p2,
          name: 'حلوى شرقى فاخرة',
          nameEn: const Value('Oriental Sweets'),
          categoryId: const Value(_catGrocery),
          baseUnitId: _unitKg,
          sku: const Value('GRC-002'),
          sellingPrice: 12000,
          minStockMilli: const Value(2000),
          isWeighed: const Value(true),
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await fts.upsertProduct(
    productId: p2,
    name: 'حلوى شرقى فاخرة',
    nameEn: 'Oriental Sweets',
    sku: 'GRC-002',
  );
  await db
      .into(db.stockSnapshot)
      .insert(
        StockSnapshotCompanion.insert(
          branchId: _branchA,
          productId: p2,
          quantityMilli: const Value(8500),
          appliedSeq: const Value(1),
          updatedAt: _nowMs,
        ),
      );

  // Product 3: Inactive product (must be excluded from search and barcode).
  const p3 = '01J0000000PROD000000000003';
  await db
      .into(db.products)
      .insert(
        ProductsCompanion.insert(
          id: p3,
          name: 'ألبان متوقفة',
          categoryId: const Value(_catDairy),
          baseUnitId: _unitPiece,
          sellingPrice: 1000,
          isActive: const Value(false),
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await fts.upsertProduct(productId: p3, name: 'ألبان متوقفة');
  await db
      .into(db.productBarcodes)
      .insert(
        ProductBarcodesCompanion.insert(
          barcode: '6221000000003',
          productId: p3,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );

  // Product 4: Tombstoned product (must be excluded from search).
  const p4 = '01J0000000PROD000000000004';
  await db
      .into(db.products)
      .insert(
        ProductsCompanion.insert(
          id: p4,
          name: 'ألبان محذوفة',
          categoryId: const Value(_catDairy),
          baseUnitId: _unitPiece,
          sellingPrice: 1000,
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
          deletedAt: const Value(_nowMs + 500),
        ),
      );
  await fts.upsertProduct(productId: p4, name: 'ألبان محذوفة');
}

void main() {
  group('product_search_models helpers', () {
    test('normalizeBarcodeInput converts Arabic-Indic digits and trims', () {
      expect(normalizeBarcodeInput('  ٦٢٢١٠٠٠٠٠٠٠٠١  '), '6221000000001');
      expect(normalizeBarcodeInput('۱۲۳۴۵۶۷۸۹۰'), '1234567890');
      expect(normalizeBarcodeInput('   '), '');
    });

    test('formatQuantityMilli formats integers, fractions, and negatives', () {
      expect(formatQuantityMilli(0), '0');
      expect(formatQuantityMilli(5000), '5');
      expect(formatQuantityMilli(1500), '1.5');
      expect(formatQuantityMilli(1250), '1.25');
      expect(formatQuantityMilli(1005), '1.005');
      expect(formatQuantityMilli(-500), '-0.5');
    });
  });

  group('ProductSearchRepository', () {
    late AppDatabase db;
    late ProductSearchRepository repo;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      await _seedSampleCatalog(db);
      repo = ProductSearchRepository(db);
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'Arabic FTS search ignores hamza, taa marbuta, alef maqsura, tashkeel, '
      'and Arabic-Indic digits',
      () async {
        // Hamza stripped (ألبان -> البان), taa marbuta (جهينة -> جهينه),
        // Arabic-Indic digit (١ -> 1), partial token prefix.
        final milkHits = await repo.searchProducts(
          'البان جهينه ١',
          branchId: _branchA,
        );
        expect(milkHits, hasLength(1));
        final milk = milkHits.single;
        expect(milk.productId, '01J0000000PROD000000000001');
        expect(milk.matchKind, ProductMatchKind.ftsName);
        expect(milk.resolvedPrice, 3800);
        expect(milk.priceSource, PriceResolutionSource.branchBase);
        // 6000 snapshot + (-2000 unsynced seq 11); seq 9 is ignored.
        expect(milk.availableStockMilli, 4000);
        expect(milk.isLowStock, isTrue);

        // Alef maqsura (حلوى شرقى -> حلوي شرقي) & taa marbuta.
        final sweetsHits = await repo.searchProducts(
          'حلوي شرقي فاخره',
          branchId: _branchA,
        );
        expect(sweetsHits, hasLength(1));
        expect(sweetsHits.single.productId, '01J0000000PROD000000000002');
        expect(sweetsHits.single.allowsFractionalQuantity, isTrue);
        expect(sweetsHits.single.isLowStock, isFalse);

        // English name and SKU lookup.
        final enHits = await repo.searchProducts('juhayna', branchId: _branchB);
        expect(enHits, hasLength(1));
        expect(enHits.single.resolvedPrice, 3500);
        expect(enHits.single.priceSource, PriceResolutionSource.companyBase);

        final skuHits = await repo.searchProducts('GRC-002');
        expect(skuHits, hasLength(1));
        expect(skuHits.single.productId, '01J0000000PROD000000000002');
      },
    );

    test('exact barcode lookup resolves base and unit prices', () async {
      // Base unit barcode in Branch A (branch base override = 3800).
      final baseHitA = await repo.lookupByBarcode(
        '٦٢٢١٠٠٠٠٠٠٠٠١',
        branchId: _branchA,
      );
      expect(baseHitA, isNotNull);
      expect(baseHitA!.matchKind, ProductMatchKind.exactBarcode);
      expect(baseHitA.matchedBarcode, '6221000000001');
      expect(baseHitA.matchedUnitId, isNull);
      expect(baseHitA.resolvedPrice, 3800);
      expect(baseHitA.priceSource, PriceResolutionSource.branchBase);
      expect(baseHitA.displayUnitName, 'قطعة');

      // Carton barcode in Branch A (branch unit override = 41500).
      final cartonHitA = await repo.lookupByBarcode(
        '6221000000012',
        branchId: _branchA,
      );
      expect(cartonHitA, isNotNull);
      expect(cartonHitA!.matchedUnitName, 'كرتونة 12');
      expect(cartonHitA.matchedFactorMilli, 12000);
      expect(cartonHitA.resolvedPrice, 41500);
      expect(cartonHitA.priceSource, PriceResolutionSource.branchUnit);
      expect(cartonHitA.displayUnitName, 'كرتونة 12');

      // Carton barcode in Branch B (falls back to product unit price = 40000).
      final cartonHitB = await repo.lookupByBarcode(
        '6221000000012',
        branchId: _branchB,
      );
      expect(cartonHitB, isNotNull);
      expect(cartonHitB!.resolvedPrice, 40000);
      expect(cartonHitB.priceSource, PriceResolutionSource.productUnit);

      // Pack of 6 barcode in Branch A (scales branch base: 3800 * 6 = 22800).
      final packHitA = await repo.lookupByBarcode(
        '6221000000006',
        branchId: _branchA,
      );
      expect(packHitA, isNotNull);
      expect(packHitA!.resolvedPrice, 22800);
      expect(packHitA.priceSource, PriceResolutionSource.branchBaseScaled);

      // Pack of 6 barcode in Branch B (scales company base: 3500 * 6 = 21000).
      final packHitB = await repo.lookupByBarcode(
        '6221000000006',
        branchId: _branchB,
      );
      expect(packHitB, isNotNull);
      expect(packHitB!.resolvedPrice, 21000);
      expect(packHitB.priceSource, PriceResolutionSource.companyBaseScaled);

      // When branchId is null, stock is NOT aggregated across branches
      // (availableStockMilli == null, isLowStock == false) and prices use
      // company defaults.
      final noBranchBarcode = await repo.lookupByBarcode('6221000000001');
      expect(noBranchBarcode, isNotNull);
      expect(noBranchBarcode!.resolvedPrice, 3500);
      expect(noBranchBarcode.priceSource, PriceResolutionSource.companyBase);
      expect(noBranchBarcode.availableStockMilli, isNull);
      expect(noBranchBarcode.isLowStock, isFalse);

      final noBranchBrowse = await repo.searchProducts('');
      expect(noBranchBrowse, hasLength(2));
      expect(
        noBranchBrowse.every((h) => h.availableStockMilli == null),
        isTrue,
      );

      final noBranchDetails = await repo.getProductDetails(
        '01J0000000PROD000000000001',
      );
      expect(noBranchDetails, isNotNull);
      expect(noBranchDetails!.branchBasePrice, isNull);
      expect(noBranchDetails.summary.availableStockMilli, isNull);
      expect(noBranchDetails.units[0].resolvedPrice, 21000);

      // Contract check: branch-scoped stock matches StockReader exactly and
      // stays isolated per branch (Branch B has 0 stock, never sees Branch A).
      final stockReader = StockReader(db);
      const p1 = '01J0000000PROD000000000001';
      expect(
        baseHitA.availableStockMilli,
        await stockReader.available(branchId: _branchA, productId: p1),
      );
      final branchBHit = await repo.lookupByBarcode(
        '6221000000001',
        branchId: _branchB,
      );
      expect(
        branchBHit!.availableStockMilli,
        await stockReader.available(branchId: _branchB, productId: p1),
      );
      expect(branchBHit.availableStockMilli, 0);

      // Orphaned packaging-unit barcode (unit removed on pull) safely falls
      // back to base-unit pricing instead of a phantom packaging unit.
      const orphanUnitId = '01J0000000PUNIT_ORPHAN0001';
      await db
          .into(db.productBarcodes)
          .insert(
            ProductBarcodesCompanion.insert(
              barcode: '6221000000099',
              productId: p1,
              productUnitId: const Value(orphanUnitId),
              createdAt: _nowMs,
              updatedAt: _nowMs,
            ),
          );
      await db
          .into(db.productBranchPrices)
          .insert(
            ProductBranchPricesCompanion.insert(
              id: '${_branchA}_${p1}_$orphanUnitId',
              branchId: _branchA,
              productId: p1,
              productUnitId: const Value(orphanUnitId),
              sellingPrice: 99999,
              revision: 1,
              createdAt: _nowMs,
              updatedAt: _nowMs,
            ),
          );
      final orphanHit = await repo.lookupByBarcode(
        '6221000000099',
        branchId: _branchA,
      );
      expect(orphanHit, isNotNull);
      expect(orphanHit!.matchedUnitId, isNull);
      expect(orphanHit.matchedUnitName, isNull);
      expect(orphanHit.displayUnitName, 'قطعة');
      expect(orphanHit.resolvedPrice, 3800);
      expect(orphanHit.priceSource, PriceResolutionSource.branchBase);

      // Tombstoned, inactive, and blank barcodes return null.
      expect(await repo.lookupByBarcode('6221000999999'), isNull);
      expect(await repo.lookupByBarcode('6221000000003'), isNull);
      expect(await repo.lookupByBarcode('   '), isNull);
    });

    test(
      'category filtering works for browse, FTS, and exact barcode',
      () async {
        final dairyAll = await repo.searchProducts('', categoryId: _catDairy);
        expect(dairyAll.map((h) => h.productId), [
          '01J0000000PROD000000000001',
        ]);

        // Barcode of dairy item filtered by grocery returns empty.
        final mismatch = await repo.searchProducts(
          '6221000000001',
          categoryId: _catGrocery,
        );
        expect(mismatch, isEmpty);

        // Exact barcode search with matching category puts exactBarcode first.
        final matched = await repo.searchProducts(
          '6221000000001',
          categoryId: _catDairy,
          branchId: _branchA,
        );
        expect(matched, hasLength(1));
        expect(matched.single.matchKind, ProductMatchKind.exactBarcode);
      },
    );

    test(
      'getProductDetails loads packaging units and active barcodes only',
      () async {
        final details = await repo.getProductDetails(
          '01J0000000PROD000000000001',
          branchId: _branchA,
        );
        expect(details, isNotNull);
        expect(details!.branchBasePrice, 3800);
        expect(details.units, hasLength(2));
        // Ordered by factorMilli ascending: 6000 (باكت 6), 12000 (كرتونة 12).
        expect(details.units[0].name, 'باكت 6');
        expect(details.units[0].resolvedPrice, 22800);
        expect(details.units[1].name, 'كرتونة 12');
        expect(details.units[1].resolvedPrice, 41500);
        // 3 active barcodes; tombstoned 6221000999999 excluded.
        expect(details.barcodes.map((b) => b.barcode), [
          '6221000000001',
          '6221000000006',
          '6221000000012',
        ]);
        expect(details.barcodes[0].productUnitName, isNull);
        expect(details.barcodes[1].productUnitName, 'باكت 6');
        expect(details.barcodes[2].productUnitName, 'كرتونة 12');

        // Missing or deleted product returns null.
        expect(
          await repo.getProductDetails('01J0000000MISSING000000000'),
          isNull,
        );
        expect(
          await repo.getProductDetails('01J0000000PROD000000000004'),
          isNull,
        );
      },
    );
  });

  group('Performance benchmarks (Step 07 AC #2 & TAS2-12 AC #3)', () {
    test(
      '20,000 products: exact barcode lookup < 50ms and Arabic FTS < 200ms',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final repo = ProductSearchRepository(db);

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

        const totalProducts = 20000;
        final prefixes = <String>[
          'ألبان',
          'عصير',
          'مكرونة',
          'زيت',
          'شاي',
          'سكر',
          'أرز',
          'جبنة',
          'منظف',
          'بسكويت',
        ];

        // Bulk-seed 20,000 products + 20,000 barcodes + 20,000 FTS rows in a
        // single SQLite transaction.
        await db.transaction(() async {
          for (var i = 0; i < totalProducts; i++) {
            final padded = i.toString().padLeft(6, '0');
            final id = '01J0000000BENCH00000$padded';
            final prefix = prefixes[i % prefixes.length];
            final name = i == 15432
                ? 'أَلبان المراعي الفريدة 15432'
                : '$prefix صنف رقم $i';
            final barcode = '6229000$padded';

            await db.customInsert(
              'INSERT INTO products (id, name, base_unit_id, selling_price, '
              'revision, created_at, updated_at) VALUES (?, ?, ?, ?, 1, ?, ?)',
              variables: [
                Variable<String>(id),
                Variable<String>(name),
                const Variable<String>(_unitPiece),
                Variable<int>(1000 + (i % 5000)),
                const Variable<int>(_nowMs),
                const Variable<int>(_nowMs),
              ],
            );
            await db.customInsert(
              'INSERT INTO product_barcodes '
              '(barcode, product_id, revision, created_at, updated_at) '
              'VALUES (?, ?, 1, ?, ?)',
              variables: [
                Variable<String>(barcode),
                Variable<String>(id),
                const Variable<int>(_nowMs),
                const Variable<int>(_nowMs),
              ],
            );
            await db.customInsert(
              'INSERT INTO products_fts (product_id, name, name_en, sku) '
              'VALUES (?, ?, ?, ?)',
              variables: [
                Variable<String>(id),
                Variable<String>(normalizeArabicForFts(name)),
                const Variable<String>(''),
                Variable<String>('sku-$padded'),
              ],
            );
          }
        });

        // Warm up SQLite query planner once before timing.
        final warmup = await repo.lookupByBarcode(
          '6229000000000',
          branchId: _branchA,
        );
        expect(warmup, isNotNull);

        // 1. Exact barcode lookup on 20,000 products: MUST be < 50ms each.
        final probeBarcodes = <String>[
          '6229000000001',
          '6229000010000',
          '6229000015432',
          '6229000019999',
          '6229999999999', // miss
        ];
        for (final code in probeBarcodes) {
          final sw = Stopwatch()..start();
          final hit = await repo.lookupByBarcode(code, branchId: _branchA);
          sw.stop();
          expect(
            sw.elapsedMilliseconds,
            lessThan(50),
            reason:
                'Barcode lookup for $code took ${sw.elapsedMilliseconds}ms '
                '(budget < 50ms on 20k products)',
          );
          if (code != '6229999999999') {
            expect(hit, isNotNull);
          } else {
            expect(hit, isNull);
          }
        }

        // 2. Arabic FTS search on 20,000 products: MUST be < 200ms.
        final ftsSw = Stopwatch()..start();
        final ftsHits = await repo.searchProducts(
          'البان المراعي الفريده',
          branchId: _branchA,
        );
        ftsSw.stop();
        expect(ftsHits, hasLength(1));
        expect(ftsHits.single.productId, '01J0000000BENCH00000015432');
        expect(
          ftsSw.elapsedMilliseconds,
          lessThan(200),
          reason:
              'Arabic FTS search took ${ftsSw.elapsedMilliseconds}ms '
              '(budget < 200ms on 5k+ products)',
        );
      },
    );
  });

  group('ProductSearchScreen widget tests (SUNMI V3 360dp RTL)', () {
    testWidgets(
      'searches offline by Arabic name, exact barcode, category chip, and '
      'opens read-only details sheet without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await _seedSampleCatalog(db);

        final identity = DeviceIdentity(
          companyId: '01J0000000C0MPANYA00000001',
          deviceId: '01J0000000DEV1CE0000000001',
          branchId: _branchA,
          invoicePrefix: 'D1',
          label: 'كاشير 1',
          activatedAtMs: _nowMs,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              initialDeviceIdentityProvider.overrideWithValue(identity),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const ProductSearchScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Browse shows the 2 active non-deleted products with count header.
        expect(find.text('الأصناف (2)'), findsOneWidget);
        expect(find.text('أَلبان جُهَينَة 1 لتر'), findsOneWidget);
        expect(find.text('حلوى شرقى فاخرة'), findsOneWidget);
        expect(find.text('ألبان متوقفة'), findsNothing);

        // Filter by grocery category chip.
        await tester.tap(
          find.byKey(const Key('category_filter_chip_$_catGrocery')),
        );
        await tester.pumpAndSettle();
        expect(find.text('الأصناف (1)'), findsOneWidget);
        expect(find.text('حلوى شرقى فاخرة'), findsOneWidget);
        expect(find.text('أَلبان جُهَينَة 1 لتر'), findsNothing);

        // Reset category filter to All.
        await tester.tap(find.byKey(const Key('category_filter_chip_all')));
        await tester.pumpAndSettle();
        expect(find.text('الأصناف (2)'), findsOneWidget);

        // Type normalized Arabic query without hamza/tashkeel.
        await tester.enterText(
          find.byKey(const Key('product_search_field')),
          'جهينه',
        );
        await tester.pumpAndSettle();
        expect(find.text('نتائج البحث (1)'), findsOneWidget);
        expect(find.text('أَلبان جُهَينَة 1 لتر'), findsOneWidget);
        expect(find.textContaining('مخزون منخفض'), findsOneWidget);

        // Search exact packaging-unit barcode -> shows carton price (415.00).
        await tester.enterText(
          find.byKey(const Key('product_search_field')),
          '6221000000012',
        );
        await tester.pumpAndSettle();
        expect(find.text('/ كرتونة 12'), findsOneWidget);
        expect(find.textContaining('415.00'), findsOneWidget);

        // Tap product card -> opens read-only details bottom sheet.
        await tester.tap(
          find.byKey(
            const Key('product_search_hit_01J0000000PROD000000000001'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('product_details_sheet')), findsOneWidget);
        expect(find.text('وحدات العبوة'), findsOneWidget);
        expect(find.text('أكواد الباركود'), findsOneWidget);
        expect(find.text('باكت 6'), findsNWidgets(2));
        expect(find.text('كرتونة 12'), findsNWidgets(2));

        // Close details sheet and verify empty search state.
        Navigator.of(
          tester.element(find.byKey(const Key('product_details_sheet'))),
        ).pop();
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('product_search_field')),
          'غيرموجوداطلاقا',
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('product_search_empty_state')),
          findsOneWidget,
        );
        expect(find.text('لا توجد نتائج مطابقة للبحث'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Clean Drift stream teardown.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets('invokes onProductSelected callback when provided', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await _seedSampleCatalog(db);

      ProductSearchHit? picked;
      await tester.pumpWidget(
        ProviderScope(
          key: const Key('product_search_callback_scope'),
          overrides: [appDatabaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            locale: TashilLocale.arabic,
            supportedLocales: TashilLocale.supported,
            localizationsDelegates: TashilLocale.delegates,
            theme: TashilTheme.light(),
            home: ProductSearchScreen(onProductSelected: (hit) => picked = hit),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const Key('product_search_hit_01J0000000PROD000000000002')),
      );
      await tester.pumpAndSettle();

      expect(picked, isNotNull);
      expect(picked!.productId, '01J0000000PROD000000000002');
      expect(find.byKey(const Key('product_details_sheet')), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    });

    testWidgets('shows empty catalog state when database has no products', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      await tester.pumpWidget(
        ProviderScope(
          key: const Key('product_search_empty_db_scope'),
          overrides: [appDatabaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            locale: TashilLocale.arabic,
            supportedLocales: TashilLocale.supported,
            localizationsDelegates: TashilLocale.delegates,
            theme: TashilTheme.light(),
            home: const ProductSearchScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('product_search_empty_state')),
        findsOneWidget,
      );
      expect(find.text('لا توجد أصناف مسجلة بعد'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    });
  });
}
