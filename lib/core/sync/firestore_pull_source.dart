import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:tashil_erp/core/sync/pull_models.dart';

/// Production read-only [SyncPullSource] backed by Cloud Firestore
/// (`sync-strategy §4`, `firestore.rules`).
///
/// Clients never write Firestore directly; all queries strictly respect the
/// tenant, branch, and module constraints in `firestore.rules` (including the
/// dual-query pattern for `members`).
class FirestoreSyncPullSource implements SyncPullSource {
  new({this.firestore});

  final FirebaseFirestore? firestore;

  FirebaseFirestore get _db => firestore ?? FirebaseFirestore.instance;

  @override
  Future<PullDocument?> fetchCompanyDoc({required String companyId}) async {
    final snap = await _db.doc('companies/$companyId').get();
    if (!snap.exists) return null;
    final data = snap.data();
    if (data == null) return null;
    return parseDocumentMap(snap.id, data);
  }

  @override
  Future<PullDocument?> fetchBranchDoc({
    required String companyId,
    required String branchId,
  }) async {
    final snap = await _db.doc('companies/$companyId/branches/$branchId').get();
    if (!snap.exists) return null;
    final data = snap.data();
    if (data == null) return null;
    return parseDocumentMap(snap.id, data);
  }

  @override
  Future<PullPage> fetchCollectionPage({
    required String companyId,
    required PullCollectionSpec spec,
    required String branchId,
    required int windowStartUpdatedAtMs,
    required PullCursor? pageAfterCursor,
    required int pageSize,
  }) async {
    final colRef = _db.collection('companies/$companyId/${spec.collection}');
    final windowTs = Timestamp.fromMillisecondsSinceEpoch(
      windowStartUpdatedAtMs,
    );

    if (spec.queryMode == PullQueryMode.membersDualQuery) {
      return await _fetchMembersDualQuery(
        colRef: colRef,
        branchId: branchId,
        windowTs: windowTs,
        pageAfterCursor: pageAfterCursor,
        pageSize: pageSize,
      );
    }

    if (spec.queryMode == PullQueryMode.transferDualQuery) {
      return await _fetchTransferDualQuery(
        colRef: colRef,
        branchId: branchId,
        windowTs: windowTs,
        pageAfterCursor: pageAfterCursor,
        pageSize: pageSize,
      );
    }

    Query<Map<String, dynamic>> query = colRef;
    if (spec.queryMode == PullQueryMode.branchScopedCollection) {
      query = query.where('branchId', isEqualTo: branchId);
    }

    query = query
        .where('updatedAt', isGreaterThanOrEqualTo: windowTs)
        .orderBy('updatedAt')
        .orderBy(FieldPath.documentId);

    if (pageAfterCursor != null && !pageAfterCursor.isInitial) {
      query = query.startAfter(<Object>[
        Timestamp.fromMillisecondsSinceEpoch(pageAfterCursor.updatedAtMs),
        pageAfterCursor.docId,
      ]);
    }

    // Fetch pageSize + 1 to detect whether additional pages remain cleanly.
    final snap = await query.limit(pageSize + 1).get();
    final hasMore = snap.docs.length > pageSize;
    final pageDocs = hasMore ? snap.docs.sublist(0, pageSize) : snap.docs;
    final parsed = pageDocs
        .map((doc) => parseDocumentMap(doc.id, doc.data()))
        .toList(growable: false);

    return PullPage(
      documents: parsed,
      hasMore: hasMore,
      lastCursor: parsed.isEmpty ? pageAfterCursor : parsed.last.cursor,
    );
  }

  /// Executes the two bounded, ordered list queries required by
  /// `firestore.rules` (lines 324–326) so devices only read members assigned
  /// to their branch or all branches (`branchIds == []`), then merges both
  /// `pageSize + 1` slices cleanly by `(updatedAtMs, id)`.
  Future<PullPage> _fetchMembersDualQuery({
    required CollectionReference<Map<String, dynamic>> colRef,
    required String branchId,
    required Timestamp windowTs,
    required PullCursor? pageAfterCursor,
    required int pageSize,
  }) async {
    var branchQuery = colRef
        .where('branchIds', arrayContains: branchId)
        .where('updatedAt', isGreaterThanOrEqualTo: windowTs)
        .orderBy('updatedAt')
        .orderBy(FieldPath.documentId);

    var allBranchesQuery = colRef
        .where('branchIds', isEqualTo: const <String>[])
        .where('updatedAt', isGreaterThanOrEqualTo: windowTs)
        .orderBy('updatedAt')
        .orderBy(FieldPath.documentId);

    if (pageAfterCursor != null && !pageAfterCursor.isInitial) {
      final cursorValues = <Object>[
        Timestamp.fromMillisecondsSinceEpoch(pageAfterCursor.updatedAtMs),
        pageAfterCursor.docId,
      ];
      branchQuery = branchQuery.startAfter(cursorValues);
      allBranchesQuery = allBranchesQuery.startAfter(cursorValues);
    }

    final results = await Future.wait<QuerySnapshot<Map<String, dynamic>>>([
      branchQuery.limit(pageSize + 1).get(),
      allBranchesQuery.limit(pageSize + 1).get(),
    ]);

    final branchDocs = results[0].docs
        .map((doc) => parseDocumentMap(doc.id, doc.data()))
        .toList(growable: false);
    final allBranchesDocs = results[1].docs
        .map((doc) => parseDocumentMap(doc.id, doc.data()))
        .toList(growable: false);

    return mergeMembersDualPages(
      branchDocs: branchDocs,
      allBranchesDocs: allBranchesDocs,
      pageSize: pageSize,
      pageAfterCursor: pageAfterCursor,
    );
  }

  /// Executes the two bounded, ordered list queries required by
  /// `firestore.rules` lines 529–547 so devices read transfers where their
  /// branch is either `fromBranchId` or `toBranchId`, then merges both
  /// `pageSize + 1` slices cleanly by `(updatedAtMs, id)` (`TAS2-41`).
  Future<PullPage> _fetchTransferDualQuery({
    required CollectionReference<Map<String, dynamic>> colRef,
    required String branchId,
    required Timestamp windowTs,
    required PullCursor? pageAfterCursor,
    required int pageSize,
  }) async {
    var fromQuery = colRef
        .where('fromBranchId', isEqualTo: branchId)
        .where('updatedAt', isGreaterThanOrEqualTo: windowTs)
        .orderBy('updatedAt')
        .orderBy(FieldPath.documentId);

    var toQuery = colRef
        .where('toBranchId', isEqualTo: branchId)
        .where('updatedAt', isGreaterThanOrEqualTo: windowTs)
        .orderBy('updatedAt')
        .orderBy(FieldPath.documentId);

    if (pageAfterCursor != null && !pageAfterCursor.isInitial) {
      final cursorValues = <Object>[
        Timestamp.fromMillisecondsSinceEpoch(pageAfterCursor.updatedAtMs),
        pageAfterCursor.docId,
      ];
      fromQuery = fromQuery.startAfter(cursorValues);
      toQuery = toQuery.startAfter(cursorValues);
    }

    final results = await Future.wait<QuerySnapshot<Map<String, dynamic>>>([
      fromQuery.limit(pageSize + 1).get(),
      toQuery.limit(pageSize + 1).get(),
    ]);

    final fromDocs = results[0].docs
        .map((doc) => parseDocumentMap(doc.id, doc.data()))
        .toList(growable: false);
    final toDocs = results[1].docs
        .map((doc) => parseDocumentMap(doc.id, doc.data()))
        .toList(growable: false);

    return mergeMembersDualPages(
      branchDocs: fromDocs,
      allBranchesDocs: toDocs,
      pageSize: pageSize,
      pageAfterCursor: pageAfterCursor,
    );
  }

  /// Merges two pre-ordered `limit(pageSize + 1)` slices from the `members`
  /// dual query into a single deduplicated, cursor-paginated [PullPage].
  static PullPage mergeMembersDualPages({
    required List<PullDocument> branchDocs,
    required List<PullDocument> allBranchesDocs,
    required int pageSize,
    required PullCursor? pageAfterCursor,
  }) {
    final byId = <String, PullDocument>{};
    for (final doc in branchDocs) {
      byId[doc.id] = doc;
    }
    for (final doc in allBranchesDocs) {
      byId[doc.id] = doc;
    }

    final merged = byId.values.toList()
      ..sort((a, b) => a.cursor.compareTo(b.cursor));

    final hasMore =
        merged.length > pageSize ||
        branchDocs.length > pageSize ||
        allBranchesDocs.length > pageSize;
    final pageDocs = merged.length > pageSize
        ? merged.sublist(0, pageSize)
        : merged;

    return PullPage(
      documents: pageDocs,
      hasMore: hasMore,
      lastCursor: pageDocs.isEmpty ? pageAfterCursor : pageDocs.last.cursor,
    );
  }

  /// Normalizes a Firestore document map (converting `Timestamp`/`DateTime`
  /// fields to epoch ms UTC ints) into a [PullDocument].
  static PullDocument parseDocumentMap(
    String id,
    Map<String, Object?> rawData,
  ) {
    final updatedAtMs = parseEpochMs(rawData['updatedAt']) ?? 0;
    final createdAtMs = parseEpochMs(rawData['createdAt']) ?? updatedAtMs;
    final deletedAtMs = parseEpochMs(rawData['deletedAt']);
    final revRaw = rawData['revision'];
    final int revision;
    if (revRaw == null) {
      revision = 1;
    } else if (revRaw is int) {
      revision = revRaw;
    } else if (revRaw is double &&
        revRaw.isFinite &&
        revRaw == revRaw.truncateToDouble()) {
      revision = revRaw.toInt();
    } else {
      // Non-integral or malformed revision — rejected by PullWorker.
      revision = -1;
    }

    return PullDocument(
      id: id,
      revision: revision,
      updatedAtMs: updatedAtMs,
      createdAtMs: createdAtMs,
      deletedAtMs: deletedAtMs,
      data: Map<String, Object?>.unmodifiable(rawData),
    );
  }

  /// Converts Firestore `Timestamp`, `DateTime`, integral `num`, or ISO-8601
  /// `String` into epoch milliseconds UTC.
  static int? parseEpochMs(Object? value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is double &&
        value.isFinite &&
        value == value.truncateToDouble()) {
      return value.toInt();
    }
    if (value is Timestamp) return value.millisecondsSinceEpoch;
    if (value is DateTime) return value.toUtc().millisecondsSinceEpoch;
    if (value is String && value.isNotEmpty) {
      return DateTime.tryParse(value)?.toUtc().millisecondsSinceEpoch;
    }
    return null;
  }
}
