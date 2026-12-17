import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/providers.dart';

const String _companyId = '01J0000000C0MPANYA00000001';
const String _branchId = '01J0000000BRANCH0000000001';
const String _deviceId = '01J0000000DEV1CE0000000001';
const String _memberId = '01J0000000MEMBER0000000001';
const String _prodId = '01J0000000PR0DUCT000000001';
const String _unitId = '01J0000000UN1T000000000001';
const String _catId = '01J0000000CATEG0RY00000001';

/// Deterministic in-memory [SyncPullSource] supporting `(updatedAt, docId)`
/// cursor pagination, 2-minute overlap windows, and injectable mid-pagination
/// network errors (`docs/plan/steps/05-sync-engine.md` PR B).
class _FakePullSource implements SyncPullSource {
  PullDocument? companyDoc;
  PullDocument? branchDoc;
  final Map<String, List<PullDocument>> collections = {};
  final List<({String collection, int windowStartMs, PullCursor? after})>
  queries = [];

  String? failCollectionOnCall;
  int? failOnPageNumber;
  bool failCompanyPermissionDeniedOnce = false;
  final Set<String> alwaysFailCollections = <String>{};
  final Map<String, int> _pageCallCounts = {};

  void putDoc(String collection, PullDocument doc) {
    collections.putIfAbsent(collection, () => <PullDocument>[])
      ..removeWhere((existing) => existing.id == doc.id)
      ..add(doc);
  }

  @override
  Future<PullDocument?> fetchCompanyDoc({required String companyId}) async {
    if (failCompanyPermissionDeniedOnce) {
      failCompanyPermissionDeniedOnce = false;
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
        message: 'Stale permissionsVersion (pv) claim',
      );
    }
    return companyDoc;
  }

  @override
  Future<PullDocument?> fetchBranchDoc({
    required String companyId,
    required String branchId,
  }) async => branchDoc;

  @override
  Future<PullPage> fetchCollectionPage({
    required String companyId,
    required PullCollectionSpec spec,
    required String branchId,
    required int windowStartUpdatedAtMs,
    required PullCursor? pageAfterCursor,
    required int pageSize,
  }) async {
    queries.add((
      collection: spec.collection,
      windowStartMs: windowStartUpdatedAtMs,
      after: pageAfterCursor,
    ));

    final count = (_pageCallCounts[spec.collection] ?? 0) + 1;
    _pageCallCounts[spec.collection] = count;
    if (alwaysFailCollections.contains(spec.collection)) {
      throw StateError('Persistent failure on ${spec.collection}');
    }
    if (failCollectionOnCall == spec.collection &&
        (failOnPageNumber == null || failOnPageNumber == count)) {
      failCollectionOnCall = null;
      failOnPageNumber = null;
      throw StateError('Simulated network loss on ${spec.collection}');
    }

    final all = List<PullDocument>.from(
      collections[spec.collection] ?? const <PullDocument>[],
    )..sort((a, b) => a.cursor.compareTo(b.cursor));

    final matching = all.where((doc) {
      if (doc.updatedAtMs < windowStartUpdatedAtMs) return false;
      if (pageAfterCursor != null && !pageAfterCursor.isInitial) {
        return doc.cursor.compareTo(pageAfterCursor) > 0;
      }
      return true;
    }).toList();

    final hasMore = matching.length > pageSize;
    final pageDocs = hasMore ? matching.sublist(0, pageSize) : matching;

    return PullPage(
      documents: pageDocs,
      hasMore: hasMore,
      lastCursor: pageDocs.isEmpty ? pageAfterCursor : pageDocs.last.cursor,
    );
  }
}

void main() {
  group('PullCursor & FirestoreSyncPullSource parsing (TAS2-78)', () {
    test(
      'PullCursor computes 2-min overlap window and tie-breaks by docId',
      () {
        expect(PullCursor.initial.isInitial, isTrue);
        expect(PullCursor.initial.computeWindowStartMs(), 0);

        const early = PullCursor(updatedAtMs: 30000, docId: 'A');
        expect(early.computeWindowStartMs(), 0);

        const cursorA = PullCursor(updatedAtMs: 500000, docId: '01A');
        const cursorB = PullCursor(updatedAtMs: 500000, docId: '01B');
        const cursorC = PullCursor(updatedAtMs: 500001, docId: '01A');

        expect(cursorA.computeWindowStartMs(), 500000 - kPullOverlapWindowMs);
        expect(cursorA.compareTo(cursorB), lessThan(0));
        expect(cursorB.compareTo(cursorA), greaterThan(0));
        expect(cursorB.compareTo(cursorC), lessThan(0));
        expect(cursorA, const PullCursor(updatedAtMs: 500000, docId: '01A'));
        expect(
          cursorA.hashCode,
          const PullCursor(updatedAtMs: 500000, docId: '01A').hashCode,
        );
        expect(cursorA.toString(), contains('500000'));
      },
    );

    test('FirestoreSyncPullSource parses Timestamp, DateTime, int, and ISO '
        'strings', () {
      final ts = Timestamp.fromMillisecondsSinceEpoch(1735000000000);
      final dt = DateTime.utc(2026, 12, 15, 10);
      expect(FirestoreSyncPullSource.parseEpochMs(ts), 1735000000000);
      expect(
        FirestoreSyncPullSource.parseEpochMs(dt),
        dt.millisecondsSinceEpoch,
      );
      expect(FirestoreSyncPullSource.parseEpochMs(12345), 12345);
      expect(
        FirestoreSyncPullSource.parseEpochMs('2026-12-15T10:00:00.000Z'),
        dt.millisecondsSinceEpoch,
      );
      expect(FirestoreSyncPullSource.parseEpochMs(null), isNull);

      final parsed = FirestoreSyncPullSource.parseDocumentMap('doc-1', {
        'revision': 4,
        'updatedAt': ts,
        'createdAt': 1734999000000,
        'deletedAt': null,
        'name': 'ألبان',
      });
      expect(parsed.id, 'doc-1');
      expect(parsed.revision, 4);
      expect(parsed.updatedAtMs, 1735000000000);
      expect(parsed.createdAtMs, 1734999000000);
      expect(parsed.isDeleted, isFalse);

      final badRev = FirestoreSyncPullSource.parseDocumentMap('doc-bad', {
        'revision': 1.5,
        'updatedAt': ts,
      });
      expect(badRev.revision, -1);
      expect(FirestoreSyncPullSource.parseEpochMs(123.45), isNull);
    });

    test('mergeMembersDualPages merges bounded ordered slices cleanly across '
        'pages', () {
      PullDocument mk(String id, int ts) => PullDocument(
        id: id,
        revision: 1,
        updatedAtMs: ts,
        createdAtMs: ts,
        data: {'displayName': id},
      );

      // Page 1 (pageSize=2): branch query returns 3 docs (limit 3),
      // all-branches query returns 2 docs (including 1 duplicate id).
      final page1 = FirestoreSyncPullSource.mergeMembersDualPages(
        branchDocs: [mk('m1', 100), mk('m3', 300), mk('m5', 500)],
        allBranchesDocs: [mk('m2', 200), mk('m3', 300)],
        pageSize: 2,
        pageAfterCursor: null,
      );
      expect(page1.documents.map((d) => d.id).toList(), ['m1', 'm2']);
      expect(page1.hasMore, isTrue);
      expect(page1.lastCursor, const PullCursor(updatedAtMs: 200, docId: 'm2'));

      // Page 2 after m2: merged has m3, m5 (2 docs) and neither query hit
      // pageSize + 1 -> hasMore is false.
      final page2 = FirestoreSyncPullSource.mergeMembersDualPages(
        branchDocs: [mk('m3', 300), mk('m5', 500)],
        allBranchesDocs: [mk('m3', 300)],
        pageSize: 2,
        pageAfterCursor: page1.lastCursor,
      );
      expect(page2.documents.map((d) => d.id).toList(), ['m3', 'm5']);
      expect(page2.hasMore, isFalse);
      expect(page2.lastCursor, const PullCursor(updatedAtMs: 500, docId: 'm5'));
    });
  });

  group('PullWorker cursor, conflicts & projection caches (TAS2-78)', () {
    late AppDatabase db;
    late _FakePullSource source;
    late DateTime now;
    late PullWorker worker;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      source = _FakePullSource();
      now = DateTime.utc(2026, 12, 15, 10, 5);
      worker = PullWorker(
        db,
        source: source,
        now: () => now,
        pageSize: 3,
        autoFullSnapshotOnAnomaly: false,
      );
    });

    tearDown(() async {
      await db.close();
    });

    const categoriesSpec = PullCollectionSpec(
      collection: 'categories',
      requiredModule: AppModule.products,
      queryMode: PullQueryMode.companyCollection,
    );

    const productsSpec = PullCollectionSpec(
      collection: 'products',
      requiredModule: AppModule.products,
      queryMode: PullQueryMode.companyCollection,
    );

    const stockLevelsSpec = PullCollectionSpec(
      collection: 'stockLevels',
      requiredModule: AppModule.inventory,
      queryMode: PullQueryMode.branchScopedCollection,
      isProjection: true,
    );

    const partyBalancesSpec = PullCollectionSpec(
      collection: 'partyBalances',
      requiredModule: AppModule.parties,
      queryMode: PullQueryMode.companyCollection,
      isProjection: true,
    );

    test(
      'overlap window (cursor - 2 min) catches a late-committed write without '
      'losing data or regressing the cursor',
      () async {
        final t1 = DateTime.utc(2026, 12, 15, 10, 4).millisecondsSinceEpoch;
        final t2 = DateTime.utc(2026, 12, 15, 10, 5).millisecondsSinceEpoch;
        final tLate = DateTime.utc(
          2026,
          12,
          15,
          10,
          4,
          15,
        ).millisecondsSinceEpoch;

        source
          ..putDoc(
            'categories',
            PullDocument(
              id: '01J0000000CAT0000000000001',
              revision: 1,
              updatedAtMs: t1,
              createdAtMs: t1,
              data: const {'name': 'مشروبات', 'sortOrder': 1},
            ),
          )
          ..putDoc(
            'categories',
            PullDocument(
              id: '01J0000000CAT0000000000002',
              revision: 1,
              updatedAtMs: t2,
              createdAtMs: t2,
              data: const {'name': 'ألبان', 'sortOrder': 2},
            ),
          );

        final first = await worker.pullCollection(
          companyId: _companyId,
          branchId: _branchId,
          deviceId: _deviceId,
          spec: categoriesSpec,
        );
        expect(first.succeeded, isTrue);
        expect(first.appliedCount, 2);
        expect(
          await worker.readCursor('categories'),
          PullCursor(updatedAtMs: t2, docId: '01J0000000CAT0000000000002'),
        );

        // Late write arrives on server with timestamp 45s BEFORE cursor t2
        // (inside the 2-minute overlap window).
        source.putDoc(
          'categories',
          PullDocument(
            id: '01J0000000CAT0000000000003',
            revision: 1,
            updatedAtMs: tLate,
            createdAtMs: tLate,
            data: const {'name': 'مخبوزات متأخرة', 'sortOrder': 3},
          ),
        );

        final second = await worker.pullCollection(
          companyId: _companyId,
          branchId: _branchId,
          deviceId: _deviceId,
          spec: categoriesSpec,
        );
        expect(second.succeeded, isTrue);
        // Queried from t2 - 2 min so it received all 3 docs, applied the late
        // doc, and skipped the 2 already-present docs at revision 1!
        expect(source.queries.last.windowStartMs, t2 - kPullOverlapWindowMs);
        expect(second.appliedCount, 1);
        expect(second.skippedStaleCount, 2);

        final rows = await db.select(db.categories).get();
        expect(rows.length, 3);
        expect(rows.any((r) => r.id == '01J0000000CAT0000000000003'), isTrue);
        // Cursor stayed at t2 (monotonic, never regressed to tLate).
        expect(
          await worker.readCursor('categories'),
          PullCursor(updatedAtMs: t2, docId: '01J0000000CAT0000000000002'),
        );
      },
    );

    test('resumes cleanly from persisted page cursor after network loss '
        'mid-pagination', () async {
      final baseMs = DateTime.utc(2026, 12, 15, 9).millisecondsSinceEpoch;
      for (var i = 1; i <= 7; i++) {
        final ts =
            baseMs + i * 10 * 60 * 1000; // 10 min apart (> 2 min overlap)
        source.putDoc(
          'categories',
          PullDocument(
            id: '01J0000000CAT000000000000$i',
            revision: 1,
            updatedAtMs: ts,
            createdAtMs: ts,
            data: {'name': 'تصنيف $i', 'sortOrder': i},
          ),
        );
      }

      // Fail on page 2 of categories (pageSize = 3 -> page 1 succeeds with 3).
      source
        ..failCollectionOnCall = 'categories'
        ..failOnPageNumber = 2;

      final interrupted = await worker.pullCollection(
        companyId: _companyId,
        branchId: _branchId,
        deviceId: _deviceId,
        spec: categoriesSpec,
      );
      expect(interrupted.succeeded, isFalse);
      expect(interrupted.appliedCount, 3);
      expect(
        await worker.readCursor('categories'),
        PullCursor(
          updatedAtMs: baseMs + 3 * 10 * 60 * 1000,
          docId: '01J0000000CAT0000000000003',
        ),
      );

      // Resume pull after network returns -> skips doc 3 (same rev) and
      // pulls 4..7.
      final resumed = await worker.pullCollection(
        companyId: _companyId,
        branchId: _branchId,
        deviceId: _deviceId,
        spec: categoriesSpec,
      );
      expect(resumed.succeeded, isTrue);
      expect(resumed.appliedCount, 4);
      expect(resumed.skippedStaleCount, 1);

      final allRows = await db.select(db.categories).get();
      expect(allRows.length, 7);
      expect(
        await worker.readCursor('categories'),
        PullCursor(
          updatedAtMs: baseMs + 7 * 10 * 60 * 1000,
          docId: '01J0000000CAT0000000000007',
        ),
      );
    });

    test('enforces revision-wins, tombstones, wholesale product_units '
        'replacement, and products_fts indexing', () async {
      final fts = ProductsFtsIndex(db);
      final t1 = now.millisecondsSinceEpoch;

      // Rev 2 with 2 packaging units.
      source.putDoc(
        'products',
        PullDocument(
          id: _prodId,
          revision: 2,
          updatedAtMs: t1,
          createdAtMs: t1,
          data: {
            'name': 'لَبَن طازج 1 لتر',
            'nameEn': 'Fresh Milk 1L',
            'baseUnitId': _unitId,
            'sku': 'MLK-01',
            'sellingPrice': 3500,
            'costPrice': 2400,
            'units': [
              {
                'id': '01J0000000PU00000000000001',
                'name': 'علبة 6',
                'factorMilli': 6000,
                'sellingPrice': 20000,
              },
              {
                'id': '01J0000000PU00000000000002',
                'name': 'كرتونة 12',
                'factorMilli': 12000,
                'sellingPrice': 39000,
              },
            ],
          },
        ),
      );

      final r1 = await worker.pullCollection(
        companyId: _companyId,
        branchId: _branchId,
        deviceId: _deviceId,
        spec: productsSpec,
      );
      expect(r1.appliedCount, 1);
      expect((await db.select(db.productUnits).get()).length, 2);
      expect(await fts.searchProductIds('لبن'), [_prodId]);

      // Stale rev 1 must be ignored (never downgrades rev 2!).
      source.putDoc(
        'products',
        PullDocument(
          id: _prodId,
          revision: 1,
          updatedAtMs: t1 + 1000,
          createdAtMs: t1,
          data: const {
            'name': 'اسم قديم',
            'baseUnitId': _unitId,
            'sellingPrice': 1000,
            'units': <Object?>[],
          },
        ),
      );
      final rStale = await worker.pullCollection(
        companyId: _companyId,
        branchId: _branchId,
        deviceId: _deviceId,
        spec: productsSpec,
      );
      expect(rStale.appliedCount, 0);
      expect(rStale.skippedStaleCount, 1);
      expect(
        (await (db.select(
          db.products,
        )..where((t) => t.id.equals(_prodId))).getSingle()).sellingPrice,
        3500,
      );

      // Rev 3 replaces product_units wholesale with 1 new unit.
      source.putDoc(
        'products',
        PullDocument(
          id: _prodId,
          revision: 3,
          updatedAtMs: t1 + 2000,
          createdAtMs: t1,
          data: const {
            'name': 'لبن خالي الدسم',
            'baseUnitId': _unitId,
            'sellingPrice': 3800,
            'units': [
              {
                'id': '01J0000000PU00000000000003',
                'name': 'باكت 24',
                'factorMilli': 24000,
                'sellingPrice': 85000,
              },
            ],
          },
        ),
      );
      final r3 = await worker.pullCollection(
        companyId: _companyId,
        branchId: _branchId,
        deviceId: _deviceId,
        spec: productsSpec,
      );
      expect(r3.appliedCount, 1);
      final unitsAfterRev3 = await db.select(db.productUnits).get();
      expect(unitsAfterRev3.map((u) => u.id).toList(), [
        '01J0000000PU00000000000003',
      ]);
      expect(await fts.searchProductIds('خالي'), [_prodId]);

      // Rev 4 tombstones the product: sets deleted_at (never hard deletes),
      // clears product_units, and removes from products_fts.
      final deletedAtMs = t1 + 3000;
      source.putDoc(
        'products',
        PullDocument(
          id: _prodId,
          revision: 4,
          updatedAtMs: deletedAtMs,
          createdAtMs: t1,
          deletedAtMs: deletedAtMs,
          data: const {
            'name': 'لبن خالي الدسم',
            'baseUnitId': _unitId,
            'sellingPrice': 3800,
          },
        ),
      );
      final r4 = await worker.pullCollection(
        companyId: _companyId,
        branchId: _branchId,
        deviceId: _deviceId,
        spec: productsSpec,
      );
      expect(r4.tombstoneCount, 1);
      final tombstoned = await (db.select(
        db.products,
      )..where((t) => t.id.equals(_prodId))).getSingle();
      expect(tombstoned.deletedAt, deletedAtMs);
      expect(await db.select(db.productUnits).get(), isEmpty);
      expect(await fts.searchProductIds('لبن'), isEmpty);
    });

    test('rebases stock_snapshot preserving unprojected local movements and '
        'updates party_balances', () async {
      final committer = DocumentCommitter(db, now: () => now);
      final stockReader = StockReader(db);

      // Two offline sales commit seq 1 (-2000) and seq 2 (-3000).
      await committer.commit<void>(
        docType: 'sale',
        collection: 'sales',
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _memberId,
        movements: const [
          LocalMovementInput(
            productId: _prodId,
            quantityMilli: -2000,
            sourceType: 'SALE',
            lineNo: 1,
          ),
        ],
        buildPayload: (env) => {'id': env.id, 'seq': env.deviceSeq},
        writeDocument: (_) async {},
      );
      await committer.commit<void>(
        docType: 'sale',
        collection: 'sales',
        branchId: _branchId,
        deviceId: _deviceId,
        createdBy: _memberId,
        movements: const [
          LocalMovementInput(
            productId: _prodId,
            quantityMilli: -3000,
            sourceType: 'SALE',
            lineNo: 1,
          ),
        ],
        buildPayload: (env) => {'id': env.id, 'seq': env.deviceSeq},
        writeDocument: (_) async {},
      );

      // Pull 1: server snapshot has 10 units, lastSeqByDevice[device] = 0.
      source.putDoc(
        'stockLevels',
        PullDocument(
          id: '${_branchId}_$_prodId',
          revision: 1,
          updatedAtMs: now.millisecondsSinceEpoch,
          createdAtMs: now.millisecondsSinceEpoch,
          data: const {
            'branchId': _branchId,
            'productId': _prodId,
            'quantityMilli': 10000,
            'lastSeqByDevice': <String, Object?>{},
          },
        ),
      );
      await worker.pullCollection(
        companyId: _companyId,
        branchId: _branchId,
        deviceId: _deviceId,
        spec: stockLevelsSpec,
      );
      // Available = 10000 - 2000 - 3000 = 5000!
      expect(
        await stockReader.available(branchId: _branchId, productId: _prodId),
        5000,
      );
      expect((await db.select(db.localStockMovements).get()).length, 2);

      // Pull 2: server projector folded seq 1 -> quantityMilli = 8000,
      // lastSeqByDevice[device] = 1. seq 1 compacts, seq 2 remains intact!
      source.putDoc(
        'stockLevels',
        PullDocument(
          id: '${_branchId}_$_prodId',
          revision: 2,
          updatedAtMs: now.millisecondsSinceEpoch + 1000,
          createdAtMs: now.millisecondsSinceEpoch,
          data: const {
            'branchId': _branchId,
            'productId': _prodId,
            'quantityMilli': 8000,
            'lastSeqByDevice': <String, Object?>{_deviceId: 1},
          },
        ),
      );
      final rebaseRes = await worker.pullCollection(
        companyId: _companyId,
        branchId: _branchId,
        deviceId: _deviceId,
        spec: stockLevelsSpec,
      );
      expect(rebaseRes.compactedMovementsCount, 1);
      expect((await db.select(db.localStockMovements).get()).length, 1);
      // Available is STILL 8000 - 3000 = 5000 (zero double-counting!).
      expect(
        await stockReader.available(branchId: _branchId, productId: _prodId),
        5000,
      );

      // Party balances cache pull (revision-wins).
      source.putDoc(
        'partyBalances',
        PullDocument(
          id: 'customer_01J0000000CUST000000000001',
          revision: 2,
          updatedAtMs: now.millisecondsSinceEpoch,
          createdAtMs: now.millisecondsSinceEpoch,
          data: const {
            'partyType': 'customer',
            'partyId': '01J0000000CUST000000000001',
            'balance': 45000,
          },
        ),
      );
      final pbRes = await worker.pullCollection(
        companyId: _companyId,
        branchId: _branchId,
        deviceId: _deviceId,
        spec: partyBalancesSpec,
      );
      expect(pbRes.appliedCount, 1);
      final pbRow = await db.select(db.partyBalances).getSingle();
      expect(pbRow.balance, 45000);
      expect(pbRow.partyType, 'customer');
    });

    test('pullAll pulls all enabled collections, applies normal revision jumps '
        'without full snapshot, enforces per-collection nightly interval, and '
        'heals corrupted cursors on reference collections only', () async {
      final t1 = now.millisecondsSinceEpoch;
      source
        ..companyDoc = PullDocument(
          id: _companyId,
          revision: 1,
          updatedAtMs: t1,
          createdAtMs: t1,
          data: const {
            'code': 'DEMO',
            'legalName': 'شركة تسهيل',
            'tradeName': 'تسهيل',
            'defaultVatRateBp': 1400,
            'address': {'governorate': 'القاهرة'},
          },
        )
        ..branchDoc = PullDocument(
          id: _branchId,
          revision: 1,
          updatedAtMs: t1,
          createdAtMs: t1,
          data: const {
            'name': 'الفرع الرئيسي',
            'code': 'MAIN',
            'kind': 'store',
            'phone': '01000000000',
          },
        )
        ..putDoc(
          'roles',
          PullDocument(
            id: 'cashier',
            revision: 1,
            updatedAtMs: t1,
            createdAtMs: t1,
            data: const {
              'name': 'كاشير',
              'isSystem': true,
              'permissions': ['pos.sell'],
              'maxDiscountBp': 500,
            },
          ),
        )
        ..putDoc(
          'members',
          PullDocument(
            id: _memberId,
            revision: 1,
            updatedAtMs: t1,
            createdAtMs: t1,
            data: const {
              'displayName': 'أحمد كاشير',
              'roleId': 'cashier',
              'branchIds': [_branchId],
              'status': 'active',
            },
          ),
        )
        ..putDoc(
          'units',
          PullDocument(
            id: _unitId,
            revision: 1,
            updatedAtMs: t1,
            createdAtMs: t1,
            data: const {'name': 'قطعة', 'etaUnitCode': 'EA', 'decimals': 0},
          ),
        )
        ..putDoc(
          'categories',
          PullDocument(
            id: _catId,
            revision: 1,
            updatedAtMs: t1,
            createdAtMs: t1,
            data: const {'name': 'ألبان', 'sortOrder': 1},
          ),
        )
        ..putDoc(
          'productBarcodes',
          PullDocument(
            id: '6221234567890',
            revision: 1,
            updatedAtMs: t1,
            createdAtMs: t1,
            data: const {'productId': _prodId},
          ),
        )
        ..putDoc(
          'productBranchPrices',
          PullDocument(
            id: '${_branchId}_${_prodId}_base',
            revision: 1,
            updatedAtMs: t1,
            createdAtMs: t1,
            data: const {
              'branchId': _branchId,
              'productId': _prodId,
              'sellingPrice': 3900,
            },
          ),
        )
        ..putDoc(
          'customers',
          PullDocument(
            id: '01J0000000CUST000000000001',
            revision: 1,
            updatedAtMs: t1,
            createdAtMs: t1,
            data: const {
              'name': 'عميل 1',
              'phone': '01012345678',
              'creditLimit': 50000,
            },
          ),
        )
        ..putDoc(
          'suppliers',
          PullDocument(
            id: '01J0000000SUPP000000000001',
            revision: 1,
            updatedAtMs: t1,
            createdAtMs: t1,
            data: const {'name': 'مورد 1', 'phone': '01112345678'},
          ),
        )
        ..putDoc(
          'stockLevels',
          PullDocument(
            id: '${_branchId}_$_prodId',
            revision: 1,
            updatedAtMs: t1,
            createdAtMs: t1,
            data: const {
              'branchId': _branchId,
              'productId': _prodId,
              'quantityMilli': 10000,
            },
          ),
        );

      final fullWorker = PullWorker(db, source: source, now: () => now);

      // First pull runs as full snapshot (per-collection timestamps missing).
      expect(await fullWorker.isFullSnapshotDue(), isTrue);
      final firstAll = await fullWorker.pullAll(
        companyId: _companyId,
        branchId: _branchId,
        deviceId: _deviceId,
        enabledModules: AppModule.all,
      );
      expect(firstAll.hasErrors, isFalse);
      expect(firstAll.fullSnapshotRun, isTrue);
      expect(firstAll.totalApplied, 11);
      expect(await fullWorker.isFullSnapshotDue(), isFalse);

      // Next pull 1 hour later is incremental; a normal multi-edit revision
      // jump (rev 1 -> rev 5) on categories AND stockLevels applies directly
      // WITHOUT triggering a full snapshot!
      now = now.add(const Duration(hours: 1));
      source
        ..queries.clear()
        ..putDoc(
          'categories',
          PullDocument(
            id: _catId,
            revision: 5,
            updatedAtMs: now.millisecondsSinceEpoch,
            createdAtMs: t1,
            data: const {'name': 'ألبان وأجبان', 'sortOrder': 2},
          ),
        )
        ..putDoc(
          'stockLevels',
          PullDocument(
            id: '${_branchId}_$_prodId',
            revision: 9,
            updatedAtMs: now.millisecondsSinceEpoch,
            createdAtMs: t1,
            data: const {
              'branchId': _branchId,
              'productId': _prodId,
              'quantityMilli': 6000,
            },
          ),
        );
      final secondAll = await fullWorker.pullAll(
        companyId: _companyId,
        branchId: _branchId,
        deviceId: _deviceId,
        enabledModules: AppModule.all,
      );
      expect(secondAll.fullSnapshotRun, isFalse);
      expect(secondAll.fullSnapshotReconciledAnomaly, isFalse);
      expect(secondAll.anyCursorAnomaly, isFalse);
      final catQueries = source.queries
          .where((q) => q.collection == 'categories')
          .toList();
      expect(catQueries.length, 1);
      expect(catQueries.single.windowStartMs, greaterThan(0));
      final updatedCat = await (db.select(
        db.categories,
      )..where((t) => t.id.equals(_catId))).getSingle();
      expect(updatedCat.revision, 5);
      expect(updatedCat.name, 'ألبان وأجبان');
      final updatedStock = await db.select(db.stockSnapshot).getSingle();
      expect(updatedStock.revision, 9);
      expect(updatedStock.quantityMilli, 6000);

      // Corrupt cursors into the future on both `categories` (reference) and
      // `stockLevels` (projection): ONLY `categories` auto-reconciles and
      // heals its cursor; `stockLevels` never auto-snapshots on anomaly.
      final futureMs = now.add(const Duration(days: 30)).millisecondsSinceEpoch;
      await db
          .into(db.syncCursors)
          .insertOnConflictUpdate(
            SyncCursorsCompanion.insert(
              collection: 'categories',
              updatedAt: Value(futureMs),
              docId: const Value('future'),
            ),
          );
      await db
          .into(db.syncCursors)
          .insertOnConflictUpdate(
            SyncCursorsCompanion.insert(
              collection: 'stockLevels',
              updatedAt: Value(futureMs),
              docId: const Value('future'),
            ),
          );
      source.queries.clear();
      final healedRun = await fullWorker.pullAll(
        companyId: _companyId,
        branchId: _branchId,
        deviceId: _deviceId,
        enabledModules: AppModule.all,
      );
      expect(healedRun.fullSnapshotReconciledAnomaly, isTrue);
      expect(healedRun.fullSnapshotCollections, const {'categories'});
      final healedCatCursor = await fullWorker.readCursor('categories');
      expect(healedCatCursor.updatedAtMs, now.millisecondsSinceEpoch);
      final stockQueriesAfterCorrupt = source.queries
          .where((q) => q.collection == 'stockLevels')
          .toList();
      expect(stockQueriesAfterCorrupt.length, 1);
      expect(stockQueriesAfterCorrupt.single.windowStartMs, greaterThan(0));

      // After 25 hours, nightly full snapshot becomes due again.
      now = now.add(const Duration(hours: 25));
      expect(await fullWorker.isFullSnapshotDue(), isTrue);

      // Disabled modules (e.g. omitting `parties`) skip customers/suppliers.
      source.queries.clear();
      await fullWorker.pullAll(
        companyId: _companyId,
        branchId: _branchId,
        deviceId: _deviceId,
        enabledModules: const {AppModule.core},
      );
      expect(source.queries.map((q) => q.collection).toSet(), const {
        'roles',
        'members',
      });
    });

    test('one failing collection does not force healthy collections to '
        're-snapshot or freeze last_pull_at', () async {
      final t1 = now.millisecondsSinceEpoch;
      source
        ..putDoc(
          'categories',
          PullDocument(
            id: _catId,
            revision: 1,
            updatedAtMs: t1,
            createdAtMs: t1,
            data: const {'name': 'ألبان'},
          ),
        )
        ..putDoc(
          'stockLevels',
          PullDocument(
            id: '${_branchId}_$_prodId',
            revision: 1,
            updatedAtMs: t1,
            createdAtMs: t1,
            data: const {
              'branchId': _branchId,
              'productId': _prodId,
              'quantityMilli': 5000,
            },
          ),
        )
        ..alwaysFailCollections.add('stockLevels');

      final fullWorker = PullWorker(db, source: source, now: () => now);
      final run1 = await fullWorker.pullAll(
        companyId: _companyId,
        branchId: _branchId,
        deviceId: _deviceId,
        enabledModules: const {
          AppModule.core,
          AppModule.products,
          AppModule.inventory,
        },
      );
      expect(run1.hasErrors, isTrue);
      expect(await fullWorker.isFullSnapshotDueFor('categories'), isFalse);
      expect(await fullWorker.isFullSnapshotDueFor('stockLevels'), isTrue);

      // `last_pull_at` still moved forward because healthy collections ran.
      final lastPullRow =
          await (db.select(db.syncState)
                ..where((t) => t.key.equals(SyncStateKeys.lastPullAt)))
              .getSingleOrNull();
      expect(lastPullRow?.value, '$t1');

      // 5 minutes later, `stockLevels` recovers: ONLY `stockLevels` runs a
      // full snapshot (`windowStartMs == 0`), while `categories` stays
      // incremental (`windowStartMs > 0`).
      now = now.add(const Duration(minutes: 5));
      source
        ..alwaysFailCollections.clear()
        ..queries.clear();
      final run2 = await fullWorker.pullAll(
        companyId: _companyId,
        branchId: _branchId,
        deviceId: _deviceId,
        enabledModules: const {
          AppModule.core,
          AppModule.products,
          AppModule.inventory,
        },
      );
      expect(run2.hasErrors, isFalse);
      expect(run2.fullSnapshotCollections, const {'stockLevels'});
      final catQ = source.queries.singleWhere(
        (q) => q.collection == 'categories',
      );
      final stockQ = source.queries.singleWhere(
        (q) => q.collection == 'stockLevels',
      );
      expect(catQ.windowStartMs, greaterThan(0));
      expect(stockQ.windowStartMs, 0);
      expect(await fullWorker.isFullSnapshotDueFor('stockLevels'), isFalse);
    });

    test('skips non-integral money/quantity docs instead of truncating and '
        'reports them without blocking valid siblings', () async {
      final t1 = now.millisecondsSinceEpoch;
      final reported = <({String collection, String docId, String reason})>[];
      final strictWorker = PullWorker(
        db,
        source: source,
        now: () => now,
        onInvalidDocument: (collection, docId, reason) {
          reported.add((collection: collection, docId: docId, reason: reason));
        },
      );

      // Malformed fractional sellingPrice alongside a valid sibling product.
      source
        ..putDoc(
          'products',
          PullDocument(
            id: '01J0000000PR0DBAD000000001',
            revision: 1,
            updatedAtMs: t1,
            createdAtMs: t1,
            data: const {
              'name': 'صنف بسعر عشري خاطئ',
              'baseUnitId': _unitId,
              'sellingPrice': 35.5,
            },
          ),
        )
        ..putDoc(
          'products',
          PullDocument(
            id: '01J0000000PR0DBAD000000002',
            revision: 1,
            updatedAtMs: t1 + 100,
            createdAtMs: t1,
            data: const {
              'name': 'صنف بوحدة عشري خاطئ',
              'baseUnitId': _unitId,
              'sellingPrice': 3500,
              'units': [
                {
                  'id': '01J0000000PUBAD00000000001',
                  'name': 'كرتونة',
                  'factorMilli': 12.5,
                },
              ],
            },
          ),
        )
        ..putDoc(
          'products',
          PullDocument(
            id: _prodId,
            revision: 1,
            updatedAtMs: t1 + 200,
            createdAtMs: t1,
            data: const {
              'name': 'صنف سليم',
              'baseUnitId': _unitId,
              'sellingPrice': 3500.0, // integral double is accepted
            },
          ),
        )
        ..putDoc(
          'stockLevels',
          PullDocument(
            id: '${_branchId}_$_prodId',
            revision: 1,
            updatedAtMs: t1,
            createdAtMs: t1,
            data: const {
              'branchId': _branchId,
              'productId': _prodId,
              'quantityMilli': 10.25,
            },
          ),
        );

      final prodRes = await strictWorker.pullCollection(
        companyId: _companyId,
        branchId: _branchId,
        deviceId: _deviceId,
        spec: productsSpec,
      );
      expect(prodRes.invalidDocCount, 2);
      expect(prodRes.appliedCount, 1);
      final savedProducts = await db.select(db.products).get();
      expect(savedProducts.map((p) => p.id).toList(), [_prodId]);
      expect(savedProducts.single.sellingPrice, 3500);

      final stockRes = await strictWorker.pullCollection(
        companyId: _companyId,
        branchId: _branchId,
        deviceId: _deviceId,
        spec: stockLevelsSpec,
      );
      expect(stockRes.invalidDocCount, 1);
      expect(stockRes.appliedCount, 0);
      expect(await db.select(db.stockSnapshot).get(), isEmpty);

      expect(reported.length, 3);
      expect(reported.map((r) => r.collection).toList(), [
        'products',
        'products',
        'stockLevels',
      ]);
    });

    test('syncLifecycleProvider wires pullWorkerProvider on activation, '
        'connectivity online, and resume', () async {
      final t1 = now.millisecondsSinceEpoch;
      source.putDoc(
        'categories',
        PullDocument(
          id: _catId,
          revision: 1,
          updatedAtMs: t1,
          createdAtMs: t1,
          data: const {'name': 'ألبان'},
        ),
      );

      final identity = DeviceIdentity(
        companyId: _companyId,
        deviceId: _deviceId,
        branchId: _branchId,
        invoicePrefix: 'D1',
        label: 'كاشير 1',
        activatedAtMs: t1,
      );
      final onlineController = StreamController<bool>.broadcast();
      addTearDown(onlineController.close);

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
          initialDeviceIdentityProvider.overrideWithValue(identity),
          syncPullSourceProvider.overrideWithValue(source),
          syncPushTransportProvider.overrideWithValue(_NoopPushTransport()),
          outboxBackupPathProvider.overrideWithValue(() async => null),
          connectivityMonitorProvider.overrideWithValue(
            StreamConnectivityMonitor(onlineController.stream),
          ),
        ],
      );
      addTearDown(container.dispose);

      final lastSyncSub = container.listen(lastSyncAtProvider, (_, _) {});
      addTearDown(lastSyncSub.close);

      final lifecycle = container.read(syncLifecycleProvider);
      expect(lifecycle.isActive, isTrue);

      // Wait for initial pull triggered on activation.
      for (var i = 0; i < 40; i++) {
        if ((await db.select(db.categories).get()).isNotEmpty) break;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect((await db.select(db.categories).get()).length, 1);

      // Add a second category, emit connectivity online -> pulls automatically!
      now = now.add(const Duration(minutes: 1));
      source.putDoc(
        'categories',
        PullDocument(
          id: '01J0000000CAT0000000000099',
          revision: 1,
          updatedAtMs: now.millisecondsSinceEpoch,
          createdAtMs: now.millisecondsSinceEpoch,
          data: const {'name': 'عصائر'},
        ),
      );
      onlineController.add(true);
      for (var i = 0; i < 40; i++) {
        if ((await db.select(db.categories).get()).length == 2) break;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect((await db.select(db.categories).get()).length, 2);

      // Explicit triggerPull updates lastSyncAtProvider via last_pull_at.
      final pulled = await lifecycle.triggerPull();
      expect(pulled?.hasErrors, isFalse);

      int? latestSync;
      for (var i = 0; i < 30; i++) {
        latestSync = container.read(lastSyncAtProvider).asData?.value;
        if (latestSync == now.millisecondsSinceEpoch) break;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(latestSync, now.millisecondsSinceEpoch);
    });

    test('maps stockLevels.lastSaleAt into stock_snapshot.last_sale_at_ms '
        '(TAS2-27)', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final source = _FakePullSource();
      final saleAtMs = DateTime.utc(
        2026,
        12,
        14,
        15,
        30,
      ).millisecondsSinceEpoch;
      source.putDoc(
        'stockLevels',
        PullDocument(
          id: '${_branchId}_$_prodId',
          revision: 1,
          updatedAtMs: saleAtMs,
          createdAtMs: saleAtMs,
          data: <String, Object?>{
            'branchId': _branchId,
            'productId': _prodId,
            'quantityMilli': 8000,
            'lastSaleAt': Timestamp.fromMillisecondsSinceEpoch(saleAtMs),
            'lastSeqByDevice': <String, Object?>{_deviceId: 3},
          },
        ),
      );

      final worker = PullWorker(db, source: source);
      final spec = kPullCollectionSpecs.firstWhere(
        (s) => s.collection == 'stockLevels',
      );
      final first = await worker.pullCollection(
        companyId: _companyId,
        branchId: _branchId,
        deviceId: _deviceId,
        spec: spec,
        fullSnapshot: true,
      );
      expect(first.appliedCount, 1);
      var snap = await db.select(db.stockSnapshot).getSingle();
      expect(snap.quantityMilli, 8000);
      expect(snap.lastSaleAtMs, saleAtMs);

      // Subsequent non-sale revision with null lastSaleAt keeps existing value.
      source.putDoc(
        'stockLevels',
        PullDocument(
          id: '${_branchId}_$_prodId',
          revision: 2,
          updatedAtMs: saleAtMs + 60000,
          createdAtMs: saleAtMs,
          data: <String, Object?>{
            'branchId': _branchId,
            'productId': _prodId,
            'quantityMilli': 7000,
            'lastSaleAt': null,
            'lastSeqByDevice': <String, Object?>{_deviceId: 4},
          },
        ),
      );
      final second = await worker.pullCollection(
        companyId: _companyId,
        branchId: _branchId,
        deviceId: _deviceId,
        spec: spec,
        fullSnapshot: true,
      );
      expect(second.appliedCount, 1);
      snap = await db.select(db.stockSnapshot).getSingle();
      expect(snap.quantityMilli, 7000);
      expect(snap.lastSaleAtMs, saleAtMs);
    });

    test(
      'refreshes device claims on permission-denied stale pv and pulls newly '
      'enabled module within the same pull (TAS2-73 AC #1)',
      () async {
        const expCatId = '01J0000000EXPCAT0000000001';
        source
          ..failCompanyPermissionDeniedOnce = true
          ..companyDoc = PullDocument(
            id: _companyId,
            revision: 1,
            updatedAtMs: now.millisecondsSinceEpoch,
            createdAtMs: now.millisecondsSinceEpoch,
            data: <String, Object?>{
              'code': 'DEMO',
              'legalName': 'شركة تسهيل',
              'tradeName': 'تسهيل',
              'permissionsVersion': 2,
            },
          )
          ..putDoc(
            'expenseCategories',
            PullDocument(
              id: expCatId,
              revision: 1,
              updatedAtMs: now.millisecondsSinceEpoch,
              createdAtMs: now.millisecondsSinceEpoch,
              data: <String, Object?>{'name': 'كهرباء', 'isActive': true},
            ),
          );

        var refreshCalls = 0;
        final workerWithRefresh = PullWorker(
          db,
          source: source,
          now: () => now,
          onRefreshDeviceClaims:
              ({expectedPermissionsVersion, permissionDenied = false}) async {
                refreshCalls++;
                expect(permissionDenied, isTrue);
                return const <String>{
                  AppModule.core,
                  AppModule.syncAdmin,
                  AppModule.expenses,
                };
              },
        );

        final run = await workerWithRefresh.pullAll(
          companyId: _companyId,
          branchId: _branchId,
          deviceId: _deviceId,
          enabledModules: const <String>{AppModule.core, AppModule.syncAdmin},
        );

        expect(refreshCalls, 1);
        expect(run.claimsRefreshed, isTrue);
        expect(run.refreshedEnabledModules, contains(AppModule.expenses));
        expect(
          run.collections.any(
            (c) => c.collection == 'expenseCategories' && c.appliedCount == 1,
          ),
          isTrue,
        );

        final pvRow =
            await (db.select(
                  db.syncState,
                )..where((t) => t.key.equals(SyncStateKeys.permissionsVersion)))
                .getSingle();
        expect(pvRow.value, '2');
      },
    );

    test('refreshes claims on permissionsVersion bump even when revision '
        'is unchanged', () async {
      source.companyDoc = PullDocument(
        id: _companyId,
        revision: 1,
        updatedAtMs: now.millisecondsSinceEpoch,
        createdAtMs: now.millisecondsSinceEpoch,
        data: <String, Object?>{
          'code': 'DEMO',
          'legalName': 'شركة تسهيل',
          'tradeName': 'تسهيل',
          'permissionsVersion': 1,
        },
      );

      var refreshCalls = 0;
      final workerWithRefresh = PullWorker(
        db,
        source: source,
        now: () => now,
        onRefreshDeviceClaims:
            ({expectedPermissionsVersion, permissionDenied = false}) async {
              refreshCalls++;
              return expectedPermissionsVersion == 2
                  ? const <String>{
                      AppModule.core,
                      AppModule.syncAdmin,
                      AppModule.parties,
                    }
                  : const <String>{AppModule.core, AppModule.syncAdmin};
            },
      );

      // Initial pull observes pv=1
      final first = await workerWithRefresh.pullAll(
        companyId: _companyId,
        branchId: _branchId,
        deviceId: _deviceId,
        enabledModules: const <String>{AppModule.core, AppModule.syncAdmin},
      );
      expect(first.claimsRefreshed, isTrue);
      expect(refreshCalls, 1);

      // Second pull with same pv=1 does not refresh
      final second = await workerWithRefresh.pullAll(
        companyId: _companyId,
        branchId: _branchId,
        deviceId: _deviceId,
        enabledModules: const <String>{AppModule.core, AppModule.syncAdmin},
      );
      expect(second.claimsRefreshed, isFalse);
      expect(refreshCalls, 1);

      // Super-admin calls setCompanyModules -> pv bumps to 2 (revision stays 1)
      source.companyDoc = PullDocument(
        id: _companyId,
        revision: 1,
        updatedAtMs: now.millisecondsSinceEpoch + 1000,
        createdAtMs: now.millisecondsSinceEpoch,
        data: <String, Object?>{
          'code': 'DEMO',
          'legalName': 'شركة تسهيل',
          'tradeName': 'تسهيل',
          'permissionsVersion': 2,
        },
      );
      final third = await workerWithRefresh.pullAll(
        companyId: _companyId,
        branchId: _branchId,
        deviceId: _deviceId,
        enabledModules: const <String>{AppModule.core, AppModule.syncAdmin},
      );
      expect(third.claimsRefreshed, isTrue);
      expect(refreshCalls, 2);
      expect(third.refreshedEnabledModules, contains(AppModule.parties));
    });
  });
}

class _NoopPushTransport implements SyncPushTransport {
  @override
  Future<SyncPushResponse> pushBatch(SyncPushRequest request) async {
    return SyncPushResponse(
      serverTimeMs: request.deviceNowMs,
      clockOffsetMs: 0,
      clockSkew: false,
      deviceStatus: 'active',
      lastAckedSeq: 0,
      results: const [],
    );
  }
}
