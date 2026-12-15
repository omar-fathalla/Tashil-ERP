import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/arabic_fts.dart';
import 'package:tashil_erp/core/database/document_committer.dart';
import 'package:tashil_erp/core/database/outbox_writer.dart';
import 'package:tashil_erp/core/database/sync_state_keys.dart';
import 'package:tashil_erp/core/ids/ulid_factory.dart';
import 'package:tashil_erp/core/sync/master_data_client.dart';
import 'package:tashil_erp/features/products/domain/product_form_models.dart';
import 'package:tashil_erp/features/products/domain/product_search_models.dart';

/// Reference repository for creating and editing products, their packaging
/// `units[]`, `productBarcodes`, and per-branch `productBranchPrices`
/// (`TAS2-8`, `TAS2-116`, Decision #23, `core-schema §3`).
///
/// Architectural contract:
/// - Online edits and creates go through [MasterDataClient] (`upsertMaster`).
/// - Offline product creation (`createProductOffline`, Decision #23) saves the
///   new product + units + barcodes locally as **pending** (`revision = 0`),
///   indexes it in `products_fts`, and enqueues one `product_create` outbox
///   row in **one Drift transaction** so it is immediately usable offline.
/// - Products are NEVER deleted from the device UI — only deactivated via
///   `isActive = false` (pending unconfirmed copies may be discarded only when
///   resolving a server duplicate-barcode conflict via
///   [resolvePendingProductConflict]).
/// - `costPrice` is server-computed (weighted average from receiving) and is
///   never sent by clients.
class ProductRepository {
  new(
    this._db, {
    required this._client,
    OutboxWriter? outboxWriter,
    int Function()? now,
    this._ulidFactory,
    this.onAfterMutation,
    this.onAfterOutboxWrite,
  }) : _outboxWriter = outboxWriter ?? OutboxWriter(_db),
       _now = now ?? _defaultNowMs,
       _fts = ProductsFtsIndex(_db);

  final AppDatabase _db;
  final MasterDataClient _client;
  final OutboxWriter _outboxWriter;
  final int Function() _now;
  final ProductsFtsIndex _fts;
  UlidFactory? _ulidFactory;

  /// Optional fail-open callback invoked after an ACKed online write or
  /// revision conflict (typically `syncLifecycleProvider.triggerPull()`).
  final Future<void> Function()? onAfterMutation;

  /// Optional fail-open callback invoked after an offline `product_create`
  /// outbox row commits (typically
  /// `pushSyncSchedulerProvider.triggerIfPending()`).
  final Future<void> Function()? onAfterOutboxWrite;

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
  /// product in Drift. Returns structured [BarcodeConflictInfo] (existing ID,
  /// name, and selling price in integer piastres) if found (`TAS2-116`).
  Future<BarcodeConflictInfo?> findConflictingBarcode(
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

    final product =
        await (_db.select(_db.products)
              ..where((t) => t.id.equals(row.productId) & t.deletedAt.isNull()))
            .getSingleOrNull();
    if (product == null) return null;

    return BarcodeConflictInfo(
      barcode: normalized,
      existingProductId: product.id,
      existingProductName: product.name,
      existingSellingPrice: product.sellingPrice,
    );
  }

  /// Checks locally whether [rawBarcode] is already assigned to another active
  /// product in Drift. Returns the conflicting product's name if found.
  Future<String?> findConflictingBarcodeProductName(
    String rawBarcode, {
    String? excludingProductId,
  }) async {
    final conflict = await findConflictingBarcode(
      rawBarcode,
      excludingProductId: excludingProductId,
    );
    return conflict?.existingProductName;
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
      final conflict = await findConflictingBarcode(
        code,
        excludingProductId: resolvedProductId,
      );
      if (conflict != null) {
        throw ProductIntegrityException(
          kind: ProductIntegrityErrorKind.duplicateBarcode,
          conflictingBarcode: code,
          barcodeConflict: conflict,
          messageAr:
              'الباركود $code مسجل بالفعل للصنف '
              '"${conflict.existingProductName}".',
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

  /// Creates a new product offline (or before device activation) by saving it
  /// locally as **pending** (`revision = 0`) and queueing one `product_create`
  /// outbox row in ONE Drift transaction (`TAS2-116`, Decision #23).
  ///
  /// The product is immediately searchable, sellable in POS, and printable for
  /// barcode labels. When connectivity returns, `syncPush` confirms it on the
  /// server (`revision = 1`) or returns a typed duplicate-barcode conflict.
  Future<SavedProductResult> createProductOffline(
    ProductFormDraft draft, {
    required String createdBy,
    String? deviceId,
    String? branchId,
  }) async {
    // 1. Validate fields & integer invariants (identical to online save).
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

    final resolvedProductId = (draft.id != null && draft.id!.isNotEmpty)
        ? draft.id!
        : await _mintUlid();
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
      final conflict = await findConflictingBarcode(
        code,
        excludingProductId: resolvedProductId,
      );
      if (conflict != null) {
        throw ProductIntegrityException(
          kind: ProductIntegrityErrorKind.duplicateBarcode,
          conflictingBarcode: code,
          barcodeConflict: conflict,
          messageAr:
              'الباركود $code مسجل بالفعل للصنف '
              '"${conflict.existingProductName}".',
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
    final nowMs = _now();

    final outboxPayload = <String, Object?>{
      'id': resolvedProductId,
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
      'barcodes': <Map<String, Object?>>[
        for (final b in normalizedBarcodes)
          <String, Object?>{
            'barcode': b.barcode,
            'productUnitId': b.unitIndex == null
                ? null
                : resolvedUnits[b.unitIndex!].id,
          },
      ],
      'createdBy': createdBy,
      if (deviceId != null && deviceId.isNotEmpty) 'deviceId': deviceId,
      if (branchId != null && branchId.isNotEmpty) 'branchId': branchId,
      'deviceTime': nowMs,
    };

    // 2. Persist pending product (`revision = 0`) + units + barcodes + FTS +
    //    one `sync_outbox` row atomically in a single Drift transaction.
    await _db.transaction(() async {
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
              costPrice: const Value(0),
              vatRateBp: Value(draft.vatRateBp),
              minStockMilli: Value(draft.minStockMilli),
              trackStock: Value(draft.trackStock),
              allowNegativeStock: Value(draft.allowNegativeStock),
              isWeighed: Value(draft.isWeighed),
              isActive: Value(draft.isActive),
              revision: const Value(0),
              createdAt: Value(nowMs),
              updatedAt: Value(nowMs),
              deletedAt: const Value(null),
            ),
          );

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

      for (final b in normalizedBarcodes) {
        final unitId = b.unitIndex == null
            ? null
            : resolvedUnits[b.unitIndex!].id;
        await _db
            .into(_db.productBarcodes)
            .insertOnConflictUpdate(
              ProductBarcodesCompanion(
                barcode: Value(b.barcode),
                productId: Value(resolvedProductId),
                productUnitId: Value(unitId),
                revision: const Value(0),
                createdAt: Value(nowMs),
                updatedAt: Value(nowMs),
                deletedAt: const Value(null),
              ),
            );
      }

      await _fts.upsertProduct(
        productId: resolvedProductId,
        name: trimmedName,
        nameEn: normalizedNameEn,
        sku: normalizedSku,
      );

      await _outboxWriter.writeInTransaction(
        docType: 'product_create',
        collection: 'products',
        docId: resolvedProductId,
        buildPayload: (seq) => <String, Object?>{
          ...outboxPayload,
          'deviceSeq': seq,
        },
        createdAtMs: nowMs,
      );
    });

    await _notifyAfterOutboxWriteFailOpen();
    return SavedProductResult(
      productId: resolvedProductId,
      revision: 0,
      unitIds: List<String>.unmodifiable(resolvedUnits.map((u) => u.id)),
      barcodes: List<String>.unmodifiable(
        normalizedBarcodes.map((b) => b.barcode),
      ),
      queuedOffline: true,
    );
  }

  /// Resolves a duplicate-barcode conflict for a pending local product
  /// (`revision == 0`) after the user edits [existingProductId] (`TAS2-116`):
  ///
  /// Note: `stock_snapshot` is server-projected (`PullWorker`-only) and never
  /// exists for an unconfirmed `revision == 0` pending product.
  ///
  /// In ONE Drift transaction:
  /// 1. Maps each pending packaging unit (`product_units`) to the matching
  ///    packaging unit on [existingProductId] (same `factorMilli`, preferring
  ///    matching name) or `null` (existing product's base unit).
  /// 2. Re-points local references (`local_stock_movements` via
  ///    [DocumentCommitter], `stock_count_drafts`, `stock_alerts`, and any
  ///    unsent local `opening_balances` / `stock_counts` / `stock_waste`
  ///    documents) from [pendingProductId] to [existingProductId].
  /// 3. Re-points all held-back **unsent** (`pending`) `sync_outbox` payloads
  ///    via [OutboxWriter.repointPendingProductInTransaction], recomputing
  ///    hashes and re-linking `prev_hash` across unsent rows so the server
  ///    projector applies those documents to [existingProductId].
  /// 4. Discards the pending local product row (`revision == 0`), its pending
  ///    barcodes (`revision == 0`), packaging units, and FTS entry.
  /// 5. Marks the `sync_outbox` `product_create` row as resolved (`synced`)
  ///    while preserving `seq` and `prev_hash` chain integrity.
  Future<void> resolvePendingProductConflict({
    required String pendingProductId,
    required String existingProductId,
  }) async {
    if (pendingProductId == existingProductId) return;
    final nowMs = _now();

    await _db.transaction(() async {
      // 0. Build pending -> existing packaging unit ID mapping before deleting
      //    pending `product_units`.
      final pendingUnits = await (_db.select(
        _db.productUnits,
      )..where((t) => t.productId.equals(pendingProductId))).get();
      final existingUnits = await (_db.select(
        _db.productUnits,
      )..where((t) => t.productId.equals(existingProductId))).get();
      final unitIdMap = <String, String?>{};
      for (final pu in pendingUnits) {
        final normalizedName = pu.name.trim().toLowerCase();
        ProductUnitRow? match;
        for (final eu in existingUnits) {
          if (eu.factorMilli != pu.factorMilli) continue;
          match ??= eu;
          if (eu.name.trim().toLowerCase() == normalizedName) {
            match = eu;
            break;
          }
        }
        unitIdMap[pu.id] = match?.id;
      }

      // 1. Re-point local stock movements via DocumentCommitter
      //    (`AGENTS.md` #8).
      await DocumentCommitter.repointLocalMovementsProductInTransaction(
        _db,
        fromProductId: pendingProductId,
        toProductId: existingProductId,
      );

      // 2. Re-point any open local stock-count drafts (`items_json`).
      final drafts = await _db.select(_db.stockCountDrafts).get();
      for (final draft in drafts) {
        if (!draft.itemsJson.contains(pendingProductId) &&
            !unitIdMap.keys.any(draft.itemsJson.contains)) {
          continue;
        }
        try {
          final decoded = jsonDecode(draft.itemsJson);
          if (decoded is! List) continue;
          final byProductId = <String, Map<String, Object?>>{};
          var changed = false;
          for (final rawItem in decoded) {
            if (rawItem is! Map) continue;
            final item = Map<String, Object?>.of(
              rawItem.cast<String, Object?>(),
            );
            final pid = item['productId'] as String?;
            if (pid == null) continue;
            final targetPid = pid == pendingProductId ? existingProductId : pid;
            if (pid == pendingProductId) {
              changed = true;
              item['productId'] = existingProductId;
            }
            final rawUnitId = item['productUnitId'];
            if (rawUnitId is String && unitIdMap.containsKey(rawUnitId)) {
              item['productUnitId'] = unitIdMap[rawUnitId];
              changed = true;
            }
            final prev = byProductId[targetPid];
            if (prev != null) {
              final prevCounted = (prev['countedMilli'] as num?)?.toInt() ?? 0;
              final curCounted = (item['countedMilli'] as num?)?.toInt() ?? 0;
              prev['countedMilli'] = prevCounted + curCounted;
              prev['updatedAt'] = nowMs;
            } else {
              byProductId[targetPid] = item;
            }
          }
          if (changed) {
            await (_db.update(
              _db.stockCountDrafts,
            )..where((t) => t.id.equals(draft.id))).write(
              StockCountDraftsCompanion(
                itemsJson: Value(jsonEncode(byProductId.values.toList())),
                updatedAt: Value(nowMs),
              ),
            );
          }
        } on Object {
          // Skip malformed draft JSON without aborting resolution.
        }
      }

      // 3. Re-point or deduplicate local `stock_alerts`.
      final pendingAlerts = await (_db.select(
        _db.stockAlerts,
      )..where((t) => t.productId.equals(pendingProductId))).get();
      for (final alert in pendingAlerts) {
        final existingAlert =
            await (_db.select(_db.stockAlerts)..where(
                  (t) =>
                      t.branchId.equals(alert.branchId) &
                      t.productId.equals(existingProductId),
                ))
                .getSingleOrNull();
        if (existingAlert != null) {
          await (_db.delete(
            _db.stockAlerts,
          )..where((t) => t.id.equals(alert.id))).go();
        } else {
          await (_db.update(
            _db.stockAlerts,
          )..where((t) => t.id.equals(alert.id))).write(
            StockAlertsCompanion(
              productId: Value(existingProductId),
              updatedAt: Value(nowMs),
            ),
          );
        }
      }

      // 4. Re-point held-back unsent (`pending`) outbox rows & re-link hashes.
      await _outboxWriter.repointPendingProductInTransaction(
        pendingProductId: pendingProductId,
        existingProductId: existingProductId,
        unitIdMap: unitIdMap,
      );

      // 5. Mirror re-pointed IDs in unsent local inventory document tables.
      await _repointUnsentLocalDocuments(
        pendingProductId: pendingProductId,
        existingProductId: existingProductId,
        unitIdMap: unitIdMap,
      );

      // 6. Discard the local pending copy ONLY if it is still unconfirmed
      //    (`revision == 0`).
      final pendingProduct =
          await (_db.select(_db.products)..where(
                (t) => t.id.equals(pendingProductId) & t.revision.equals(0),
              ))
              .getSingleOrNull();
      if (pendingProduct != null) {
        await (_db.delete(_db.productBarcodes)..where(
              (t) =>
                  t.productId.equals(pendingProductId) & t.revision.equals(0),
            ))
            .go();
        await (_db.delete(
          _db.productUnits,
        )..where((t) => t.productId.equals(pendingProductId))).go();
        await (_db.delete(_db.productBranchPrices)..where(
              (t) =>
                  t.productId.equals(pendingProductId) & t.revision.equals(0),
            ))
            .go();
        await _fts.removeProduct(pendingProductId);
        await (_db.delete(_db.products)..where(
              (t) => t.id.equals(pendingProductId) & t.revision.equals(0),
            ))
            .go();
      }

      // 7. Mark the `product_create` outbox row as resolved while preserving
      //    `seq` and `prev_hash` chain continuity.
      await (_db.update(_db.syncOutbox)..where(
            (t) =>
                t.collection.equals('products') &
                t.docId.equals(pendingProductId) &
                t.status.isIn(const <String>['poison', 'pending', 'failed']),
          ))
          .write(
            SyncOutboxCompanion(
              status: const Value('synced'),
              ackedAt: Value(nowMs),
              nextAttemptAt: const Value(null),
              lastError: Value('resolved_to:$existingProductId'),
            ),
          );
    });

    // Wake PushSyncScheduler so any held-back outbox rows (now pointing to
    // `existingProductId`) push immediately.
    await _notifyAfterOutboxWriteFailOpen();
  }

  Future<void> _repointUnsentLocalDocuments({
    required String pendingProductId,
    required String existingProductId,
    required Map<String, String?> unitIdMap,
  }) async {
    String? rewriteLinesJson(String rawJson) {
      if (!rawJson.contains(pendingProductId) &&
          !unitIdMap.keys.any(rawJson.contains)) {
        return null;
      }
      try {
        final decoded = jsonDecode(rawJson);
        if (decoded is! List) return null;
        var changed = false;
        final out = <Object?>[];
        for (final raw in decoded) {
          if (raw is! Map) {
            out.add(raw);
            continue;
          }
          final map = Map<String, Object?>.of(raw.cast<String, Object?>());
          if (map['productId'] == pendingProductId) {
            map['productId'] = existingProductId;
            changed = true;
          }
          final rawUnitId = map['productUnitId'];
          if (rawUnitId is String && unitIdMap.containsKey(rawUnitId)) {
            map['productUnitId'] = unitIdMap[rawUnitId];
            changed = true;
          }
          out.add(map);
        }
        return changed ? jsonEncode(out) : null;
      } on Object {
        return null;
      }
    }

    final openings = await (_db.select(
      _db.openingBalances,
    )..where((t) => t.syncStatus.equals('pending'))).get();
    for (final row in openings) {
      final updated = rewriteLinesJson(row.linesJson);
      if (updated != null) {
        await (_db.update(_db.openingBalances)
              ..where((t) => t.id.equals(row.id)))
            .write(OpeningBalancesCompanion(linesJson: Value(updated)));
      }
    }

    final counts = await (_db.select(
      _db.stockCounts,
    )..where((t) => t.syncStatus.equals('pending'))).get();
    for (final row in counts) {
      final updated = rewriteLinesJson(row.linesJson);
      if (updated != null) {
        await (_db.update(_db.stockCounts)..where((t) => t.id.equals(row.id)))
            .write(StockCountsCompanion(linesJson: Value(updated)));
      }
    }

    final wastes = await (_db.select(
      _db.stockWaste,
    )..where((t) => t.syncStatus.equals('pending'))).get();
    for (final row in wastes) {
      final updated = rewriteLinesJson(row.linesJson);
      if (updated != null) {
        await (_db.update(_db.stockWaste)..where((t) => t.id.equals(row.id)))
            .write(StockWasteCompanion(linesJson: Value(updated)));
      }
    }

    final pendingPurchases = await (_db.select(
      _db.purchases,
    )..where((t) => t.syncStatus.equals('pending'))).get();
    for (final row in pendingPurchases) {
      final updated = rewriteLinesJson(row.linesJson);
      if (updated != null) {
        await (_db.update(_db.purchases)..where((t) => t.id.equals(row.id)))
            .write(PurchasesCompanion(linesJson: Value(updated)));
      }
    }

    final pendingPurchaseVoids = await (_db.select(
      _db.purchaseVoids,
    )..where((t) => t.syncStatus.equals('pending'))).get();
    for (final row in pendingPurchaseVoids) {
      final updated = rewriteLinesJson(row.linesJson);
      if (updated != null) {
        await (_db.update(_db.purchaseVoids)..where((t) => t.id.equals(row.id)))
            .write(PurchaseVoidsCompanion(linesJson: Value(updated)));
      }
    }

    final pendingPurchaseReturns = await (_db.select(
      _db.purchaseReturns,
    )..where((t) => t.syncStatus.equals('pending'))).get();
    for (final row in pendingPurchaseReturns) {
      final updated = rewriteLinesJson(row.linesJson);
      if (updated != null) {
        await (_db.update(_db.purchaseReturns)
              ..where((t) => t.id.equals(row.id)))
            .write(PurchaseReturnsCompanion(linesJson: Value(updated)));
      }
    }

    final pDrafts = await _db.select(_db.purchaseDrafts).get();
    for (final row in pDrafts) {
      final updated = rewriteLinesJson(row.linesJson);
      if (updated != null) {
        await (_db.update(_db.purchaseDrafts)
              ..where((t) => t.id.equals(row.id)))
            .write(PurchaseDraftsCompanion(linesJson: Value(updated)));
      }
    }
  }

  /// Watches unresolved offline product duplicate-barcode conflicts from
  /// `sync_outbox` (`status == 'poison'`, `collection == 'products'`).
  Stream<List<PendingProductConflict>> watchPendingProductConflicts() {
    final query = _db.select(_db.syncOutbox)
      ..where(
        (t) => t.collection.equals('products') & t.status.equals('poison'),
      )
      ..orderBy([(t) => OrderingTerm.desc(t.seq)]);
    return query.watch().map((rows) {
      final out = <PendingProductConflict>[];
      for (final row in rows) {
        final conflict = BarcodeConflictInfo.tryDecodeOutboxReason(
          row.lastError,
        );
        if (conflict == null) continue;
        var pendingName = row.docId;
        try {
          final decoded = jsonDecode(row.payloadJson);
          if (decoded is Map && decoded['name'] is String) {
            final trimmed = (decoded['name'] as String).trim();
            if (trimmed.isNotEmpty) pendingName = trimmed;
          }
        } on Object {
          // Fall back to docId.
        }
        out.add(
          PendingProductConflict(
            outboxSeq: row.seq,
            pendingProductId: row.docId,
            pendingProductName: pendingName,
            conflict: conflict,
            createdAtMs: row.createdAt,
          ),
        );
      }
      return List<PendingProductConflict>.unmodifiable(out);
    });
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

  Future<void> _notifyAfterOutboxWriteFailOpen() async {
    final callback = onAfterOutboxWrite;
    if (callback == null) return;
    try {
      await callback();
    } on Object {
      // Background push trigger is best-effort; outbox row is already durable.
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
