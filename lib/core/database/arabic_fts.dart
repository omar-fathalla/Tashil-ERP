import 'package:drift/drift.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/sync_state_keys.dart';

/// Current `products_fts` normalization schema version (`TAS2-12`).
///
/// Bump whenever [normalizeArabicForFts] rules change so existing installs
/// re-index once via [ProductsFtsIndex.ensureUpToDate].
const String productsFtsNormalizationVersion = 'v2';

/// Current `customers_fts` / `suppliers_fts` normalization schema version
/// (`TAS2-113`).
const String partiesFtsNormalizationVersion = 'v1';

/// Arabic diacritics (tashkeel), Quranic annotations, dagger alef, and
/// tatweel/kashida stripped during FTS normalization (`Step 04`).
final RegExp _arabicDiacriticsAndTatweel = RegExp(
  r'[\u0610-\u061A\u0640\u064B-\u065F\u0670\u06D6-\u06ED]',
);

/// Alef variants (`أ`, `إ`, `آ`, `ٱ`) normalized to bare alef (`ا`).
final RegExp _arabicAlefVariants = RegExp('[أإآٱ]');

final RegExp _whitespaceRun = RegExp(r'\s+');

/// Strips FTS5 operators / punctuation from query tokens so arbitrary user
/// input can never trigger SQLite FTS5 syntax errors.
final RegExp _ftsQueryUnsafeChars = RegExp(r'[^\p{L}\p{N}_]+', unicode: true);

/// Normalizes Arabic & Latin text for `products_fts` indexing and querying
/// (`docs/plan/steps/04-device-database.md`, `TAS2-12`):
/// - Strips Arabic tashkeel / harakat and tatweel (`ـ`).
/// - Normalizes all hamza forms: `أ` / `إ` / `آ` / `ٱ` → `ا`, `ئ` → `ي`,
///   `ؤ` → `و`, and strips standalone `ء`.
/// - Normalizes `ة` → `ه`.
/// - Normalizes `ى` → `ي`.
/// - Converts Arabic-Indic (`٠-٩`) and Extended Arabic-Indic (`۰-۹`) digits to
///   Western ASCII digits (`0-9`).
/// - Lowercases Latin text and collapses whitespace.
String normalizeArabicForFts(String input) {
  if (input.isEmpty) return '';

  final buffer = StringBuffer();
  final stripped = input
      .replaceAll(_arabicDiacriticsAndTatweel, '')
      .replaceAll(_arabicAlefVariants, 'ا')
      .replaceAll('ئ', 'ي')
      .replaceAll('ؤ', 'و')
      .replaceAll('ء', '')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي');

  for (var i = 0; i < stripped.length; i++) {
    final code = stripped.codeUnitAt(i);
    if (code >= 0x0660 && code <= 0x0669) {
      // Arabic-Indic digits ٠..٩ -> 0..9.
      buffer.writeCharCode(0x30 + (code - 0x0660));
    } else if (code >= 0x06F0 && code <= 0x06F9) {
      // Extended Arabic-Indic digits ۰..۹ -> 0..9.
      buffer.writeCharCode(0x30 + (code - 0x06F0));
    } else {
      buffer.writeCharCode(code);
    }
  }

  return buffer.toString().toLowerCase().replaceAll(_whitespaceRun, ' ').trim();
}

/// Builds a safe FTS5 prefix-match query string from raw user input.
///
/// Returns `''` when no searchable token remains after normalization.
String buildFtsMatchQuery(String rawQuery) {
  final normalized = normalizeArabicForFts(rawQuery);
  if (normalized.isEmpty) return '';

  final tokens = normalized
      .replaceAll(_ftsQueryUnsafeChars, ' ')
      .trim()
      .split(_whitespaceRun)
      .where((t) => t.isNotEmpty)
      .toList();

  if (tokens.isEmpty) return '';
  return tokens.map((t) => '"$t"*').join(' ');
}

/// Manages the local FTS5 virtual table `products_fts` (`core-schema §6.1`).
class ProductsFtsIndex {
  const new(this._db);

  final AppDatabase _db;

  /// Indexes or replaces one product entry in `products_fts` using normalized
  /// Arabic/Latin text.
  Future<void> upsertProduct({
    required String productId,
    required String name,
    String? nameEn,
    String? sku,
  }) async {
    await _db.transaction(() async {
      await _db.customStatement(
        'DELETE FROM products_fts WHERE product_id = ?',
        [productId],
      );
      await _db.customInsert(
        'INSERT INTO products_fts (product_id, name, name_en, sku) '
        'VALUES (?, ?, ?, ?)',
        variables: [
          Variable<String>(productId),
          Variable<String>(normalizeArabicForFts(name)),
          Variable<String>(normalizeArabicForFts(nameEn ?? '')),
          Variable<String>(normalizeArabicForFts(sku ?? '')),
        ],
      );
    });
  }

  /// Removes a product from `products_fts` (e.g. on tombstone or deactivation).
  Future<void> removeProduct(String productId) async {
    await _db.customStatement('DELETE FROM products_fts WHERE product_id = ?', [
      productId,
    ]);
  }

  /// Rebuilds `products_fts` wholesale from all non-deleted `products` rows.
  Future<int> rebuildFromProducts() {
    return _db.transaction(() async {
      await _db.customStatement('DELETE FROM products_fts');
      final rows = await (_db.select(
        _db.products,
      )..where((t) => t.deletedAt.isNull())).get();
      for (final p in rows) {
        await _db.customInsert(
          'INSERT INTO products_fts (product_id, name, name_en, sku) '
          'VALUES (?, ?, ?, ?)',
          variables: [
            Variable<String>(p.id),
            Variable<String>(normalizeArabicForFts(p.name)),
            Variable<String>(normalizeArabicForFts(p.nameEn ?? '')),
            Variable<String>(normalizeArabicForFts(p.sku ?? '')),
          ],
        );
      }
      return rows.length;
    });
  }

  /// Ensures `products_fts` matches [productsFtsNormalizationVersion].
  ///
  /// When an existing install upgrades from an older normalization version,
  /// this rebuilds `products_fts` from `products` once and records
  /// [SyncStateKeys.productsFtsVersion] in `sync_state` atomically.
  /// Returns `true` if a rebuild ran, or `false` if already up to date.
  Future<bool> ensureUpToDate({DateTime Function()? now}) async {
    final current =
        await (_db.select(_db.syncState)
              ..where((t) => t.key.equals(SyncStateKeys.productsFtsVersion)))
            .getSingleOrNull();
    if (current?.value == productsFtsNormalizationVersion) {
      return false;
    }

    final clock = now ?? DateTime.now;
    await _db.transaction(() async {
      await rebuildFromProducts();
      await _db
          .into(_db.syncState)
          .insertOnConflictUpdate(
            SyncStateCompanion.insert(
              key: SyncStateKeys.productsFtsVersion,
              value: productsFtsNormalizationVersion,
              updatedAt: clock().toUtc().millisecondsSinceEpoch,
            ),
          );
    });
    return true;
  }

  /// Searches `products_fts` with Arabic/Latin normalization and prefix
  /// matching, ordered by FTS5 BM25 relevance.
  Future<List<String>> searchProductIds(
    String rawQuery, {
    int limit = 50,
  }) async {
    final matchExpr = buildFtsMatchQuery(rawQuery);
    if (matchExpr.isEmpty) return const <String>[];

    final rows = await _db
        .customSelect(
          'SELECT product_id FROM products_fts '
          'WHERE products_fts MATCH ? '
          'ORDER BY bm25(products_fts) '
          'LIMIT ?',
          variables: [Variable<String>(matchExpr), Variable<int>(limit)],
          readsFrom: {_db.productsFts},
        )
        .get();

    return List<String>.unmodifiable(
      rows.map((r) => r.read<String>('product_id')),
    );
  }
}

/// Manages local FTS5 virtual tables (`customers_fts`, `suppliers_fts`) and
/// normalized `name_norm` columns on `customers` / `suppliers` (`TAS2-113`).
class PartiesFtsIndex {
  const new(this._db);

  final AppDatabase _db;

  /// Normalizes a party phone string to digits-only Egyptian form for FTS5
  /// indexing without depending on UI/feature packages.
  static String normalizePhoneForIndex(String raw) {
    final ascii = normalizeArabicForFts(raw);
    if (ascii.isEmpty) return '';
    final stripped = ascii.replaceAll(RegExp(r'[\s\-().+]'), '');
    if (stripped.isEmpty) return '';
    if (!RegExp(r'^\d+$').hasMatch(stripped)) return stripped;
    if (stripped.startsWith('00201') && stripped.length == 14) {
      return '0${stripped.substring(4)}';
    }
    if (stripped.startsWith('002001') && stripped.length == 15) {
      return stripped.substring(4);
    }
    if (stripped.startsWith('201') && stripped.length == 12) {
      return '0${stripped.substring(2)}';
    }
    if (stripped.startsWith('2001') && stripped.length == 13) {
      return stripped.substring(2);
    }
    if (RegExp(r'^1[0125]\d{8}$').hasMatch(stripped)) {
      return '0$stripped';
    }
    if (stripped.startsWith('0020') &&
        stripped.length >= 12 &&
        stripped.length <= 13) {
      return '0${stripped.substring(4)}';
    }
    if (stripped.startsWith('20') &&
        !stripped.startsWith('201') &&
        stripped.length >= 10 &&
        stripped.length <= 11) {
      return '0${stripped.substring(2)}';
    }
    return stripped;
  }

  /// Indexes or replaces one customer entry in `customers_fts`.
  Future<void> upsertCustomer({
    required String customerId,
    required String name,
    required String phone,
  }) async {
    await _db.transaction(() async {
      await _db.customStatement(
        'DELETE FROM customers_fts WHERE customer_id = ?',
        [customerId],
      );
      await _db.customInsert(
        'INSERT INTO customers_fts (customer_id, name_norm, phone) '
        'VALUES (?, ?, ?)',
        variables: [
          Variable<String>(customerId),
          Variable<String>(normalizeArabicForFts(name)),
          Variable<String>(normalizePhoneForIndex(phone)),
        ],
      );
    });
  }

  /// Removes a customer from `customers_fts` (e.g. on tombstone).
  Future<void> removeCustomer(String customerId) async {
    await _db.customStatement(
      'DELETE FROM customers_fts WHERE customer_id = ?',
      [customerId],
    );
  }

  /// Indexes or replaces one supplier entry in `suppliers_fts`.
  Future<void> upsertSupplier({
    required String supplierId,
    required String name,
    required String phone,
  }) async {
    await _db.transaction(() async {
      await _db.customStatement(
        'DELETE FROM suppliers_fts WHERE supplier_id = ?',
        [supplierId],
      );
      await _db.customInsert(
        'INSERT INTO suppliers_fts (supplier_id, name_norm, phone) '
        'VALUES (?, ?, ?)',
        variables: [
          Variable<String>(supplierId),
          Variable<String>(normalizeArabicForFts(name)),
          Variable<String>(normalizePhoneForIndex(phone)),
        ],
      );
    });
  }

  /// Removes a supplier from `suppliers_fts` (e.g. on tombstone).
  Future<void> removeSupplier(String supplierId) async {
    await _db.customStatement(
      'DELETE FROM suppliers_fts WHERE supplier_id = ?',
      [supplierId],
    );
  }

  /// Backfills `customers.name_norm` and rebuilds `customers_fts` from all
  /// non-deleted `customers` rows.
  Future<int> rebuildCustomers() {
    return _db.transaction(() async {
      await _db.customStatement('DELETE FROM customers_fts');
      final rows = await _db
          .customSelect(
            'SELECT id, name, phone, name_norm '
            'FROM customers WHERE deleted_at IS NULL',
          )
          .get();
      for (final row in rows) {
        final id = row.read<String>('id');
        final name = row.read<String>('name');
        final phone = row.read<String>('phone');
        final normName = normalizeArabicForFts(name);
        if (row.read<String>('name_norm') != normName) {
          await _db.customUpdate(
            'UPDATE customers SET name_norm = ? WHERE id = ?',
            variables: [Variable<String>(normName), Variable<String>(id)],
            updates: {_db.customers},
          );
        }
        await _db.customInsert(
          'INSERT INTO customers_fts (customer_id, name_norm, phone) '
          'VALUES (?, ?, ?)',
          variables: [
            Variable<String>(id),
            Variable<String>(normName),
            Variable<String>(normalizePhoneForIndex(phone)),
          ],
        );
      }
      return rows.length;
    });
  }

  /// Backfills `suppliers.name_norm` and rebuilds `suppliers_fts` from all
  /// non-deleted `suppliers` rows.
  Future<int> rebuildSuppliers() {
    return _db.transaction(() async {
      await _db.customStatement('DELETE FROM suppliers_fts');
      final rows = await _db
          .customSelect(
            'SELECT id, name, phone, name_norm '
            'FROM suppliers WHERE deleted_at IS NULL',
          )
          .get();
      for (final row in rows) {
        final id = row.read<String>('id');
        final name = row.read<String>('name');
        final phone = row.read<String>('phone');
        final normName = normalizeArabicForFts(name);
        if (row.read<String>('name_norm') != normName) {
          await _db.customUpdate(
            'UPDATE suppliers SET name_norm = ? WHERE id = ?',
            variables: [Variable<String>(normName), Variable<String>(id)],
            updates: {_db.suppliers},
          );
        }
        await _db.customInsert(
          'INSERT INTO suppliers_fts (supplier_id, name_norm, phone) '
          'VALUES (?, ?, ?)',
          variables: [
            Variable<String>(id),
            Variable<String>(normName),
            Variable<String>(normalizePhoneForIndex(phone)),
          ],
        );
      }
      return rows.length;
    });
  }

  /// Backfills `name_norm` and rebuilds both `customers_fts` and
  /// `suppliers_fts` atomically.
  Future<int> rebuildAll() {
    return _db.transaction(() async {
      final c = await rebuildCustomers();
      final s = await rebuildSuppliers();
      return c + s;
    });
  }

  /// Ensures `customers_fts` and `suppliers_fts` match
  /// [partiesFtsNormalizationVersion], rebuilding once on upgrade.
  Future<bool> ensureUpToDate({DateTime Function()? now}) async {
    final current =
        await (_db.select(_db.syncState)
              ..where((t) => t.key.equals(SyncStateKeys.partiesFtsVersion)))
            .getSingleOrNull();
    if (current?.value == partiesFtsNormalizationVersion) {
      return false;
    }

    final clock = now ?? DateTime.now;
    await _db.transaction(() async {
      await rebuildAll();
      await _db
          .into(_db.syncState)
          .insertOnConflictUpdate(
            SyncStateCompanion.insert(
              key: SyncStateKeys.partiesFtsVersion,
              value: partiesFtsNormalizationVersion,
              updatedAt: clock().toUtc().millisecondsSinceEpoch,
            ),
          );
    });
    return true;
  }

  /// Lazily backfills any `customers` rows whose `name_norm` is still blank
  /// (e.g. direct raw inserts in tests or fixtures).
  ///
  /// Uses `idx_customers_name_norm` so it returns in <0.1ms when all rows are
  /// already indexed.
  Future<int> syncMissingCustomerIndexRows() async {
    var totalUpdated = 0;
    while (true) {
      final missing = await _db
          .customSelect(
            'SELECT id, name, phone FROM customers '
            "WHERE deleted_at IS NULL AND name_norm = '' AND trim(name) != '' "
            'LIMIT 500',
          )
          .get();
      if (missing.isEmpty) break;

      var updatedInBatch = 0;
      await _db.transaction(() async {
        for (final row in missing) {
          final id = row.read<String>('id');
          final name = row.read<String>('name');
          final phone = row.read<String>('phone');
          final normName = normalizeArabicForFts(name);
          if (normName.isEmpty) continue;
          updatedInBatch++;
          await _db.customUpdate(
            'UPDATE customers SET name_norm = ? WHERE id = ?',
            variables: [Variable<String>(normName), Variable<String>(id)],
          );
          await _db.customStatement(
            'DELETE FROM customers_fts WHERE customer_id = ?',
            [id],
          );
          await _db.customInsert(
            'INSERT INTO customers_fts (customer_id, name_norm, phone) '
            'VALUES (?, ?, ?)',
            variables: [
              Variable<String>(id),
              Variable<String>(normName),
              Variable<String>(normalizePhoneForIndex(phone)),
            ],
          );
        }
      });
      totalUpdated += updatedInBatch;
      if (updatedInBatch == 0) break;
    }
    return totalUpdated;
  }

  /// Lazily backfills any `suppliers` rows whose `name_norm` is still blank.
  ///
  /// Uses `idx_suppliers_name_norm` so it returns in <0.1ms when all rows are
  /// already indexed.
  Future<int> syncMissingSupplierIndexRows() async {
    var totalUpdated = 0;
    while (true) {
      final missing = await _db
          .customSelect(
            'SELECT id, name, phone FROM suppliers '
            "WHERE deleted_at IS NULL AND name_norm = '' AND trim(name) != '' "
            'LIMIT 500',
          )
          .get();
      if (missing.isEmpty) break;

      var updatedInBatch = 0;
      await _db.transaction(() async {
        for (final row in missing) {
          final id = row.read<String>('id');
          final name = row.read<String>('name');
          final phone = row.read<String>('phone');
          final normName = normalizeArabicForFts(name);
          if (normName.isEmpty) continue;
          updatedInBatch++;
          await _db.customUpdate(
            'UPDATE suppliers SET name_norm = ? WHERE id = ?',
            variables: [Variable<String>(normName), Variable<String>(id)],
          );
          await _db.customStatement(
            'DELETE FROM suppliers_fts WHERE supplier_id = ?',
            [id],
          );
          await _db.customInsert(
            'INSERT INTO suppliers_fts (supplier_id, name_norm, phone) '
            'VALUES (?, ?, ?)',
            variables: [
              Variable<String>(id),
              Variable<String>(normName),
              Variable<String>(normalizePhoneForIndex(phone)),
            ],
          );
        }
      });
      totalUpdated += updatedInBatch;
      if (updatedInBatch == 0) break;
    }
    return totalUpdated;
  }
}
