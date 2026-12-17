import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;
import 'package:tashil_erp/core/auth/permissions.dart';

/// Overlap window subtracted from each pull cursor (`2 minutes`,
/// `sync-strategy §4`, `docs/plan/steps/05-sync-engine.md` PR B) so writes
/// committed slightly out of server-timestamp order are never missed.
const int kPullOverlapWindowMs = 2 * 60 * 1000;

/// Maximum documents requested per paginated pull query (`05-sync-engine.md`).
const int kPullPageSize = 500;

/// Default interval between automatic full-snapshot reconciliation pulls
/// (`24 hours` — nightly full snapshot per `sync-strategy §4`).
const int kFullSnapshotIntervalMs = 24 * 60 * 60 * 1000;

/// Composite per-collection pull cursor `(updated_at, doc_id)`
/// (`core-schema §6.3`, `sync-strategy §4`).
@immutable
class PullCursor implements Comparable<PullCursor> {
  const new({required this.updatedAtMs, required this.docId});

  static const PullCursor initial = PullCursor(updatedAtMs: 0, docId: '');

  final int updatedAtMs;
  final String docId;

  bool get isInitial => updatedAtMs <= 0 && docId.isEmpty;

  /// Computes the query lower bound `max(0, updatedAtMs - overlapWindowMs)`
  /// (`sync-strategy §4`). Returns `0` for initial cursors.
  int computeWindowStartMs({int overlapWindowMs = kPullOverlapWindowMs}) {
    if (updatedAtMs <= 0) return 0;
    return math.max(0, updatedAtMs - overlapWindowMs);
  }

  @override
  int compareTo(PullCursor other) {
    final tsCmp = updatedAtMs.compareTo(other.updatedAtMs);
    if (tsCmp != 0) return tsCmp;
    return docId.compareTo(other.docId);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PullCursor &&
          updatedAtMs == other.updatedAtMs &&
          docId == other.docId;

  @override
  int get hashCode => Object.hash(updatedAtMs, docId);

  @override
  String toString() => 'PullCursor(updatedAtMs: $updatedAtMs, docId: $docId)';
}

/// Query shape for a pullable Firestore reference or projection collection.
enum PullQueryMode {
  /// Single tenant document (`companies/{cid}`).
  companyDoc,

  /// Single branch document (`companies/{cid}/branches/{bid}`).
  singleBranchDoc,

  /// Company-wide collection queried by `(updatedAt, __name__)`.
  companyCollection,

  /// Branch-scoped collection (`where('branchId', isEqualTo: bid)`).
  branchScopedCollection,

  /// Members dual-query (`branchIds array-contains bid` + `branchIds == []`)
  /// matching `firestore.rules` lines 324–326.
  membersDualQuery,

  /// Inter-branch transfer dual-query (`fromBranchId == bid` +
  /// `toBranchId == bid`) matching `firestore.rules` lines 529–547 (`TAS2-41`).
  transferDualQuery,
}

/// Metadata descriptor for each collection pulled by `PullWorker`.
class PullCollectionSpec {
  const new({
    required this.collection,
    required this.requiredModule,
    required this.queryMode,
    this.isProjection = false,
  });

  final String collection;
  final String requiredModule;
  final PullQueryMode queryMode;
  final bool isProjection;
}

/// Ordered list of all pullable collections (`core-schema §6.1`,
/// `docs/plan/steps/05-sync-engine.md` PR B).
const List<PullCollectionSpec> kPullCollectionSpecs = <PullCollectionSpec>[
  PullCollectionSpec(
    collection: 'company',
    requiredModule: AppModule.core,
    queryMode: PullQueryMode.companyDoc,
  ),
  PullCollectionSpec(
    collection: 'branches',
    requiredModule: AppModule.core,
    queryMode: PullQueryMode.singleBranchDoc,
  ),
  PullCollectionSpec(
    collection: 'roles',
    requiredModule: AppModule.core,
    queryMode: PullQueryMode.companyCollection,
  ),
  PullCollectionSpec(
    collection: 'members',
    requiredModule: AppModule.core,
    queryMode: PullQueryMode.membersDualQuery,
  ),
  PullCollectionSpec(
    collection: 'categories',
    requiredModule: AppModule.products,
    queryMode: PullQueryMode.companyCollection,
  ),
  PullCollectionSpec(
    collection: 'units',
    requiredModule: AppModule.products,
    queryMode: PullQueryMode.companyCollection,
  ),
  PullCollectionSpec(
    collection: 'products',
    requiredModule: AppModule.products,
    queryMode: PullQueryMode.companyCollection,
  ),
  PullCollectionSpec(
    collection: 'productBarcodes',
    requiredModule: AppModule.products,
    queryMode: PullQueryMode.companyCollection,
  ),
  PullCollectionSpec(
    collection: 'productBranchPrices',
    requiredModule: AppModule.products,
    queryMode: PullQueryMode.branchScopedCollection,
  ),
  PullCollectionSpec(
    collection: 'customers',
    requiredModule: AppModule.parties,
    queryMode: PullQueryMode.companyCollection,
  ),
  PullCollectionSpec(
    collection: 'suppliers',
    requiredModule: AppModule.parties,
    queryMode: PullQueryMode.companyCollection,
  ),
  PullCollectionSpec(
    collection: 'offers',
    requiredModule: AppModule.pos,
    queryMode: PullQueryMode.companyCollection,
  ),
  PullCollectionSpec(
    collection: 'expenseCategories',
    requiredModule: AppModule.expenses,
    queryMode: PullQueryMode.companyCollection,
  ),
  PullCollectionSpec(
    collection: 'stockLevels',
    requiredModule: AppModule.inventory,
    queryMode: PullQueryMode.branchScopedCollection,
    isProjection: true,
  ),
  PullCollectionSpec(
    collection: 'stockAlerts',
    requiredModule: AppModule.inventory,
    queryMode: PullQueryMode.branchScopedCollection,
    isProjection: true,
  ),
  PullCollectionSpec(
    collection: 'stockTransfers',
    requiredModule: AppModule.inventory,
    queryMode: PullQueryMode.transferDualQuery,
    isProjection: true,
  ),
  PullCollectionSpec(
    collection: 'transferReceipts',
    requiredModule: AppModule.inventory,
    queryMode: PullQueryMode.transferDualQuery,
    isProjection: true,
  ),
  PullCollectionSpec(
    collection: 'partyBalances',
    requiredModule: AppModule.parties,
    queryMode: PullQueryMode.companyCollection,
    isProjection: true,
  ),
  PullCollectionSpec(
    collection: 'etaDocuments',
    requiredModule: AppModule.eta,
    queryMode: PullQueryMode.branchScopedCollection,
    isProjection: true,
  ),
];

/// Normalized document returned by [SyncPullSource].
class PullDocument {
  const new({
    required this.id,
    required this.revision,
    required this.updatedAtMs,
    required this.createdAtMs,
    required this.data,
    this.deletedAtMs,
  });

  final String id;
  final int revision;
  final int updatedAtMs;
  final int createdAtMs;
  final int? deletedAtMs;
  final Map<String, Object?> data;

  bool get isDeleted => deletedAtMs != null;

  PullCursor get cursor => PullCursor(updatedAtMs: updatedAtMs, docId: id);
}

/// One page returned by [SyncPullSource.fetchCollectionPage].
class PullPage {
  const new({required this.documents, required this.hasMore, this.lastCursor});

  final List<PullDocument> documents;
  final bool hasMore;
  final PullCursor? lastCursor;
}

/// Read-only pull source abstraction (`FirestoreSyncPullSource` in production;
/// deterministic fake source in unit/integration tests).
abstract interface class SyncPullSource {
  Future<PullDocument?> fetchCompanyDoc({required String companyId});

  Future<PullDocument?> fetchBranchDoc({
    required String companyId,
    required String branchId,
  });

  Future<PullPage> fetchCollectionPage({
    required String companyId,
    required PullCollectionSpec spec,
    required String branchId,
    required int windowStartUpdatedAtMs,
    required PullCursor? pageAfterCursor,
    required int pageSize,
  });
}

/// Callback invoked when a pulled Firestore document fails strict schema
/// validation (e.g. non-integral money/quantity) and is skipped (`TAS2-78`).
typedef PullInvalidDocumentCallback = void Function(
  String collection,
  String docId,
  String reason,
);

/// Callback invoked by `PullWorker` when a pull hits a stale `pv`
/// (`permission-denied`) or observes a newer company `permissionsVersion`
/// (`TAS2-73` AC #1). Implementations force-refresh the Firebase Auth ID token
/// and return the updated enabled module IDs (`mods`), or `null` if
/// unavailable.
typedef PullRefreshClaimsCallback = Future<Set<String>?> Function({
  int? expectedPermissionsVersion,
  bool permissionDenied,
});

/// Per-collection outcome produced by `PullWorker`.
class PullCollectionSummary {
  const new({
    required this.collection,
    this.pagesFetched = 0,
    this.fetchedCount = 0,
    this.appliedCount = 0,
    this.skippedStaleCount = 0,
    this.invalidDocCount = 0,
    this.tombstoneCount = 0,
    this.compactedMovementsCount = 0,
    this.cursorAnomalyDetected = false,
    this.finalCursor = PullCursor.initial,
    this.error,
  });

  final String collection;
  final int pagesFetched;
  final int fetchedCount;
  final int appliedCount;
  final int skippedStaleCount;
  final int invalidDocCount;
  final int tombstoneCount;
  final int compactedMovementsCount;
  final bool cursorAnomalyDetected;
  final PullCursor finalCursor;
  final String? error;

  bool get succeeded => error == null;
}

/// Aggregate outcome of a `PullWorker.pullAll` cycle.
class PullRunSummary {
  const new({
    this.collections = const <PullCollectionSummary>[],
    this.fullSnapshotRun = false,
    this.fullSnapshotCollections = const <String>{},
    this.fullSnapshotReconciledAnomaly = false,
    this.claimsRefreshed = false,
    this.refreshedEnabledModules,
  });

  final List<PullCollectionSummary> collections;
  final bool fullSnapshotRun;
  final Set<String> fullSnapshotCollections;
  final bool fullSnapshotReconciledAnomaly;
  final bool claimsRefreshed;
  final Set<String>? refreshedEnabledModules;

  int get totalFetched => collections.fold(0, (sum, c) => sum + c.fetchedCount);
  int get totalApplied => collections.fold(0, (sum, c) => sum + c.appliedCount);
  int get totalSkippedStale =>
      collections.fold(0, (sum, c) => sum + c.skippedStaleCount);
  int get totalInvalidDocs =>
      collections.fold(0, (sum, c) => sum + c.invalidDocCount);
  int get totalTombstones =>
      collections.fold(0, (sum, c) => sum + c.tombstoneCount);
  bool get hasErrors => collections.any((c) => !c.succeeded);
  bool get anyCursorAnomaly => collections.any((c) => c.cursorAnomalyDetected);
}
