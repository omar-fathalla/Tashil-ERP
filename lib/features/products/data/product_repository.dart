import 'package:drift/drift.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/arabic_fts.dart';
import 'package:tashil_erp/core/database/sync_state_keys.dart';
import 'package:tashil_erp/core/ids/ulid_factory.dart';
import 'package:tashil_erp/core/sync/master_data_client.dart';
import 'package:tashil_erp/features/products/domain/product_form_models.dart';
import 'package:tashil_erp/features/products/domain/product_search_models.dart';

/// Online-only Reference repository for creating and editing products, their
/// packaging `units[]`, `productBarcodes`, and per-branch `productBranchPrices`
/// (`TAS2-8`, `docs/plan/steps/07-products.md`, `core-schema §3`).
///
/// Architectural contract:
/// - Writes ALWAYS go online through [MasterDataClient] (`upsertMaster`).
/// - Local Drift tables (`products`, `product_units`, `product_barcodes`,
///   `product_branch_prices`, `products_fts`) are NEVER mutated before server
///   ACK and NEVER written to `sync_outbox`.
/// - Products are NEVER deleted from the device UI — only deactivated via
///   `isActive = false`.
/// - `costPrice` is server-computed (weighted average from receiving) and is
///   never sent by clients.
class ProductRepository {
  new(
    this._db, {
    required this._client,
    int Function()? now,
    this._ulidFactory,
    this.onAfterMutation,
  }) : _now = now ?? _defaultNowMs,
       _fts = ProductsFtsIndex(_db);

  final AppDatabase _db;
  final MasterDataClient _client;
  final int Function() _now;
  final ProductsFtsIndex _fts;
  UlidFactory? _ulidFactory;

  /// Optional fail-open callback invoked after an ACKed write or revision
  /// conflict (typically `syncLifecycleProvider.triggerPull()`).
  final Future<void> Function()? onAfterMutation;

  static int _defaultNowMs() => DateTime.now().toUtc().millisecondsSinceEpoch;

  /// Loads an existing product from Drift together with its `product_units`,
  /// active `product_barcodes`, and active `product_branch_prices` for
  /// [branchId]. Returns `null` if missing or tombstoned.
  Future<ProductEditRecord?> loadForEdit(
    String productId, {
    String? branchId,
  }) async {
    final row =
        await (_db.select(_db.products)
              ..where((t) => t.id.equals(productId) & t.deletedAt.isNull()))
            .getSingleOrNull();
    if (row == null) return null;

    final hasBranch = branchId != null && branchId.isNotEmpty;
    final branchPriceRows = hasBranch
        ? await (_db.select(_db.productBranchPrices)..where(
                (t) =>
                    t.branchId.equals(branchId) &
                    t.productId.equals(productId) &
                    t.deletedAt.isNull(),
              ))
              .get()
        : const <ProductBranchPriceRow>[];

    int? branchBasePrice;
    int? branchBasePriceRevision;
    final branchUnitPrices = <String, int>{};
    final branchUnitRevisions = <String, int>{};
    for (final bp in branchPriceRows) {
      if (bp.productUnitId == null) {
        branchBasePrice = bp.sellingPrice;
        branchBasePriceRevision = bp.revision;
      } else {
        branchUnitPrices[bp.productUnitId!] = bp.sellingPrice;
        branchUnitRevisions[bp.productUnitId!] = bp.revision;
      }
    }

    final unitRows =
        await (_db.select(_db.productUnits)
              ..where((t) => t.productId.equals(productId))
              ..orderBy([(t) => OrderingTerm.asc(t.factorMilli)]))
            .get();

    final unitIndexById = <String, int>{};
    final units = <ProductUnitDraft>[];
    for (var i = 0; i < unitRows.length; i++) {
      final u = unitRows[i];
      unitIndexById[u.id] = i;
      units.add(
        ProductUnitDraft(
          id: u.id,
          name: u.name,
          factorMilli: u.factorMilli,
          sellingPrice: u.sellingPrice,
          branchSellingPrice: branchUnitPrices[u.id],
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

    final barcodes = <ProductBarcodeDraft>[
      for (final b in barcodeRows)
        ProductBarcodeDraft(
          barcode: b.barcode,
          productUnitId: b.productUnitId,
          unitIndex: b.productUnitId == null
              ? null
              : unitIndexById[b.productUnitId!],
          existingRevision: b.revision,
        ),
    ];

    return ProductEditRecord(
      id: row.id,
      revision: row.revision,
      name: row.name,
      nameEn: row.nameEn,
      categoryId: row.categoryId,
      baseUnitId: row.baseUnitId,
      sku: row.sku,
      sellingPrice: row.sellingPrice,
      costPrice: row.costPrice,
      vatRateBp: row.vatRateBp,
      minStockMilli: row.minStockMilli,
      trackStock: row.trackStock,
      allowNegativeStock: row.allowNegativeStock,
      isWeighed: row.isWeighed,
      isActive: row.isActive,
      branchBasePrice: branchBasePrice,
      branchBasePriceRevision: branchBasePriceRevision,
      branchUnitPriceRevisions: Map<String, int>.unmodifiable(
        branchUnitRevisions,
      ),
      units: List<ProductUnitDraft>.unmodifiable(units),
      barcodes: List<ProductBarcodeDraft>.unmodifiable(barcodes),
    );
  }

  /// Checks locally whether [rawBarcode] is already assigned to another active
  /// product in Drift. Returns the conflicting product's name if found.
  Future<String?> findConflictingBarcodeProductName(
    String rawBarcode, {
    String? excludingProductId,
  }) async {
    final normalized = normalizeBarcodeInput(rawBarcode);
    if (normalized.isEmpty) return null;

    final row =
        await (_db.select(_db.productBarcodes)..where(
              (t) => t.barcode.equals(normalized) & t.deletedAt.isNull(),
            ))
            .getSingleOrNull();
    if (row == null) return null;
    if (excludingProductId != null && row.productId == excludingProductId) {
      return null;
    }

    final product = await (_db.select(
      _db.products,
    )..where((t) => t.id.equals(row.productId))).getSingleOrNull();
    return product?.name ?? row.productId;
  }

  /// Creates or updates a product online via `upsertMaster`, followed by its
  /// `productBarcodes` and active-branch `productBranchPrices`, then mirrors
  /// server-confirmed rows into Drift in a single transaction.
  Future<SavedProductResult> saveProduct(
    ProductFormDraft draft, {
    String? branchId,
  }) async {
    // 1. Validate fields & integer invariants.
    final nameError = validateProductName(draft.name);
    if (nameError != null) {
      throw ProductIntegrityException(
        kind: ProductIntegrityErrorKind.invalidInput,
        messageAr: nameError,
      );
    }
    if (!isValidUlid(draft.baseUnitId)) {
      throw const ProductIntegrityException(
        kind: ProductIntegrityErrorKind.invalidInput,
        messageAr: 'اختر وحدة قياس أساسية صالحة.',
      );
    }
    if (draft.categoryId != null &&
        draft.categoryId!.isNotEmpty &&
        !isValidUlid(draft.categoryId!)) {
      throw const ProductIntegrityException(
        kind: ProductIntegrityErrorKind.invalidInput,
        messageAr: 'التصنيف المختار غير صالح.',
      );
    }
    if (draft.sellingPrice < 0) {
      throw const ProductIntegrityException(
        kind: ProductIntegrityErrorKind.invalidInput,
        messageAr: 'سعر البيع لا يمكن أن يكون سالباً.',
      );
    }
    if (draft.minStockMilli < 0) {
      throw const ProductIntegrityException(
        kind: ProductIntegrityErrorKind.invalidInput,
        messageAr: 'الحد الأدنى للمخزون لا يمكن أن يكون سالباً.',
      );
    }
    if (draft.branchBasePrice != null && draft.branchBasePrice! < 0) {
      throw const ProductIntegrityException(
        kind: ProductIntegrityErrorKind.invalidInput,
        messageAr: 'سعر الفرع لا يمكن أن يكون سالباً.',
      );
    }
    if (draft.units.length > maxProductUnitsCount) {
      throw const ProductIntegrityException(
        kind: ProductIntegrityErrorKind.invalidInput,
        messageAr: 'الحد الأقصى لوحدات العبوة هو $maxProductUnitsCount وحدة.',
      );
    }

    final seenUnitNames = <String>{};
    for (final unit in draft.units) {
      final err = validateProductUnit(unit);
      if (err != null) {
        throw ProductIntegrityException(
          kind: ProductIntegrityErrorKind.invalidInput,
          messageAr: err,
        );
      }
      final key = unit.name.trim().toLowerCase();
      if (!seenUnitNames.add(key)) {
        throw ProductIntegrityException(
          kind: ProductIntegrityErrorKind.invalidInput,
          messageAr: 'اسم وحدة العبوة "${unit.name.trim()}" مكرر.',
        );
      }
    }

    // 2. Validate & deduplicate barcodes locally before hitting the server.
    final isCreate = draft.id == null || draft.id!.isEmpty;
    final resolvedProductId = isCreate ? await _mintUlid() : draft.id!;
    if (!isValidUlid(resolvedProductId)) {
      throw const ProductIntegrityException(
        kind: ProductIntegrityErrorKind.invalidInput,
        messageAr: 'معرّف الصنف غير صالح.',
      );
    }

    final normalizedBarcodes = <_NormalizedBarcode>[];
    final seenBarcodes = <String>{};
    for (final entry in draft.barcodes) {
      final err = validateProductBarcode(entry.barcode);
      if (err != null) {
        throw ProductIntegrityException(
          kind: ProductIntegrityErrorKind.invalidInput,
          messageAr: err,
        );
      }
      final code = normalizeBarcodeInput(entry.barcode);
      if (!seenBarcodes.add(code)) {
        throw ProductIntegrityException(
          kind: ProductIntegrityErrorKind.duplicateBarcode,
          conflictingBarcode: code,
          messageAr: 'الباركود $code مكرر في نفس الصنف.',
        );
      }
      final conflictName = await findConflictingBarcodeProductName(
        code,
        excludingProductId: resolvedProductId,
      );
      if (conflictName != null) {
        throw ProductIntegrityException(
          kind: ProductIntegrityErrorKind.duplicateBarcode,
          conflictingBarcode: code,
          messageAr: 'الباركود $code مسجل بالفعل للصنف "$conflictName".',
        );
      }
      if (entry.unitIndex != null &&
          (entry.unitIndex! < 0 || entry.unitIndex! >= draft.units.length)) {
        throw const ProductIntegrityException(
          kind: ProductIntegrityErrorKind.invalidInput,
          messageAr: 'وحدة العبوة المرتبطة بالباركود غير صالحة.',
        );
      }
      normalizedBarcodes.add(
        _NormalizedBarcode(barcode: code, unitIndex: entry.unitIndex),
      );
    }

    // 3. Load existing local state for optimistic concurrency & diffs.
    final existingProduct = isCreate
        ? null
        : await (_db.select(
            _db.products,
          )..where((t) => t.id.equals(resolvedProductId))).getSingleOrNull();
    final existingBarcodes = isCreate
        ? const <ProductBarcodeRow>[]
        : await (_db.select(_db.productBarcodes)..where(
                (t) =>
                    t.productId.equals(resolvedProductId) &
                    t.deletedAt.isNull(),
              ))
              .get();
    final hasBranch = branchId != null && branchId.isNotEmpty;
    final existingBranchPrices = (!isCreate && hasBranch)
        ? await (_db.select(_db.productBranchPrices)..where(
                (t) =>
                    t.branchId.equals(branchId) &
                    t.productId.equals(resolvedProductId) &
                    t.deletedAt.isNull(),
              ))
              .get()
        : const <ProductBranchPriceRow>[];

    // 4. Mint monotonic ULIDs for any newly added packaging units.
    final resolvedUnits = <_ResolvedUnit>[];
    for (final unit in draft.units) {
      final unitId = (unit.id != null && unit.id!.isNotEmpty)
          ? unit.id!
          : await _mintUlid();
      if (!isValidUlid(unitId)) {
        throw const ProductIntegrityException(
          kind: ProductIntegrityErrorKind.invalidInput,
          messageAr: 'معرّف وحدة العبوة غير صالح.',
        );
      }
      resolvedUnits.add(
        _ResolvedUnit(
          id: unitId,
          name: unit.name.trim(),
          factorMilli: unit.factorMilli,
          sellingPrice: unit.sellingPrice,
          branchSellingPrice: unit.branchSellingPrice,
          isDefaultSale: unit.isDefaultSale,
          isDefaultPurchase: unit.isDefaultPurchase,
        ),
      );
    }

    final trimmedName = draft.name.trim();
    final normalizedNameEn =
        draft.nameEn == null || draft.nameEn!.trim().isEmpty
        ? null
        : draft.nameEn!.trim();
    final normalizedCategoryId =
        draft.categoryId == null || draft.categoryId!.trim().isEmpty
        ? null
        : draft.categoryId!.trim();
    final normalizedSku = draft.sku == null || draft.sku!.trim().isEmpty
        ? null
        : draft.sku!.trim();

    final resolvedExpectedRevision =
        draft.expectedRevision ?? (isCreate ? 0 : existingProduct?.revision);

    // 5. Upsert `products/{id}` online (never includes server-owned costPrice).
    final UpsertMasterResult productAck;
    try {
      productAck = await _client.upsert(
        collection: 'products',
        id: resolvedProductId,
        expectedRevision: resolvedExpectedRevision,
        data: <String, Object?>{
          'name': trimmedName,
          'nameEn': normalizedNameEn,
          'categoryId': normalizedCategoryId,
          'baseUnitId': draft.baseUnitId,
          'sku': normalizedSku,
          'sellingPrice': draft.sellingPrice,
          'vatRateBp': draft.vatRateBp,
          'minStockMilli': draft.minStockMilli,
          'trackStock': draft.trackStock,
          'allowNegativeStock': draft.allowNegativeStock,
          'isWeighed': draft.isWeighed,
          'isActive': draft.isActive,
          'units': <Map<String, Object?>>[
            for (final u in resolvedUnits)
              <String, Object?>{
                'id': u.id,
                'name': u.name,
                'factorMilli': u.factorMilli,
                'sellingPrice': u.sellingPrice,
                'isDefaultSale': u.isDefaultSale,
                'isDefaultPurchase': u.isDefaultPurchase,
              },
          ],
        },
      );
    } on UpsertMasterException catch (error) {
      if (error.kind == UpsertMasterErrorKind.revisionConflict) {
        await _notifyAfterMutationFailOpen();
      }
      rethrow;
    }

    // Mirror the ACKed `products` doc + wholesale `product_units` + FTS
    // immediately so partial failures in barcode/branch-price writes never
    // leave the local product revision stale on retry.
    final nowMs = _now();
    await _db.transaction(() async {
      final latest = await (_db.select(
        _db.products,
      )..where((t) => t.id.equals(resolvedProductId))).getSingleOrNull();
      if (latest == null || latest.revision < productAck.revision) {
        await _db
            .into(_db.products)
            .insertOnConflictUpdate(
              ProductsCompanion(
                id: Value(resolvedProductId),
                name: Value(trimmedName),
                nameEn: Value(normalizedNameEn),
                categoryId: Value(normalizedCategoryId),
                baseUnitId: Value(draft.baseUnitId),
                sku: Value(normalizedSku),
                sellingPrice: Value(draft.sellingPrice),
                costPrice: Value(latest?.costPrice ?? 0),
                vatRateBp: Value(draft.vatRateBp),
                minStockMilli: Value(draft.minStockMilli),
                trackStock: Value(draft.trackStock),
                allowNegativeStock: Value(draft.allowNegativeStock),
                isWeighed: Value(draft.isWeighed),
                isActive: Value(draft.isActive),
                revision: Value(productAck.revision),
                createdAt: Value(latest?.createdAt ?? nowMs),
                updatedAt: Value(nowMs),
                deletedAt: const Value(null),
              ),
            );

        // Replace `product_units` wholesale (`core-schema §3.4`).
        await (_db.delete(
          _db.productUnits,
        )..where((t) => t.productId.equals(resolvedProductId))).go();
        for (final u in resolvedUnits) {
          await _db
              .into(_db.productUnits)
              .insert(
                ProductUnitsCompanion.insert(
                  id: u.id,
                  productId: resolvedProductId,
                  name: u.name,
                  factorMilli: u.factorMilli,
                  sellingPrice: Value(u.sellingPrice),
                  isDefaultSale: Value(u.isDefaultSale),
                  isDefaultPurchase: Value(u.isDefaultPurchase),
                ),
              );
        }

        // Update local FTS5 index atomically.
        await _fts.upsertProduct(
          productId: resolvedProductId,
          name: trimmedName,
          nameEn: normalizedNameEn,
          sku: normalizedSku,
        );
      }
    });

    // 6. Sync `productBarcodes` delta online (upsert new/changed, tombstone
    //    removed), followed by active-branch `productBranchPrices`.
    //    Any already-ACKed barcodes/branch prices are mirrored into Drift
    //    even if a later write fails, and a `ProductPartialSaveException`
    //    carrying `(productId, revision, unitIds)` is thrown so the caller
    //    retries safely without creating a duplicate product or stale revision.
    final existingBarcodeByCode = <String, ProductBarcodeRow>{
      for (final b in existingBarcodes) b.barcode: b,
    };
    final desiredBarcodes = <_AckedBarcode>[];
    final tombstonedBarcodes = <_TombstonedBarcode>[];
    final ackedBranchPrices = <_AckedBranchPrice>[];
    final tombstonedBranchPriceIds = <String, int>{};
    final desiredCodeSet = <String>{};

    Future<void> mirrorAckedDependents() async {
      if (desiredBarcodes.isEmpty &&
          tombstonedBarcodes.isEmpty &&
          ackedBranchPrices.isEmpty &&
          tombstonedBranchPriceIds.isEmpty) {
        return;
      }
      await _db.transaction(() async {
        for (final b in desiredBarcodes) {
          final local = await (_db.select(
            _db.productBarcodes,
          )..where((t) => t.barcode.equals(b.barcode))).getSingleOrNull();
          if (local == null || local.revision < b.revision) {
            await _db
                .into(_db.productBarcodes)
                .insertOnConflictUpdate(
                  ProductBarcodesCompanion(
                    barcode: Value(b.barcode),
                    productId: Value(resolvedProductId),
                    productUnitId: Value(b.productUnitId),
                    revision: Value(b.revision),
                    createdAt: Value(local?.createdAt ?? b.createdAt),
                    updatedAt: Value(nowMs),
                    deletedAt: const Value(null),
                  ),
                );
          }
        }

        for (final t in tombstonedBarcodes) {
          final local = await (_db.select(
            _db.productBarcodes,
          )..where((c) => c.barcode.equals(t.barcode))).getSingleOrNull();
          if (local != null && local.revision < t.revision) {
            await (_db.update(
              _db.productBarcodes,
            )..where((c) => c.barcode.equals(t.barcode))).write(
              ProductBarcodesCompanion(
                revision: Value(t.revision),
                updatedAt: Value(nowMs),
                deletedAt: Value(nowMs),
              ),
            );
          }
        }

        for (final bp in ackedBranchPrices) {
          final local = await (_db.select(
            _db.productBranchPrices,
          )..where((c) => c.id.equals(bp.id))).getSingleOrNull();
          if (local == null || local.revision < bp.revision) {
            await _db
                .into(_db.productBranchPrices)
                .insertOnConflictUpdate(
                  ProductBranchPricesCompanion(
                    id: Value(bp.id),
                    branchId: Value(bp.branchId),
                    productId: Value(resolvedProductId),
                    productUnitId: Value(bp.productUnitId),
                    sellingPrice: Value(bp.sellingPrice),
                    revision: Value(bp.revision),
                    createdAt: Value(local?.createdAt ?? bp.createdAt),
                    updatedAt: Value(nowMs),
                    deletedAt: const Value(null),
                  ),
                );
          }
        }

        for (final entry in tombstonedBranchPriceIds.entries) {
          final local = await (_db.select(
            _db.productBranchPrices,
          )..where((c) => c.id.equals(entry.key))).getSingleOrNull();
          if (local != null && local.revision < entry.value) {
            await (_db.update(
              _db.productBranchPrices,
            )..where((c) => c.id.equals(entry.key))).write(
              ProductBranchPricesCompanion(
                revision: Value(entry.value),
                updatedAt: Value(nowMs),
                deletedAt: Value(nowMs),
              ),
            );
          }
        }
      });
    }

    try {
      for (final nb in normalizedBarcodes) {
        desiredCodeSet.add(nb.barcode);
        final targetUnitId = nb.unitIndex == null
            ? null
            : resolvedUnits[nb.unitIndex!].id;
        final existing = existingBarcodeByCode[nb.barcode];
        if (existing != null && existing.productUnitId == targetUnitId) {
          // Unchanged active barcode on this product.
          desiredBarcodes.add(
            _AckedBarcode(
              barcode: nb.barcode,
              productUnitId: targetUnitId,
              revision: existing.revision,
              createdAt: existing.createdAt,
            ),
          );
          continue;
        }
        final ack = await _client.upsert(
          collection: 'productBarcodes',
          id: nb.barcode,
          expectedRevision: existing?.revision,
          data: <String, Object?>{
            'productId': resolvedProductId,
            'productUnitId': targetUnitId,
          },
        );
        desiredBarcodes.add(
          _AckedBarcode(
            barcode: nb.barcode,
            productUnitId: targetUnitId,
            revision: ack.revision,
            createdAt: existing?.createdAt ?? nowMs,
          ),
        );
      }

      for (final existing in existingBarcodes) {
        if (!desiredCodeSet.contains(existing.barcode)) {
          final ack = await _client.tombstone(
            collection: 'productBarcodes',
            id: existing.barcode,
            expectedRevision: existing.revision,
          );
          tombstonedBarcodes.add(
            _TombstonedBarcode(
              barcode: existing.barcode,
              revision: ack.revision,
            ),
          );
        }
      }

      // 7. Sync active-branch `productBranchPrices` delta online.
      if (hasBranch) {
        final existingBpById = <String, ProductBranchPriceRow>{
          for (final bp in existingBranchPrices) bp.id: bp,
        };
        final desiredBpPrices = <String, ({String? unitId, int price})>{};
        if (draft.branchBasePrice != null) {
          desiredBpPrices['${branchId}_${resolvedProductId}_base'] = (
            unitId: null,
            price: draft.branchBasePrice!,
          );
        }
        for (final u in resolvedUnits) {
          if (u.branchSellingPrice != null) {
            desiredBpPrices['${branchId}_${resolvedProductId}_${u.id}'] = (
              unitId: u.id,
              price: u.branchSellingPrice!,
            );
          }
        }

        for (final entry in desiredBpPrices.entries) {
          final bpId = entry.key;
          final desired = entry.value;
          final existing = existingBpById[bpId];
          if (existing != null && existing.sellingPrice == desired.price) {
            continue;
          }
          final ack = await _client.upsert(
            collection: 'productBranchPrices',
            id: bpId,
            expectedRevision: existing?.revision,
            data: <String, Object?>{
              'branchId': branchId,
              'productId': resolvedProductId,
              'productUnitId': desired.unitId,
              'sellingPrice': desired.price,
            },
          );
          ackedBranchPrices.add(
            _AckedBranchPrice(
              id: bpId,
              branchId: branchId,
              productUnitId: desired.unitId,
              sellingPrice: desired.price,
              revision: ack.revision,
              createdAt: existing?.createdAt ?? nowMs,
            ),
          );
        }

        for (final existing in existingBranchPrices) {
          if (!desiredBpPrices.containsKey(existing.id)) {
            final ack = await _client.tombstone(
              collection: 'productBranchPrices',
              id: existing.id,
              expectedRevision: existing.revision,
            );
            tombstonedBranchPriceIds[existing.id] = ack.revision;
          }
        }
      }

      // 8. Mirror server-confirmed barcodes and branch prices into Drift.
      await mirrorAckedDependents();
    } on UpsertMasterException catch (error) {
      await mirrorAckedDependents();
      await _notifyAfterMutationFailOpen();
      throw ProductPartialSaveException(
        productId: resolvedProductId,
        revision: productAck.revision,
        unitIds: List<String>.unmodifiable(resolvedUnits.map((u) => u.id)),
        cause: error,
      );
    }

    await _notifyAfterMutationFailOpen();
    return SavedProductResult(
      productId: resolvedProductId,
      revision: productAck.revision,
      unitIds: List<String>.unmodifiable(resolvedUnits.map((u) => u.id)),
      barcodes: List<String>.unmodifiable(
        desiredBarcodes.map((b) => b.barcode),
      ),
    );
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
      // Background refresh is best-effort; never fail an ACKed write.
    }
  }
}

class _NormalizedBarcode {
  const new({required this.barcode, required this.unitIndex});
  final String barcode;
  final int? unitIndex;
}

class _ResolvedUnit {
  const new({
    required this.id,
    required this.name,
    required this.factorMilli,
    required this.sellingPrice,
    required this.branchSellingPrice,
    required this.isDefaultSale,
    required this.isDefaultPurchase,
  });

  final String id;
  final String name;
  final int factorMilli;
  final int? sellingPrice;
  final int? branchSellingPrice;
  final bool isDefaultSale;
  final bool isDefaultPurchase;
}

class _AckedBarcode {
  const new({
    required this.barcode,
    required this.productUnitId,
    required this.revision,
    required this.createdAt,
  });

  final String barcode;
  final String? productUnitId;
  final int revision;
  final int createdAt;
}

class _TombstonedBarcode {
  const new({required this.barcode, required this.revision});
  final String barcode;
  final int revision;
}

class _AckedBranchPrice {
  const new({
    required this.id,
    required this.branchId,
    required this.productUnitId,
    required this.sellingPrice,
    required this.revision,
    required this.createdAt,
  });

  final String id;
  final String branchId;
  final String? productUnitId;
  final int sellingPrice;
  final int revision;
  final int createdAt;
}
