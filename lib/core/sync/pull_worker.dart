import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/arabic_fts.dart';
import 'package:tashil_erp/core/database/sync_state_keys.dart';
import 'package:tashil_erp/core/sync/branch_directory_client.dart';
import 'package:tashil_erp/core/sync/firestore_pull_source.dart';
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
///   Normal multi-edit revision jumps (e.g. rev 1 → rev 5) apply directly
///   without triggering a full snapshot.
/// - Strict integer validation: non-integral money/quantity/integer fields
///   (e.g. `35.5` from legacy/console edits) are never silently truncated —
///   the malformed document is skipped, counted, and reported via
///   [onInvalidDocument].
/// - Tombstones: sets `deleted_at` (never hard-deletes reference rows) and
///   removes tombstoned products from `products_fts`.
/// - `product_units`: replaced wholesale per product on newer product revision.
/// - `stock_snapshot` (rebase, not replace — `core-schema §5.4`): updates
///   server quantity + `applied_seq = lastSeqByDevice[deviceId]` and compacts
///   only `local_stock_movements` with `device_seq <= applied_seq`, leaving all
///   unprojected local sales intact.
/// - Per-collection nightly full-snapshot tracking
///   (`last_full_snapshot_at:<collection>`) so one failing collection never
///   forces re-snapshotting healthy collections or freezes `last_pull_at`.
/// - Automatic full-snapshot recovery only on genuine cursor/revision
///   corruption (future cursor ahead of clock + overlap, or local reference
///   revision higher than server's) — never on projection collections.
class PullWorker {
  new(
    this._db, {
    required this.source,
    this.branchDirectoryClient,
    ProductsFtsIndex? ftsIndex,
    PartiesFtsIndex? partiesFtsIndex,
    DateTime Function()? now,
    this.onInvalidDocument,
    this.onRefreshDeviceClaims,
    this.pageSize = kPullPageSize,
    this.overlapWindowMs = kPullOverlapWindowMs,
    this.fullSnapshotIntervalMs = kFullSnapshotIntervalMs,
    this.branchDirectoryRefreshIntervalMs = 15 * 60 * 1000,
    this.autoFullSnapshotOnAnomaly = true,
    this.maxPagesPerCollection = 200,
  }) : assert(pageSize >= 1 && pageSize <= 500, 'pageSize must be 1..500'),
       _fts = ftsIndex ?? ProductsFtsIndex(_db),
       _partiesFts = partiesFtsIndex ?? PartiesFtsIndex(_db),
       _now = now ?? DateTime.now;

  final AppDatabase _db;
  final SyncPullSource source;
  final CompanyBranchDirectoryClient? branchDirectoryClient;
  final ProductsFtsIndex _fts;
  final PartiesFtsIndex _partiesFts;
  final DateTime Function() _now;
  final PullInvalidDocumentCallback? onInvalidDocument;
  final PullRefreshClaimsCallback? onRefreshDeviceClaims;
  final int pageSize;
  final int overlapWindowMs;
  final int fullSnapshotIntervalMs;
  final int branchDirectoryRefreshIntervalMs;
  final bool autoFullSnapshotOnAnomaly;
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

  /// Whether a nightly full snapshot is due for [collection] based on
  /// `sync_state.last_full_snapshot_at:<collection>`.
  Future<bool> isFullSnapshotDueFor(String collection) async {
    final nowMs = _now().toUtc().millisecondsSinceEpoch;
    final key = SyncStateKeys.lastFullSnapshotAtFor(collection);
    final row = await (_db.select(
      _db.syncState,
    )..where((t) => t.key.equals(key))).getSingleOrNull();
    if (row == null) return true;
    final lastMs = int.tryParse(row.value) ?? 0;
    if (lastMs <= 0) return true;
    return nowMs - lastMs >= fullSnapshotIntervalMs;
  }

  /// Whether a nightly full snapshot is due for at least one enabled
  /// collection.
  Future<bool> isFullSnapshotDue({
    Set<String> enabledModules = AppModule.all,
  }) async {
    for (final spec in kPullCollectionSpecs) {
      if (!enabledModules.contains(spec.requiredModule)) continue;
      if (await isFullSnapshotDueFor(spec.collection)) return true;
    }
    return false;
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
      final outcome = await _pullCompanyDocWithClaimsRefresh(
        companyId: companyId,
        spec: spec,
      );
      return outcome.summary;
    }
    if (spec.queryMode == PullQueryMode.singleBranchDoc) {
      return await _pullBranchDoc(
        companyId: companyId,
        branchId: branchId,
        spec: spec,
      );
    }

    final nowMs = _now().toUtc().millisecondsSinceEpoch;
    final existingCursor = await readCursor(spec.collection);
    final windowStartMs = fullSnapshot
        ? 0
        : existingCursor.computeWindowStartMs(overlapWindowMs: overlapWindowMs);

    // Detect stored cursor corruption (cursor jumped into the future beyond
    // clock + overlap window) on non-projection collections.
    var cursorAnomalyDetected =
        !fullSnapshot &&
        !spec.isProjection &&
        !existingCursor.isInitial &&
        existingCursor.updatedAtMs > nowMs + overlapWindowMs;

    var pagesFetched = 0;
    var fetchedCount = 0;
    var appliedCount = 0;
    var skippedStaleCount = 0;
    var invalidDocCount = 0;
    var tombstoneCount = 0;
    var compactedMovementsCount = 0;
    var persistedCursor = fullSnapshot ? PullCursor.initial : existingCursor;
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
          resetCorruptedEmptyCursor:
              fullSnapshot &&
              pagesFetched == 1 &&
              page.documents.isEmpty &&
              existingCursor.updatedAtMs > nowMs + overlapWindowMs,
        );

        appliedCount += pageResult.appliedCount;
        skippedStaleCount += pageResult.skippedStaleCount;
        invalidDocCount += pageResult.invalidDocCount;
        tombstoneCount += pageResult.tombstoneCount;
        compactedMovementsCount += pageResult.compactedMovementsCount;
        if (pageResult.cursorAnomalyDetected) {
          cursorAnomalyDetected = true;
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
        invalidDocCount: invalidDocCount,
        tombstoneCount: tombstoneCount,
        compactedMovementsCount: compactedMovementsCount,
        cursorAnomalyDetected: cursorAnomalyDetected,
        finalCursor: persistedCursor,
      );
    } on Object catch (error) {
      return PullCollectionSummary(
        collection: spec.collection,
        pagesFetched: pagesFetched,
        fetchedCount: fetchedCount,
        appliedCount: appliedCount,
        skippedStaleCount: skippedStaleCount,
        invalidDocCount: invalidDocCount,
        tombstoneCount: tombstoneCount,
        compactedMovementsCount: compactedMovementsCount,
        cursorAnomalyDetected: cursorAnomalyDetected,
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
    final summaries = <PullCollectionSummary>[];
    final fullSnapshotCollections = <String>{};
    final anomalySpecs = <PullCollectionSpec>[];
    var activeModules = Set<String>.from(enabledModules);
    var claimsRefreshed = false;
    Set<String>? refreshedEnabledModules;

    for (final spec in kPullCollectionSpecs) {
      if (!activeModules.contains(spec.requiredModule)) {
        continue;
      }
      final runCollectionFull =
          forceFullSnapshot || await isFullSnapshotDueFor(spec.collection);
      if (runCollectionFull) {
        fullSnapshotCollections.add(spec.collection);
      }

      late final PullCollectionSummary summary;
      if (spec.queryMode == PullQueryMode.companyDoc) {
        final companyOutcome = await _pullCompanyDocWithClaimsRefresh(
          companyId: companyId,
          spec: spec,
        );
        summary = companyOutcome.summary;
        if (companyOutcome.claimsRefreshed) {
          claimsRefreshed = true;
          if (companyOutcome.refreshedModules != null &&
              companyOutcome.refreshedModules!.isNotEmpty) {
            refreshedEnabledModules = companyOutcome.refreshedModules;
            activeModules = Set<String>.from(companyOutcome.refreshedModules!);
          }
        }
      } else {
        summary = await pullCollection(
          companyId: companyId,
          branchId: branchId,
          deviceId: deviceId,
          spec: spec,
          fullSnapshot: runCollectionFull,
        );
      }
      summaries.add(summary);
      if (spec.collection == 'branches') {
        // Refresh the sibling branch directory via `listCompanyBranches`
        // (throttled & fail-soft when offline) so transfer destinations are
        // available on the device while `/branches/{id}` rules remain strictly
        // branch-scoped (`TAS2-41`).
        await refreshCompanyBranchesDirectory(force: forceFullSnapshot);
      }
      if (!runCollectionFull &&
          !spec.isProjection &&
          summary.succeeded &&
          summary.cursorAnomalyDetected) {
        anomalySpecs.add(spec);
      }
    }

    var reconciledAnomaly = false;
    if (autoFullSnapshotOnAnomaly && anomalySpecs.isNotEmpty) {
      reconciledAnomaly = true;
      for (final spec in anomalySpecs) {
        fullSnapshotCollections.add(spec.collection);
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
    final succeededSummaries = summaries
        .where((s) => s.succeeded)
        .toList(growable: false);
    if (succeededSummaries.isNotEmpty) {
      await _db.transaction(() async {
        // Always advance `last_pull_at` when at least one collection succeeded
        // so one failing collection never freezes the sync indicator.
        await _upsertSyncState(
          key: SyncStateKeys.lastPullAt,
          value: '$nowMs',
          updatedAtMs: nowMs,
        );
        // Track full-snapshot completion per collection so healthy collections
        // do not re-snapshot every 5 minutes if a sibling collection fails.
        for (final summary in succeededSummaries) {
          if (fullSnapshotCollections.contains(summary.collection)) {
            await _upsertSyncState(
              key: SyncStateKeys.lastFullSnapshotAtFor(summary.collection),
              value: '$nowMs',
              updatedAtMs: nowMs,
            );
          }
        }
        final allFullSucceeded =
            summaries.isNotEmpty &&
            summaries.every(
              (s) =>
                  s.succeeded && fullSnapshotCollections.contains(s.collection),
            );
        if (allFullSucceeded) {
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
      fullSnapshotRun: fullSnapshotCollections.isNotEmpty,
      fullSnapshotCollections: Set<String>.unmodifiable(
        fullSnapshotCollections,
      ),
      fullSnapshotReconciledAnomaly: reconciledAnomaly,
      claimsRefreshed: claimsRefreshed,
      refreshedEnabledModules: refreshedEnabledModules == null
          ? null
          : Set<String>.unmodifiable(refreshedEnabledModules),
    );
  }

  static bool _isPermissionDeniedError(Object error) {
    final lower = '$error'.toLowerCase();
    return lower.contains('permission-denied') ||
        lower.contains('permission_denied') ||
        lower.contains('missing or insufficient permissions');
  }

  Future<int?> _readStoredPermissionsVersion() async {
    final row =
        await (_db.select(_db.syncState)
              ..where((t) => t.key.equals(SyncStateKeys.permissionsVersion)))
            .getSingleOrNull();
    if (row == null) return null;
    return int.tryParse(row.value);
  }

  Future<void> _persistClaimsMetadata({
    int? permissionsVersion,
    Set<String>? enabledModules,
  }) async {
    final nowMs = _now().toUtc().millisecondsSinceEpoch;
    await _db.transaction(() async {
      if (permissionsVersion != null) {
        await _upsertSyncState(
          key: SyncStateKeys.permissionsVersion,
          value: '$permissionsVersion',
          updatedAtMs: nowMs,
        );
      }
      if (enabledModules != null && enabledModules.isNotEmpty) {
        final sorted = enabledModules.toList()..sort();
        await _upsertSyncState(
          key: SyncStateKeys.enabledModules,
          value: jsonEncode(sorted),
          updatedAtMs: nowMs,
        );
      }
    });
  }

  Future<_CompanyPullOutcome> _pullCompanyDocWithClaimsRefresh({
    required String companyId,
    required PullCollectionSpec spec,
  }) async {
    var claimsRefreshed = false;
    Set<String>? refreshedModules;

    try {
      PullDocument? doc;
      try {
        doc = await source.fetchCompanyDoc(companyId: companyId);
      } on Object catch (error) {
        if (!_isPermissionDeniedError(error) || onRefreshDeviceClaims == null) {
          rethrow;
        }
        // When super-admin calls `setCompanyModules`, `permissionsVersion`
        // bumps and Security Rules immediately reject the stale device token
        // (`pv != company.permissionsVersion`). Force-refresh once and retry
        // within the same pull cycle (`TAS2-73` AC #1).
        refreshedModules = await onRefreshDeviceClaims!(permissionDenied: true);
        claimsRefreshed = true;
        if (refreshedModules != null && refreshedModules.isNotEmpty) {
          await _persistClaimsMetadata(enabledModules: refreshedModules);
        }
        doc = await source.fetchCompanyDoc(companyId: companyId);
      }

      if (doc == null) {
        return _CompanyPullOutcome(
          summary: PullCollectionSummary(
            collection: spec.collection,
            pagesFetched: 1,
          ),
          claimsRefreshed: claimsRefreshed,
          refreshedModules: refreshedModules,
        );
      }

      // Inspect `permissionsVersion` regardless of `company.revision` because
      // `setCompanyModules` bumps `permissionsVersion` without bumping
      // `company.revision`.
      final rawPv = doc.data['permissionsVersion'];
      final serverPv = rawPv is int
          ? rawPv
          : (rawPv is double &&
                    rawPv.isFinite &&
                    rawPv == rawPv.truncateToDouble()
                ? rawPv.toInt()
                : null);
      if (serverPv != null && serverPv > 0) {
        final storedPv = await _readStoredPermissionsVersion();
        final pvChanged = storedPv == null || serverPv > storedPv;
        if (pvChanged && !claimsRefreshed && onRefreshDeviceClaims != null) {
          try {
            refreshedModules = await onRefreshDeviceClaims!(
              expectedPermissionsVersion: serverPv,
              permissionDenied: false,
            );
            claimsRefreshed = true;
          } on Object catch (_) {
            // Fail open: keep pulling with current claims if token refresh
            // fails transiently; do not advance storedPv so next pull retries.
          }
        }
        if (pvChanged && (claimsRefreshed || onRefreshDeviceClaims == null)) {
          await _persistClaimsMetadata(
            permissionsVersion: serverPv,
            enabledModules: refreshedModules,
          );
        } else if (claimsRefreshed) {
          await _persistClaimsMetadata(
            permissionsVersion: serverPv,
            enabledModules: refreshedModules,
          );
        }
      }

      var applied = 0;
      var skipped = 0;
      var invalid = 0;
      try {
        _validateRevision(doc);
        await _db.transaction(() async {
          final existing = await (_db.select(
            _db.company,
          )..where((t) => t.id.equals(doc!.id))).getSingleOrNull();
          if (existing != null && doc!.revision <= existing.revision) {
            skipped = 1;
            return;
          }
          await _upsertCompanyRow(doc!);
          applied = 1;
        });
      } on _InvalidPullDocumentException catch (e) {
        invalid = 1;
        onInvalidDocument?.call(spec.collection, doc.id, e.message);
      }

      return _CompanyPullOutcome(
        summary: PullCollectionSummary(
          collection: spec.collection,
          pagesFetched: 1,
          fetchedCount: 1,
          appliedCount: applied,
          skippedStaleCount: skipped,
          invalidDocCount: invalid,
          finalCursor: doc.cursor,
        ),
        claimsRefreshed: claimsRefreshed,
        refreshedModules: refreshedModules,
      );
    } on Object catch (error) {
      return _CompanyPullOutcome(
        summary: PullCollectionSummary(
          collection: spec.collection,
          error: '$error',
        ),
        claimsRefreshed: claimsRefreshed,
        refreshedModules: refreshedModules,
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
      var invalid = 0;
      var tombstones = 0;
      try {
        _validateRevision(doc);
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
      } on _InvalidPullDocumentException catch (e) {
        invalid = 1;
        onInvalidDocument?.call(spec.collection, doc.id, e.message);
      }

      return PullCollectionSummary(
        collection: spec.collection,
        pagesFetched: 1,
        fetchedCount: 1,
        appliedCount: applied,
        skippedStaleCount: skipped,
        invalidDocCount: invalid,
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
    required bool resetCorruptedEmptyCursor,
  }) {
    return _db.transaction<_PageApplyResult>(() async {
      var appliedCount = 0;
      var skippedStaleCount = 0;
      var invalidDocCount = 0;
      var tombstoneCount = 0;
      var compactedMovementsCount = 0;
      var cursorAnomalyDetected = false;
      var maxCursor = existingCursor;
      final detectAnomaly = !fullSnapshot && !spec.isProjection;

      for (final doc in documents) {
        try {
          _validateRevision(doc);
          final outcome = await _applyDocument(
            spec: spec,
            branchId: branchId,
            deviceId: deviceId,
            doc: doc,
            detectAnomaly: detectAnomaly,
          );
          if (outcome.applied) {
            appliedCount++;
            if (doc.isDeleted) tombstoneCount++;
          } else {
            skippedStaleCount++;
          }
          compactedMovementsCount += outcome.compactedMovements;
          if (outcome.cursorAnomaly) {
            cursorAnomalyDetected = true;
          }
        } on _InvalidPullDocumentException catch (e) {
          invalidDocCount++;
          onInvalidDocument?.call(spec.collection, doc.id, e.message);
        }

        if (doc.cursor.compareTo(maxCursor) > 0) {
          maxCursor = doc.cursor;
        }
      }

      final shouldPersistCursor =
          maxCursor.compareTo(existingCursor) > 0 || resetCorruptedEmptyCursor;
      if (shouldPersistCursor) {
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
        invalidDocCount: invalidDocCount,
        tombstoneCount: tombstoneCount,
        compactedMovementsCount: compactedMovementsCount,
        cursorAnomalyDetected: cursorAnomalyDetected,
        nextCursor: maxCursor,
      );
    });
  }

  Future<_DocApplyOutcome> _applyDocument({
    required PullCollectionSpec spec,
    required String branchId,
    required String deviceId,
    required PullDocument doc,
    required bool detectAnomaly,
  }) async {
    return await switch (spec.collection) {
      'roles' => _applyRole(doc, detectAnomaly: detectAnomaly),
      'members' => _applyMember(doc, detectAnomaly: detectAnomaly),
      'categories' => _applyCategory(doc, detectAnomaly: detectAnomaly),
      'units' => _applyUnit(doc, detectAnomaly: detectAnomaly),
      'products' => _applyProduct(doc, detectAnomaly: detectAnomaly),
      'productBarcodes' => _applyProductBarcode(
        doc,
        detectAnomaly: detectAnomaly,
      ),
      'productBranchPrices' => _applyProductBranchPrice(
        doc,
        fallbackBranchId: branchId,
        detectAnomaly: detectAnomaly,
      ),
      'customers' => _applyCustomer(doc, detectAnomaly: detectAnomaly),
      'suppliers' => _applySupplier(doc, detectAnomaly: detectAnomaly),
      'offers' => _applyOffer(doc, detectAnomaly: detectAnomaly),
      'expenseCategories' => _applyExpenseCategory(
        doc,
        detectAnomaly: detectAnomaly,
      ),
      'stockLevels' => _applyStockLevel(
        doc,
        fallbackBranchId: branchId,
        deviceId: deviceId,
      ),
      'stockAlerts' => _applyStockAlert(doc, fallbackBranchId: branchId),
      'stockTransfers' => _applyStockTransfer(doc, fallbackBranchId: branchId),
      'transferReceipts' => _applyTransferReceipt(
        doc,
        fallbackBranchId: branchId,
      ),
      'partyBalances' => _applyPartyBalance(doc, deviceId: deviceId),
      'etaDocuments' => _applyEtaDocument(doc, fallbackBranchId: branchId),
      _ => const _DocApplyOutcome(applied: false),
    };
  }

  Future<void> _upsertCompanyRow(PullDocument doc) async {
    final d = doc.data;
    final defaultVatRateBp = _readStrictInt(
      d['defaultVatRateBp'],
      field: 'defaultVatRateBp',
      fallback: 1400,
    );
    final maxOfflineHours = _readStrictInt(
      d['maxOfflineHours'],
      field: 'maxOfflineHours',
      fallback: 24,
    );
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
            defaultVatRateBp: Value(defaultVatRateBp),
            maxOfflineHours: Value(maxOfflineHours),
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
    required bool detectAnomaly,
  }) async {
    final existing = await (_db.select(
      _db.roles,
    )..where((t) => t.id.equals(doc.id))).getSingleOrNull();
    if (existing != null && doc.revision <= existing.revision) {
      return _DocApplyOutcome(
        applied: false,
        cursorAnomaly: detectAnomaly && doc.revision < existing.revision,
      );
    }
    final d = doc.data;
    final maxDiscountBp = _readStrictInt(
      d['maxDiscountBp'],
      field: 'maxDiscountBp',
      fallback: 0,
    );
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
            maxDiscountBp: Value(maxDiscountBp),
            revision: doc.revision,
            createdAt: doc.createdAtMs,
            updatedAt: doc.updatedAtMs,
            deletedAt: Value(doc.deletedAtMs),
          ),
        );
    return const _DocApplyOutcome(applied: true);
  }

  Future<_DocApplyOutcome> _applyMember(
    PullDocument doc, {
    required bool detectAnomaly,
  }) async {
    final existing = await (_db.select(
      _db.members,
    )..where((t) => t.id.equals(doc.id))).getSingleOrNull();
    if (existing != null && doc.revision <= existing.revision) {
      return _DocApplyOutcome(
        applied: false,
        cursorAnomaly: detectAnomaly && doc.revision < existing.revision,
      );
    }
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
            pinApprovalParams: Value(
              _readNullableString(d['pinApprovalParams']),
            ),
            status: Value(_readString(d['status'], fallback: 'active')),
            revision: doc.revision,
            createdAt: doc.createdAtMs,
            updatedAt: doc.updatedAtMs,
            deletedAt: Value(doc.deletedAtMs),
          ),
        );
    return const _DocApplyOutcome(applied: true);
  }

  Future<_DocApplyOutcome> _applyCategory(
    PullDocument doc, {
    required bool detectAnomaly,
  }) async {
    final existing = await (_db.select(
      _db.categories,
    )..where((t) => t.id.equals(doc.id))).getSingleOrNull();
    if (existing != null && doc.revision <= existing.revision) {
      return _DocApplyOutcome(
        applied: false,
        cursorAnomaly: detectAnomaly && doc.revision < existing.revision,
      );
    }
    final d = doc.data;
    final sortOrder = _readStrictInt(
      d['sortOrder'],
      field: 'sortOrder',
      fallback: 0,
    );
    await _db
        .into(_db.categories)
        .insertOnConflictUpdate(
          CategoriesCompanion.insert(
            id: doc.id,
            name: _readString(d['name']),
            parentId: Value(_readNullableString(d['parentId'])),
            sortOrder: Value(sortOrder),
            isActive: Value(_readBool(d['isActive'], fallback: true)),
            revision: doc.revision,
            createdAt: doc.createdAtMs,
            updatedAt: doc.updatedAtMs,
            deletedAt: Value(doc.deletedAtMs),
          ),
        );
    return const _DocApplyOutcome(applied: true);
  }

  Future<_DocApplyOutcome> _applyUnit(
    PullDocument doc, {
    required bool detectAnomaly,
  }) async {
    final existing = await (_db.select(
      _db.units,
    )..where((t) => t.id.equals(doc.id))).getSingleOrNull();
    if (existing != null && doc.revision <= existing.revision) {
      return _DocApplyOutcome(
        applied: false,
        cursorAnomaly: detectAnomaly && doc.revision < existing.revision,
      );
    }
    final d = doc.data;
    final decimals = _readStrictInt(
      d['decimals'],
      field: 'decimals',
      fallback: 0,
    );
    await _db
        .into(_db.units)
        .insertOnConflictUpdate(
          UnitsCompanion.insert(
            id: doc.id,
            name: _readString(d['name']),
            etaUnitCode: Value(_readNullableString(d['etaUnitCode'])),
            decimals: Value(decimals),
            revision: doc.revision,
            createdAt: doc.createdAtMs,
            updatedAt: doc.updatedAtMs,
            deletedAt: Value(doc.deletedAtMs),
          ),
        );
    return const _DocApplyOutcome(applied: true);
  }

  Future<_DocApplyOutcome> _applyProduct(
    PullDocument doc, {
    required bool detectAnomaly,
  }) async {
    final existing = await (_db.select(
      _db.products,
    )..where((t) => t.id.equals(doc.id))).getSingleOrNull();
    if (existing != null && doc.revision <= existing.revision) {
      return _DocApplyOutcome(
        applied: false,
        cursorAnomaly: detectAnomaly && doc.revision < existing.revision,
      );
    }
    final d = doc.data;
    final name = _readString(d['name']);
    final nameEn = _readNullableString(d['nameEn']);
    final sku = _readNullableString(d['sku']);

    // Validate every integer field (including embedded units) BEFORE mutating
    // SQLite so malformed numeric values never partially overwrite or truncate.
    final sellingPrice = _readStrictInt(
      d['sellingPrice'],
      field: 'sellingPrice',
      fallback: 0,
    );
    final costPrice = _readStrictInt(
      d['costPrice'],
      field: 'costPrice',
      fallback: 0,
    );
    final vatRateBp = _readStrictNullableInt(
      d['vatRateBp'],
      field: 'vatRateBp',
    );
    final minStockMilli = _readStrictInt(
      d['minStockMilli'],
      field: 'minStockMilli',
      fallback: 0,
    );

    final unitCompanions = <ProductUnitsCompanion>[];
    if (!doc.isDeleted && d['units'] is List) {
      for (final rawUnit in d['units']! as List) {
        if (rawUnit is! Map) continue;
        final unitMap = rawUnit.cast<Object?, Object?>();
        final unitId = _readString(unitMap['id']);
        if (unitId.isEmpty) continue;
        final factorMilli = _readStrictInt(
          unitMap['factorMilli'],
          field: 'units[$unitId].factorMilli',
          fallback: 1000,
        );
        final unitSellingPrice = _readStrictNullableInt(
          unitMap['sellingPrice'],
          field: 'units[$unitId].sellingPrice',
        );
        unitCompanions.add(
          ProductUnitsCompanion.insert(
            id: unitId,
            productId: doc.id,
            name: _readString(unitMap['name']),
            factorMilli: factorMilli,
            sellingPrice: Value(unitSellingPrice),
            isDefaultSale: Value(_readBool(unitMap['isDefaultSale'])),
            isDefaultPurchase: Value(_readBool(unitMap['isDefaultPurchase'])),
          ),
        );
      }
    }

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
            sellingPrice: sellingPrice,
            costPrice: Value(costPrice),
            vatRateBp: Value(vatRateBp),
            etaItemType: Value(_readNullableString(d['etaItemType'])),
            etaItemCode: Value(_readNullableString(d['etaItemCode'])),
            etaTaxType: Value(_readNullableString(d['etaTaxType'])),
            etaTaxSubtype: Value(_readNullableString(d['etaTaxSubtype'])),
            minStockMilli: Value(minStockMilli),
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

    for (final unitCompanion in unitCompanions) {
      await _db.into(_db.productUnits).insert(unitCompanion);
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

    return const _DocApplyOutcome(applied: true);
  }

  Future<_DocApplyOutcome> _applyProductBarcode(
    PullDocument doc, {
    required bool detectAnomaly,
  }) async {
    final existing = await (_db.select(
      _db.productBarcodes,
    )..where((t) => t.barcode.equals(doc.id))).getSingleOrNull();
    if (existing != null && doc.revision <= existing.revision) {
      return _DocApplyOutcome(
        applied: false,
        cursorAnomaly: detectAnomaly && doc.revision < existing.revision,
      );
    }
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
    return const _DocApplyOutcome(applied: true);
  }

  Future<_DocApplyOutcome> _applyProductBranchPrice(
    PullDocument doc, {
    required String fallbackBranchId,
    required bool detectAnomaly,
  }) async {
    final existing = await (_db.select(
      _db.productBranchPrices,
    )..where((t) => t.id.equals(doc.id))).getSingleOrNull();
    if (existing != null && doc.revision <= existing.revision) {
      return _DocApplyOutcome(
        applied: false,
        cursorAnomaly: detectAnomaly && doc.revision < existing.revision,
      );
    }
    final d = doc.data;
    final sellingPrice = _readStrictInt(
      d['sellingPrice'],
      field: 'sellingPrice',
      fallback: 0,
    );
    await _db
        .into(_db.productBranchPrices)
        .insertOnConflictUpdate(
          ProductBranchPricesCompanion.insert(
            id: doc.id,
            branchId: _readString(d['branchId'], fallback: fallbackBranchId),
            productId: _readString(d['productId']),
            productUnitId: Value(_readNullableString(d['productUnitId'])),
            sellingPrice: sellingPrice,
            revision: doc.revision,
            createdAt: doc.createdAtMs,
            updatedAt: doc.updatedAtMs,
            deletedAt: Value(doc.deletedAtMs),
          ),
        );
    return const _DocApplyOutcome(applied: true);
  }

  Future<_DocApplyOutcome> _applyCustomer(
    PullDocument doc, {
    required bool detectAnomaly,
  }) async {
    final existing = await (_db.select(
      _db.customers,
    )..where((t) => t.id.equals(doc.id))).getSingleOrNull();
    if (existing != null && doc.revision <= existing.revision) {
      return _DocApplyOutcome(
        applied: false,
        cursorAnomaly: detectAnomaly && doc.revision < existing.revision,
      );
    }
    final d = doc.data;
    final name = _readString(d['name']);
    final phone = _readString(d['phone']);
    final creditLimit = _readStrictInt(
      d['creditLimit'],
      field: 'creditLimit',
      fallback: 0,
    );
    await _db
        .into(_db.customers)
        .insertOnConflictUpdate(
          CustomersCompanion.insert(
            id: doc.id,
            name: name,
            nameNorm: Value(normalizeArabicForFts(name)),
            phone: phone,
            buyerType: Value(_readString(d['buyerType'], fallback: 'P')),
            taxId: Value(_readNullableString(d['taxId'])),
            nationalId: Value(_readNullableString(d['nationalId'])),
            addressJson: Value(_encodeNullableJson(d['address'])),
            creditLimit: Value(creditLimit),
            isActive: Value(_readBool(d['isActive'], fallback: true)),
            revision: doc.revision,
            createdAt: doc.createdAtMs,
            updatedAt: doc.updatedAtMs,
            deletedAt: Value(doc.deletedAtMs),
          ),
        );
    if (doc.deletedAtMs != null) {
      await _partiesFts.removeCustomer(doc.id);
    } else {
      await _partiesFts.upsertCustomer(
        customerId: doc.id,
        name: name,
        phone: phone,
      );
    }
    return const _DocApplyOutcome(applied: true);
  }

  Future<_DocApplyOutcome> _applySupplier(
    PullDocument doc, {
    required bool detectAnomaly,
  }) async {
    final existing = await (_db.select(
      _db.suppliers,
    )..where((t) => t.id.equals(doc.id))).getSingleOrNull();
    if (existing != null && doc.revision <= existing.revision) {
      return _DocApplyOutcome(
        applied: false,
        cursorAnomaly: detectAnomaly && doc.revision < existing.revision,
      );
    }
    final d = doc.data;
    final name = _readString(d['name']);
    final phone = _readString(d['phone']);
    await _db
        .into(_db.suppliers)
        .insertOnConflictUpdate(
          SuppliersCompanion.insert(
            id: doc.id,
            name: name,
            nameNorm: Value(normalizeArabicForFts(name)),
            phone: phone,
            taxId: Value(_readNullableString(d['taxId'])),
            addressJson: Value(_encodeNullableJson(d['address'])),
            isActive: Value(_readBool(d['isActive'], fallback: true)),
            revision: doc.revision,
            createdAt: doc.createdAtMs,
            updatedAt: doc.updatedAtMs,
            deletedAt: Value(doc.deletedAtMs),
          ),
        );
    if (doc.deletedAtMs != null) {
      await _partiesFts.removeSupplier(doc.id);
    } else {
      await _partiesFts.upsertSupplier(
        supplierId: doc.id,
        name: name,
        phone: phone,
      );
    }
    return const _DocApplyOutcome(applied: true);
  }

  Future<_DocApplyOutcome> _applyOffer(
    PullDocument doc, {
    required bool detectAnomaly,
  }) async {
    final existing = await (_db.select(
      _db.offers,
    )..where((t) => t.id.equals(doc.id))).getSingleOrNull();
    if (existing != null && doc.revision <= existing.revision) {
      return _DocApplyOutcome(
        applied: false,
        cursorAnomaly: detectAnomaly && doc.revision < existing.revision,
      );
    }
    final d = doc.data;
    final kind = _readString(d['kind']);
    final targetType = _readString(d['targetType']);
    final targetId = _readString(d['targetId']);
    if (kind.isEmpty || targetType.isEmpty || targetId.isEmpty) {
      throw const _InvalidPullDocumentException(
        'Missing kind, targetType, or targetId on offers doc',
      );
    }
    final discountBp = _readStrictInt(
      d['discountBp'],
      field: 'discountBp',
      fallback: 0,
    );
    final discountAmountPiastres = _readStrictInt(
      d['discountAmountPiastres'],
      field: 'discountAmountPiastres',
      fallback: 0,
    );
    final buyQtyMilli = _readStrictInt(
      d['buyQtyMilli'],
      field: 'buyQtyMilli',
      fallback: 0,
    );
    final freeQtyMilli = _readStrictInt(
      d['freeQtyMilli'],
      field: 'freeQtyMilli',
      fallback: 0,
    );
    final startsAt = _readStrictInt(d['startsAt'], field: 'startsAt');
    final endsAt = _readStrictInt(d['endsAt'], field: 'endsAt');
    if (endsAt <= startsAt) {
      throw const _InvalidPullDocumentException(
        'Invalid offer schedule: endsAt must be > startsAt',
      );
    }

    await _db
        .into(_db.offers)
        .insertOnConflictUpdate(
          OffersCompanion.insert(
            id: doc.id,
            name: _readString(d['name']),
            kind: kind,
            targetType: targetType,
            targetId: targetId,
            branchId: Value(_readNullableString(d['branchId'])),
            discountBp: Value(discountBp),
            discountAmountPiastres: Value(discountAmountPiastres),
            buyQtyMilli: Value(buyQtyMilli),
            freeQtyMilli: Value(freeQtyMilli),
            startsAt: startsAt,
            endsAt: endsAt,
            isActive: Value(_readBool(d['isActive'], fallback: true)),
            revision: doc.revision,
            createdAt: doc.createdAtMs,
            updatedAt: doc.updatedAtMs,
            deletedAt: Value(doc.deletedAtMs),
          ),
        );
    return const _DocApplyOutcome(applied: true);
  }

  Future<_DocApplyOutcome> _applyExpenseCategory(
    PullDocument doc, {
    required bool detectAnomaly,
  }) async {
    final existing = await (_db.select(
      _db.expenseCategories,
    )..where((t) => t.id.equals(doc.id))).getSingleOrNull();
    if (existing != null && doc.revision <= existing.revision) {
      return _DocApplyOutcome(
        applied: false,
        cursorAnomaly: detectAnomaly && doc.revision < existing.revision,
      );
    }
    final d = doc.data;
    final name = _readString(d['name']);
    if (name.isEmpty) {
      throw const _InvalidPullDocumentException(
        'Missing name on expenseCategories doc',
      );
    }
    await _db
        .into(_db.expenseCategories)
        .insertOnConflictUpdate(
          ExpenseCategoriesCompanion.insert(
            id: doc.id,
            name: name,
            isActive: Value(_readBool(d['isActive'], fallback: true)),
            revision: doc.revision,
            createdAt: doc.createdAtMs,
            updatedAt: doc.updatedAtMs,
            deletedAt: Value(doc.deletedAtMs),
          ),
        );
    return const _DocApplyOutcome(applied: true);
  }

  /// Rebases `stock_snapshot` from `stockLevels/{branchId}_{productId}` without
  /// deleting unprojected `local_stock_movements` (`core-schema §5.4`,
  /// `sync-strategy §5`).
  Future<_DocApplyOutcome> _applyStockLevel(
    PullDocument doc, {
    required String fallbackBranchId,
    required String deviceId,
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
      throw const _InvalidPullDocumentException(
        'Missing branchId or productId on stockLevels doc',
      );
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

    final quantityMilli = _readStrictInt(
      d['quantityMilli'],
      field: 'quantityMilli',
      fallback: 0,
    );

    final rawSeqMap = d['lastSeqByDevice'];
    var incomingAppliedSeq = 0;
    if (rawSeqMap is Map) {
      final rawSeq = rawSeqMap[deviceId];
      if (rawSeq != null) {
        incomingAppliedSeq = _readStrictInt(
          rawSeq,
          field: 'lastSeqByDevice[$deviceId]',
        );
      }
    }
    final effectiveAppliedSeq = existing == null
        ? incomingAppliedSeq
        : math.max(existing.appliedSeq, incomingAppliedSeq);

    final incomingLastSaleAtMs = _readOptionalTimestampMs(
      d['lastSaleAt'],
      field: 'lastSaleAt',
    );
    final effectiveLastSaleAtMs = switch ((
      existing?.lastSaleAtMs,
      incomingLastSaleAtMs,
    )) {
      (final int prev, final int next) => math.max(prev, next),
      (null, final int next) => next,
      (final int prev, null) => prev,
      (null, null) => null,
    };

    await _db
        .into(_db.stockSnapshot)
        .insertOnConflictUpdate(
          StockSnapshotCompanion.insert(
            branchId: branchId,
            productId: productId,
            quantityMilli: Value(quantityMilli),
            appliedSeq: Value(effectiveAppliedSeq),
            lastSaleAtMs: Value(effectiveLastSaleAtMs),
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

    return _DocApplyOutcome(applied: true, compactedMovements: compacted);
  }

  Future<_DocApplyOutcome> _applyStockAlert(
    PullDocument doc, {
    required String fallbackBranchId,
  }) async {
    final existing = await (_db.select(
      _db.stockAlerts,
    )..where((t) => t.id.equals(doc.id))).getSingleOrNull();
    if (existing != null && doc.updatedAtMs < existing.updatedAt) {
      return const _DocApplyOutcome(applied: false);
    }

    final d = doc.data;
    final branchId = _readString(d['branchId'], fallback: fallbackBranchId);
    final productId = _readString(d['productId']);
    if (productId.isEmpty) {
      throw const _InvalidPullDocumentException(
        'stockAlerts document missing productId',
      );
    }
    final quantityMilli = _readStrictInt(
      d['quantityMilli'],
      field: 'quantityMilli',
      fallback: 0,
    );
    final triggeredSeq = _readStrictNullableInt(
      d['triggeredByDeviceSeq'],
      field: 'triggeredByDeviceSeq',
    );
    final resolvedAt = _readOptionalTimestampMs(
      d['resolvedAt'],
      field: 'resolvedAt',
    );

    await _db
        .into(_db.stockAlerts)
        .insertOnConflictUpdate(
          StockAlertsCompanion.insert(
            id: doc.id,
            branchId: branchId,
            productId: productId,
            type: _readString(d['type'], fallback: 'negative_stock'),
            flag: _readString(d['flag'], fallback: 'oversold'),
            quantityMilli: quantityMilli,
            triggeredByDocId: Value(_readNullableString(d['triggeredByDocId'])),
            triggeredByDeviceId: Value(
              _readNullableString(d['triggeredByDeviceId']),
            ),
            triggeredByDeviceSeq: Value(triggeredSeq),
            resolved: Value(_readBool(d['resolved'])),
            resolvedAt: Value(resolvedAt),
            createdAt: doc.createdAtMs,
            updatedAt: doc.updatedAtMs,
          ),
        );
    return const _DocApplyOutcome(applied: true);
  }

  Future<_DocApplyOutcome> _applyEtaDocument(
    PullDocument doc, {
    required String fallbackBranchId,
  }) async {
    final existing = await (_db.select(
      _db.etaReceiptStatus,
    )..where((t) => t.internalId.equals(doc.id))).getSingleOrNull();
    if (existing != null && doc.updatedAtMs < existing.updatedAt) {
      return const _DocApplyOutcome(applied: false);
    }

    final d = doc.data;
    final branchId = _readString(d['branchId'], fallback: fallbackBranchId);
    final rawErrors = d['errors'];
    String? errorSummary;
    if (rawErrors is List && rawErrors.isNotEmpty) {
      final first = rawErrors.first;
      if (first is Map) {
        final code = _readNullableString(first['code']);
        final message = _readNullableString(first['message']);
        if (code != null && message != null) {
          errorSummary = '$code: $message';
        } else {
          errorSummary = message ?? code;
        }
      } else if (first is String && first.trim().isNotEmpty) {
        errorSummary = first.trim();
      }
    }

    await _db
        .into(_db.etaReceiptStatus)
        .insertOnConflictUpdate(
          EtaReceiptStatusCompanion.insert(
            internalId: doc.id,
            branchId: branchId,
            saleId: Value(_readNullableString(d['saleId'])),
            saleReturnId: Value(_readNullableString(d['saleReturnId'])),
            docType: Value(_readString(d['docType'], fallback: 'receipt')),
            etaReceiptType: Value(
              _readString(d['etaReceiptType'], fallback: 's'),
            ),
            status: Value(_readString(d['status'], fallback: 'queued')),
            etaUuid: Value(_readNullableString(d['etaUuid'])),
            qrUrl: Value(_readNullableString(d['qrUrl'])),
            errorSummary: Value(errorSummary),
            updatedAt: doc.updatedAtMs,
          ),
        );
    return const _DocApplyOutcome(applied: true);
  }

  Future<_DocApplyOutcome> _applyPartyBalance(
    PullDocument doc, {
    required String deviceId,
  }) async {
    final existing = await (_db.select(
      _db.partyBalances,
    )..where((t) => t.id.equals(doc.id))).getSingleOrNull();
    if (existing != null && doc.revision <= existing.revision) {
      return const _DocApplyOutcome(applied: false);
    }
    final d = doc.data;
    final balance = _readStrictInt(d['balance'], field: 'balance', fallback: 0);
    final parts = doc.id.split('_');
    final partyType = _readString(
      d['partyType'],
      fallback: parts.isNotEmpty ? parts.first : 'customer',
    );
    final partyId = _readString(
      d['partyId'],
      fallback: parts.length >= 2 ? parts.sublist(1).join('_') : doc.id,
    );

    final rawSeqMap = d['lastSeqByDevice'];
    var incomingAppliedSeq = 0;
    if (rawSeqMap is Map) {
      final rawSeq = rawSeqMap[deviceId];
      if (rawSeq != null) {
        incomingAppliedSeq = _readStrictInt(
          rawSeq,
          field: 'lastSeqByDevice[$deviceId]',
        );
      }
    }
    final effectiveAppliedSeq = existing == null
        ? incomingAppliedSeq
        : math.max(existing.appliedSeq, incomingAppliedSeq);

    await _db
        .into(_db.partyBalances)
        .insertOnConflictUpdate(
          PartyBalancesCompanion.insert(
            id: doc.id,
            partyType: partyType,
            partyId: partyId,
            balance: Value(balance),
            appliedSeq: Value(effectiveAppliedSeq),
            revision: Value(doc.revision),
            updatedAt: doc.updatedAtMs,
          ),
        );
    return const _DocApplyOutcome(applied: true);
  }

  /// Fetches the active company's branch & warehouse directory via the
  /// `listCompanyBranches` callable (`branchDirectoryClient`), throttled by
  /// [branchDirectoryRefreshIntervalMs] unless [force] is `true`, and merges
  /// it into local Drift `branches` (`TAS2-41`).
  ///
  /// Always fails softly (returns `0`) when offline or when no
  /// [branchDirectoryClient] is configured so pull cycles and UI screens never
  /// fail due to transient connectivity loss.
  Future<int> refreshCompanyBranchesDirectory({bool force = false}) async {
    final client = branchDirectoryClient;
    if (client == null) return 0;

    final nowMs = _now().toUtc().millisecondsSinceEpoch;
    if (!force && branchDirectoryRefreshIntervalMs > 0) {
      final row =
          await (_db.select(_db.syncState)
                ..where(
                  (t) => t.key.equals(SyncStateKeys.lastBranchDirectoryPullAt),
                )
                ..limit(1))
              .getSingleOrNull();
      final lastMs = row == null ? 0 : (int.tryParse(row.value) ?? 0);
      if (lastMs > 0 && nowMs - lastMs < branchDirectoryRefreshIntervalMs) {
        return 0;
      }
    }

    try {
      final docs = await client.fetchCompanyBranches();
      final applied = await applyCompanyBranchesDirectory(docs);
      await _upsertSyncState(
        key: SyncStateKeys.lastBranchDirectoryPullAt,
        value: '$nowMs',
        updatedAtMs: nowMs,
      );
      return applied;
    } on Object catch (_) {
      return 0;
    }
  }

  /// Upserts company branch directory rows (e.g. returned from the
  /// `listCompanyBranches` callable) into local Drift `branches` so devices
  /// can select sibling branches as transfer destinations (`TAS2-41`).
  Future<int> applyCompanyBranchesDirectory(List<PullDocument> docs) async {
    var applied = 0;
    await _db.transaction(() async {
      for (final doc in docs) {
        final existing = await (_db.select(
          _db.branches,
        )..where((t) => t.id.equals(doc.id))).getSingleOrNull();
        if (existing != null && doc.revision < existing.revision) continue;
        await _upsertBranchRow(doc);
        applied++;
      }
    });
    return applied;
  }

  Future<_DocApplyOutcome> _applyStockTransfer(
    PullDocument doc, {
    required String fallbackBranchId,
  }) async {
    final existing = await (_db.select(
      _db.stockTransfers,
    )..where((t) => t.id.equals(doc.id))).getSingleOrNull();
    if (existing != null) {
      if (existing.syncStatus != 'synced') {
        await (_db.update(
          _db.stockTransfers,
        )..where((t) => t.id.equals(doc.id))).write(
          StockTransfersCompanion(
            syncStatus: const Value('synced'),
            syncedAt: Value(doc.updatedAtMs),
          ),
        );
        return const _DocApplyOutcome(applied: true);
      }
      return const _DocApplyOutcome(applied: false);
    }

    final d = doc.data;
    final fromBranchId = _readString(
      d['fromBranchId'],
      fallback: fallbackBranchId,
    );
    final toBranchId = _readString(d['toBranchId']);
    if (fromBranchId.isEmpty || toBranchId.isEmpty) {
      throw const _InvalidPullDocumentException(
        'stockTransfers missing fromBranchId or toBranchId',
      );
    }

    final rawLines = d['lines'];
    if (rawLines is! List) {
      throw const _InvalidPullDocumentException(
        'stockTransfers missing lines array',
      );
    }
    var computedSentMilli = 0;
    var computedCostPiastres = 0;
    for (final raw in rawLines) {
      if (raw is! Map) continue;
      final qty = _readStrictInt(raw['quantityMilli'], field: 'quantityMilli');
      final unitCost = _readStrictInt(
        raw['unitCost'],
        field: 'unitCost',
        fallback: 0,
      );
      computedSentMilli += qty;
      computedCostPiastres += (qty * unitCost) ~/ 1000;
    }

    final deviceTime =
        _readOptionalTimestampMs(
          d['deviceTimeMs'] ?? d['deviceTime'],
          field: 'deviceTime',
        ) ??
        doc.createdAtMs;
    final deviceSeq = _readStrictInt(
      d['deviceSeq'],
      field: 'deviceSeq',
      fallback: 0,
    );
    final lineCount = _readStrictInt(
      d['lineCount'],
      field: 'lineCount',
      fallback: rawLines.length,
    );
    final totalSentMilli = _readStrictInt(
      d['totalSentMilli'],
      field: 'totalSentMilli',
      fallback: computedSentMilli,
    );
    final totalCostPiastres = _readStrictInt(
      d['totalCostPiastres'],
      field: 'totalCostPiastres',
      fallback: computedCostPiastres,
    );

    await _db
        .into(_db.stockTransfers)
        .insert(
          StockTransfersCompanion.insert(
            id: doc.id,
            branchId: _readString(d['branchId'], fallback: fromBranchId),
            deviceId: _readString(d['deviceId']),
            deviceSeq: deviceSeq,
            deviceTime: deviceTime,
            businessDay: _readString(d['businessDay']),
            createdBy: _readString(d['createdBy']),
            payloadHash: _readString(d['payloadHash']),
            syncStatus: const Value('synced'),
            syncedAt: Value(doc.updatedAtMs),
            transferNo: _readString(d['transferNo'], fallback: doc.id),
            fromBranchId: fromBranchId,
            toBranchId: toBranchId,
            notes: Value(_readNullableString(d['notes'])),
            linesJson: jsonEncode(rawLines),
            lineCount: lineCount,
            totalSentMilli: totalSentMilli,
            totalCostPiastres: Value(totalCostPiastres),
          ),
        );
    return const _DocApplyOutcome(applied: true);
  }

  Future<_DocApplyOutcome> _applyTransferReceipt(
    PullDocument doc, {
    required String fallbackBranchId,
  }) async {
    final existing = await (_db.select(
      _db.transferReceipts,
    )..where((t) => t.id.equals(doc.id))).getSingleOrNull();
    if (existing != null) {
      if (existing.syncStatus != 'synced') {
        await (_db.update(
          _db.transferReceipts,
        )..where((t) => t.id.equals(doc.id))).write(
          TransferReceiptsCompanion(
            syncStatus: const Value('synced'),
            syncedAt: Value(doc.updatedAtMs),
          ),
        );
        return const _DocApplyOutcome(applied: true);
      }
      return const _DocApplyOutcome(applied: false);
    }

    final d = doc.data;
    final transferId = _readString(d['transferId']);
    final fromBranchId = _readString(d['fromBranchId']);
    final toBranchId = _readString(d['toBranchId'], fallback: fallbackBranchId);
    if (transferId.isEmpty || fromBranchId.isEmpty || toBranchId.isEmpty) {
      throw const _InvalidPullDocumentException(
        'transferReceipts missing transferId, fromBranchId, or toBranchId',
      );
    }

    final rawLines = d['lines'];
    if (rawLines is! List) {
      throw const _InvalidPullDocumentException(
        'transferReceipts missing lines array',
      );
    }

    // Reconcile against any local receipt for the same transferId (e.g., if
    // two devices in the same branch received the transfer offline and the
    // server accepted the peer's receipt while rejecting ours as poison).
    final existingByTransfer =
        await (_db.select(_db.transferReceipts)
              ..where((t) => t.transferId.equals(transferId))
              ..limit(1))
            .get();
    if (existingByTransfer.isNotEmpty) {
      final localRow = existingByTransfer.first;
      if (localRow.id == doc.id) {
        return const _DocApplyOutcome(applied: false);
      }
      if (localRow.syncStatus == 'synced') {
        return const _DocApplyOutcome(applied: false);
      }
      await (_db.delete(
        _db.localStockMovements,
      )..where((m) => m.sourceId.equals(localRow.id))).go();
      await (_db.delete(
        _db.transferReceipts,
      )..where((t) => t.id.equals(localRow.id))).go();
    }
    var computedSentMilli = 0;
    var computedReceivedMilli = 0;
    var computedDiscrepancyMilli = 0;
    for (final raw in rawLines) {
      if (raw is! Map) continue;
      final sent = _readStrictInt(
        raw['sentQuantityMilli'],
        field: 'sentQuantityMilli',
        fallback: _readStrictInt(raw['quantityMilli'], field: 'quantityMilli'),
      );
      final received = _readStrictInt(
        raw['quantityMilli'],
        field: 'quantityMilli',
      );
      computedSentMilli += sent;
      computedReceivedMilli += received;
      computedDiscrepancyMilli += math.max(0, sent - received);
    }

    final deviceTime =
        _readOptionalTimestampMs(
          d['deviceTimeMs'] ?? d['deviceTime'],
          field: 'deviceTime',
        ) ??
        doc.createdAtMs;
    final deviceSeq = _readStrictInt(
      d['deviceSeq'],
      field: 'deviceSeq',
      fallback: 0,
    );
    final lineCount = _readStrictInt(
      d['lineCount'],
      field: 'lineCount',
      fallback: rawLines.length,
    );
    final totalSentMilli = _readStrictInt(
      d['totalSentMilli'],
      field: 'totalSentMilli',
      fallback: computedSentMilli,
    );
    final totalReceivedMilli = _readStrictInt(
      d['totalReceivedMilli'],
      field: 'totalReceivedMilli',
      fallback: computedReceivedMilli,
    );
    final totalDiscrepancyMilli = _readStrictInt(
      d['totalDiscrepancyMilli'],
      field: 'totalDiscrepancyMilli',
      fallback: computedDiscrepancyMilli,
    );

    await _db
        .into(_db.transferReceipts)
        .insert(
          TransferReceiptsCompanion.insert(
            id: doc.id,
            branchId: _readString(d['branchId'], fallback: toBranchId),
            deviceId: _readString(d['deviceId']),
            deviceSeq: deviceSeq,
            deviceTime: deviceTime,
            businessDay: _readString(d['businessDay']),
            createdBy: _readString(d['createdBy']),
            payloadHash: _readString(d['payloadHash']),
            syncStatus: const Value('synced'),
            syncedAt: Value(doc.updatedAtMs),
            transferId: transferId,
            fromBranchId: fromBranchId,
            toBranchId: toBranchId,
            notes: Value(_readNullableString(d['notes'])),
            linesJson: jsonEncode(rawLines),
            lineCount: lineCount,
            totalSentMilli: totalSentMilli,
            totalReceivedMilli: totalReceivedMilli,
            totalDiscrepancyMilli: Value(totalDiscrepancyMilli),
          ),
        );
    return const _DocApplyOutcome(applied: true);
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

  static void _validateRevision(PullDocument doc) {
    if (doc.revision < 1) {
      throw _InvalidPullDocumentException(
        'Invalid non-positive/non-integral revision (${doc.revision})',
      );
    }
  }

  static String _readString(Object? value, {String fallback = ''}) =>
      value is String ? value : fallback;

  static String? _readNullableString(Object? value) =>
      value is String && value.isNotEmpty ? value : null;

  /// Strictly parses an integer field (`int` or integral finite `double`).
  ///
  /// Throws [_InvalidPullDocumentException] on fractional `double`s, `NaN`,
  /// `Infinity`, or non-numeric types so money/quantity fields are never
  /// silently truncated.
  static int _readStrictInt(
    Object? value, {
    required String field,
    int? fallback,
  }) {
    if (value == null) {
      if (fallback != null) return fallback;
      throw _InvalidPullDocumentException('Missing integer field "$field"');
    }
    if (value is int) return value;
    if (value is double) {
      if (!value.isFinite || value != value.truncateToDouble()) {
        throw _InvalidPullDocumentException(
          'Non-integral numeric value $value for "$field"',
        );
      }
      return value.toInt();
    }
    throw _InvalidPullDocumentException(
      'Expected integer for "$field", got ${value.runtimeType}',
    );
  }

  static int? _readStrictNullableInt(Object? value, {required String field}) {
    if (value == null) return null;
    return _readStrictInt(value, field: field);
  }

  /// Parses an optional timestamp field that may arrive from Firestore as a
  /// `Timestamp`, `DateTime`, epoch ms `int`/integral `double`, or ISO-8601
  /// string (`FirestoreSyncPullSource.parseEpochMs`).
  static int? _readOptionalTimestampMs(Object? value, {required String field}) {
    if (value == null) return null;
    final parsed = FirestoreSyncPullSource.parseEpochMs(value);
    if (parsed == null) {
      throw _InvalidPullDocumentException(
        'Invalid timestamp value "$value" for "$field"',
      );
    }
    return parsed;
  }

  static bool _readBool(Object? value, {bool fallback = false}) =>
      value is bool ? value : fallback;

  static String? _encodeNullableJson(Object? value) {
    if (value == null) return null;
    if (value is String) return value.isEmpty ? null : value;
    return jsonEncode(value);
  }
}

class _InvalidPullDocumentException implements Exception {
  const new(this.message);

  final String message;

  @override
  String toString() => 'InvalidPullDocumentException: $message';
}

class _PageApplyResult {
  const new({
    required this.appliedCount,
    required this.skippedStaleCount,
    required this.invalidDocCount,
    required this.tombstoneCount,
    required this.compactedMovementsCount,
    required this.cursorAnomalyDetected,
    required this.nextCursor,
  });

  final int appliedCount;
  final int skippedStaleCount;
  final int invalidDocCount;
  final int tombstoneCount;
  final int compactedMovementsCount;
  final bool cursorAnomalyDetected;
  final PullCursor nextCursor;
}

class _DocApplyOutcome {
  const new({
    required this.applied,
    this.compactedMovements = 0,
    this.cursorAnomaly = false,
  });

  final bool applied;
  final int compactedMovements;
  final bool cursorAnomaly;
}

class _CompanyPullOutcome {
  const new({
    required this.summary,
    this.claimsRefreshed = false,
    this.refreshedModules,
  });

  final PullCollectionSummary summary;
  final bool claimsRefreshed;
  final Set<String>? refreshedModules;
}
