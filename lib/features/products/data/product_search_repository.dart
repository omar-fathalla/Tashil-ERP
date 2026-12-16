import 'package:drift/drift.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/arabic_fts.dart';
import 'package:tashil_erp/core/database/stock_reader.dart';
import 'package:tashil_erp/core/pricing/price_resolver.dart';
import 'package:tashil_erp/features/products/domain/product_search_models.dart';

/// Fast offline-first product search and exact barcode lookup repository
/// (`TAS2-12`, `docs/plan/steps/07-products.md`, `core-schema §3.3–§3.6`).
///
/// Performance guarantees:
/// - Exact barcode lookup uses `product_barcodes` PRIMARY KEY (`O(log N)` —
///   < 50ms even on 20,000 products).
/// - Arabic/English/SKU name search uses SQLite FTS5 `products_fts` normalized
///   via [normalizeArabicForFts] (ignores all hamza forms, taa marbuta, alef
///   maqsura, tashkeel, tatweel, and Arabic-Indic digits) followed by a single
///   batched SQL hydration preserving BM25 relevance order
///   (< 200ms on 5,000+ products).
/// - Branch-scoped stock reads delegate directly to [StockReader]
///   (`core-schema §5.4`); when `branchId` is null/empty, `availableStockMilli`
///   is `null` (never sums stock across branches).
class ProductSearchRepository {
  new(this._db, {StockReader? stockReader})
    : _stockReader = stockReader ?? StockReader(_db);

  final AppDatabase _db;
  final StockReader _stockReader;

  /// Exact single-key barcode lookup against `product_barcodes` PRIMARY KEY.
  ///
  /// Returns `null` if the barcode does not exist, is tombstoned, or points to
  /// a deleted/inactive product. Resolves the effective branch/unit selling
  /// price per `core-schema §3.6`. If a barcode references a `product_unit_id`
  /// that no longer exists in `product_units` (orphaned unit barcode after a
  /// wholesale units pull), it safely falls back to the product's base unit.
  Future<ProductSearchHit?> lookupByBarcode(
    String rawBarcode, {
    String? branchId,
  }) async {
    final barcode = normalizeBarcodeInput(rawBarcode);
    if (barcode.isEmpty) return null;

    final hasBranch = branchId != null && branchId.isNotEmpty;
    final branchPriceJoin = hasBranch
        ? '''
          LEFT JOIN product_branch_prices bp_base
            ON bp_base.branch_id = ?
           AND bp_base.product_id = p.id
           AND bp_base.product_unit_id IS NULL
           AND bp_base.deleted_at IS NULL
          LEFT JOIN product_branch_prices bp_unit
            ON bp_unit.branch_id = ?
           AND bp_unit.product_id = p.id
           AND bp_unit.product_unit_id = pu.id
           AND bp_unit.deleted_at IS NULL
        '''
        : '';
    final branchCols = hasBranch
        ? '''
          bp_base.selling_price AS branch_base_price,
          bp_unit.selling_price AS branch_unit_price
        '''
        : '''
          NULL AS branch_base_price,
          NULL AS branch_unit_price
        ''';

    final sql =
        '''
      SELECT
        p.id AS product_id,
        p.name AS name,
        p.name_en AS name_en,
        p.sku AS sku,
        p.category_id AS category_id,
        c.name AS category_name,
        p.base_unit_id AS base_unit_id,
        COALESCE(u.name, '') AS base_unit_name,
        COALESCE(u.decimals, 0) AS base_unit_decimals,
        p.selling_price AS selling_price,
        p.min_stock_milli AS min_stock_milli,
        p.track_stock AS track_stock,
        p.is_weighed AS is_weighed,
        p.revision AS revision,
        pb.barcode AS matched_barcode,
        pu.id AS matched_unit_id,
        pu.name AS matched_unit_name,
        pu.factor_milli AS matched_factor_milli,
        pu.selling_price AS product_unit_price,
        $branchCols
      FROM product_barcodes pb
      INNER JOIN products p ON p.id = pb.product_id
      LEFT JOIN units u ON u.id = p.base_unit_id
      LEFT JOIN categories c ON c.id = p.category_id AND c.deleted_at IS NULL
      LEFT JOIN product_units pu
        ON pu.id = pb.product_unit_id
       AND pu.product_id = p.id
      $branchPriceJoin
      WHERE pb.barcode = ?
        AND pb.deleted_at IS NULL
        AND p.deleted_at IS NULL
        AND p.is_active = 1
      LIMIT 1
    ''';

    final vars = <Variable<Object>>[
      if (hasBranch) ...<Variable<Object>>[
        Variable<String>(branchId),
        Variable<String>(branchId),
      ],
      Variable<String>(barcode),
    ];

    final row = await _db.customSelect(sql, variables: vars).getSingleOrNull();
    if (row == null) return null;

    final productId = row.read<String>('product_id');
    final stockMilli = hasBranch
        ? await _stockReader.available(branchId: branchId, productId: productId)
        : null;
    return _hitFromRow(
      row,
      matchKind: ProductMatchKind.exactBarcode,
      availableStockMilli: stockMilli,
    );
  }

  /// Searches active non-deleted products by exact barcode and/or Arabic/Latin
  /// normalized FTS5 name/SKU query, optionally filtered by [categoryId].
  ///
  /// When [rawQuery] is empty, browses active products ordered alphabetically
  /// up to [limit].
  Future<List<ProductSearchHit>> searchProducts(
    String rawQuery, {
    String? categoryId,
    String? branchId,
    int limit = 50,
  }) async {
    final trimmed = rawQuery.trim();
    final hasCategory = categoryId != null && categoryId.isNotEmpty;

    if (trimmed.isEmpty) {
      return await _browseProducts(
        categoryId: hasCategory ? categoryId : null,
        branchId: branchId,
        limit: limit,
      );
    }

    final hits = <ProductSearchHit>[];
    final seenProductIds = <String>{};

    // 1. Exact barcode match gets highest priority (single PK lookup).
    final barcodeHit = await lookupByBarcode(trimmed, branchId: branchId);
    if (barcodeHit != null &&
        (!hasCategory || barcodeHit.categoryId == categoryId)) {
      hits.add(barcodeHit);
      seenProductIds.add(barcodeHit.productId);
    }

    // 2. FTS5 Arabic/Latin/SKU prefix search ordered by BM25 relevance,
    //    filtering active/non-deleted products (and categoryId) before LIMIT.
    final remaining = limit - hits.length;
    if (remaining > 0) {
      final ftsIds = await _searchFtsProductIds(
        trimmed,
        categoryId: hasCategory ? categoryId : null,
        limit: remaining + seenProductIds.length,
      );
      final idsToHydrate = <String>[
        for (final id in ftsIds)
          if (!seenProductIds.contains(id)) id,
      ];
      if (idsToHydrate.isNotEmpty) {
        final hydrated = await _hydrateProductsByIds(
          idsToHydrate,
          categoryId: hasCategory ? categoryId : null,
          branchId: branchId,
        );
        for (final id in idsToHydrate) {
          final hit = hydrated[id];
          if (hit == null) continue;
          hits.add(hit);
          if (hits.length >= limit) break;
        }
      }
    }

    return List<ProductSearchHit>.unmodifiable(hits);
  }

  /// Hydrates a specific list of active, non-deleted [productIds] with branch
  /// prices and stock, preserving the caller's ordering (used by POS pinned
  /// favorites grid in `TAS2-22`).
  Future<List<ProductSearchHit>> getProductsByIds(
    List<String> productIds, {
    String? branchId,
  }) async {
    if (productIds.isEmpty) return const <ProductSearchHit>[];
    final uniqueIds = <String>[];
    final seen = <String>{};
    for (final id in productIds) {
      if (id.isNotEmpty && seen.add(id)) {
        uniqueIds.add(id);
      }
    }
    if (uniqueIds.isEmpty) return const <ProductSearchHit>[];
    final hydrated = await _hydrateProductsByIds(uniqueIds, branchId: branchId);
    return List<ProductSearchHit>.unmodifiable([
      for (final id in uniqueIds)
        if (hydrated[id] != null) hydrated[id]!,
    ]);
  }

  Future<List<String>> _searchFtsProductIds(
    String rawQuery, {
    required int limit,
    String? categoryId,
  }) async {
    final matchExpr = buildFtsMatchQuery(rawQuery);
    if (matchExpr.isEmpty) return const <String>[];

    final hasCategory = categoryId != null && categoryId.isNotEmpty;
    final sql =
        '''
      SELECT products_fts.product_id
      FROM products_fts
      INNER JOIN products p ON p.id = products_fts.product_id
      WHERE products_fts MATCH ?
        AND p.deleted_at IS NULL
        AND p.is_active = 1
        ${hasCategory ? 'AND p.category_id = ?' : ''}
      ORDER BY bm25(products_fts)
      LIMIT ?
    ''';

    final vars = <Variable<Object>>[
      Variable<String>(matchExpr),
      if (hasCategory) Variable<String>(categoryId),
      Variable<int>(limit),
    ];

    final rows = await _db
        .customSelect(
          sql,
          variables: vars,
          readsFrom: {_db.productsFts, _db.products},
        )
        .get();

    return List<String>.unmodifiable(
      rows.map((r) => r.read<String>('product_id')),
    );
  }

  /// Loads complete read-only product details including all packaging units
  /// (with branch-resolved prices) and all active barcodes.
  Future<ProductDetailsView?> getProductDetails(
    String productId, {
    String? branchId,
  }) async {
    final hydrated = await _hydrateProductsByIds(
      <String>[productId],
      branchId: branchId,
      includeInactive: true,
    );
    final summary = hydrated[productId];
    if (summary == null) return null;

    final productRow = await (_db.select(
      _db.products,
    )..where((t) => t.id.equals(productId))).getSingle();

    final hasBranch = branchId != null && branchId.isNotEmpty;
    final branchPrices = hasBranch
        ? await (_db.select(_db.productBranchPrices)..where(
                (t) =>
                    t.branchId.equals(branchId) &
                    t.productId.equals(productId) &
                    t.deletedAt.isNull(),
              ))
              .get()
        : const <ProductBranchPriceRow>[];

    int? branchBasePrice;
    final branchUnitPrices = <String, int>{};
    for (final bp in branchPrices) {
      if (bp.productUnitId == null) {
        branchBasePrice = bp.sellingPrice;
      } else {
        branchUnitPrices[bp.productUnitId!] = bp.sellingPrice;
      }
    }

    final unitRows =
        await (_db.select(_db.productUnits)
              ..where((t) => t.productId.equals(productId))
              ..orderBy([(t) => OrderingTerm.asc(t.factorMilli)]))
            .get();

    final unitNamesById = <String, String>{};
    final units = <ProductUnitOption>[];
    for (final u in unitRows) {
      unitNamesById[u.id] = u.name;
      final resolved = resolveProductPrice(
        companyBasePrice: productRow.sellingPrice,
        branchBasePrice: branchBasePrice,
        isPackagingUnit: true,
        factorMilli: u.factorMilli,
        productUnitPrice: u.sellingPrice,
        branchUnitPrice: branchUnitPrices[u.id],
      );
      units.add(
        ProductUnitOption(
          id: u.id,
          name: u.name,
          factorMilli: u.factorMilli,
          explicitSellingPrice: u.sellingPrice,
          resolvedPrice: resolved.pricePiastres,
          priceSource: resolved.source,
          isDefaultSale: u.isDefaultSale,
          isDefaultPurchase: u.isDefaultPurchase,
        ),
      );
    }

    final barcodeRows =
        await (_db.select(_db.productBarcodes)
              ..where(
                (t) => t.productId.equals(productId) & t.deletedAt.isNull(),
              )
              ..orderBy([(t) => OrderingTerm.asc(t.barcode)]))
            .get();

    final barcodes = <ProductBarcodeItem>[
      for (final b in barcodeRows)
        ProductBarcodeItem(
          barcode: b.barcode,
          productUnitId: b.productUnitId,
          productUnitName: b.productUnitId == null
              ? null
              : unitNamesById[b.productUnitId!],
        ),
    ];

    return ProductDetailsView(
      summary: summary,
      units: List<ProductUnitOption>.unmodifiable(units),
      barcodes: List<ProductBarcodeItem>.unmodifiable(barcodes),
      allowNegativeStock: productRow.allowNegativeStock,
      branchBasePrice: branchBasePrice,
      vatRateBp: productRow.vatRateBp,
    );
  }

  Future<List<ProductSearchHit>> _browseProducts({
    required int limit,
    String? categoryId,
    String? branchId,
  }) async {
    final hasBranch = branchId != null && branchId.isNotEmpty;
    final hasCategory = categoryId != null && categoryId.isNotEmpty;
    final branchPriceJoin = hasBranch
        ? '''
          LEFT JOIN product_branch_prices bp_base
            ON bp_base.branch_id = ?
           AND bp_base.product_id = p.id
           AND bp_base.product_unit_id IS NULL
           AND bp_base.deleted_at IS NULL
        '''
        : '';
    final branchCol = hasBranch
        ? 'bp_base.selling_price AS branch_base_price'
        : 'NULL AS branch_base_price';

    final sql =
        '''
      SELECT
        p.id AS product_id,
        p.name AS name,
        p.name_en AS name_en,
        p.sku AS sku,
        p.category_id AS category_id,
        c.name AS category_name,
        p.base_unit_id AS base_unit_id,
        COALESCE(u.name, '') AS base_unit_name,
        COALESCE(u.decimals, 0) AS base_unit_decimals,
        p.selling_price AS selling_price,
        p.min_stock_milli AS min_stock_milli,
        p.track_stock AS track_stock,
        p.is_weighed AS is_weighed,
        p.revision AS revision,
        NULL AS matched_barcode,
        NULL AS matched_unit_id,
        NULL AS matched_unit_name,
        NULL AS matched_factor_milli,
        NULL AS product_unit_price,
        NULL AS branch_unit_price,
        $branchCol
      FROM products p
      LEFT JOIN units u ON u.id = p.base_unit_id
      LEFT JOIN categories c ON c.id = p.category_id AND c.deleted_at IS NULL
      $branchPriceJoin
      WHERE p.deleted_at IS NULL
        AND p.is_active = 1
        ${hasCategory ? 'AND p.category_id = ?' : ''}
      ORDER BY p.name ASC, p.id ASC
      LIMIT ?
    ''';

    final vars = <Variable<Object>>[
      if (hasBranch) Variable<String>(branchId),
      if (hasCategory) Variable<String>(categoryId),
      Variable<int>(limit),
    ];

    final rows = await _db.customSelect(sql, variables: vars).get();
    final stockByProduct = hasBranch
        ? await _stockReader.availableMany(
            branchId: branchId,
            productIds: rows.map((r) => r.read<String>('product_id')),
          )
        : null;
    return List<ProductSearchHit>.unmodifiable([
      for (final row in rows)
        _hitFromRow(
          row,
          matchKind: ProductMatchKind.categoryBrowse,
          availableStockMilli: stockByProduct?[row.read<String>('product_id')],
        ),
    ]);
  }

  Future<Map<String, ProductSearchHit>> _hydrateProductsByIds(
    List<String> productIds, {
    String? categoryId,
    String? branchId,
    bool includeInactive = false,
  }) async {
    if (productIds.isEmpty) return const <String, ProductSearchHit>{};

    final hasBranch = branchId != null && branchId.isNotEmpty;
    final hasCategory = categoryId != null && categoryId.isNotEmpty;
    final placeholders = List<String>.filled(productIds.length, '?').join(', ');
    final branchPriceJoin = hasBranch
        ? '''
          LEFT JOIN product_branch_prices bp_base
            ON bp_base.branch_id = ?
           AND bp_base.product_id = p.id
           AND bp_base.product_unit_id IS NULL
           AND bp_base.deleted_at IS NULL
        '''
        : '';
    final branchCol = hasBranch
        ? 'bp_base.selling_price AS branch_base_price'
        : 'NULL AS branch_base_price';

    final sql =
        '''
      SELECT
        p.id AS product_id,
        p.name AS name,
        p.name_en AS name_en,
        p.sku AS sku,
        p.category_id AS category_id,
        c.name AS category_name,
        p.base_unit_id AS base_unit_id,
        COALESCE(u.name, '') AS base_unit_name,
        COALESCE(u.decimals, 0) AS base_unit_decimals,
        p.selling_price AS selling_price,
        p.min_stock_milli AS min_stock_milli,
        p.track_stock AS track_stock,
        p.is_weighed AS is_weighed,
        p.revision AS revision,
        NULL AS matched_barcode,
        NULL AS matched_unit_id,
        NULL AS matched_unit_name,
        NULL AS matched_factor_milli,
        NULL AS product_unit_price,
        NULL AS branch_unit_price,
        $branchCol
      FROM products p
      LEFT JOIN units u ON u.id = p.base_unit_id
      LEFT JOIN categories c ON c.id = p.category_id AND c.deleted_at IS NULL
      $branchPriceJoin
      WHERE p.id IN ($placeholders)
        AND p.deleted_at IS NULL
        ${includeInactive ? '' : 'AND p.is_active = 1'}
        ${hasCategory ? 'AND p.category_id = ?' : ''}
    ''';

    final vars = <Variable<Object>>[
      if (hasBranch) Variable<String>(branchId),
      for (final id in productIds) Variable<String>(id),
      if (hasCategory) Variable<String>(categoryId),
    ];

    final rows = await _db.customSelect(sql, variables: vars).get();
    final stockByProduct = hasBranch
        ? await _stockReader.availableMany(
            branchId: branchId,
            productIds: rows.map((r) => r.read<String>('product_id')),
          )
        : null;
    return <String, ProductSearchHit>{
      for (final row in rows)
        row.read<String>('product_id'): _hitFromRow(
          row,
          matchKind: ProductMatchKind.ftsName,
          availableStockMilli: stockByProduct?[row.read<String>('product_id')],
        ),
    };
  }

  static ProductSearchHit _hitFromRow(
    QueryRow row, {
    required ProductMatchKind matchKind,
    required int? availableStockMilli,
  }) {
    final companyBasePrice = row.read<int>('selling_price');
    final branchBasePrice = row.readNullable<int>('branch_base_price');
    final matchedUnitId = row.readNullable<String>('matched_unit_id');
    final matchedFactorMilli =
        row.readNullable<int>('matched_factor_milli') ?? 1000;
    final productUnitPrice = row.readNullable<int>('product_unit_price');
    final branchUnitPrice = row.readNullable<int>('branch_unit_price');

    final resolved = resolveProductPrice(
      companyBasePrice: companyBasePrice,
      branchBasePrice: branchBasePrice,
      isPackagingUnit: matchedUnitId != null,
      factorMilli: matchedFactorMilli,
      productUnitPrice: productUnitPrice,
      branchUnitPrice: branchUnitPrice,
    );

    return ProductSearchHit(
      productId: row.read<String>('product_id'),
      name: row.read<String>('name'),
      nameEn: row.readNullable<String>('name_en'),
      sku: row.readNullable<String>('sku'),
      categoryId: row.readNullable<String>('category_id'),
      categoryName: row.readNullable<String>('category_name'),
      baseUnitId: row.read<String>('base_unit_id'),
      baseUnitName: row.read<String>('base_unit_name'),
      baseUnitDecimals: row.read<int>('base_unit_decimals'),
      matchedBarcode: row.readNullable<String>('matched_barcode'),
      matchedUnitId: matchedUnitId,
      matchedUnitName: row.readNullable<String>('matched_unit_name'),
      matchedFactorMilli: matchedFactorMilli,
      resolvedPrice: resolved.pricePiastres,
      priceSource: resolved.source,
      baseSellingPrice: companyBasePrice,
      minStockMilli: row.read<int>('min_stock_milli'),
      availableStockMilli: availableStockMilli,
      trackStock: row.read<bool>('track_stock'),
      isWeighed: row.read<bool>('is_weighed'),
      matchKind: matchKind,
      isPendingSync: row.read<int>('revision') == 0,
    );
  }
}
