import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/arabic_fts.dart';
import 'package:tashil_erp/core/database/sync_state_keys.dart';
import 'package:tashil_erp/core/sync/pull_models.dart';

/// Device-side reference and projection pull worker (`sync-strategy §4 & §5`,
/// `core-schema §5.4 & §6.3`, `docs/plan/steps/05-sync-engine.md` PR B,
/// `TAS2-78`).
///
/// Guarantees:
/// - Per-collection cursor `(updated_at, doc_id)` persisted in `sync_cursors`.
/// - Overlap window: every incremental pull queries from `cursor − 2 min` so
///   late-committed server writes inside the window are never missed.
/// - Pagination: pages of up to [pageSize] (`500`) committed transactionally
///   alongside cursor advancement so network loss mid-pull resumes cleanly.
/// - Conflict resolution: strictly revision-wins (`incoming.revision > local`).
/// - Tombstones: sets `deleted_at` (never hard-deletes reference rows) and
///   removes tombstoned products from `products_fts`.
/// - `product_units`: replaced wholesale per product on newer product revision.
/// - `stock_snapshot` (rebase, not replace — `core-schema §5.4`): updates
///   server quantity + `applied_seq = lastSeqByDevice[deviceId]` and compacts
///   only `local_stock_movements` with `device_seq <= applied_seq`, leaving all
///   unprojected local sales intact.
/// - Nightly full snapshot (24h interval) and automatic full-snapshot catch-up
///   when a revision gap is detected.
class PullWorker {
  new(
    this._db, {
    required this.source,
    ProductsFtsIndex? ftsIndex,
    DateTime Function()? now,
    this.pageSize = kPullPageSize,
    this.overlapWindowMs = kPullOverlapWindowMs,
    this.fullSnapshotIntervalMs = kFullSnapshotIntervalMs,
    this.autoFullSnapshotOnGap = true,
    this.maxPagesPerCollection = 200,
  }) : assert(pageSize >= 1 && pageSize <= 500, 'pageSize must be 1..500'),
       _fts = ftsIndex ?? ProductsFtsIndex(_db),
       _now = now ?? DateTime.now;

  final AppDatabase _db;
  final SyncPullSource source;
  final ProductsFtsIndex _fts;
  final DateTime Function() _now;
  final int pageSize;
  final int overlapWindowMs;
  final int fullSnapshotIntervalMs;
  final bool autoFullSnapshotOnGap;
  final int maxPagesPerCollection;

  Future<PullRunSummary>? _activeRun;

  /// Whether a pull cycle is currently executing.
  bool get isRunning => _activeRun != null;

  /// Reads the stored `(updated_at, doc_id)` cursor for [collection], or
  /// [PullCursor.initial] if never pulled.
  Future<PullCursor> readCursor(String collection) async {
    final row = await (_db.select(
      _db.syncCursors,
    )..where((t) => t.collection.equals(collection))).getSingleOrNull();
    if (row == null) return PullCursor.initial;
    return PullCursor(updatedAtMs: row.updatedAt, docId: row.docId);
  }

  /// Whether a nightly full snapshot is due based on
  /// `sync_state.last_full_snapshot_at`.
  Future<bool> isFullSnapshotDue() async {
    final nowMs = _now().toUtc().millisecondsSinceEpoch;
    final row =
        await (_db.select(_db.syncState)
              ..where((t) => t.key.equals(SyncStateKeys.lastFullSnapshotAt)))
            .getSingleOrNull();
    if (row == null) return true;
    final lastMs = int.tryParse(row.value) ?? 0;
    if (lastMs <= 0) return true;
    return nowMs - lastMs >= fullSnapshotIntervalMs;
  }

  /// Pulls all collections allowed by [enabledModules] for the activated
  /// device (`companyId`, `branchId`, `deviceId`).
  ///
  /// Concurrent calls share the active single-flight future.
  Future<PullRunSummary> pullAll({
    required String companyId,
    required String branchId,
    required String deviceId,
    required Set<String> enabledModules,
    bool forceFullSnapshot = false,
  }) {
    final existing = _activeRun;
    if (existing != null) return existing;

    final future = _runPullAll(
      companyId: companyId,
      branchId: branchId,
      deviceId: deviceId,
      enabledModules: enabledModules,
      forceFullSnapshot: forceFullSnapshot,
    );
    _activeRun = future;
    unawaited(
      future.whenComplete(() {
        if (identical(_activeRun, future)) {
          _activeRun = null;
        }
      }),
    );
    return future;
  }

  /// Pulls a single collection specified by [spec].
  Future<PullCollectionSummary> pullCollection({
    required String companyId,
    required String branchId,
    required String deviceId,
    required PullCollectionSpec spec,
    bool fullSnapshot = false,
  }) async {
    if (spec.queryMode == PullQueryMode.companyDoc) {
      return await _pullCompanyDoc(companyId: companyId, spec: spec);
    }
    if (spec.queryMode == PullQueryMode.singleBranchDoc) {
      return await _pullBranchDoc(
        companyId: companyId,
        branchId: branchId,
        spec: spec,
      );
    }

    final existingCursor = await readCursor(spec.collection);
    final windowStartMs = fullSnapshot
        ? 0
        : existingCursor.computeWindowStartMs(overlapWindowMs: overlapWindowMs);

    var pagesFetched = 0;
    var fetchedCount = 0;
    var appliedCount = 0;
    var skippedStaleCount = 0;
    var tombstoneCount = 0;
    var compactedMovementsCount = 0;
    var revisionGapDetected = false;
    var persistedCursor = existingCursor;
    PullCursor? pageAfterCursor;

    try {
      while (pagesFetched < maxPagesPerCollection) {
        final page = await source.fetchCollectionPage(
          companyId: companyId,
          spec: spec,
          branchId: branchId,
          windowStartUpdatedAtMs: windowStartMs,
          pageAfterCursor: pageAfterCursor,
          pageSize: pageSize,
        );
        pagesFetched++;
        fetchedCount += page.documents.length;

        final pageResult = await _applyPageInTransaction(
          spec: spec,
          branchId: branchId,
          deviceId: deviceId,
          documents: page.documents,
          existingCursor: persistedCursor,
          fullSnapshot: fullSnapshot,
        );

        appliedCount += pageResult.appliedCount;
        skippedStaleCount += pageResult.skippedStaleCount;
        tombstoneCount += pageResult.tombstoneCount;
        compactedMovementsCount += pageResult.compactedMovementsCount;
        if (pageResult.revisionGapDetected) {
          revisionGapDetected = true;
        }
        persistedCursor = pageResult.nextCursor;

        if (!page.hasMore || page.documents.isEmpty) {
          break;
        }
        final nextAfter = page.lastCursor ?? page.documents.last.cursor;
        if (pageAfterCursor != null &&
            nextAfter.compareTo(pageAfterCursor) <= 0) {
          // Guard against non-advancing cursor from a faulty transport.
          break;
        }
        pageAfterCursor = nextAfter;
      }

      return PullCollectionSummary(
        collection: spec.collection,
        pagesFetched: pagesFetched,
        fetchedCount: fetchedCount,
        appliedCount: appliedCount,
        skippedStaleCount: skippedStaleCount,
        tombstoneCount: tombstoneCount,
        compactedMovementsCount: compactedMovementsCount,
        revisionGapDetected: revisionGapDetected,
        finalCursor: persistedCursor,
      );
    } on Object catch (error) {
      return PullCollectionSummary(
        collection: spec.collection,
        pagesFetched: pagesFetched,
        fetchedCount: fetchedCount,
        appliedCount: appliedCount,
        skippedStaleCount: skippedStaleCount,
        tombstoneCount: tombstoneCount,
        compactedMovementsCount: compactedMovementsCount,
        revisionGapDetected: revisionGapDetected,
        finalCursor: persistedCursor,
        error: '$error',
      );
    }
  }

  Future<PullRunSummary> _runPullAll({
    required String companyId,
    required String branchId,
    required String deviceId,
    required Set<String> enabledModules,
    required bool forceFullSnapshot,
  }) async {
    final runFullSnapshot = forceFullSnapshot || await isFullSnapshotDue();
    final summaries = <PullCollectionSummary>[];
    final gappedSpecs = <PullCollectionSpec>[];

    for (final spec in kPullCollectionSpecs) {
      if (!enabledModules.contains(spec.requiredModule)) {
        continue;
      }
      final summary = await pullCollection(
        companyId: companyId,
        branchId: branchId,
        deviceId: deviceId,
        spec: spec,
        fullSnapshot: runFullSnapshot,
      );
      summaries.add(summary);
      if (!runFullSnapshot &&
          summary.succeeded &&
          summary.revisionGapDetected) {
        gappedSpecs.add(spec);
      }
    }

    var reconciledGap = false;
    if (autoFullSnapshotOnGap && gappedSpecs.isNotEmpty) {
      reconciledGap = true;
      for (final spec in gappedSpecs) {
        final fullSummary = await pullCollection(
          companyId: companyId,
          branchId: branchId,
          deviceId: deviceId,
          spec: spec,
          fullSnapshot: true,
        );
        final idx = summaries.indexWhere(
          (s) => s.collection == spec.collection,
        );
        if (idx >= 0) {
          summaries[idx] = fullSummary;
        }
      }
    }

    final nowMs = _now().toUtc().millisecondsSinceEpoch;
    final anyError = summaries.any((s) => !s.succeeded);
    if (!anyError) {
      await _db.transaction(() async {
        await _upsertSyncState(
          key: SyncStateKeys.lastPullAt,
          value: '$nowMs',
          updatedAtMs: nowMs,
        );
        if (runFullSnapshot) {
          await _upsertSyncState(
            key: SyncStateKeys.lastFullSnapshotAt,
            value: '$nowMs',
            updatedAtMs: nowMs,
          );
        }
      });
    }

    return PullRunSummary(
      collections: List<PullCollectionSummary>.unmodifiable(summaries),
      fullSnapshotRun: runFullSnapshot,
      fullSnapshotReconciledGap: reconciledGap,
    );
  }

  Future<PullCollectionSummary> _pullCompanyDoc({
    required String companyId,
    required PullCollectionSpec spec,
  }) async {
    try {
      final doc = await source.fetchCompanyDoc(companyId: companyId);
      if (doc == null) {
        return PullCollectionSummary(
          collection: spec.collection,
          pagesFetched: 1,
        );
      }

      var applied = 0;
      var skipped = 0;
      await _db.transaction(() async {
        final existing = await (_db.select(
          _db.company,
        )..where((t) => t.id.equals(doc.id))).getSingleOrNull();
        if (existing != null && doc.revision <= existing.revision) {
          skipped = 1;
          return;
        }
        await _upsertCompanyRow(doc);
        applied = 1;
      });

      return PullCollectionSummary(
        collection: spec.collection,
        pagesFetched: 1,
        fetchedCount: 1,
        appliedCount: applied,
        skippedStaleCount: skipped,
        finalCursor: doc.cursor,
      );
    } on Object catch (error) {
      return PullCollectionSummary(
        collection: spec.collection,
        error: '$error',
      );
    }
  }

  Future<PullCollectionSummary> _pullBranchDoc({
    required String companyId,
    required String branchId,
    required PullCollectionSpec spec,
  }) async {
    try {
      final doc = await source.fetchBranchDoc(
        companyId: companyId,
        branchId: branchId,
      );
      if (doc == null) {
        return PullCollectionSummary(
          collection: spec.collection,
          pagesFetched: 1,
        );
      }

      var applied = 0;
      var skipped = 0;
      var tombstones = 0;
      await _db.transaction(() async {
        final existing = await (_db.select(
          _db.branches,
        )..where((t) => t.id.equals(doc.id))).getSingleOrNull();
        if (existing != null && doc.revision <= existing.revision) {
          skipped = 1;
          return;
        }
        await _upsertBranchRow(doc);
        applied = 1;
        if (doc.isDeleted) tombstones = 1;
      });

      return PullCollectionSummary(
        collection: spec.collection,
        pagesFetched: 1,
        fetchedCount: 1,
        appliedCount: applied,
        skippedStaleCount: skipped,
        tombstoneCount: tombstones,
        finalCursor: doc.cursor,
      );
    } on Object catch (error) {
      return PullCollectionSummary(
        collection: spec.collection,
        error: '$error',
      );
    }
  }

  Future<_PageApplyResult> _applyPageInTransaction({
    required PullCollectionSpec spec,
    required String branchId,
    required String deviceId,
    required List<PullDocument> documents,
    required PullCursor existingCursor,
    required bool fullSnapshot,
  }) {
    return _db.transaction<_PageApplyResult>(() async {
      var appliedCount = 0;
      var skippedStaleCount = 0;
      var tombstoneCount = 0;
      var compactedMovementsCount = 0;
      var revisionGapDetected = false;
      var maxCursor = existingCursor;

      for (final doc in documents) {
        final outcome = await _applyDocument(
          spec: spec,
          branchId: branchId,
          deviceId: deviceId,
          doc: doc,
          detectGap: !fullSnapshot,
        );
        if (outcome.applied) {
          appliedCount++;
          if (doc.isDeleted) tombstoneCount++;
        } else {
          skippedStaleCount++;
        }
        compactedMovementsCount += outcome.compactedMovements;
        if (outcome.revisionGap) {
          revisionGapDetected = true;
        }
        if (doc.cursor.compareTo(maxCursor) > 0) {
          maxCursor = doc.cursor;
        }
      }

      if (maxCursor.compareTo(existingCursor) > 0) {
        await _db
            .into(_db.syncCursors)
            .insertOnConflictUpdate(
              SyncCursorsCompanion.insert(
                collection: spec.collection,
                updatedAt: Value(maxCursor.updatedAtMs),
                docId: Value(maxCursor.docId),
              ),
            );
      }

      return _PageApplyResult(
        appliedCount: appliedCount,
        skippedStaleCount: skippedStaleCount,
        tombstoneCount: tombstoneCount,
        compactedMovementsCount: compactedMovementsCount,
        revisionGapDetected: revisionGapDetected,
        nextCursor: maxCursor,
      );
    });
  }

  Future<_DocApplyOutcome> _applyDocument({
    required PullCollectionSpec spec,
    required String branchId,
    required String deviceId,
    required PullDocument doc,
    required bool detectGap,
  }) async {
    return await switch (spec.collection) {
      'roles' => _applyRole(doc, detectGap: detectGap),
      'members' => _applyMember(doc, detectGap: detectGap),
      'categories' => _applyCategory(doc, detectGap: detectGap),
      'units' => _applyUnit(doc, detectGap: detectGap),
      'products' => _applyProduct(doc, detectGap: detectGap),
      'productBarcodes' => _applyProductBarcode(doc, detectGap: detectGap),
      'productBranchPrices' => _applyProductBranchPrice(
        doc,
        fallbackBranchId: branchId,
        detectGap: detectGap,
      ),
      'customers' => _applyCustomer(doc, detectGap: detectGap),
      'suppliers' => _applySupplier(doc, detectGap: detectGap),
      'stockLevels' => _applyStockLevel(
        doc,
        fallbackBranchId: branchId,
        deviceId: deviceId,
        detectGap: detectGap,
      ),
      'partyBalances' => _applyPartyBalance(doc, detectGap: detectGap),
      _ => const _DocApplyOutcome(applied: false),
    };
  }

  Future<void> _upsertCompanyRow(PullDocument doc) async {
    final d = doc.data;
    await _db
        .into(_db.company)
        .insertOnConflictUpdate(
          CompanyCompanion.insert(
            id: doc.id,
            code: _readString(d['code']),
            legalName: _readString(d['legalName']),
            tradeName: _readString(d['tradeName']),
            taxRegistrationNo: Value(
              _readNullableString(d['taxRegistrationNo']),
            ),
            commercialRegisterNo: Value(
              _readNullableString(d['commercialRegisterNo']),
            ),
            addressJson: Value(_encodeNullableJson(d['address'])),
            status: Value(_readString(d['status'], fallback: 'active')),
            currency: Value(_readString(d['currency'], fallback: 'EGP')),
            timezone: Value(
              _readString(d['timezone'], fallback: 'Africa/Cairo'),
            ),
            pricesIncludeVat: Value(
              _readBool(d['pricesIncludeVat'], fallback: true),
            ),
            defaultVatRateBp: Value(
              _readInt(d['defaultVatRateBp'], fallback: 1400),
            ),
            maxOfflineHours: Value(
              _readInt(d['maxOfflineHours'], fallback: 24),
            ),
            databaseId: Value(
              _readString(d['databaseId'], fallback: '(default)'),
            ),
            receiptHeader: Value(_readNullableString(d['receiptHeader'])),
            receiptFooter: Value(_readNullableString(d['receiptFooter'])),
            revision: Value(doc.revision),
            createdAt: doc.createdAtMs,
            updatedAt: doc.updatedAtMs,
          ),
        );
  }

  Future<void> _upsertBranchRow(PullDocument doc) async {
    final d = doc.data;
    await _db
        .into(_db.branches)
        .insertOnConflictUpdate(
          BranchesCompanion.insert(
            id: doc.id,
            name: _readString(d['name']),
            code: _readString(d['code']),
            kind: Value(_readString(d['kind'], fallback: 'store')),
            addressJson: Value(_encodeNullableJson(d['address'])),
            etaBranchId: Value(_readNullableString(d['etaBranchId'])),
            phone: Value(_readNullableString(d['phone'])),
            isActive: Value(_readBool(d['isActive'], fallback: true)),
            revision: doc.revision,
            createdAt: doc.createdAtMs,
            updatedAt: doc.updatedAtMs,
            deletedAt: Value(doc.deletedAtMs),
          ),
        );
  }

  Future<_DocApplyOutcome> _applyRole(
    PullDocument doc, {
    required bool detectGap,
  }) async {
    final existing = await (_db.select(
      _db.roles,
    )..where((t) => t.id.equals(doc.id))).getSingleOrNull();
    if (existing != null && doc.revision <= existing.revision) {
      return const _DocApplyOutcome(applied: false);
    }
    final gap =
        detectGap && existing != null && doc.revision > existing.revision + 1;
    final d = doc.data;
    final perms = d['permissions'] is List
        ? (d['permissions']! as List).whereType<String>().toList(
            growable: false,
          )
        : const <String>[];
    await _db
        .into(_db.roles)
        .insertOnConflictUpdate(
          RolesCompanion.insert(
            id: doc.id,
            name: _readString(d['name']),
            nameEn: Value(_readNullableString(d['nameEn'])),
            isSystem: Value(_readBool(d['isSystem'])),
            permissionsJson: Value(jsonEncode(perms)),
            maxDiscountBp: Value(_readInt(d['maxDiscountBp'])),
            revision: doc.revision,
            createdAt: doc.createdAtMs,
            updatedAt: doc.updatedAtMs,
            deletedAt: Value(doc.deletedAtMs),
          ),
        );
    return _DocApplyOutcome(applied: true, revisionGap: gap);
  }

  Future<_DocApplyOutcome> _applyMember(
    PullDocument doc, {
    required bool detectGap,
  }) async {
    final existing = await (_db.select(
      _db.members,
    )..where((t) => t.id.equals(doc.id))).getSingleOrNull();
    if (existing != null && doc.revision <= existing.revision) {
      return const _DocApplyOutcome(applied: false);
    }
    final gap =
        detectGap && existing != null && doc.revision > existing.revision + 1;
    final d = doc.data;
    final branchIds = d['branchIds'] is List
        ? (d['branchIds']! as List).whereType<String>().toList(growable: false)
        : const <String>[];
    await _db
        .into(_db.members)
        .insertOnConflictUpdate(
          MembersCompanion.insert(
            id: doc.id,
            uid: Value(_readNullableString(d['uid'])),
            displayName: _readString(d['displayName']),
            phone: Value(_readNullableString(d['phone'])),
            roleId: _readString(d['roleId']),
            branchIdsJson: Value(jsonEncode(branchIds)),
            pinHash: Value(_readNullableString(d['pinHash'])),
            status: Value(_readString(d['status'], fallback: 'active')),
            revision: doc.revision,
            createdAt: doc.createdAtMs,
            updatedAt: doc.updatedAtMs,
            deletedAt: Value(doc.deletedAtMs),
          ),
        );
    return _DocApplyOutcome(applied: true, revisionGap: gap);
  }

  Future<_DocApplyOutcome> _applyCategory(
    PullDocument doc, {
    required bool detectGap,
  }) async {
    final existing = await (_db.select(
      _db.categories,
    )..where((t) => t.id.equals(doc.id))).getSingleOrNull();
    if (existing != null && doc.revision <= existing.revision) {
      return const _DocApplyOutcome(applied: false);
    }
    final gap =
        detectGap && existing != null && doc.revision > existing.revision + 1;
    final d = doc.data;
    await _db
        .into(_db.categories)
        .insertOnConflictUpdate(
          CategoriesCompanion.insert(
            id: doc.id,
            name: _readString(d['name']),
            parentId: Value(_readNullableString(d['parentId'])),
            sortOrder: Value(_readInt(d['sortOrder'])),
            isActive: Value(_readBool(d['isActive'], fallback: true)),
            revision: doc.revision,
            createdAt: doc.createdAtMs,
            updatedAt: doc.updatedAtMs,
            deletedAt: Value(doc.deletedAtMs),
          ),
        );
    return _DocApplyOutcome(applied: true, revisionGap: gap);
  }

  Future<_DocApplyOutcome> _applyUnit(
    PullDocument doc, {
    required bool detectGap,
  }) async {
    final existing = await (_db.select(
      _db.units,
    )..where((t) => t.id.equals(doc.id))).getSingleOrNull();
    if (existing != null && doc.revision <= existing.revision) {
      return const _DocApplyOutcome(applied: false);
    }
    final gap =
        detectGap && existing != null && doc.revision > existing.revision + 1;
    final d = doc.data;
    await _db
        .into(_db.units)
        .insertOnConflictUpdate(
          UnitsCompanion.insert(
            id: doc.id,
            name: _readString(d['name']),
            etaUnitCode: Value(_readNullableString(d['etaUnitCode'])),
            decimals: Value(_readInt(d['decimals'])),
            revision: doc.revision,
            createdAt: doc.createdAtMs,
            updatedAt: doc.updatedAtMs,
            deletedAt: Value(doc.deletedAtMs),
          ),
        );
    return _DocApplyOutcome(applied: true, revisionGap: gap);
  }

  Future<_DocApplyOutcome> _applyProduct(
    PullDocument doc, {
    required bool detectGap,
  }) async {
    final existing = await (_db.select(
      _db.products,
    )..where((t) => t.id.equals(doc.id))).getSingleOrNull();
    if (existing != null && doc.revision <= existing.revision) {
      return const _DocApplyOutcome(applied: false);
    }
    final gap =
        detectGap && existing != null && doc.revision > existing.revision + 1;
    final d = doc.data;
    final name = _readString(d['name']);
    final nameEn = _readNullableString(d['nameEn']);
    final sku = _readNullableString(d['sku']);

    await _db
        .into(_db.products)
        .insertOnConflictUpdate(
          ProductsCompanion.insert(
            id: doc.id,
            name: name,
            nameEn: Value(nameEn),
            categoryId: Value(_readNullableString(d['categoryId'])),
            baseUnitId: _readString(d['baseUnitId']),
            sku: Value(sku),
            sellingPrice: _readInt(d['sellingPrice']),
            costPrice: Value(_readInt(d['costPrice'])),
            vatRateBp: Value(_readNullableInt(d['vatRateBp'])),
            etaItemType: Value(_readNullableString(d['etaItemType'])),
            etaItemCode: Value(_readNullableString(d['etaItemCode'])),
            etaTaxType: Value(_readNullableString(d['etaTaxType'])),
            etaTaxSubtype: Value(_readNullableString(d['etaTaxSubtype'])),
            minStockMilli: Value(_readInt(d['minStockMilli'])),
            trackStock: Value(_readBool(d['trackStock'], fallback: true)),
            allowNegativeStock: Value(
              _readBool(d['allowNegativeStock'], fallback: true),
            ),
            isWeighed: Value(_readBool(d['isWeighed'])),
            isActive: Value(_readBool(d['isActive'], fallback: true)),
            revision: doc.revision,
            createdAt: doc.createdAtMs,
            updatedAt: doc.updatedAtMs,
            deletedAt: Value(doc.deletedAtMs),
          ),
        );

    // Replace `product_units` wholesale for this product (`05-sync-engine.md`).
    await (_db.delete(
      _db.productUnits,
    )..where((t) => t.productId.equals(doc.id))).go();

    if (!doc.isDeleted && d['units'] is List) {
      for (final rawUnit in d['units']! as List) {
        if (rawUnit is! Map) continue;
        final unitMap = rawUnit.cast<Object?, Object?>();
        final unitId = _readString(unitMap['id']);
        if (unitId.isEmpty) continue;
        await _db
            .into(_db.productUnits)
            .insert(
              ProductUnitsCompanion.insert(
                id: unitId,
                productId: doc.id,
                name: _readString(unitMap['name']),
                factorMilli: _readInt(unitMap['factorMilli'], fallback: 1000),
                sellingPrice: Value(_readNullableInt(unitMap['sellingPrice'])),
                isDefaultSale: Value(_readBool(unitMap['isDefaultSale'])),
                isDefaultPurchase: Value(
                  _readBool(unitMap['isDefaultPurchase']),
                ),
              ),
            );
      }
    }

    // Keep FTS5 product index synchronized with pulled catalog & tombstones.
    if (doc.isDeleted) {
      await _fts.removeProduct(doc.id);
    } else {
      await _fts.upsertProduct(
        productId: doc.id,
        name: name,
        nameEn: nameEn,
        sku: sku,
      );
    }

    return _DocApplyOutcome(applied: true, revisionGap: gap);
  }

  Future<_DocApplyOutcome> _applyProductBarcode(
    PullDocument doc, {
    required bool detectGap,
  }) async {
    final existing = await (_db.select(
      _db.productBarcodes,
    )..where((t) => t.barcode.equals(doc.id))).getSingleOrNull();
    if (existing != null && doc.revision <= existing.revision) {
      return const _DocApplyOutcome(applied: false);
    }
    final gap =
        detectGap && existing != null && doc.revision > existing.revision + 1;
    final d = doc.data;
    await _db
        .into(_db.productBarcodes)
        .insertOnConflictUpdate(
          ProductBarcodesCompanion.insert(
            barcode: doc.id,
            productId: _readString(d['productId']),
            productUnitId: Value(_readNullableString(d['productUnitId'])),
            revision: Value(doc.revision),
            createdAt: doc.createdAtMs,
            updatedAt: doc.updatedAtMs,
            deletedAt: Value(doc.deletedAtMs),
          ),
        );
    return _DocApplyOutcome(applied: true, revisionGap: gap);
  }

  Future<_DocApplyOutcome> _applyProductBranchPrice(
    PullDocument doc, {
    required String fallbackBranchId,
    required bool detectGap,
  }) async {
    final existing = await (_db.select(
      _db.productBranchPrices,
    )..where((t) => t.id.equals(doc.id))).getSingleOrNull();
    if (existing != null && doc.revision <= existing.revision) {
      return const _DocApplyOutcome(applied: false);
    }
    final gap =
        detectGap && existing != null && doc.revision > existing.revision + 1;
    final d = doc.data;
    await _db
        .into(_db.productBranchPrices)
        .insertOnConflictUpdate(
          ProductBranchPricesCompanion.insert(
            id: doc.id,
            branchId: _readString(d['branchId'], fallback: fallbackBranchId),
            productId: _readString(d['productId']),
            productUnitId: Value(_readNullableString(d['productUnitId'])),
            sellingPrice: _readInt(d['sellingPrice']),
            revision: doc.revision,
            createdAt: doc.createdAtMs,
            updatedAt: doc.updatedAtMs,
            deletedAt: Value(doc.deletedAtMs),
          ),
        );
    return _DocApplyOutcome(applied: true, revisionGap: gap);
  }

  Future<_DocApplyOutcome> _applyCustomer(
    PullDocument doc, {
    required bool detectGap,
  }) async {
    final existing = await (_db.select(
      _db.customers,
    )..where((t) => t.id.equals(doc.id))).getSingleOrNull();
    if (existing != null && doc.revision <= existing.revision) {
      return const _DocApplyOutcome(applied: false);
    }
    final gap =
        detectGap && existing != null && doc.revision > existing.revision + 1;
    final d = doc.data;
    await _db
        .into(_db.customers)
        .insertOnConflictUpdate(
          CustomersCompanion.insert(
            id: doc.id,
            name: _readString(d['name']),
            phone: _readString(d['phone']),
            buyerType: Value(_readString(d['buyerType'], fallback: 'P')),
            taxId: Value(_readNullableString(d['taxId'])),
            nationalId: Value(_readNullableString(d['nationalId'])),
            addressJson: Value(_encodeNullableJson(d['address'])),
            creditLimit: Value(_readInt(d['creditLimit'])),
            isActive: Value(_readBool(d['isActive'], fallback: true)),
            revision: doc.revision,
            createdAt: doc.createdAtMs,
            updatedAt: doc.updatedAtMs,
            deletedAt: Value(doc.deletedAtMs),
          ),
        );
    return _DocApplyOutcome(applied: true, revisionGap: gap);
  }

  Future<_DocApplyOutcome> _applySupplier(
    PullDocument doc, {
    required bool detectGap,
  }) async {
    final existing = await (_db.select(
      _db.suppliers,
    )..where((t) => t.id.equals(doc.id))).getSingleOrNull();
    if (existing != null && doc.revision <= existing.revision) {
      return const _DocApplyOutcome(applied: false);
    }
    final gap =
        detectGap && existing != null && doc.revision > existing.revision + 1;
    final d = doc.data;
    await _db
        .into(_db.suppliers)
        .insertOnConflictUpdate(
          SuppliersCompanion.insert(
            id: doc.id,
            name: _readString(d['name']),
            phone: _readString(d['phone']),
            taxId: Value(_readNullableString(d['taxId'])),
            addressJson: Value(_encodeNullableJson(d['address'])),
            isActive: Value(_readBool(d['isActive'], fallback: true)),
            revision: doc.revision,
            createdAt: doc.createdAtMs,
            updatedAt: doc.updatedAtMs,
            deletedAt: Value(doc.deletedAtMs),
          ),
        );
    return _DocApplyOutcome(applied: true, revisionGap: gap);
  }

  /// Rebases `stock_snapshot` from `stockLevels/{branchId}_{productId}` without
  /// deleting unprojected `local_stock_movements` (`core-schema §5.4`,
  /// `sync-strategy §5`).
  Future<_DocApplyOutcome> _applyStockLevel(
    PullDocument doc, {
    required String fallbackBranchId,
    required String deviceId,
    required bool detectGap,
  }) async {
    final d = doc.data;
    final parts = doc.id.split('_');
    final branchId = _readString(
      d['branchId'],
      fallback: parts.length >= 2 ? parts.first : fallbackBranchId,
    );
    final productId = _readString(
      d['productId'],
      fallback: parts.length >= 2 ? parts.sublist(1).join('_') : '',
    );
    if (branchId.isEmpty || productId.isEmpty) {
      return const _DocApplyOutcome(applied: false);
    }

    final existing =
        await (_db.select(_db.stockSnapshot)..where(
              (t) =>
                  t.branchId.equals(branchId) & t.productId.equals(productId),
            ))
            .getSingleOrNull();

    if (existing != null && doc.revision <= existing.revision) {
      return const _DocApplyOutcome(applied: false);
    }
    final gap =
        detectGap && existing != null && doc.revision > existing.revision + 1;

    final rawSeqMap = d['lastSeqByDevice'];
    var incomingAppliedSeq = 0;
    if (rawSeqMap is Map) {
      final rawSeq = rawSeqMap[deviceId];
      if (rawSeq is num) {
        incomingAppliedSeq = rawSeq.toInt();
      }
    }
    final effectiveAppliedSeq = existing == null
        ? incomingAppliedSeq
        : math.max(existing.appliedSeq, incomingAppliedSeq);

    await _db
        .into(_db.stockSnapshot)
        .insertOnConflictUpdate(
          StockSnapshotCompanion.insert(
            branchId: branchId,
            productId: productId,
            quantityMilli: Value(_readInt(d['quantityMilli'])),
            appliedSeq: Value(effectiveAppliedSeq),
            revision: Value(doc.revision),
            updatedAt: doc.updatedAtMs,
          ),
        );

    // Compact only local movements already folded into the server projection
    // (`device_seq <= effectiveAppliedSeq`); newer unsynced movements stay
    // intact so `StockReader.available()` rebases accurately.
    var compacted = 0;
    if (effectiveAppliedSeq > 0) {
      compacted =
          await (_db.delete(_db.localStockMovements)..where(
                (t) =>
                    t.branchId.equals(branchId) &
                    t.productId.equals(productId) &
                    t.deviceSeq.isSmallerOrEqualValue(effectiveAppliedSeq),
              ))
              .go();
    }

    return _DocApplyOutcome(
      applied: true,
      compactedMovements: compacted,
      revisionGap: gap,
    );
  }

  Future<_DocApplyOutcome> _applyPartyBalance(
    PullDocument doc, {
    required bool detectGap,
  }) async {
    final existing = await (_db.select(
      _db.partyBalances,
    )..where((t) => t.id.equals(doc.id))).getSingleOrNull();
    if (existing != null && doc.revision <= existing.revision) {
      return const _DocApplyOutcome(applied: false);
    }
    final gap =
        detectGap && existing != null && doc.revision > existing.revision + 1;
    final d = doc.data;
    final parts = doc.id.split('_');
    final partyType = _readString(
      d['partyType'],
      fallback: parts.isNotEmpty ? parts.first : 'customer',
    );
    final partyId = _readString(
      d['partyId'],
      fallback: parts.length >= 2 ? parts.sublist(1).join('_') : doc.id,
    );

    await _db
        .into(_db.partyBalances)
        .insertOnConflictUpdate(
          PartyBalancesCompanion.insert(
            id: doc.id,
            partyType: partyType,
            partyId: partyId,
            balance: Value(_readInt(d['balance'])),
            revision: Value(doc.revision),
            updatedAt: doc.updatedAtMs,
          ),
        );
    return _DocApplyOutcome(applied: true, revisionGap: gap);
  }

  Future<void> _upsertSyncState({
    required String key,
    required String value,
    required int updatedAtMs,
  }) async {
    await _db
        .into(_db.syncState)
        .insertOnConflictUpdate(
          SyncStateCompanion.insert(
            key: key,
            value: value,
            updatedAt: updatedAtMs,
          ),
        );
  }

  static String _readString(Object? value, {String fallback = ''}) =>
      value is String ? value : fallback;

  static String? _readNullableString(Object? value) =>
      value is String && value.isNotEmpty ? value : null;

  static int _readInt(Object? value, {int fallback = 0}) =>
      value is num ? value.toInt() : fallback;

  static int? _readNullableInt(Object? value) =>
      value is num ? value.toInt() : null;

  static bool _readBool(Object? value, {bool fallback = false}) =>
      value is bool ? value : fallback;

  static String? _encodeNullableJson(Object? value) {
    if (value == null) return null;
    if (value is String) return value.isEmpty ? null : value;
    return jsonEncode(value);
  }
}

class _PageApplyResult {
  const new({
    required this.appliedCount,
    required this.skippedStaleCount,
    required this.tombstoneCount,
    required this.compactedMovementsCount,
    required this.revisionGapDetected,
    required this.nextCursor,
  });

  final int appliedCount;
  final int skippedStaleCount;
  final int tombstoneCount;
  final int compactedMovementsCount;
  final bool revisionGapDetected;
  final PullCursor nextCursor;
}

class _DocApplyOutcome {
  const new({
    required this.applied,
    this.compactedMovements = 0,
    this.revisionGap = false,
  });

  final bool applied;
  final int compactedMovements;
  final bool revisionGap;
}
