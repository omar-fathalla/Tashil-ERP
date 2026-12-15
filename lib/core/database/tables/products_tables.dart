import 'package:drift/drift.dart';
import 'package:tashil_erp/core/database/tables/mixins.dart';

/// Product categories (`categories/{id}`, `core-schema §3.1`).
@DataClassName('CategoryRow')
class Categories extends Table with ReferenceColumns {
  TextColumn get name => text()();
  TextColumn get parentId => text().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
}

/// Base measurement units (`units/{id}`, `core-schema §3.2`).
@DataClassName('UnitRow')
class Units extends Table with ReferenceColumns {
  TextColumn get name => text()();
  TextColumn get etaUnitCode => text().nullable()();

  /// Allowed fractional decimals (`0` = integers only, up to `3`).
  IntColumn get decimals => integer().withDefault(const Constant(0))();
}

/// Product catalog items (`products/{id}`, `core-schema §3.3`).
///
/// Intentionally carries NO stock column: available stock is computed from
/// `stock_snapshot` + `local_stock_movements` (`core-schema §5.4`).
@TableIndex(name: 'idx_products_category', columns: {#categoryId, #isActive})
@DataClassName('ProductRow')
class Products extends Table with ReferenceColumns {
  TextColumn get name => text()();
  TextColumn get nameEn => text().nullable()();
  TextColumn get categoryId => text().nullable()();
  TextColumn get baseUnitId => text()();
  TextColumn get sku => text().nullable()();

  /// Default company selling price in piastres per base unit.
  IntColumn get sellingPrice => integer()();

  /// Weighted-average cost in piastres per base unit (server-computed).
  IntColumn get costPrice => integer().withDefault(const Constant(0))();

  /// Optional per-product VAT override in basis points; null = company default.
  IntColumn get vatRateBp => integer().nullable()();
  TextColumn get etaItemType => text().nullable()();
  TextColumn get etaItemCode => text().nullable()();
  TextColumn get etaTaxType => text().nullable()();
  TextColumn get etaTaxSubtype => text().nullable()();

  /// Low-stock alert threshold in thousandths of the base unit (`*Milli`).
  IntColumn get minStockMilli => integer().withDefault(const Constant(0))();
  BoolColumn get trackStock => boolean().withDefault(const Constant(true))();
  BoolColumn get allowNegativeStock =>
      boolean().withDefault(const Constant(true))();
  BoolColumn get isWeighed => boolean().withDefault(const Constant(false))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
}

/// Packaging/sale units for a product (`products.units[]`, `core-schema §3.4`).
///
/// Replaced wholesale on every pull of its parent product.
@TableIndex(name: 'idx_product_units_product', columns: {#productId})
@DataClassName('ProductUnitRow')
class ProductUnits extends Table {
  TextColumn get id => text()();
  TextColumn get productId => text()();
  TextColumn get name => text()();

  /// Multiplied by 1000 relative to the base unit (e.g. carton of 12 = 12000).
  IntColumn get factorMilli => integer()();

  /// Optional unit selling price in piastres; null = `factor * base price`.
  IntColumn get sellingPrice => integer().nullable()();
  BoolColumn get isDefaultSale =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get isDefaultPurchase =>
      boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Barcode lookup table (`productBarcodes/{barcode}`, `core-schema §3.5`).
///
/// Primary key is `barcode` itself for single-key POS scanner lookup.
@TableIndex(name: 'idx_product_barcodes_product', columns: {#productId})
@DataClassName('ProductBarcodeRow')
class ProductBarcodes extends Table {
  TextColumn get barcode => text()();
  TextColumn get productId => text()();
  TextColumn get productUnitId => text().nullable()();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {barcode};
}

/// Per-branch price overrides (`productBranchPrices/{branchId}_{productId}_{unitId|base}`,
/// `core-schema §3.6`).
@TableIndex(
  name: 'idx_branch_prices_lookup',
  columns: {#branchId, #productId, #productUnitId},
)
@DataClassName('ProductBranchPriceRow')
class ProductBranchPrices extends Table with ReferenceColumns {
  TextColumn get branchId => text()();
  TextColumn get productId => text()();
  TextColumn get productUnitId => text().nullable()();

  /// Branch selling price in piastres.
  IntColumn get sellingPrice => integer()();
}
