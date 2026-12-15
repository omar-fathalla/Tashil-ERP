import 'package:flutter/foundation.dart' show immutable;
import 'package:tashil_erp/core/ids/ulid_factory.dart';

/// Product category reference record (`categories/{id}`, `core-schema §3.1`).
@immutable
class CatalogCategory {
  const new({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.updatedAt,
    this.parentId,
    this.sortOrder = 0,
    this.isActive = true,
    this.revision = 1,
    this.deletedAt,
  });

  final String id;
  final String name;
  final String? parentId;
  final int sortOrder;
  final bool isActive;
  final int revision;
  final int createdAt;
  final int updatedAt;
  final int? deletedAt;

  bool get isDeleted => deletedAt != null;

  CatalogCategory copyWith({
    String? name,
    String? parentId,
    bool clearParentId = false,
    int? sortOrder,
    bool? isActive,
    int? revision,
    int? createdAt,
    int? updatedAt,
    int? deletedAt,
    bool clearDeletedAt = false,
  }) {
    return CatalogCategory(
      id: id,
      name: name ?? this.name,
      parentId: clearParentId ? null : (parentId ?? this.parentId),
      sortOrder: sortOrder ?? this.sortOrder,
      isActive: isActive ?? this.isActive,
      revision: revision ?? this.revision,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CatalogCategory &&
          id == other.id &&
          name == other.name &&
          parentId == other.parentId &&
          sortOrder == other.sortOrder &&
          isActive == other.isActive &&
          revision == other.revision &&
          createdAt == other.createdAt &&
          updatedAt == other.updatedAt &&
          deletedAt == other.deletedAt;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    parentId,
    sortOrder,
    isActive,
    revision,
    createdAt,
    updatedAt,
    deletedAt,
  );
}

/// Base measurement unit reference record (`units/{id}`, `core-schema §3.2`).
@immutable
class CatalogUnit {
  const new({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.updatedAt,
    this.etaUnitCode,
    this.decimals = 0,
    this.revision = 1,
    this.deletedAt,
  });

  final String id;
  final String name;
  final String? etaUnitCode;

  /// Allowed fractional decimals (`0` = integers only, up to `3`).
  final int decimals;
  final int revision;
  final int createdAt;
  final int updatedAt;
  final int? deletedAt;

  bool get isDeleted => deletedAt != null;

  /// True when quantities in this unit allow fractional input (e.g. kilo = 3).
  bool get allowsFractionalQuantity => decimals > 0;

  CatalogUnit copyWith({
    String? name,
    String? etaUnitCode,
    bool clearEtaUnitCode = false,
    int? decimals,
    int? revision,
    int? createdAt,
    int? updatedAt,
    int? deletedAt,
    bool clearDeletedAt = false,
  }) {
    return CatalogUnit(
      id: id,
      name: name ?? this.name,
      etaUnitCode: clearEtaUnitCode ? null : (etaUnitCode ?? this.etaUnitCode),
      decimals: decimals ?? this.decimals,
      revision: revision ?? this.revision,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CatalogUnit &&
          id == other.id &&
          name == other.name &&
          etaUnitCode == other.etaUnitCode &&
          decimals == other.decimals &&
          revision == other.revision &&
          createdAt == other.createdAt &&
          updatedAt == other.updatedAt &&
          deletedAt == other.deletedAt;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    etaUnitCode,
    decimals,
    revision,
    createdAt,
    updatedAt,
    deletedAt,
  );
}

/// Lightweight active product view joined with its base unit for fast
/// category-filtered product browsing in POS & catalog screens (`TAS2-9`).
@immutable
class CatalogProductSummary {
  const new({
    required this.id,
    required this.name,
    required this.baseUnitId,
    required this.unitName,
    required this.unitDecimals,
    required this.sellingPrice,
    this.nameEn,
    this.categoryId,
    this.isWeighed = false,
  });

  final String id;
  final String name;
  final String? nameEn;
  final String? categoryId;
  final String baseUnitId;
  final String unitName;
  final int unitDecimals;

  /// Selling price in integer piastres (`core-schema §1.2`).
  final int sellingPrice;
  final bool isWeighed;

  bool get allowsFractionalQuantity => unitDecimals > 0 || isWeighed;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CatalogProductSummary &&
          id == other.id &&
          name == other.name &&
          nameEn == other.nameEn &&
          categoryId == other.categoryId &&
          baseUnitId == other.baseUnitId &&
          unitName == other.unitName &&
          unitDecimals == other.unitDecimals &&
          sellingPrice == other.sellingPrice &&
          isWeighed == other.isWeighed;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    nameEn,
    categoryId,
    baseUnitId,
    unitName,
    unitDecimals,
    sellingPrice,
    isWeighed,
  );
}

/// Quick-fill preset for common Egyptian retail measurement units (`TAS2-9`).
@immutable
class UnitPreset {
  const new({
    required this.name,
    required this.etaUnitCode,
    required this.decimals,
  });

  final String name;
  final String etaUnitCode;
  final int decimals;
}

/// Common retail unit presets (piece, kilo with 3 decimals, box, liter, etc.).
const List<UnitPreset> defaultUnitPresets = <UnitPreset>[
  UnitPreset(name: 'قطعة', etaUnitCode: 'EA', decimals: 0),
  UnitPreset(name: 'كيلو', etaUnitCode: 'KGM', decimals: 3),
  UnitPreset(name: 'علبة', etaUnitCode: 'BX', decimals: 0),
  UnitPreset(name: 'لتر', etaUnitCode: 'LTR', decimals: 3),
  UnitPreset(name: 'متر', etaUnitCode: 'MTR', decimals: 2),
  UnitPreset(name: 'كرتونة', etaUnitCode: 'CS', decimals: 0),
];

/// Maximum category name length (`functions/src/core/upsertMasterLogic.ts`).
const int maxCategoryNameLength = 120;

/// Maximum category sort order (`functions/src/core/upsertMasterLogic.ts`).
const int maxCategorySortOrder = 1000000;

/// Maximum unit name length (`functions/src/core/upsertMasterLogic.ts`).
const int maxUnitNameLength = 80;

/// Maximum ETA unit code length (`functions/src/core/upsertMasterLogic.ts`).
const int maxEtaUnitCodeLength = 20;

/// Maximum allowed decimal places for a unit (`core-schema §3.2`).
const int maxUnitDecimals = 3;

/// Validates a category name; returns an Arabic error string or `null`.
String? validateCategoryName(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return 'أدخل اسم التصنيف.';
  }
  if (trimmed.length > maxCategoryNameLength) {
    return 'اسم التصنيف لا يجب أن يتجاوز $maxCategoryNameLength حرفاً.';
  }
  return null;
}

/// Validates a category sort order text field; returns an Arabic error or null.
String? validateCategorySortOrderText(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return null; // Defaults to 0.
  }
  final parsed = int.tryParse(trimmed);
  if (parsed == null || parsed < 0 || parsed > maxCategorySortOrder) {
    return 'أدخل رقماً صحيحاً بين 0 و $maxCategorySortOrder.';
  }
  return null;
}

/// Validates a category parent choice, rejecting invalid ULIDs, self-parenting,
/// and ancestor cycles.
String? validateCategoryParent({
  required String? categoryId,
  required String? parentId,
  required List<CatalogCategory> allCategories,
}) {
  if (parentId == null || parentId.isEmpty) return null;
  if (!isValidUlid(parentId)) {
    return 'التصنيف الأب غير صالح.';
  }
  if (categoryId != null && parentId == categoryId) {
    return 'لا يمكن اختيار التصنيف نفسه كتصنيف أب.';
  }
  if (categoryId == null) return null;

  final byId = <String, CatalogCategory>{
    for (final cat in allCategories) cat.id: cat,
  };
  final visited = <String>{categoryId};
  String? cursor = parentId;
  while (cursor != null) {
    if (!visited.add(cursor)) {
      return 'لا يمكن ربط التصنيف بتصنيف فرعي تابع له.';
    }
    cursor = byId[cursor]?.parentId;
  }
  return null;
}

/// Validates a measurement unit name; returns an Arabic error string or `null`.
String? validateUnitName(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return 'أدخل اسم الوحدة.';
  }
  if (trimmed.length > maxUnitNameLength) {
    return 'اسم الوحدة لا يجب أن يتجاوز $maxUnitNameLength حرفاً.';
  }
  return null;
}

/// Validates an optional ETA unit code; returns an Arabic error or `null`.
String? validateEtaUnitCode(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  if (trimmed.length > maxEtaUnitCodeLength) {
    return 'كود وحدة ETA لا يجب أن يتجاوز $maxEtaUnitCodeLength حرفاً.';
  }
  if (RegExp(r'\s').hasMatch(trimmed)) {
    return 'كود وحدة ETA لا يجب أن يحتوي على مسافات.';
  }
  return null;
}

/// Validates unit decimal places (`0..3`); returns an Arabic error or `null`.
String? validateUnitDecimals(int decimals) {
  if (decimals < 0 || decimals > maxUnitDecimals) {
    return 'عدد المنازل العشرية يجب أن يكون بين 0 و $maxUnitDecimals.';
  }
  return null;
}

/// Reason a catalog reference write was blocked by local referential or
/// quantity-precision integrity checks (`TAS2-9`).
enum CatalogIntegrityErrorKind {
  categoryInUse,
  unitInUse,
  unitDecimalsCannotBeLowered,
}

/// Thrown when deleting a category/unit that still has non-deleted dependants
/// or lowering `decimals` on a unit already referenced by products.
@immutable
class CatalogIntegrityException implements Exception {
  const new({
    required this.kind,
    required this.messageAr,
    this.dependantProductCount = 0,
    this.dependantCategoryCount = 0,
  });

  final CatalogIntegrityErrorKind kind;
  final String messageAr;
  final int dependantProductCount;
  final int dependantCategoryCount;

  @override
  String toString() => 'CatalogIntegrityException($kind): $messageAr';
}

/// Dependant counts for a category (`products` + child `categories`).
@immutable
class CategoryDependants {
  const new({required this.productCount, required this.childCategoryCount});

  final int productCount;
  final int childCategoryCount;

  bool get hasAny => productCount > 0 || childCategoryCount > 0;
}
