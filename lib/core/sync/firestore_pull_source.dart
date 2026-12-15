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

  /// Executes the two list queries required by `firestore.rules` (lines
  /// 324–326) so devices only read members assigned to their branch or all
  /// branches (`branchIds == []`), then merges, deduplicates, and sorts by
  /// `(updatedAtMs, id)`.
  Future<PullPage> _fetchMembersDualQuery({
    required CollectionReference<Map<String, dynamic>> colRef,
    required String branchId,
    required Timestamp windowTs,
    required PullCursor? pageAfterCursor,
    required int pageSize,
  }) async {
    final results = await Future.wait<QuerySnapshot<Map<String, dynamic>>>([
      colRef
          .where('branchIds', arrayContains: branchId)
          .where('updatedAt', isGreaterThanOrEqualTo: windowTs)
          .get(),
      colRef
          .where('branchIds', isEqualTo: const <String>[])
          .where('updatedAt', isGreaterThanOrEqualTo: windowTs)
          .get(),
    ]);

    final byId = <String, PullDocument>{};
    for (final snap in results) {
      for (final doc in snap.docs) {
        byId[doc.id] = parseDocumentMap(doc.id, doc.data());
      }
    }

    final sorted = byId.values.toList()
      ..sort((a, b) => a.cursor.compareTo(b.cursor));

    final filtered = pageAfterCursor == null || pageAfterCursor.isInitial
        ? sorted
        : sorted
              .where((doc) => doc.cursor.compareTo(pageAfterCursor) > 0)
              .toList(growable: false);

    final hasMore = filtered.length > pageSize;
    final pageDocs = hasMore ? filtered.sublist(0, pageSize) : filtered;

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
    final revision = revRaw is num ? revRaw.toInt() : 1;

    return PullDocument(
      id: id,
      revision: revision,
      updatedAtMs: updatedAtMs,
      createdAtMs: createdAtMs,
      deletedAtMs: deletedAtMs,
      data: Map<String, Object?>.unmodifiable(rawData),
    );
  }

  /// Converts Firestore `Timestamp`, `DateTime`, `int`, or ISO-8601 `String`
  /// into epoch milliseconds UTC.
  static int? parseEpochMs(Object? value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is Timestamp) return value.millisecondsSinceEpoch;
    if (value is DateTime) return value.toUtc().millisecondsSinceEpoch;
    if (value is String && value.isNotEmpty) {
      return DateTime.tryParse(value)?.toUtc().millisecondsSinceEpoch;
    }
    return null;
  }
}
