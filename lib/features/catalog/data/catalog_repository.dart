import 'package:drift/drift.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/sync_state_keys.dart';
import 'package:tashil_erp/core/ids/ulid_factory.dart';
import 'package:tashil_erp/core/sync/master_data_client.dart';
import 'package:tashil_erp/features/catalog/domain/catalog_models.dart';

/// Repository for `categories` and `units` Reference collections (`TAS2-9`).
///
/// Architectural contract (`core-schema §1.6`, `sync-strategy §3`):
/// - Reads stream reactively from Drift (`categories`, `units`, `products`).
/// - Writes ALWAYS go online through [MasterDataClient] (`upsertMaster`).
/// - Local Drift rows are NEVER mutated before server ACK and NEVER written to
///   `sync_outbox`.
/// - On server ACK, the confirmed row (with server `revision`) is upserted
///   into Drift only when `result.revision > local.revision` (or absent), and
///   [onAfterMutation] is invoked fail-open to trigger a background pull.
/// - On [UpsertMasterErrorKind.revisionConflict], [onAfterMutation] is invoked
///   fail-open so the local device pulls the winning revision immediately.
class CatalogRepository {
  new(
    this._db, {
    required this._client,
    int Function()? now,
    this._ulidFactory,
    this.onAfterMutation,
  }) : _now = now ?? _defaultNowMs;

  final AppDatabase _db;
  final MasterDataClient _client;
  final int Function() _now;
  UlidFactory? _ulidFactory;

  /// Optional callback invoked after an ACKed write or revision conflict
  /// (typically `syncLifecycleProvider.triggerPull()`). Errors are swallowed
  /// so a failed background refresh never cancels an ACKed mutation.
  final Future<void> Function()? onAfterMutation;

  static int _defaultNowMs() => DateTime.now().toUtc().millisecondsSinceEpoch;

  /// Watches non-deleted categories ordered by
  /// `sortOrder ASC, name ASC, id ASC`.
  Stream<List<CatalogCategory>> watchCategories({bool includeInactive = true}) {
    final query = _db.select(_db.categories)
      ..where((t) {
        final notDeleted = t.deletedAt.isNull();
        return includeInactive
            ? notDeleted
            : notDeleted & t.isActive.equals(true);
      })
      ..orderBy([
        (t) => OrderingTerm(expression: t.sortOrder),
        (t) => OrderingTerm(expression: t.name),
        (t) => OrderingTerm(expression: t.id),
      ]);
    return query.watch().map(
      (rows) => List<CatalogCategory>.unmodifiable(rows.map(_categoryFromRow)),
    );
  }

  /// Watches non-deleted measurement units ordered by `name ASC, id ASC`.
  Stream<List<CatalogUnit>> watchUnits() {
    final query = _db.select(_db.units)
      ..where((t) => t.deletedAt.isNull())
      ..orderBy([
        (t) => OrderingTerm(expression: t.name),
        (t) => OrderingTerm(expression: t.id),
      ]);
    return query.watch().map(
      (rows) => List<CatalogUnit>.unmodifiable(rows.map(_unitFromRow)),
    );
  }

  /// Watches active non-deleted products filtered by [categoryId] (or all
  /// active products when [categoryId] is `null`), joined with their base unit.
  Stream<List<CatalogProductSummary>> watchProductsByCategory(
    String? categoryId,
  ) {
    final hasCategory = categoryId != null && categoryId.isNotEmpty;
    final sql = hasCategory
        ? '''
          SELECT
            p.id AS id,
            p.name AS name,
            p.name_en AS name_en,
            p.category_id AS category_id,
            p.base_unit_id AS base_unit_id,
            COALESCE(u.name, '') AS unit_name,
            COALESCE(u.decimals, 0) AS unit_decimals,
            p.selling_price AS selling_price,
            p.is_weighed AS is_weighed
          FROM products p
          LEFT JOIN units u ON u.id = p.base_unit_id
          WHERE p.deleted_at IS NULL
            AND p.is_active = 1
            AND p.category_id = ?
          ORDER BY p.name ASC, p.id ASC
        '''
        : '''
          SELECT
            p.id AS id,
            p.name AS name,
            p.name_en AS name_en,
            p.category_id AS category_id,
            p.base_unit_id AS base_unit_id,
            COALESCE(u.name, '') AS unit_name,
            COALESCE(u.decimals, 0) AS unit_decimals,
            p.selling_price AS selling_price,
            p.is_weighed AS is_weighed
          FROM products p
          LEFT JOIN units u ON u.id = p.base_unit_id
          WHERE p.deleted_at IS NULL
            AND p.is_active = 1
          ORDER BY p.name ASC, p.id ASC
        ''';

    final query = _db.customSelect(
      sql,
      variables: hasCategory
          ? <Variable<Object>>[Variable<String>(categoryId)]
          : const <Variable<Object>>[],
      readsFrom: {_db.products, _db.units},
    );

    return query.watch().map((rows) {
      return List<CatalogProductSummary>.unmodifiable([
        for (final row in rows)
          CatalogProductSummary(
            id: row.read<String>('id'),
            name: row.read<String>('name'),
            nameEn: row.readNullable<String>('name_en'),
            categoryId: row.readNullable<String>('category_id'),
            baseUnitId: row.read<String>('base_unit_id'),
            unitName: row.read<String>('unit_name'),
            unitDecimals: row.read<int>('unit_decimals'),
            sellingPrice: row.read<int>('selling_price'),
            isWeighed: row.read<bool>('is_weighed'),
          ),
      ]);
    });
  }

  /// Creates or updates a category via `upsertMaster('categories')`.
  Future<CatalogCategory> saveCategory({
    required String name,
    String? id,
    String? parentId,
    int sortOrder = 0,
    bool isActive = true,
    int? expectedRevision,
  }) async {
    final trimmedName = name.trim();
    final nameError = validateCategoryName(trimmedName);
    if (nameError != null) {
      throw ArgumentError.value(name, 'name', nameError);
    }
    if (sortOrder < 0 || sortOrder > maxCategorySortOrder) {
      throw RangeError.range(sortOrder, 0, maxCategorySortOrder, 'sortOrder');
    }

    final normalizedParentId = parentId == null || parentId.trim().isEmpty
        ? null
        : parentId.trim();
    final existingRows = await (_db.select(
      _db.categories,
    )..where((t) => t.deletedAt.isNull())).get();
    final parentError = validateCategoryParent(
      categoryId: id,
      parentId: normalizedParentId,
      allCategories: existingRows.map(_categoryFromRow).toList(),
    );
    if (parentError != null) {
      throw ArgumentError.value(parentId, 'parentId', parentError);
    }

    final isCreate = id == null || id.isEmpty;
    final resolvedId = isCreate ? await _mintUlid() : id;
    if (!isValidUlid(resolvedId)) {
      throw ArgumentError.value(id, 'id', 'Invalid category ULID.');
    }

    final existing = isCreate
        ? null
        : await (_db.select(
            _db.categories,
          )..where((t) => t.id.equals(resolvedId))).getSingleOrNull();
    final resolvedExpectedRevision =
        expectedRevision ?? (isCreate ? null : existing?.revision);

    final UpsertMasterResult result;
    try {
      result = await _client.upsert(
        collection: 'categories',
        id: resolvedId,
        expectedRevision: resolvedExpectedRevision,
        data: <String, Object?>{
          'name': trimmedName,
          'parentId': normalizedParentId,
          'sortOrder': sortOrder,
          'isActive': isActive,
        },
      );
    } on UpsertMasterException catch (error) {
      if (error.kind == UpsertMasterErrorKind.revisionConflict) {
        await _notifyAfterMutationFailOpen();
      }
      rethrow;
    }

    final nowMs = _now();
    final createdAt = existing?.createdAt ?? nowMs;
    await _db.transaction(() async {
      final latest = await (_db.select(
        _db.categories,
      )..where((t) => t.id.equals(resolvedId))).getSingleOrNull();
      if (latest != null && latest.revision >= result.revision) {
        return;
      }
      await _db
          .into(_db.categories)
          .insertOnConflictUpdate(
            CategoriesCompanion(
              id: Value(resolvedId),
              name: Value(trimmedName),
              parentId: Value(normalizedParentId),
              sortOrder: Value(sortOrder),
              isActive: Value(isActive),
              revision: Value(result.revision),
              createdAt: Value(latest?.createdAt ?? createdAt),
              updatedAt: Value(nowMs),
              deletedAt: const Value(null),
            ),
          );
    });

    await _notifyAfterMutationFailOpen();
    return CatalogCategory(
      id: resolvedId,
      name: trimmedName,
      parentId: normalizedParentId,
      sortOrder: sortOrder,
      isActive: isActive,
      revision: result.revision,
      createdAt: createdAt,
      updatedAt: nowMs,
    );
  }

  /// Enables or disables [category] via `upsertMaster('categories')`.
  Future<CatalogCategory> setCategoryActive({
    required CatalogCategory category,
    required bool isActive,
  }) {
    return saveCategory(
      id: category.id,
      name: category.name,
      parentId: category.parentId,
      sortOrder: category.sortOrder,
      isActive: isActive,
      expectedRevision: category.revision,
    );
  }

  /// Counts non-deleted products and child categories referencing [categoryId].
  Future<CategoryDependants> countCategoryDependants(String categoryId) async {
    final productCountExp = _db.products.id.count();
    final productRow =
        await (_db.selectOnly(_db.products)
              ..addColumns([productCountExp])
              ..where(
                _db.products.categoryId.equals(categoryId) &
                    _db.products.deletedAt.isNull(),
              ))
            .getSingle();

    final childCountExp = _db.categories.id.count();
    final childRow =
        await (_db.selectOnly(_db.categories)
              ..addColumns([childCountExp])
              ..where(
                _db.categories.parentId.equals(categoryId) &
                    _db.categories.deletedAt.isNull(),
              ))
            .getSingle();

    return CategoryDependants(
      productCount: productRow.read(productCountExp) ?? 0,
      childCategoryCount: childRow.read(childCountExp) ?? 0,
    );
  }

  /// Counts non-deleted products referencing [unitId] as their `base_unit_id`.
  ///
  /// Note: in `core-schema §3.3–3.4`, `products.base_unit_id` is the foreign
  /// key to `units.id`; `product_units` rows are owned by their parent product.
  Future<int> countUnitDependants(String unitId) {
    final productCountExp = _db.products.id.count();
    final query = _db.selectOnly(_db.products)
      ..addColumns([productCountExp])
      ..where(
        _db.products.baseUnitId.equals(unitId) &
            _db.products.deletedAt.isNull(),
      );
    return query.getSingle().then((row) => row.read(productCountExp) ?? 0);
  }

  /// Soft-deletes (tombstones) a category via `upsertMaster('categories')`.
  ///
  /// Throws [CatalogIntegrityException] before calling the server if any
  /// non-deleted products or child categories still reference [id].
  Future<void> deleteCategory({
    required String id,
    required int expectedRevision,
  }) async {
    if (!isValidUlid(id)) {
      throw ArgumentError.value(id, 'id', 'Invalid category ULID.');
    }

    final dependants = await countCategoryDependants(id);
    if (dependants.hasAny) {
      final messageAr =
          dependants.productCount > 0 && dependants.childCategoryCount > 0
          ? 'لا يمكن حذف التصنيف لارتباطه بـ ${dependants.productCount} صنف '
                'و${dependants.childCategoryCount} تصنيف فرعي — '
                'يمكنك تعطيله بدلاً من الحذف.'
          : dependants.productCount > 0
          ? 'لا يمكن حذف التصنيف لأنه مستخدم في ${dependants.productCount} '
                'صنف — يمكنك تعطيله أو نقل الأصناف أولاً.'
          : 'لا يمكن حذف التصنيف لأنه يحتوي على '
                '${dependants.childCategoryCount} تصنيف فرعي — '
                'يمكنك تعطيله أو نقل التصنيفات الفرعية أولاً.';
      throw CatalogIntegrityException(
        kind: CatalogIntegrityErrorKind.categoryInUse,
        messageAr: messageAr,
        dependantProductCount: dependants.productCount,
        dependantCategoryCount: dependants.childCategoryCount,
      );
    }

    final UpsertMasterResult result;
    try {
      result = await _client.tombstone(
        collection: 'categories',
        id: id,
        expectedRevision: expectedRevision,
      );
    } on UpsertMasterException catch (error) {
      if (error.kind == UpsertMasterErrorKind.revisionConflict) {
        await _notifyAfterMutationFailOpen();
      }
      rethrow;
    }

    final nowMs = _now();
    await _db.transaction(() async {
      final latest = await (_db.select(
        _db.categories,
      )..where((t) => t.id.equals(id))).getSingleOrNull();
      // Skip local tombstone if row is missing locally (background pull will
      // reconcile it) or already at/ahead of the server revision.
      if (latest == null || latest.revision >= result.revision) {
        return;
      }
      await (_db.update(_db.categories)..where((t) => t.id.equals(id))).write(
        CategoriesCompanion(
          revision: Value(result.revision),
          updatedAt: Value(nowMs),
          deletedAt: Value(nowMs),
        ),
      );
    });

    await _notifyAfterMutationFailOpen();
  }

  /// Creates or updates a measurement unit via `upsertMaster('units')`.
  Future<CatalogUnit> saveUnit({
    required String name,
    required int decimals,
    String? id,
    String? etaUnitCode,
    int? expectedRevision,
  }) async {
    final trimmedName = name.trim();
    final nameError = validateUnitName(trimmedName);
    if (nameError != null) {
      throw ArgumentError.value(name, 'name', nameError);
    }

    final normalizedCode = etaUnitCode == null || etaUnitCode.trim().isEmpty
        ? null
        : etaUnitCode.trim();
    if (normalizedCode != null) {
      final codeError = validateEtaUnitCode(normalizedCode);
      if (codeError != null) {
        throw ArgumentError.value(etaUnitCode, 'etaUnitCode', codeError);
      }
    }

    final decimalsError = validateUnitDecimals(decimals);
    if (decimalsError != null) {
      throw RangeError.range(decimals, 0, maxUnitDecimals, 'decimals');
    }

    final isCreate = id == null || id.isEmpty;
    final resolvedId = isCreate ? await _mintUlid() : id;
    if (!isValidUlid(resolvedId)) {
      throw ArgumentError.value(id, 'id', 'Invalid unit ULID.');
    }

    final existing = isCreate
        ? null
        : await (_db.select(
            _db.units,
          )..where((t) => t.id.equals(resolvedId))).getSingleOrNull();

    // Prevent lowering decimals on a unit already referenced by non-deleted
    // products so existing fractional *Milli stock/sale quantities stay valid.
    if (!isCreate && existing != null && decimals < existing.decimals) {
      final dependantProducts = await countUnitDependants(resolvedId);
      if (dependantProducts > 0) {
        throw CatalogIntegrityException(
          kind: CatalogIntegrityErrorKind.unitDecimalsCannotBeLowered,
          dependantProductCount: dependantProducts,
          messageAr:
              'لا يمكن تقليل المنازل العشرية من ${existing.decimals} إلى '
              '$decimals لأن الوحدة مستخدمة في $dependantProducts صنف. '
              'يمكنك زيادة المنازل العشرية فقط.',
        );
      }
    }

    final resolvedExpectedRevision =
        expectedRevision ?? (isCreate ? null : existing?.revision);

    final UpsertMasterResult result;
    try {
      result = await _client.upsert(
        collection: 'units',
        id: resolvedId,
        expectedRevision: resolvedExpectedRevision,
        data: <String, Object?>{
          'name': trimmedName,
          'etaUnitCode': normalizedCode,
          'decimals': decimals,
        },
      );
    } on UpsertMasterException catch (error) {
      if (error.kind == UpsertMasterErrorKind.revisionConflict) {
        await _notifyAfterMutationFailOpen();
      }
      rethrow;
    }

    final nowMs = _now();
    final createdAt = existing?.createdAt ?? nowMs;
    await _db.transaction(() async {
      final latest = await (_db.select(
        _db.units,
      )..where((t) => t.id.equals(resolvedId))).getSingleOrNull();
      if (latest != null && latest.revision >= result.revision) {
        return;
      }
      await _db
          .into(_db.units)
          .insertOnConflictUpdate(
            UnitsCompanion(
              id: Value(resolvedId),
              name: Value(trimmedName),
              etaUnitCode: Value(normalizedCode),
              decimals: Value(decimals),
              revision: Value(result.revision),
              createdAt: Value(latest?.createdAt ?? createdAt),
              updatedAt: Value(nowMs),
              deletedAt: const Value(null),
            ),
          );
    });

    await _notifyAfterMutationFailOpen();
    return CatalogUnit(
      id: resolvedId,
      name: trimmedName,
      etaUnitCode: normalizedCode,
      decimals: decimals,
      revision: result.revision,
      createdAt: createdAt,
      updatedAt: nowMs,
    );
  }

  /// Soft-deletes (tombstones) a measurement unit via `upsertMaster('units')`.
  ///
  /// Throws [CatalogIntegrityException] before calling the server if any
  /// non-deleted products reference [id] as their `base_unit_id`.
  Future<void> deleteUnit({
    required String id,
    required int expectedRevision,
  }) async {
    if (!isValidUlid(id)) {
      throw ArgumentError.value(id, 'id', 'Invalid unit ULID.');
    }

    final dependantProducts = await countUnitDependants(id);
    if (dependantProducts > 0) {
      throw CatalogIntegrityException(
        kind: CatalogIntegrityErrorKind.unitInUse,
        dependantProductCount: dependantProducts,
        messageAr:
            'لا يمكن حذف الوحدة لأنها مستخدمة في $dependantProducts صنف — '
            'عطّل أو انقل الأصناف لوحدة أخرى أولاً.',
      );
    }

    final UpsertMasterResult result;
    try {
      result = await _client.tombstone(
        collection: 'units',
        id: id,
        expectedRevision: expectedRevision,
      );
    } on UpsertMasterException catch (error) {
      if (error.kind == UpsertMasterErrorKind.revisionConflict) {
        await _notifyAfterMutationFailOpen();
      }
      rethrow;
    }

    final nowMs = _now();
    await _db.transaction(() async {
      final latest = await (_db.select(
        _db.units,
      )..where((t) => t.id.equals(id))).getSingleOrNull();
      // Skip local tombstone if row is missing locally (background pull will
      // reconcile it) or already at/ahead of the server revision.
      if (latest == null || latest.revision >= result.revision) {
        return;
      }
      await (_db.update(_db.units)..where((t) => t.id.equals(id))).write(
        UnitsCompanion(
          revision: Value(result.revision),
          updatedAt: Value(nowMs),
          deletedAt: Value(nowMs),
        ),
      );
    });

    await _notifyAfterMutationFailOpen();
  }

  Future<String> _mintUlid() async {
    var factory = _ulidFactory;
    if (factory == null) {
      final savedRow =
          await (_db.select(_db.syncState)
                ..where((t) => t.key.equals(SyncStateKeys.ulidLastMs)))
              .getSingleOrNull();
      final savedMs = savedRow == null
          ? -1
          : (int.tryParse(savedRow.value) ?? -1);
      factory = UlidFactory(initialLastMs: savedMs, nowMs: _now);
      _ulidFactory = factory;
    }

    final previousMs = factory.lastTimestampMs;
    final ulid = factory.next();
    final updatedMs = factory.lastTimestampMs;
    if (updatedMs > previousMs) {
      await _db
          .into(_db.syncState)
          .insertOnConflictUpdate(
            SyncStateCompanion(
              key: const Value(SyncStateKeys.ulidLastMs),
              value: Value('$updatedMs'),
              updatedAt: Value(_now()),
            ),
          );
    }
    return ulid;
  }

  Future<void> _notifyAfterMutationFailOpen() async {
    final callback = onAfterMutation;
    if (callback == null) return;
    try {
      await callback();
    } on Object {
      // Background refresh is best-effort; never fail an ACKed write or mask a
      // revision conflict exception.
    }
  }

  static CatalogCategory _categoryFromRow(CategoryRow row) {
    return CatalogCategory(
      id: row.id,
      name: row.name,
      parentId: row.parentId,
      sortOrder: row.sortOrder,
      isActive: row.isActive,
      revision: row.revision,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
      deletedAt: row.deletedAt,
    );
  }

  static CatalogUnit _unitFromRow(UnitRow row) {
    return CatalogUnit(
      id: row.id,
      name: row.name,
      etaUnitCode: row.etaUnitCode,
      decimals: row.decimals,
      revision: row.revision,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
      deletedAt: row.deletedAt,
    );
  }
}
