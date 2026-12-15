import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/arabic_fts.dart';
import 'package:tashil_erp/core/database/sync_state_keys.dart';

void main() {
  group('Arabic normalization & products_fts (FTS5, TAS2-108)', () {
    test('normalizeArabicForFts strips tashkeel/tatweel, normalizes alef, '
        'ta-marbuta, alef-maqsura, and converts Arabic-Indic digits', () {
      expect(normalizeArabicForFts('أَحْمَدُ'), 'احمد');
      expect(normalizeArabicForFts('إبراهيم'), 'ابراهيم');
      expect(normalizeArabicForFts('آيفون'), 'ايفون');
      expect(normalizeArabicForFts('مائدة'), 'مايده');
      expect(normalizeArabicForFts('لؤلؤ'), 'لولو');
      expect(normalizeArabicForFts('ماء نقي'), 'ما نقي');
      expect(normalizeArabicForFts('شيء'), 'شي');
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

    test('ignores all hamza forms (ئ/ؤ/ء) in both index and query directions '
        'and auto-reindexes existing installs once on reopen', () async {
      final tempDir = Directory.systemTemp.createTempSync('tashil_fts_v2_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final dbFile = File('${tempDir.path}/fts_upgrade.sqlite');
      const now = 1700000000000;

      // 1. Seed a DB with both-direction hamza products, then simulate a
      //    legacy v1 FTS index (where ئ/ؤ/ء were left unnormalized).
      final db1 = AppDatabase(NativeDatabase(dbFile));
      const pWithHamza1 = '01J0000000HAMZA00000000001';
      const pWithHamza2 = '01J0000000HAMZA00000000002';
      const pWithHamza3 = '01J0000000HAMZA00000000003';
      const pPlain1 = '01J0000000HAMZA00000000004';
      const pPlain2 = '01J0000000HAMZA00000000005';
      const pPlain3 = '01J0000000HAMZA00000000006';

      for (final entry in <(String, String)>[
        (pWithHamza1, 'مائدة طعام'),
        (pWithHamza2, 'أرز لؤلؤ'),
        (pWithHamza3, 'ماء معدني'),
        (pPlain1, 'فايض مخزن'),
        (pPlain2, 'مومنين بلح'),
        (pPlain3, 'دوا شراب'),
      ]) {
        await db1
            .into(db1.products)
            .insert(
              ProductsCompanion.insert(
                id: entry.$1,
                name: entry.$2,
                baseUnitId: '01J000000000000000000000U1',
                sellingPrice: 1000,
                revision: 1,
                createdAt: now,
                updatedAt: now,
              ),
            );
      }

      // Write stale legacy v1 FTS rows (keeping ئ/ؤ/ء) and no version stamp.
      await db1.customStatement('DELETE FROM products_fts');
      await db1.customInsert(
        'INSERT INTO products_fts (product_id, name, name_en, sku) '
        'VALUES (?, ?, ?, ?)',
        variables: const [
          Variable<String>(pWithHamza1),
          Variable<String>('مائده طعام'),
          Variable<String>(''),
          Variable<String>(''),
        ],
      );
      await db1.customInsert(
        'INSERT INTO products_fts (product_id, name, name_en, sku) '
        'VALUES (?, ?, ?, ?)',
        variables: const [
          Variable<String>(pWithHamza2),
          Variable<String>('ارز لؤلؤ'),
          Variable<String>(''),
          Variable<String>(''),
        ],
      );
      await db1.close();

      // 2. Reopen existing DB -> beforeOpen runs ensureUpToDate() once.
      final db2 = AppDatabase(NativeDatabase(dbFile));
      addTearDown(db2.close);
      final fts2 = ProductsFtsIndex(db2);

      // Indexed WITH hamza -> queried WITHOUT hamza.
      expect(await fts2.searchProductIds('مايده'), equals([pWithHamza1]));
      expect(await fts2.searchProductIds('لولو'), equals([pWithHamza2]));
      expect(await fts2.searchProductIds('ما معدني'), equals([pWithHamza3]));

      // Indexed WITHOUT hamza -> queried WITH hamza.
      expect(await fts2.searchProductIds('فائض'), equals([pPlain1]));
      expect(await fts2.searchProductIds('مؤمنين'), equals([pPlain2]));
      expect(await fts2.searchProductIds('دواء'), equals([pPlain3]));

      // Version stamp was written to sync_state and subsequent calls no-op.
      final stamp =
          await (db2.select(db2.syncState)
                ..where((t) => t.key.equals(SyncStateKeys.productsFtsVersion)))
              .getSingleOrNull();
      expect(stamp?.value, productsFtsNormalizationVersion);
      expect(await fts2.ensureUpToDate(), isFalse);
    });
  });
}
