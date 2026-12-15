import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/member_repository.dart';
import 'package:tashil_erp/core/auth/member_session_provider.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/role.dart';
import 'package:tashil_erp/core/auth/role_repository.dart';
import 'package:tashil_erp/core/auth/roles_permissions_provider.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/arabic_fts.dart';
import 'package:tashil_erp/core/database/database_provider.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/sync/master_data_client.dart';
import 'package:tashil_erp/core/sync/pull_models.dart';
import 'package:tashil_erp/core/sync/pull_worker.dart';
import 'package:tashil_erp/core/sync/sync_provider.dart';
import 'package:tashil_erp/features/products/data/product_repository.dart';
import 'package:tashil_erp/features/products/data/product_search_repository.dart';
import 'package:tashil_erp/features/products/domain/product_form_models.dart';
import 'package:tashil_erp/features/products/presentation/product_form_provider.dart';
import 'package:tashil_erp/features/products/presentation/product_form_screen.dart';
import 'package:tashil_erp/features/products/presentation/product_search_screen.dart';

const _nowMs = 1700000000000;
const _companyId = '01J0000000C0MPANYA00000001';
const _branchA = '01J0000000BRANCH000000000A';
const _catDairy = '01J0000000CATEG0RY00000001';
const _unitPiece = '01J0000000VN1T000000000001';

/// Deterministic in-memory cloud store implementing both [MasterDataClient]
/// (for Device A writes) and [SyncPullSource] (for Device B pulls) so we can
/// verify Step 07 AC #1 end-to-end across two separate SQLite databases.
class _InMemoryProductCloud implements MasterDataClient, SyncPullSource {
  final Map<String, Map<String, _CloudDoc>> _store =
      <String, Map<String, _CloudDoc>>{};
  final List<({String collection, String id, bool deleted})> calls = [];
  int _clockMs = _nowMs + 1000;
  UpsertMasterException? nextError;

  @override
  Future<UpsertMasterResult> upsert({
    required String collection,
    required String id,
    required Map<String, Object?> data,
    int? expectedRevision,
  }) async {
    if (nextError != null) {
      final err = nextError!;
      nextError = null;
      throw err;
    }

    final col = _store.putIfAbsent(collection, () => <String, _CloudDoc>{});
    final existing = col[id];

    // Enforce optimistic concurrency identical to `resolveNextRevision`.
    if (existing == null && expectedRevision != null && expectedRevision != 0) {
      throw const UpsertMasterException(
        kind: UpsertMasterErrorKind.revisionConflict,
        code: 'failed-precondition',
        message: 'Revision conflict on missing doc.',
        messageAr: 'تم تعديل السجل من جهاز آخر.',
      );
    }
    if (existing != null &&
        expectedRevision != null &&
        expectedRevision != existing.revision) {
      throw UpsertMasterException(
        kind: UpsertMasterErrorKind.revisionConflict,
        code: 'failed-precondition',
        message:
            'Revision conflict: expected $expectedRevision, '
            'current ${existing.revision}.',
        messageAr: 'تم تعديل السجل من جهاز آخر.',
      );
    }

    // Enforce server-side barcode uniqueness identical to `upsertMaster`.
    if (collection == 'productBarcodes' &&
        existing != null &&
        existing.deletedAtMs == null) {
      final incomingProductId = data['productId'];
      if (existing.data['productId'] != incomingProductId ||
          expectedRevision == null) {
        throw const UpsertMasterException(
          kind: UpsertMasterErrorKind.alreadyExists,
          code: 'already-exists',
          message: 'Barcode already exists.',
          messageAr: 'هذا الباركود مسجل بالفعل لصنف آخر.',
        );
      }
    }

    final nextRev = (existing?.revision ?? 0) + 1;
    final ts = _clockMs += 100;
    final storedData = Map<String, Object?>.of(data);
    if (collection == 'products') {
      storedData['costPrice'] = existing?.data['costPrice'] ?? 0;
    }
    col[id] = _CloudDoc(
      id: id,
      revision: nextRev,
      createdAtMs: existing?.createdAtMs ?? ts,
      updatedAtMs: ts,
      deletedAtMs: null,
      data: storedData,
    );
    calls.add((collection: collection, id: id, deleted: false));
    return UpsertMasterResult(
      collection: collection,
      id: id,
      revision: nextRev,
      deleted: false,
    );
  }

  @override
  Future<UpsertMasterResult> tombstone({
    required String collection,
    required String id,
    required int expectedRevision,
  }) async {
    final col = _store.putIfAbsent(collection, () => <String, _CloudDoc>{});
    final existing = col[id];
    final nextRev = (existing?.revision ?? expectedRevision) + 1;
    final ts = _clockMs += 100;
    col[id] = _CloudDoc(
      id: id,
      revision: nextRev,
      createdAtMs: existing?.createdAtMs ?? ts,
      updatedAtMs: ts,
      deletedAtMs: ts,
      data: existing?.data ?? const <String, Object?>{},
    );
    calls.add((collection: collection, id: id, deleted: true));
    return UpsertMasterResult(
      collection: collection,
      id: id,
      revision: nextRev,
      deleted: true,
    );
  }

  int productCountOnServer() => _store['products']?.length ?? 0;

  void seedRemoteBarcode({required String barcode, required String productId}) {
    final col = _store.putIfAbsent(
      'productBarcodes',
      () => <String, _CloudDoc>{},
    );
    col[barcode] = _CloudDoc(
      id: barcode,
      revision: 1,
      createdAtMs: _nowMs,
      updatedAtMs: _nowMs,
      deletedAtMs: null,
      data: <String, Object?>{'productId': productId, 'productUnitId': null},
    );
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
    final docs =
        (_store[spec.collection]?.values ?? const <_CloudDoc>[]).toList()
          ..sort((a, b) {
            final cmp = a.updatedAtMs.compareTo(b.updatedAtMs);
            return cmp != 0 ? cmp : a.id.compareTo(b.id);
          });

    final filtered = <PullDocument>[];
    for (final d in docs) {
      if (spec.collection == 'productBranchPrices' &&
          d.data['branchId'] != branchId) {
        continue;
      }
      if (d.updatedAtMs < windowStartUpdatedAtMs) continue;
      if (pageAfterCursor != null) {
        final newer =
            d.updatedAtMs > pageAfterCursor.updatedAtMs ||
            (d.updatedAtMs == pageAfterCursor.updatedAtMs &&
                d.id.compareTo(pageAfterCursor.docId) > 0);
        if (!newer) continue;
      }
      filtered.add(
        PullDocument(
          id: d.id,
          revision: d.revision,
          createdAtMs: d.createdAtMs,
          updatedAtMs: d.updatedAtMs,
          deletedAtMs: d.deletedAtMs,
          data: d.data,
        ),
      );
      if (filtered.length >= pageSize) break;
    }

    return PullPage(documents: filtered, hasMore: false);
  }

  @override
  Future<PullDocument?> fetchCompanyDoc({required String companyId}) async =>
      null;

  @override
  Future<PullDocument?> fetchBranchDoc({
    required String companyId,
    required String branchId,
  }) async => null;
}

class _CloudDoc {
  const new({
    required this.id,
    required this.revision,
    required this.createdAtMs,
    required this.updatedAtMs,
    required this.deletedAtMs,
    required this.data,
  });

  final String id;
  final int revision;
  final int createdAtMs;
  final int updatedAtMs;
  final int? deletedAtMs;
  final Map<String, Object?> data;
}

Future<void> _seedBaseCatalog(AppDatabase db) async {
  await db
      .into(db.categories)
      .insert(
        CategoriesCompanion.insert(
          id: _catDairy,
          name: 'ألبان',
          sortOrder: const Value(1),
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
  await db
      .into(db.units)
      .insert(
        UnitsCompanion.insert(
          id: _unitPiece,
          name: 'قطعة',
          decimals: const Value(0),
          revision: 1,
          createdAt: _nowMs,
          updatedAt: _nowMs,
        ),
      );
}

void main() {
  group('product_form_models integer-only parsing (NO double)', () {
    test('parseEgpToPiastres handles Western & Arabic-Indic decimals', () {
      expect(parseEgpToPiastres('35'), 3500);
      expect(parseEgpToPiastres('35.5'), 3550);
      expect(parseEgpToPiastres('35.05'), 3505);
      expect(parseEgpToPiastres('0'), 0);
      expect(parseEgpToPiastres('0.75'), 75);
      expect(parseEgpToPiastres('.5'), 50);
      expect(parseEgpToPiastres('١٢٫٥٠'), 1250);

      // Invalid inputs (including commas) return null.
      expect(parseEgpToPiastres(''), isNull);
      expect(parseEgpToPiastres('-10'), isNull);
      expect(parseEgpToPiastres('1,000'), isNull);
      expect(parseEgpToPiastres('۱۲,۲۵'), isNull);
      expect(parseEgpToPiastres('12.345'), isNull);
      expect(parseEgpToPiastres('12.3.4'), isNull);
      expect(parseEgpToPiastres('abc'), isNull);
    });

    test('formatPiastresForInput formats integers and 2-decimal fractions', () {
      expect(formatPiastresForInput(0), '0');
      expect(formatPiastresForInput(3500), '35');
      expect(formatPiastresForInput(3550), '35.50');
      expect(formatPiastresForInput(3505), '35.05');
    });

    test('parseQuantityToMilli handles integer & fractional quantities', () {
      expect(parseQuantityToMilli('12'), 12000);
      expect(parseQuantityToMilli('1.5'), 1500);
      expect(parseQuantityToMilli('2.25'), 2250);
      expect(parseQuantityToMilli('0.125'), 125);
      expect(parseQuantityToMilli('٣٫٥'), 3500);
      expect(parseQuantityToMilli(''), isNull);
      expect(parseQuantityToMilli('-1'), isNull);
      expect(parseQuantityToMilli('1,000'), isNull);
      expect(parseQuantityToMilli('1.2345'), isNull);
    });
  });

  group('ProductRepository & Device A -> Device B sync (Step 07 AC #1)', () {
    test(
      'product created on Device A with units, barcodes, and branch price '
      'appears on Device B via PullWorker and is searchable immediately',
      () async {
        final dbA = AppDatabase(NativeDatabase.memory());
        final dbB = AppDatabase(NativeDatabase.memory());
        addTearDown(dbA.close);
        addTearDown(dbB.close);
        await _seedBaseCatalog(dbA);
        await _seedBaseCatalog(dbB);

        final cloud = _InMemoryProductCloud();
        final repoA = ProductRepository(dbA, client: cloud, now: () => _nowMs);

        // Create product on Device A with packaging unit, 2 barcodes, and
        // branch base + unit price overrides.
        final saved = await repoA.saveProduct(
          const ProductFormDraft(
            name: 'لبن جهينة 1 لتر',
            nameEn: 'Juhayna Milk 1L',
            categoryId: _catDairy,
            baseUnitId: _unitPiece,
            sku: 'MLK-1L',
            sellingPrice: 3500,
            minStockMilli: 5000,
            branchBasePrice: 3750,
            units: <ProductUnitDraft>[
              ProductUnitDraft(
                name: 'كرتونة 12',
                factorMilli: 12000,
                sellingPrice: 40000,
                branchSellingPrice: 41000,
                isDefaultPurchase: true,
              ),
            ],
            barcodes: <ProductBarcodeDraft>[
              ProductBarcodeDraft(barcode: '6221000000001'),
              ProductBarcodeDraft(barcode: '6221000000012', unitIndex: 0),
            ],
          ),
          branchId: _branchA,
        );

        expect(saved.revision, 1);
        expect(saved.unitIds, hasLength(1));
        expect(saved.barcodes, ['6221000000001', '6221000000012']);
        // Reference writes NEVER enter sync_outbox.
        expect(await dbA.select(dbA.syncOutbox).get(), isEmpty);

        // Pull onto Device B via PullWorker.
        final pullB = PullWorker(
          dbB,
          source: cloud,
          ftsIndex: ProductsFtsIndex(dbB),
          now: () => DateTime.fromMillisecondsSinceEpoch(_nowMs, isUtc: true),
        );
        await pullB.pullAll(
          companyId: _companyId,
          deviceId: '01J0000000DEV1CE000000000B',
          branchId: _branchA,
          enabledModules: const <String>{'core', 'products'},
        );

        // Verify Device B sees product, packaging unit, barcodes, and branch
        // prices via ProductSearchRepository.
        final searchB = ProductSearchRepository(dbB);
        final ftsHits = await searchB.searchProducts(
          'جهينه',
          branchId: _branchA,
        );
        expect(ftsHits, hasLength(1));
        expect(ftsHits.single.productId, saved.productId);
        expect(ftsHits.single.resolvedPrice, 3750);

        final cartonHit = await searchB.lookupByBarcode(
          '6221000000012',
          branchId: _branchA,
        );
        expect(cartonHit, isNotNull);
        expect(cartonHit!.matchedUnitName, 'كرتونة 12');
        expect(cartonHit.resolvedPrice, 41000);

        final detailsB = await searchB.getProductDetails(
          saved.productId,
          branchId: _branchA,
        );
        expect(detailsB, isNotNull);
        expect(detailsB!.units, hasLength(1));
        expect(detailsB.barcodes.map((b) => b.barcode), [
          '6221000000001',
          '6221000000012',
        ]);
      },
    );

    test('blocks duplicate barcodes locally and handles edit/deactivate without '
        'deleting product or overwriting server costPrice', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await _seedBaseCatalog(db);

      final cloud = _InMemoryProductCloud();
      final repo = ProductRepository(db, client: cloud, now: () => _nowMs);

      final first = await repo.saveProduct(
        const ProductFormDraft(
          name: 'زبادي طبيعي',
          baseUnitId: _unitPiece,
          sellingPrice: 1200,
          barcodes: <ProductBarcodeDraft>[
            ProductBarcodeDraft(barcode: '6221111111111'),
            ProductBarcodeDraft(barcode: '6221111111112'),
          ],
        ),
        branchId: _branchA,
      );

      // Duplicate barcode on a second product -> rejected locally before net.
      await expectLater(
        repo.saveProduct(
          const ProductFormDraft(
            name: 'زبادي فواكه',
            baseUnitId: _unitPiece,
            sellingPrice: 1500,
            barcodes: <ProductBarcodeDraft>[
              ProductBarcodeDraft(barcode: '6221111111111'),
            ],
          ),
          branchId: _branchA,
        ),
        throwsA(
          isA<ProductIntegrityException>().having(
            (e) => e.kind,
            'kind',
            ProductIntegrityErrorKind.duplicateBarcode,
          ),
        ),
      );

      // Simulate server-computed costPrice = 850 on local row.
      await (db.update(db.products)..where((t) => t.id.equals(first.productId)))
          .write(const ProductsCompanion(costPrice: Value(850)));

      // Load for edit -> reads costPrice = 850, then deactivate & remove 2nd
      // barcode.
      final loaded = await repo.loadForEdit(
        first.productId,
        branchId: _branchA,
      );
      expect(loaded, isNotNull);
      expect(loaded!.costPrice, 850);
      expect(loaded.barcodes, hasLength(2));

      final updated = await repo.saveProduct(
        ProductFormDraft(
          id: loaded.id,
          expectedRevision: loaded.revision,
          name: 'زبادي طبيعي 105 جم',
          baseUnitId: loaded.baseUnitId,
          sellingPrice: 1350,
          isActive: false,
          barcodes: const <ProductBarcodeDraft>[
            ProductBarcodeDraft(barcode: '6221111111111'),
          ],
        ),
        branchId: _branchA,
      );
      expect(updated.revision, 2);

      // Product row still exists (never deleted), deactivated, cost preserved.
      final row = await (db.select(
        db.products,
      )..where((t) => t.id.equals(first.productId))).getSingle();
      expect(row.isActive, isFalse);
      expect(row.deletedAt, isNull);
      expect(row.costPrice, 850);
      expect(row.sellingPrice, 1350);

      // Removed barcode was tombstoned (never hard-deleted).
      final removedBc = await (db.select(
        db.productBarcodes,
      )..where((t) => t.barcode.equals('6221111111112'))).getSingle();
      expect(removedBc.deletedAt, isNotNull);
    });
  });

  group('ProductFormScreen & offline gating (SUNMI V3 360dp RTL)', () {
    testWidgets(
      'Decision #23 (TAS2-116): offline enables add product with explanation '
      'while search continues to work',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await _seedBaseCatalog(db);
        const prodId = '01J0000000PR0DVCT000000099';
        await db
            .into(db.products)
            .insert(
              ProductsCompanion.insert(
                id: prodId,
                name: 'جبنة بيضاء',
                categoryId: const Value(_catDairy),
                baseUnitId: _unitPiece,
                sellingPrice: 4500,
                revision: 1,
                createdAt: _nowMs,
                updatedAt: _nowMs,
              ),
            );
        await ProductsFtsIndex(db)
            .upsertProduct(productId: prodId, name: 'جبنة بيضاء');

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              isOnlineProvider.overrideWithValue(false),
              canEditProductsProvider.overrideWithValue(true),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const ProductSearchScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Add button remains enabled offline (Decision #23) and offline
        // explanation banner is visible.
        expect(
          find.byKey(const Key('product_search_offline_add_banner')),
          findsOneWidget,
        );
        final addButton = tester.widget<ButtonStyleButton>(
          find.byKey(const Key('product_search_add_button')),
        );
        expect(addButton.onPressed, isNotNull);

        // Search still works offline!
        await tester.enterText(
          find.byKey(const Key('product_search_field')),
          'جبنه بيضا',
        );
        await tester.pumpAndSettle();
        expect(find.text('جبنة بيضاء'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'online create flow enters EGP price -> stores piastres, scans barcode, '
      'adds packaging unit, and saves cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await _seedBaseCatalog(db);
        final cloud = _InMemoryProductCloud();

        final identity = DeviceIdentity(
          companyId: _companyId,
          deviceId: '01J0000000DEV1CE0000000001',
          branchId: _branchA,
          invoicePrefix: 'D1',
          label: 'كاشير 1',
          activatedAtMs: _nowMs,
        );

        await tester.pumpWidget(
          ProviderScope(
            key: const Key('product_form_create_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              masterDataClientProvider.overrideWithValue(cloud),
              initialDeviceIdentityProvider.overrideWithValue(identity),
              isOnlineProvider.overrideWithValue(true),
              canEditProductsProvider.overrideWithValue(true),
              canChangeProductPriceProvider.overrideWithValue(true),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: ProductFormScreen(
                onScanBarcode: (_) async => '6221000555444',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Enter Arabic name and EGP selling price (42.50 -> 4250 piastres).
        await tester.enterText(
          find.byKey(const Key('product_form_name_field')),
          'شاي العروسة 250 جم',
        );
        await tester.enterText(
          find.byKey(const Key('product_form_price_field')),
          '42.50',
        );
        await tester.enterText(
          find.byKey(const Key('product_form_branch_price_field')),
          '44',
        );

        // Scroll to packaging units and add a carton unit.
        await tester.scrollUntilVisible(
          find.byKey(const Key('product_form_add_unit_button')),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.byKey(const Key('product_form_add_unit_button')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('product_unit_name_field')),
          'كرتونة 12',
        );
        await tester.enterText(
          find.byKey(const Key('product_unit_factor_field')),
          '12',
        );
        await tester.enterText(
          find.byKey(const Key('product_unit_price_field')),
          '480',
        );
        await tester.tap(find.byKey(const Key('product_unit_dialog_save')));
        await tester.pumpAndSettle();
        expect(find.text('كرتونة 12'), findsOneWidget);

        // Tap scan button -> injects '6221000555444' via onScanBarcode hook.
        await tester.scrollUntilVisible(
          find.byKey(const Key('product_form_scan_barcode_button')),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(
          find.byKey(const Key('product_form_scan_barcode_button')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('product_form_barcode_tile_6221000555444')),
          findsOneWidget,
        );

        // Scroll to Save button and submit.
        await tester.scrollUntilVisible(
          find.byKey(const Key('product_form_save_button')),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(
          find.byKey(const Key('product_form_save_button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('product_form_save_button')));
        await tester.pumpAndSettle();

        // Verify persisted in Drift with integer piastres (4250) and barcode.
        final savedProducts = await db.select(db.products).get();
        expect(savedProducts, hasLength(1));
        expect(savedProducts.single.name, 'شاي العروسة 250 جم');
        expect(savedProducts.single.sellingPrice, 4250);

        final savedUnits = await db.select(db.productUnits).get();
        expect(savedUnits, hasLength(1));
        expect(savedUnits.single.factorMilli, 12000);
        expect(savedUnits.single.sellingPrice, 48000);

        final savedBarcodes = await db.select(db.productBarcodes).get();
        expect(savedBarcodes.map((b) => b.barcode), ['6221000555444']);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'edit mode shows read-only costPrice, no delete button, and disables '
      'save when offline',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await _seedBaseCatalog(db);
        const prodId = '01J0000000PR0DVCT000000088';
        await db
            .into(db.products)
            .insert(
              ProductsCompanion.insert(
                id: prodId,
                name: 'عصير مانجو',
                baseUnitId: _unitPiece,
                sellingPrice: 1500,
                costPrice: const Value(1125),
                revision: 2,
                createdAt: _nowMs,
                updatedAt: _nowMs,
              ),
            );

        await tester.pumpWidget(
          ProviderScope(
            key: const Key('product_form_edit_offline_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              isOnlineProvider.overrideWithValue(false),
              canEditProductsProvider.overrideWithValue(true),
              canChangeProductPriceProvider.overrideWithValue(true),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const ProductFormScreen(productId: prodId),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('product_form_offline_banner')),
          findsOneWidget,
        );
        await tester.scrollUntilVisible(
          find.byKey(const Key('product_form_cost_card')),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('متوسط التكلفة (للقراءة فقط)'), findsOneWidget);
        expect(find.textContaining('11.25'), findsOneWidget);
        // No product delete button exists anywhere on the screen.
        expect(find.text('حذف الصنف'), findsNothing);

        await tester.scrollUntilVisible(
          find.byKey(const Key('product_form_save_button')),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        final saveButton = tester.widget<ButtonStyleButton>(
          find.byKey(const Key('product_form_save_button')),
        );
        expect(saveButton.onPressed, isNull);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'handles form validation, unit dialog edit/remove, duplicate barcode '
      'error, read-only cashier state, and server errors',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await _seedBaseCatalog(db);

        // Seed existing product with barcode '6220000000111' to trigger local
        // duplicate check in UI.
        const existingId = '01J0000000PR0DVCT000000077';
        await db
            .into(db.products)
            .insert(
              ProductsCompanion.insert(
                id: existingId,
                name: 'مياه معدنية',
                baseUnitId: _unitPiece,
                sellingPrice: 800,
                revision: 1,
                createdAt: _nowMs,
                updatedAt: _nowMs,
              ),
            );
        await db
            .into(db.productBarcodes)
            .insert(
              ProductBarcodesCompanion.insert(
                barcode: '6220000000111',
                productId: existingId,
                createdAt: _nowMs,
                updatedAt: _nowMs,
              ),
            );

        final cloud = _InMemoryProductCloud();
        final identity = DeviceIdentity(
          companyId: _companyId,
          deviceId: '01J0000000DEV1CE0000000002',
          branchId: _branchA,
          invoicePrefix: 'D2',
          label: 'SUNMI V3',
          activatedAtMs: _nowMs,
        );
        await tester.pumpWidget(
          ProviderScope(
            key: const Key('product_form_validation_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              masterDataClientProvider.overrideWithValue(cloud),
              initialDeviceIdentityProvider.overrideWithValue(identity),
              isOnlineProvider.overrideWithValue(true),
              canEditProductsProvider.overrideWithValue(true),
              canChangeProductPriceProvider.overrideWithValue(true),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const ProductFormScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Empty name -> shows form error banner.
        await tester.scrollUntilVisible(
          find.byKey(const Key('product_form_save_button')),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(
          find.byKey(const Key('product_form_save_button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('product_form_save_button')));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(const Key('product_form_error_banner')),
          -150,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          find.byKey(const Key('product_form_error_banner')),
          findsOneWidget,
        );

        // Fill valid name, invalid price -> price validation error.
        await tester.enterText(
          find.byKey(const Key('product_form_name_field')),
          'بسكويت شاي',
        );
        await tester.enterText(
          find.byKey(const Key('product_form_price_field')),
          'abc',
        );
        await tester.scrollUntilVisible(
          find.byKey(const Key('product_form_save_button')),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(
          find.byKey(const Key('product_form_save_button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('product_form_save_button')));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(const Key('product_form_error_banner')),
          -150,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.textContaining('سعر بيع صالح'), findsOneWidget);

        // Fix price, test packaging unit dialog validation + edit + remove.
        await tester.enterText(
          find.byKey(const Key('product_form_price_field')),
          '15',
        );
        await tester.scrollUntilVisible(
          find.byKey(const Key('product_form_add_unit_button')),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.byKey(const Key('product_form_add_unit_button')));
        await tester.pumpAndSettle();
        // Empty unit name -> shows dialog validation error.
        await tester.tap(find.byKey(const Key('product_unit_dialog_save')));
        await tester.pumpAndSettle();
        expect(find.text('اسم الوحدة مطلوب.'), findsOneWidget);

        // Bad factor -> shows factor error.
        await tester.enterText(
          find.byKey(const Key('product_unit_name_field')),
          'علبة 6',
        );
        await tester.enterText(
          find.byKey(const Key('product_unit_factor_field')),
          '0',
        );
        await tester.tap(find.byKey(const Key('product_unit_dialog_save')));
        await tester.pumpAndSettle();
        expect(find.textContaining('معاملاً صحيحاً'), findsOneWidget);

        // Valid unit -> save, then edit, then delete.
        await tester.enterText(
          find.byKey(const Key('product_unit_factor_field')),
          '6',
        );
        await tester.tap(find.byKey(const Key('product_unit_dialog_save')));
        await tester.pumpAndSettle();
        expect(find.text('علبة 6'), findsOneWidget);

        await tester.tap(find.byTooltip('تعديل الوحدة'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('product_unit_name_field')),
          'باكت 6',
        );
        await tester.tap(find.byKey(const Key('product_unit_dialog_save')));
        await tester.pumpAndSettle();
        expect(find.text('باكت 6'), findsOneWidget);

        await tester.tap(find.byTooltip('حذف الوحدة'));
        await tester.pumpAndSettle();
        expect(find.text('باكت 6'), findsNothing);

        // Enter conflicting barcode -> shows inline duplicate barcode error.
        await tester.scrollUntilVisible(
          find.byKey(const Key('product_form_barcode_field')),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.enterText(
          find.byKey(const Key('product_form_barcode_field')),
          '6220000000111',
        );
        await tester.tap(
          find.byKey(const Key('product_form_add_barcode_button')),
        );
        await tester.pumpAndSettle();
        // Local duplicate opens the Arabic conflict dialog; cancel to continue.
        expect(
          find.byKey(const Key('duplicate_barcode_conflict_dialog')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const Key('duplicate_barcode_cancel_button')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('product_form_barcode_error')),
          findsOneWidget,
        );
        expect(find.textContaining('مياه معدنية'), findsOneWidget);

        // Add unique barcode, trigger server alreadyExists error on save.
        await tester.enterText(
          find.byKey(const Key('product_form_barcode_field')),
          '6220000000222',
        );
        await tester.tap(
          find.byKey(const Key('product_form_add_barcode_button')),
        );
        await tester.pumpAndSettle();
        cloud.nextError = const UpsertMasterException(
          kind: UpsertMasterErrorKind.alreadyExists,
          code: 'already-exists',
          message: 'dup',
          messageAr: 'هذا الباركود مسجل بالفعل لصنف آخر.',
        );
        await tester.scrollUntilVisible(
          find.byKey(const Key('product_form_save_button')),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(
          find.byKey(const Key('product_form_save_button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('product_form_save_button')));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(const Key('product_form_barcode_error')),
          -150,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('هذا الباركود مسجل بالفعل لصنف آخر.'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'canEditProductsProvider & canChangeProductPriceProvider resolve '
      'strictly from active member role and enabled modules',
      (tester) async {
        final memberRepo = InMemoryMemberRepository();
        final roleRepo = InMemoryRoleRepository();
        const cashierRole = Role(
          id: 'cashier',
          name: 'كاشير',
          isSystem: true,
          permissions: <String>[AppPermission.posSell],
          maxDiscountBp: 0,
          createdAtMs: _nowMs,
          updatedAtMs: _nowMs,
        );
        const editorRole = Role(
          id: 'storekeeper',
          name: 'أمين مخزن',
          isSystem: true,
          permissions: <String>[AppPermission.productsEdit],
          maxDiscountBp: 0,
          createdAtMs: _nowMs,
          updatedAtMs: _nowMs,
        );
        const managerRole = Role(
          id: 'manager',
          name: 'مدير',
          isSystem: true,
          permissions: <String>[
            AppPermission.productsEdit,
            AppPermission.productsPriceChange,
          ],
          maxDiscountBp: 10000,
          createdAtMs: _nowMs,
          updatedAtMs: _nowMs,
        );
        await roleRepo.saveRole(cashierRole);
        await roleRepo.saveRole(editorRole);
        await roleRepo.saveRole(managerRole);

        // 1. Cashier: cannot edit products and cannot change prices.
        final c1 = ProviderContainer(
          overrides: [
            memberRepositoryProvider.overrideWithValue(memberRepo),
            roleRepositoryProvider.overrideWithValue(roleRepo),
            enabledModulesProvider.overrideWithValue(const <String>{
              AppModule.core,
              AppModule.products,
            }),
            activeMemberRoleProvider.overrideWith(
              (_) => Future<Role?>.syncValue(cashierRole),
            ),
            memberSessionProvider.overrideWith(_SignedInSessionNotifier.new),
          ],
        );
        addTearDown(c1.dispose);
        await c1.read(activeMemberRoleProvider.future);
        expect(c1.read(canEditProductsProvider), isFalse);
        expect(c1.read(canChangeProductPriceProvider), isFalse);

        // 2. Storekeeper: can edit products, cannot change prices.
        final c2 = ProviderContainer(
          overrides: [
            memberRepositoryProvider.overrideWithValue(memberRepo),
            roleRepositoryProvider.overrideWithValue(roleRepo),
            enabledModulesProvider.overrideWithValue(const <String>{
              AppModule.core,
              AppModule.products,
            }),
            activeMemberRoleProvider.overrideWith(
              (_) => Future<Role?>.syncValue(editorRole),
            ),
            memberSessionProvider.overrideWith(_SignedInSessionNotifier.new),
          ],
        );
        addTearDown(c2.dispose);
        await c2.read(activeMemberRoleProvider.future);
        expect(c2.read(canEditProductsProvider), isTrue);
        expect(c2.read(canChangeProductPriceProvider), isFalse);

        // 3. Manager with products disabled -> both false.
        final c3 = ProviderContainer(
          overrides: [
            memberRepositoryProvider.overrideWithValue(memberRepo),
            roleRepositoryProvider.overrideWithValue(roleRepo),
            enabledModulesProvider.overrideWithValue(const <String>{
              AppModule.core,
            }),
            activeMemberRoleProvider.overrideWith(
              (_) => Future<Role?>.syncValue(managerRole),
            ),
            memberSessionProvider.overrideWith(_SignedInSessionNotifier.new),
          ],
        );
        addTearDown(c3.dispose);
        await c3.read(activeMemberRoleProvider.future);
        expect(c3.read(canEditProductsProvider), isFalse);
        expect(c3.read(canChangeProductPriceProvider), isFalse);
      },
    );

    testWidgets(
      'retry after partial save (server barcode already-exists) switches to '
      'edit mode and attaches fixed barcode with zero duplicate products',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await _seedBaseCatalog(db);

        final cloud = _InMemoryProductCloud()
          // Barcode exists ONLY on server (not yet pulled to this device).
          ..seedRemoteBarcode(
            barcode: '6229999000001',
            productId: '01J0000000PR0DVCT00000009X',
          );

        final identity = DeviceIdentity(
          companyId: _companyId,
          deviceId: '01J0000000DEV1CE0000000003',
          branchId: _branchA,
          invoicePrefix: 'D3',
          label: 'SUNMI V3',
          activatedAtMs: _nowMs,
        );
        await tester.pumpWidget(
          ProviderScope(
            key: const Key('product_form_partial_retry_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              masterDataClientProvider.overrideWithValue(cloud),
              initialDeviceIdentityProvider.overrideWithValue(identity),
              isOnlineProvider.overrideWithValue(true),
              canEditProductsProvider.overrideWithValue(true),
              canChangeProductPriceProvider.overrideWithValue(true),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const ProductFormScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Fill create form with the server-conflicting barcode.
        await tester.enterText(
          find.byKey(const Key('product_form_name_field')),
          'قهوة تركي سادة',
        );
        await tester.enterText(
          find.byKey(const Key('product_form_price_field')),
          '65',
        );
        await tester.scrollUntilVisible(
          find.byKey(const Key('product_form_barcode_field')),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(
          find.byKey(const Key('product_form_add_barcode_button')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('product_form_barcode_field')),
          '6229999000001',
        );
        await tester.tap(
          find.byKey(const Key('product_form_add_barcode_button')),
        );
        await tester.pumpAndSettle();

        // First Save -> `products` ACKs (rev 1), `productBarcodes` fails with
        // server `already-exists`.
        await tester.scrollUntilVisible(
          find.byKey(const Key('product_form_save_button')),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(
          find.byKey(const Key('product_form_save_button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('product_form_save_button')));
        await tester.pumpAndSettle();

        expect(find.text('هذا الباركود مسجل بالفعل لصنف آخر.'), findsOneWidget);
        expect(cloud.productCountOnServer(), 1);
        expect((await db.select(db.products).get()).single.revision, 1);

        // Fix the barcode (remove conflicting, add valid one) and retry Save.
        await tester.scrollUntilVisible(
          find.byTooltip('إزالة الباركود'),
          150,
          scrollable: find
              .descendant(
                of: find.byType(ListView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.ensureVisible(find.byTooltip('إزالة الباركود'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('إزالة الباركود'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('product_form_barcode_tile_6229999000001')),
          findsNothing,
        );

        await tester.ensureVisible(
          find.byKey(const Key('product_form_add_barcode_button')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('product_form_barcode_field')),
          '6229999000002',
        );
        await tester.tap(
          find.byKey(const Key('product_form_add_barcode_button')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('product_form_barcode_tile_6229999000002')),
          findsOneWidget,
        );

        await tester.scrollUntilVisible(
          find.byKey(const Key('product_form_save_button')),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(
          find.byKey(const Key('product_form_save_button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('product_form_save_button')));
        await tester.pumpAndSettle();

        // Assert EXACTLY ONE product exists on server and in Drift (rev 2)
        // with the fixed barcode attached — no duplicate, no revision conflict.
        expect(cloud.productCountOnServer(), 1);
        final allProducts = await db.select(db.products).get();
        expect(allProducts, hasLength(1));
        expect(allProducts.single.name, 'قهوة تركي سادة');
        expect(allProducts.single.revision, 2);

        final activeBarcodes = await (db.select(
          db.productBarcodes,
        )..where((t) => t.deletedAt.isNull())).get();
        expect(activeBarcodes.map((b) => b.barcode), ['6229999000002']);
        expect(activeBarcodes.single.productId, allProducts.single.id);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    test('edit-mode retry after partial save carries updated revision without '
        'hitting revision conflict', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await _seedBaseCatalog(db);

      final cloud = _InMemoryProductCloud()
        ..seedRemoteBarcode(
          barcode: '6229999000009',
          productId: '01J0000000PR0DVCT00000009Z',
        );
      final repo = ProductRepository(db, client: cloud, now: () => _nowMs);

      final created = await repo.saveProduct(
        const ProductFormDraft(
          name: 'نسكافيه جولد',
          baseUnitId: _unitPiece,
          sellingPrice: 12000,
        ),
      );
      expect(created.revision, 1);

      // Edit fails halfway on conflicting barcode (product moved to rev 2).
      ProductPartialSaveException? caught;
      try {
        await repo.saveProduct(
          ProductFormDraft(
            id: created.productId,
            expectedRevision: created.revision,
            name: 'نسكافيه جولد 100 جم',
            baseUnitId: _unitPiece,
            sellingPrice: 12500,
            barcodes: const <ProductBarcodeDraft>[
              ProductBarcodeDraft(barcode: '6229999000009'),
            ],
          ),
        );
      } on ProductPartialSaveException catch (e) {
        caught = e;
      }
      expect(caught, isNotNull);
      expect(caught!.productId, created.productId);
      expect(caught.revision, 2);
      expect(caught.cause.kind, UpsertMasterErrorKind.alreadyExists);

      // Retry with carried revision (2) & fixed barcode -> succeeds at rev 3.
      final retried = await repo.saveProduct(
        ProductFormDraft(
          id: caught.productId,
          expectedRevision: caught.revision,
          name: 'نسكافيه جولد 100 جم',
          baseUnitId: _unitPiece,
          sellingPrice: 12500,
          barcodes: const <ProductBarcodeDraft>[
            ProductBarcodeDraft(barcode: '6229999000010'),
          ],
        ),
      );
      expect(retried.productId, created.productId);
      expect(retried.revision, 3);
      expect(retried.barcodes, ['6229999000010']);
      expect(cloud.productCountOnServer(), 1);
    });
  });
}

class _SignedInSessionNotifier extends MemberSessionNotifier {
  @override
  MemberSessionState build() => const MemberSessionState(
    activeMember: Member(
      id: '01J0000000MEMBER0000000001',
      displayName: 'موظف',
      roleId: 'manager',
      branchIds: <String>[_branchA],
      status: MemberStatus.active,
      createdAtMs: _nowMs,
      updatedAtMs: _nowMs,
    ),
  );
}
