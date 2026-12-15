import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/arabic_fts.dart';

void main() {
  group('Arabic normalization & products_fts (FTS5, TAS2-108)', () {
    test('normalizeArabicForFts strips tashkeel/tatweel, normalizes alef, '
        'ta-marbuta, alef-maqsura, and converts Arabic-Indic digits', () {
      expect(normalizeArabicForFts('أَحْمَدُ'), 'احمد');
      expect(normalizeArabicForFts('إبراهيم'), 'ابراهيم');
      expect(normalizeArabicForFts('آيفون'), 'ايفون');
      expect(normalizeArabicForFts('مَكَرُونَة'), 'مكرونه');
      expect(normalizeArabicForFts('مُوسَى'), 'موسي');
      expect(normalizeArabicForFts('شــــاي العروسة'), 'شاي العروسه');
      expect(normalizeArabicForFts('سكر ١.٥ كيلو'), 'سكر 1.5 كيلو');
      expect(normalizeArabicForFts('عبوة ۲۵۰ مل'), 'عبوه 250 مل');
      expect(normalizeArabicForFts('  REGINA  Pasta  '), 'regina pasta');
      expect(normalizeArabicForFts(''), '');
    });

    test('buildFtsMatchQuery sanitizes FTS5 operators safely', () {
      expect(buildFtsMatchQuery('   '), '');
      expect(buildFtsMatchQuery('*** "" ---'), '');
      expect(buildFtsMatchQuery('أحمد  مكرونة'), '"احمد"* "مكرونه"*');
      expect(
        buildFtsMatchQuery('foo:bar "OR" NOT (test)*'),
        '"foo"* "bar"* "or"* "not"* "test"*',
      );
    });

    test('finds "أحمد" via "احمد" and "مكرونة" via "مكرونه", plus SKU, '
        'English name, update, remove, and rebuildFromProducts', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final fts = ProductsFtsIndex(db);

      const p1 = '01J0000000PR0DCT0000000001';
      const p2 = '01J0000000PR0DCT0000000002';
      const p3 = '01J0000000PR0DCT0000000003';
      const pDeleted = '01J0000000PR0DCT0000000004';

      await fts.upsertProduct(
        productId: p1,
        name: 'شَايُ أَحْمَدُ الإِنجليزي ٢٥٠ جم',
        nameEn: 'Ahmad Tea 250g',
        sku: 'AHM-250',
      );
      await fts.upsertProduct(
        productId: p2,
        name: 'مَكَرُونَة ريجينا ٤٠٠ جم',
        nameEn: 'Regina Pasta 400g',
        sku: 'REG-400',
      );
      await fts.upsertProduct(
        productId: p3,
        name: 'آيفون شاحن أصلي موسى',
        nameEn: 'Original Charger',
        sku: 'CHG-001',
      );

      // Required acceptance checks:
      expect(await fts.searchProductIds('احمد'), equals([p1]));
      expect(await fts.searchProductIds('مكرونه'), equals([p2]));

      // Additional Arabic/digit/Latin/SKU checks:
      expect(await fts.searchProductIds('ايفون'), equals([p3]));
      expect(await fts.searchProductIds('موسي'), equals([p3]));
      expect(await fts.searchProductIds('شاي 250'), equals([p1]));
      expect(await fts.searchProductIds('regina'), equals([p2]));
      expect(await fts.searchProductIds('AHM'), equals([p1]));
      expect(await fts.searchProductIds('   '), isEmpty);

      // FTS5 operator characters never throw SQLite syntax errors.
      expect(await fts.searchProductIds('"مكرونة"* OR NOT foo:bar'), isEmpty);

      // Updating a product replaces its FTS row without duplicates.
      await fts.upsertProduct(
        productId: p2,
        name: 'مكرونة الملكة 400 جم',
        nameEn: 'El Maleka Pasta',
        sku: 'MLK-400',
      );
      expect(await fts.searchProductIds('ريجينا'), isEmpty);
      expect(await fts.searchProductIds('الملكه'), equals([p2]));
      expect(await fts.searchProductIds('مكرونه الملكه'), equals([p2]));

      // Removing a product clears it from FTS.
      await fts.removeProduct(p3);
      expect(await fts.searchProductIds('ايفون'), isEmpty);

      // rebuildFromProducts indexes all non-deleted rows in `products` table.
      const now = 1700000000000;
      await db
          .into(db.products)
          .insert(
            ProductsCompanion.insert(
              id: p1,
              name: 'أحمد شاي أسود',
              baseUnitId: '01J000000000000000000000U1',
              sellingPrice: 5000,
              revision: 1,
              createdAt: now,
              updatedAt: now,
            ),
          );
      await db
          .into(db.products)
          .insert(
            ProductsCompanion.insert(
              id: pDeleted,
              name: 'مكرونة محذوفة',
              baseUnitId: '01J000000000000000000000U1',
              sellingPrice: 2000,
              revision: 1,
              createdAt: now,
              updatedAt: now,
              deletedAt: const Value(now),
            ),
          );

      final rebuiltCount = await fts.rebuildFromProducts();
      expect(rebuiltCount, 1);
      expect(await fts.searchProductIds('احمد'), equals([p1]));
      expect(await fts.searchProductIds('محذوفه'), isEmpty);
    });
  });
}
