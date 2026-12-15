import 'dart:async';

import 'package:drift/drift.dart' hide Column, isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/member_repository.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/role_repository.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/ids/ulid_factory.dart';
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/features/catalog/data/catalog_repository.dart';
import 'package:tashil_erp/features/catalog/domain/catalog_models.dart';
import 'package:tashil_erp/features/catalog/presentation/catalog_provider.dart';
import 'package:tashil_erp/features/catalog/presentation/categories_units_screen.dart';
import 'package:tashil_erp/features/catalog/presentation/category_filter_bar.dart';
import 'package:tashil_erp/features/home/home_screen.dart';

class _RecordedMasterCall {
  const new({
    required this.collection,
    required this.id,
    required this.deleted,
    this.data,
    this.expectedRevision,
  });

  final String collection;
  final String id;
  final bool deleted;
  final Map<String, Object?>? data;
  final int? expectedRevision;
}

class _FakeMasterDataClient implements MasterDataClient {
  final List<_RecordedMasterCall> calls = <_RecordedMasterCall>[];
  final Map<String, int> _revisions = <String, int>{};
  UpsertMasterException? nextError;
  int? fixedRevisionOverride;

  @override
  Future<UpsertMasterResult> upsert({
    required String collection,
    required String id,
    required Map<String, Object?> data,
    int? expectedRevision,
  }) async {
    calls.add(
      _RecordedMasterCall(
        collection: collection,
        id: id,
        deleted: false,
        data: Map<String, Object?>.from(data),
        expectedRevision: expectedRevision,
      ),
    );
    final error = nextError;
    if (error != null) {
      nextError = null;
      throw error;
    }
    final key = '$collection/$id';
    final current = _revisions[key] ?? 0;
    if (expectedRevision != null &&
        current > 0 &&
        expectedRevision != current) {
      throw const UpsertMasterException(
        kind: UpsertMasterErrorKind.revisionConflict,
        code: 'failed-precondition',
        message: 'Revision mismatch',
        messageAr:
            'تم تعديل السجل من جهاز آخر. جاري تحديث البيانات — حاول مرة أخرى.',
      );
    }
    final nextRev = fixedRevisionOverride ?? (expectedRevision ?? current) + 1;
    fixedRevisionOverride = null;
    _revisions[key] = nextRev;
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
    calls.add(
      _RecordedMasterCall(
        collection: collection,
        id: id,
        deleted: true,
        expectedRevision: expectedRevision,
      ),
    );
    final error = nextError;
    if (error != null) {
      nextError = null;
      throw error;
    }
    final key = '$collection/$id';
    final nextRev = expectedRevision + 1;
    _revisions[key] = nextRev;
    return UpsertMasterResult(
      collection: collection,
      id: id,
      revision: nextRev,
      deleted: true,
    );
  }
}

class _SignedInCashierSession extends MemberSessionNotifier {
  static const Member _cashier = Member(
    id: '01J0000000000000000000MB01',
    displayName: 'أحمد كاشير',
    roleId: SystemRoleId.cashier,
    status: MemberStatus.active,
    createdAtMs: 1000,
    updatedAtMs: 1000,
  );

  @override
  MemberSessionState build() =>
      const MemberSessionState(activeMember: _cashier, isLoading: false);
}

class _SignedInManagerSession extends MemberSessionNotifier {
  static const Member _manager = Member(
    id: '01J0000000000000000000MB02',
    displayName: 'سارة مديرة',
    roleId: SystemRoleId.manager,
    status: MemberStatus.active,
    createdAtMs: 1000,
    updatedAtMs: 1000,
  );

  @override
  MemberSessionState build() =>
      const MemberSessionState(activeMember: _manager, isLoading: false);
}

void main() {
  const catDrinksId = '01J0000000000000000000CAT1';
  const catDairyId = '01J0000000000000000000CAT2';
  const catSubId = '01J0000000000000000000CAT3';
  const unitPieceId = '01J0000000000000000000VN01';
  const unitKiloId = '01J0000000000000000000VN02';

  group('Catalog models & validators', () {
    test(
      'validates category name, sortOrder, parent cycles, and unit fields',
      () {
        expect(validateCategoryName('   '), isNotNull);
        expect(validateCategoryName('مشروبات'), isNull);
        expect(validateCategoryName('أ' * 121), isNotNull);

        expect(validateCategorySortOrderText(''), isNull);
        expect(validateCategorySortOrderText('0'), isNull);
        expect(validateCategorySortOrderText('-1'), isNotNull);
        expect(validateCategorySortOrderText('abc'), isNotNull);
        expect(validateCategorySortOrderText('1000001'), isNotNull);

        final categories = <CatalogCategory>[
          const CatalogCategory(
            id: catDrinksId,
            name: 'مشروبات',
            createdAt: 1000,
            updatedAt: 1000,
          ),
          const CatalogCategory(
            id: catDairyId,
            name: 'ألبان',
            parentId: catDrinksId,
            createdAt: 1000,
            updatedAt: 1000,
          ),
          const CatalogCategory(
            id: catSubId,
            name: 'زبادي',
            parentId: catDairyId,
            createdAt: 1000,
            updatedAt: 1000,
          ),
        ];

        expect(
          validateCategoryParent(
            categoryId: catDrinksId,
            parentId: null,
            allCategories: categories,
          ),
          isNull,
        );
        expect(
          validateCategoryParent(
            categoryId: catDrinksId,
            parentId: 'not-a-ulid',
            allCategories: categories,
          ),
          isNotNull,
        );
        expect(
          validateCategoryParent(
            categoryId: catDrinksId,
            parentId: catDrinksId,
            allCategories: categories,
          ),
          isNotNull,
        );
        expect(
          validateCategoryParent(
            categoryId: catDrinksId,
            parentId: catSubId,
            allCategories: categories,
          ),
          isNotNull,
        );

        expect(validateUnitName('  '), isNotNull);
        expect(validateUnitName('كيلو'), isNull);
        expect(validateUnitName('و' * 81), isNotNull);

        expect(validateEtaUnitCode(''), isNull);
        expect(validateEtaUnitCode('KGM'), isNull);
        expect(validateEtaUnitCode('EA 1'), isNotNull);
        expect(validateEtaUnitCode('A' * 21), isNotNull);

        expect(validateUnitDecimals(0), isNull);
        expect(validateUnitDecimals(3), isNull);
        expect(validateUnitDecimals(-1), isNotNull);
        expect(validateUnitDecimals(4), isNotNull);
      },
    );

    test('model helpers report fractional quantity and equality cleanly', () {
      const piece = CatalogUnit(
        id: unitPieceId,
        name: 'قطعة',
        etaUnitCode: 'EA',
        createdAt: 1000,
        updatedAt: 1000,
      );
      const kilo = CatalogUnit(
        id: unitKiloId,
        name: 'كيلو',
        etaUnitCode: 'KGM',
        decimals: 3,
        createdAt: 1000,
        updatedAt: 1000,
      );
      expect(piece.allowsFractionalQuantity, isFalse);
      expect(kilo.allowsFractionalQuantity, isTrue);
      expect(kilo.copyWith(clearEtaUnitCode: true).etaUnitCode, isNull);
      expect(piece.copyWith(decimals: 0), piece);
      expect(piece.hashCode, piece.copyWith().hashCode);

      const cat = CatalogCategory(
        id: catDrinksId,
        name: 'مشروبات',
        parentId: catDairyId,
        createdAt: 1000,
        updatedAt: 1000,
      );
      expect(cat.copyWith(clearParentId: true).parentId, isNull);
      expect(cat.copyWith(), cat);
      expect(cat.hashCode, cat.copyWith().hashCode);

      const summary = CatalogProductSummary(
        id: '01J0000000000000000000PR01',
        name: 'جبنة رومي',
        categoryId: catDairyId,
        baseUnitId: unitKiloId,
        unitName: 'كيلو',
        unitDecimals: 3,
        sellingPrice: 28000,
      );
      expect(summary.allowsFractionalQuantity, isTrue);
      expect(summary == summary, isTrue);
      expect(summary.hashCode, isNonZero);
      expect(indexCategoriesById([cat])[catDrinksId], cat);
    });
  });

  group('CatalogRepository + Drift', () {
    late AppDatabase db;
    late _FakeMasterDataClient client;
    late CatalogRepository repo;
    var nowMs = 1760000000000;
    var afterMutationCalls = 0;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      client = _FakeMasterDataClient();
      nowMs = 1760000000000;
      afterMutationCalls = 0;
      repo = CatalogRepository(
        db,
        client: client,
        now: () => nowMs += 10,
        onAfterMutation: () async {
          afterMutationCalls++;
        },
      );
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'creates, edits, disables, and tombstones categories without outbox',
      () async {
        final created = await repo.saveCategory(
          name: '  مشروبات  ',
          sortOrder: 2,
        );
        expect(isValidUlid(created.id), isTrue);
        expect(created.name, 'مشروبات');
        expect(created.revision, 1);
        expect(created.isActive, isTrue);
        expect(afterMutationCalls, 1);

        // Monotonic ULID state persisted.
        final ulidState = await (db.select(
          db.syncState,
        )..where((t) => t.key.equals(SyncStateKeys.ulidLastMs))).getSingle();
        expect(int.parse(ulidState.value), greaterThanOrEqualTo(1760000000000));

        // Second category with lower sortOrder should appear first.
        final second = await repo.saveCategory(name: 'ألبان', sortOrder: 1);
        final all = await repo.watchCategories().first;
        expect(all.map((c) => c.name).toList(), ['ألبان', 'مشروبات']);

        // Disable first category.
        final disabled = await repo.setCategoryActive(
          category: created,
          isActive: false,
        );
        expect(disabled.isActive, isFalse);
        expect(disabled.revision, 2);

        final activeOnly = await repo
            .watchCategories(includeInactive: false)
            .first;
        expect(activeOnly.map((c) => c.id).toList(), [second.id]);

        // Tombstone disabled category.
        await repo.deleteCategory(
          id: disabled.id,
          expectedRevision: disabled.revision,
        );
        final remaining = await repo.watchCategories().first;
        expect(remaining.map((c) => c.id).toList(), [second.id]);

        // Reference writes NEVER enter sync_outbox.
        final outboxRows = await db.select(db.syncOutbox).get();
        expect(outboxRows, isEmpty);
      },
    );

    test(
      'creates, edits, and tombstones units including fractional kilo',
      () async {
        final piece = await repo.saveUnit(
          name: 'قطعة',
          etaUnitCode: 'EA',
          decimals: 0,
        );
        final kilo = await repo.saveUnit(
          name: 'كيلو',
          etaUnitCode: 'KGM',
          decimals: 3,
        );
        final box = await repo.saveUnit(
          name: 'علبة',
          etaUnitCode: 'BX',
          decimals: 0,
        );

        expect(piece.allowsFractionalQuantity, isFalse);
        expect(kilo.allowsFractionalQuantity, isTrue);
        expect(box.allowsFractionalQuantity, isFalse);

        final edited = await repo.saveUnit(
          id: kilo.id,
          name: 'كيلوجرام',
          etaUnitCode: 'KGM',
          decimals: 3,
          expectedRevision: kilo.revision,
        );
        expect(edited.revision, 2);
        expect(edited.name, 'كيلوجرام');

        // Stale revision from server cannot overwrite newer local row.
        client.fixedRevisionOverride = 1;
        await repo.saveUnit(
          id: kilo.id,
          name: 'قديم',
          etaUnitCode: 'KGM',
          decimals: 2,
          expectedRevision: edited.revision,
        );
        final unitsAfterStale = await repo.watchUnits().first;
        expect(
          unitsAfterStale.firstWhere((u) => u.id == kilo.id).name,
          'كيلوجرام',
        );

        await repo.deleteUnit(id: box.id, expectedRevision: box.revision);
        final remaining = await repo.watchUnits().first;
        expect(remaining.map((u) => u.id), isNot(contains(box.id)));

        final outboxRows = await db.select(db.syncOutbox).get();
        expect(outboxRows, isEmpty);
      },
    );

    test(
      'does not mutate Drift on error and triggers pull on revision conflict',
      () async {
        client.nextError = const UpsertMasterException(
          kind: UpsertMasterErrorKind.network,
          code: 'unavailable',
          message: 'offline',
          messageAr: 'تعذّر الاتصال بالخادم.',
        );

        await expectLater(
          repo.saveCategory(name: 'مخبوزات'),
          throwsA(isA<UpsertMasterException>()),
        );
        expect(await repo.watchCategories().first, isEmpty);
        expect(afterMutationCalls, 0);

        final created = await repo.saveCategory(name: 'مخبوزات');
        expect(afterMutationCalls, 1);

        client.nextError = const UpsertMasterException(
          kind: UpsertMasterErrorKind.revisionConflict,
          code: 'failed-precondition',
          message: 'conflict',
          messageAr: 'تعارض في الإصدار.',
        );
        await expectLater(
          repo.saveCategory(
            id: created.id,
            name: 'مخبوزات طازجة',
            expectedRevision: created.revision,
          ),
          throwsA(
            isA<UpsertMasterException>().having(
              (e) => e.kind,
              'kind',
              UpsertMasterErrorKind.revisionConflict,
            ),
          ),
        );
        // Conflict triggered background pull so loser pulls winner.
        expect(afterMutationCalls, 2);
        // Local row stays unchanged until pull applies the winner.
        final stored = await repo.watchCategories().first;
        expect(stored.single.name, 'مخبوزات');
      },
    );

    test('filters active non-deleted products by category', () async {
      await db
          .into(db.units)
          .insert(
            UnitsCompanion.insert(
              id: unitPieceId,
              name: 'قطعة',
              revision: 1,
              createdAt: 1000,
              updatedAt: 1000,
            ),
          );
      await db
          .into(db.units)
          .insert(
            UnitsCompanion.insert(
              id: unitKiloId,
              name: 'كيلو',
              decimals: const Value(3),
              revision: 1,
              createdAt: 1000,
              updatedAt: 1000,
            ),
          );
      await db
          .into(db.products)
          .insert(
            ProductsCompanion.insert(
              id: '01J0000000000000000000PR01',
              name: 'عصير مانجو',
              categoryId: const Value(catDrinksId),
              baseUnitId: unitPieceId,
              sellingPrice: 1500,
              revision: 1,
              createdAt: 1000,
              updatedAt: 1000,
            ),
          );
      await db
          .into(db.products)
          .insert(
            ProductsCompanion.insert(
              id: '01J0000000000000000000PR02',
              name: 'جبنة رومي',
              categoryId: const Value(catDairyId),
              baseUnitId: unitKiloId,
              sellingPrice: 28000,
              revision: 1,
              createdAt: 1000,
              updatedAt: 1000,
            ),
          );
      await db
          .into(db.products)
          .insert(
            ProductsCompanion.insert(
              id: '01J0000000000000000000PR03',
              name: 'منتج معطّل',
              categoryId: const Value(catDrinksId),
              baseUnitId: unitPieceId,
              sellingPrice: 500,
              isActive: const Value(false),
              revision: 1,
              createdAt: 1000,
              updatedAt: 1000,
            ),
          );
      await db
          .into(db.products)
          .insert(
            ProductsCompanion.insert(
              id: '01J0000000000000000000PR04',
              name: 'منتج محذوف',
              categoryId: const Value(catDrinksId),
              baseUnitId: unitPieceId,
              sellingPrice: 500,
              revision: 1,
              deletedAt: const Value(2000),
              createdAt: 1000,
              updatedAt: 2000,
            ),
          );

      final allProducts = await repo.watchProductsByCategory(null).first;
      expect(allProducts.map((p) => p.name).toList(), [
        'جبنة رومي',
        'عصير مانجو',
      ]);

      final drinks = await repo.watchProductsByCategory(catDrinksId).first;
      expect(drinks.map((p) => p.name).toList(), ['عصير مانجو']);
      expect(drinks.single.allowsFractionalQuantity, isFalse);

      final dairy = await repo.watchProductsByCategory(catDairyId).first;
      expect(dairy.map((p) => p.name).toList(), ['جبنة رومي']);
      expect(dairy.single.unitName, 'كيلو');
      expect(dairy.single.allowsFractionalQuantity, isTrue);
    });
    test('productsByCategoryProvider streams filtered products', () async {
      await db
          .into(db.units)
          .insert(
            UnitsCompanion.insert(
              id: unitPieceId,
              name: 'قطعة',
              revision: 1,
              createdAt: 1000,
              updatedAt: 1000,
            ),
          );
      await db
          .into(db.products)
          .insert(
            ProductsCompanion.insert(
              id: '01J0000000000000000000PR01',
              name: 'عصير مانجو',
              categoryId: const Value(catDrinksId),
              baseUnitId: unitPieceId,
              sellingPrice: 1500,
              revision: 1,
              createdAt: 1000,
              updatedAt: 1000,
            ),
          );

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          masterDataClientProvider.overrideWithValue(client),
        ],
      );
      addTearDown(container.dispose);

      final completer = Completer<List<CatalogProductSummary>>();
      final sub = container.listen(productsByCategoryProvider(catDrinksId), (
        _,
        next,
      ) {
        if (next case AsyncData(:final value) when !completer.isCompleted) {
          completer.complete(value);
        }
      }, fireImmediately: true);
      addTearDown(sub.close);

      final drinks = await completer.future;
      expect(drinks.single.name, 'عصير مانجو');

      container
          .read(selectedCategoryFilterProvider.notifier)
          .select(catDrinksId);
      expect(container.read(selectedCategoryFilterProvider), catDrinksId);
      container.read(selectedCategoryFilterProvider.notifier).clear();
      expect(container.read(selectedCategoryFilterProvider), isNull);
    });

    test('blocks deleting categories/units with dependants and lowering in-use unit decimals', () async {
      final parentCat = await repo.saveCategory(name: 'مشروبات');
      final childCat = await repo.saveCategory(
        name: 'عصائر',
        parentId: parentCat.id,
      );
      final kilo = await repo.saveUnit(
        name: 'كيلو',
        etaUnitCode: 'KGM',
        decimals: 2,
      );
      await db
          .into(db.products)
          .insert(
            ProductsCompanion.insert(
              id: '01J0000000000000000000PR10',
              name: 'عصير تفاح',
              categoryId: Value(parentCat.id),
              baseUnitId: kilo.id,
              sellingPrice: 1200,
              revision: 1,
              createdAt: 1000,
              updatedAt: 1000,
            ),
          );
      final callsBefore = client.calls.length;

      // Parent category has both 1 product and 1 child category -> blocked.
      await expectLater(
        repo.deleteCategory(
          id: parentCat.id,
          expectedRevision: parentCat.revision,
        ),
        throwsA(
          isA<CatalogIntegrityException>()
              .having(
                (e) => e.kind,
                'kind',
                CatalogIntegrityErrorKind.categoryInUse,
              )
              .having((e) => e.dependantProductCount, 'products', 1)
              .having((e) => e.dependantCategoryCount, 'children', 1)
              .having((e) => e.toString(), 'toString', contains('صنف')),
        ),
      );

      // Unit referenced by 1 product -> delete blocked.
      await expectLater(
        repo.deleteUnit(id: kilo.id, expectedRevision: kilo.revision),
        throwsA(
          isA<CatalogIntegrityException>()
              .having(
                (e) => e.kind,
                'kind',
                CatalogIntegrityErrorKind.unitInUse,
              )
              .having((e) => e.dependantProductCount, 'products', 1),
        ),
      );

      // Lowering decimals (2 -> 0 or 2 -> 1) on an in-use unit -> blocked.
      await expectLater(
        repo.saveUnit(
          id: kilo.id,
          name: 'كيلو',
          etaUnitCode: 'KGM',
          decimals: 0,
          expectedRevision: kilo.revision,
        ),
        throwsA(
          isA<CatalogIntegrityException>().having(
            (e) => e.kind,
            'kind',
            CatalogIntegrityErrorKind.unitDecimalsCannotBeLowered,
          ),
        ),
      );

      // No server call was made for any of the blocked integrity writes.
      expect(client.calls.length, callsBefore);

      // Raising decimals (2 -> 3) on an in-use unit IS allowed.
      final raised = await repo.saveUnit(
        id: kilo.id,
        name: 'كيلو',
        etaUnitCode: 'KGM',
        decimals: 3,
        expectedRevision: kilo.revision,
      );
      expect(raised.decimals, 3);
      expect(raised.revision, 2);

      // Once the product is tombstoned, childCat (no dependants) and kilo can
      // be deleted; parentCat is still blocked by childCat until childCat is
      // deleted.
      await (db.update(db.products)
            ..where((t) => t.id.equals('01J0000000000000000000PR10')))
          .write(const ProductsCompanion(deletedAt: Value(2000)));
      await expectLater(
        repo.deleteCategory(
          id: parentCat.id,
          expectedRevision: parentCat.revision,
        ),
        throwsA(
          isA<CatalogIntegrityException>()
              .having((e) => e.dependantProductCount, 'products', 0)
              .having((e) => e.dependantCategoryCount, 'children', 1),
        ),
      );

      await repo.deleteCategory(
        id: childCat.id,
        expectedRevision: childCat.revision,
      );
      await repo.deleteCategory(
        id: parentCat.id,
        expectedRevision: parentCat.revision,
      );
      await repo.deleteUnit(id: raised.id, expectedRevision: raised.revision);
      expect(await repo.watchCategories().first, isEmpty);
      expect(await repo.watchUnits().first, isEmpty);
    });
  });

  group('CategoriesUnitsScreen & CategoryFilterBar (SUNMI V3 360dp RTL)', () {
    late AppDatabase db;
    late _FakeMasterDataClient client;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      client = _FakeMasterDataClient();
    });

    tearDown(() async {
      await db.close();
    });

    Widget wrapWithApp(Widget home) {
      return ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          masterDataClientProvider.overrideWithValue(client),
          clockProvider.overrideWithValue(
            () =>
                DateTime.fromMillisecondsSinceEpoch(1760000000000, isUtc: true),
          ),
        ],
        child: MaterialApp(
          locale: TashilLocale.arabic,
          supportedLocales: TashilLocale.supported,
          localizationsDelegates: TashilLocale.delegates,
          theme: TashilTheme.light(),
          home: home,
        ),
      );
    }

    testWidgets(
      'supports category add, edit, disable, filter, delete and unit presets',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(wrapWithApp(const CategoriesUnitsScreen()));
        await tester.pumpAndSettle();

        expect(find.text('لا توجد تصنيفات بعد'), findsOneWidget);

        // Open Add Category form and trigger inline validation first.
        await tester.tap(find.byKey(const Key('catalog_add_category_fab')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('إضافة التصنيف'));
        await tester.pumpAndSettle();
        expect(find.text('أدخل اسم التصنيف.'), findsOneWidget);

        // Fill valid category and submit.
        await tester.enterText(
          find.byKey(const Key('category_name_field')),
          'مشروبات',
        );
        await tester.tap(find.text('إضافة التصنيف'));
        await tester.pumpAndSettle();

        expect(find.text('مشروبات'), findsOneWidget);
        expect(find.text('تمت إضافة التصنيف.'), findsOneWidget);

        // Edit category by tapping its card.
        await tester.tap(find.text('مشروبات'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('category_name_field')),
          'مشروبات باردة',
        );
        await tester.tap(find.text('حفظ التعديلات'));
        await tester.pumpAndSettle();
        expect(find.text('مشروبات باردة'), findsOneWidget);

        // Disable category via menu.
        final catRow = (await db.select(db.categories).get()).single;
        await tester.tap(find.byKey(Key('category_menu_${catRow.id}')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('تعطيل'));
        await tester.pumpAndSettle();
        expect(find.textContaining('معطّل'), findsOneWidget);

        // Filter to active only -> empty active state.
        await tester.tap(find.text('النشطة فقط (0)'));
        await tester.pumpAndSettle();
        expect(find.text('لا توجد تصنيفات نشطة'), findsOneWidget);

        // Back to all and delete category via confirmation dialog.
        await tester.tap(find.text('الكل (1)'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(Key('category_menu_${catRow.id}')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('حذف'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('حذف التصنيف'));
        await tester.pumpAndSettle();
        expect(find.text('لا توجد تصنيفات بعد'), findsOneWidget);

        // Switch to Units tab.
        await tester.tap(find.text('الوحدات'));
        await tester.pumpAndSettle();
        expect(find.text('لا توجد وحدات قياس بعد'), findsOneWidget);

        // Tap quick preset "كيلو" (KGM, 3 decimals fractional).
        await tester.tap(find.byKey(const Key('unit_empty_preset_كيلو')));
        await tester.pumpAndSettle();
        expect(find.textContaining('كمية عشرية حتى 3 منازل'), findsOneWidget);
        await tester.tap(find.text('إضافة الوحدة'));
        await tester.pumpAndSettle();
        expect(find.text('كيلو'), findsOneWidget);
        expect(find.textContaining('3 منازل'), findsOneWidget);
        expect(find.textContaining('KGM'), findsOneWidget);

        // Add "قطعة" via FAB + form preset.
        await tester.tap(find.byKey(const Key('catalog_add_unit_fab')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('unit_form_preset_قطعة')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('إضافة الوحدة'));
        await tester.pumpAndSettle();
        expect(find.text('قطعة'), findsOneWidget);
        expect(find.textContaining('كميات صحيحة فقط'), findsOneWidget);

        // Surface upsertMaster error cleanly inside form dialog.
        client.nextError = const UpsertMasterException(
          kind: UpsertMasterErrorKind.network,
          code: 'unavailable',
          message: 'offline',
          messageAr:
              'تعذّر الاتصال بالخادم. '
              'تعديل البيانات الأساسية يتطلب اتصالاً بالإنترنت.',
        );
        await tester.tap(find.byKey(const Key('catalog_add_unit_fab')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('unit_form_preset_علبة')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('إضافة الوحدة'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('catalog_form_error_banner')),
          findsOneWidget,
        );
        expect(find.textContaining('تعذّر الاتصال بالخادم'), findsOneWidget);

        // Delete a unit after closing the failed dialog (discard prompt).
        await tester.tap(find.byType(CloseButton));
        await tester.pumpAndSettle();
        await tester.tap(find.text('تجاهل'));
        await tester.pumpAndSettle();

        // Edit "كيلو" unit -> test inline validation then valid update.
        await tester.tap(find.text('كيلو'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('unit_eta_code_field')),
          'KG M',
        );
        await tester.tap(find.text('حفظ التعديلات'));
        await tester.pumpAndSettle();
        expect(find.textContaining('مسافات'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('unit_eta_code_field')),
          'KGM',
        );
        await tester.tap(find.text('2'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('حفظ التعديلات'));
        await tester.pumpAndSettle();
        expect(find.textContaining('2 منازل'), findsOneWidget);

        // Surface snackbar when unit delete fails on the server.
        final kiloRow = (await db.select(db.units).get()).firstWhere(
          (u) => u.name == 'كيلو',
        );
        client.nextError = const UpsertMasterException(
          kind: UpsertMasterErrorKind.permissionDenied,
          code: 'permission-denied',
          message: 'denied',
          messageAr: 'ليس لديك صلاحية تعديل التصنيفات أو الوحدات.',
        );
        await tester.tap(find.byKey(Key('unit_menu_${kiloRow.id}')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('حذف'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('حذف الوحدة'));
        await tester.pumpAndSettle();
        expect(find.textContaining('ليس لديك صلاحية'), findsOneWidget);

        // Retry delete -> succeeds.
        await tester.tap(find.byKey(Key('unit_menu_${kiloRow.id}')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('حذف'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('حذف الوحدة'));
        await tester.pumpAndSettle();
        expect(find.text('كيلو'), findsNothing);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets('CategoryFilterBar filters POS products and hides when empty', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final posHarness = Scaffold(
        body: Consumer(
          builder: (context, ref, _) {
            final products =
                ref.watch(filteredProductsByCategoryProvider).value ??
                const <CatalogProductSummary>[];
            return Column(
              children: [
                const CategoryFilterBar(),
                Expanded(
                  child: ListView(
                    children: [
                      for (final p in products)
                        ListTile(
                          title: Text(p.name),
                          trailing: Text(p.unitName),
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      );

      await tester.pumpWidget(wrapWithApp(posHarness));
      await tester.pumpAndSettle();

      // Hidden when no active categories exist (never a single chip alone).
      expect(find.byKey(const Key('category_filter_bar_list')), findsNothing);

      // Seed active + inactive categories, units, and products.
      await db
          .into(db.categories)
          .insert(
            CategoriesCompanion.insert(
              id: catDrinksId,
              name: 'مشروبات',
              sortOrder: const Value(1),
              revision: 1,
              createdAt: 1000,
              updatedAt: 1000,
            ),
          );
      await db
          .into(db.categories)
          .insert(
            CategoriesCompanion.insert(
              id: catDairyId,
              name: 'ألبان',
              sortOrder: const Value(2),
              revision: 1,
              createdAt: 1000,
              updatedAt: 1000,
            ),
          );
      await db
          .into(db.categories)
          .insert(
            CategoriesCompanion.insert(
              id: catSubId,
              name: 'موقوف',
              isActive: const Value(false),
              revision: 1,
              createdAt: 1000,
              updatedAt: 1000,
            ),
          );
      await db
          .into(db.units)
          .insert(
            UnitsCompanion.insert(
              id: unitPieceId,
              name: 'قطعة',
              revision: 1,
              createdAt: 1000,
              updatedAt: 1000,
            ),
          );
      await db
          .into(db.units)
          .insert(
            UnitsCompanion.insert(
              id: unitKiloId,
              name: 'كيلو',
              decimals: const Value(3),
              revision: 1,
              createdAt: 1000,
              updatedAt: 1000,
            ),
          );
      await db
          .into(db.products)
          .insert(
            ProductsCompanion.insert(
              id: '01J0000000000000000000PR01',
              name: 'مياه معدنية',
              categoryId: const Value(catDrinksId),
              baseUnitId: unitPieceId,
              sellingPrice: 800,
              revision: 1,
              createdAt: 1000,
              updatedAt: 1000,
            ),
          );
      await db
          .into(db.products)
          .insert(
            ProductsCompanion.insert(
              id: '01J0000000000000000000PR02',
              name: 'جبنة بيضاء',
              categoryId: const Value(catDairyId),
              baseUnitId: unitKiloId,
              sellingPrice: 12000,
              revision: 1,
              createdAt: 1000,
              updatedAt: 1000,
            ),
          );
      await tester.pumpAndSettle();

      // Active categories shown; inactive category hidden.
      expect(find.byKey(const Key('category_filter_chip_all')), findsOneWidget);
      expect(find.text('مشروبات'), findsOneWidget);
      expect(find.text('ألبان'), findsOneWidget);
      expect(find.text('موقوف'), findsNothing);
      expect(find.text('مياه معدنية'), findsOneWidget);
      expect(find.text('جبنة بيضاء'), findsOneWidget);

      // Select "ألبان" -> only "جبنة بيضاء" shown.
      await tester.tap(
        find.byKey(const Key('category_filter_chip_$catDairyId')),
      );
      await tester.pumpAndSettle();
      expect(find.text('جبنة بيضاء'), findsOneWidget);
      expect(find.text('مياه معدنية'), findsNothing);

      // Tap "الكل" -> both products shown again.
      await tester.tap(find.byKey(const Key('category_filter_chip_all')));
      await tester.pumpAndSettle();
      expect(find.text('مياه معدنية'), findsOneWidget);
      expect(find.text('جبنة بيضاء'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    });

    testWidgets(
      'CategoryFilterBar supports controlled mode and server errors',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await db
            .into(db.categories)
            .insert(
              CategoriesCompanion.insert(
                id: catDrinksId,
                name: 'مشروبات',
                sortOrder: const Value(1),
                revision: 1,
                createdAt: 1000,
                updatedAt: 1000,
              ),
            );

        String? picked;
        await tester.pumpWidget(
          wrapWithApp(
            Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) => CategoryFilterBar(
                  selectedCategoryId: picked,
                  onSelected: (value) => setState(() => picked = value),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const Key('category_filter_chip_$catDrinksId')),
        );
        await tester.pumpAndSettle();
        expect(picked, catDrinksId);

        // Also verify CategoriesUnitsScreen surfaces server errors on category
        // form submit, toggle active, and delete.
        await tester.pumpWidget(wrapWithApp(const CategoriesUnitsScreen()));
        await tester.pumpAndSettle();

        client.nextError = const UpsertMasterException(
          kind: UpsertMasterErrorKind.network,
          code: 'unavailable',
          message: 'offline',
          messageAr: 'تعذّر الاتصال بالخادم.',
        );
        await tester.tap(find.byKey(const Key('catalog_add_category_fab')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('category_name_field')),
          'مخبوزات',
        );
        await tester.tap(find.text('إضافة التصنيف'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('catalog_form_error_banner')),
          findsOneWidget,
        );
        await tester.tap(find.byType(CloseButton));
        await tester.pumpAndSettle();
        await tester.tap(find.text('تجاهل'));
        await tester.pumpAndSettle();

        // Toggle active failure snackbar.
        client.nextError = const UpsertMasterException(
          kind: UpsertMasterErrorKind.revisionConflict,
          code: 'failed-precondition',
          message: 'conflict',
          messageAr: 'تم تعديل السجل من جهاز آخر.',
        );
        await tester.tap(find.byKey(const Key('category_menu_$catDrinksId')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('تعطيل'));
        await tester.pumpAndSettle();
        expect(find.text('تم تعديل السجل من جهاز آخر.'), findsOneWidget);

        // Delete failure snackbar.
        client.nextError = const UpsertMasterException(
          kind: UpsertMasterErrorKind.permissionDenied,
          code: 'permission-denied',
          message: 'denied',
          messageAr: 'ليس لديك صلاحية.',
        );
        await tester.tap(find.byKey(const Key('category_menu_$catDrinksId')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('حذف'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('حذف التصنيف'));
        await tester.pumpAndSettle();
        expect(find.text('ليس لديك صلاحية.'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'blocks in-use deletes, locks lower decimals, and enforces read-only',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await db
            .into(db.categories)
            .insert(
              CategoriesCompanion.insert(
                id: catDrinksId,
                name: 'مشروبات',
                revision: 1,
                createdAt: 1000,
                updatedAt: 1000,
              ),
            );
        await db
            .into(db.units)
            .insert(
              UnitsCompanion.insert(
                id: unitKiloId,
                name: 'كيلو',
                etaUnitCode: const Value('KGM'),
                decimals: const Value(2),
                revision: 1,
                createdAt: 1000,
                updatedAt: 1000,
              ),
            );
        await db
            .into(db.products)
            .insert(
              ProductsCompanion.insert(
                id: '01J0000000000000000000PR20',
                name: 'جبنة رومي',
                categoryId: const Value(catDrinksId),
                baseUnitId: unitKiloId,
                sellingPrice: 28000,
                revision: 1,
                createdAt: 1000,
                updatedAt: 1000,
              ),
            );

        await tester.pumpWidget(wrapWithApp(const CategoriesUnitsScreen()));
        await tester.pumpAndSettle();

        // Attempting to delete in-use category shows blocked dialog offering
        // disable instead of delete.
        await tester.tap(find.byKey(const Key('category_menu_$catDrinksId')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('حذف'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('category_delete_blocked_dialog')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('category_blocked_disable_button')),
          findsOneWidget,
        );

        // Choose "تعطيل التصنيف" -> disables category via upsertMaster instead
        // of tombstoning.
        await tester.tap(
          find.byKey(const Key('category_blocked_disable_button')),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('معطّل'), findsOneWidget);
        expect(client.calls.single.deleted, isFalse);

        // Switch to Units tab -> attempting to delete in-use "كيلو" is blocked.
        await tester.tap(find.text('الوحدات'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('unit_menu_$unitKiloId')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('حذف'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('unit_delete_blocked_dialog')),
          findsOneWidget,
        );
        await tester.tap(find.text('حسناً'));
        await tester.pumpAndSettle();
        expect(client.calls.length, 1);

        // Edit in-use "كيلو" (decimals=2): lower segments (0, 1) are disabled,
        // lock note is shown, tapping 0 does nothing, raising to 3 succeeds.
        await tester.tap(find.text('كيلو'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('unit_decimals_locked_note')),
          findsOneWidget,
        );
        await tester.tap(find.text('0'));
        await tester.pumpAndSettle();
        expect(find.textContaining('حتى 2 منازل'), findsOneWidget);

        await tester.tap(find.text('3'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('حفظ التعديلات'));
        await tester.pumpAndSettle();
        expect(find.textContaining('3 منازل'), findsOneWidget);

        // Signed-in cashier (lacks products.edit) sees read-only banner and no
        // FAB or edit/delete menu buttons.
        final roleRepo = InMemoryRoleRepository();
        final cashierApp = ProviderScope(
          key: const Key('cashier_readonly_scope'),
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            masterDataClientProvider.overrideWithValue(client),
            memberSessionProvider.overrideWith(_SignedInCashierSession.new),
            roleRepositoryProvider.overrideWithValue(roleRepo),
            activeMemberRoleProvider.overrideWith(
              (_) => roleRepo.findById(SystemRoleId.cashier),
            ),
          ],
          child: MaterialApp(
            locale: TashilLocale.arabic,
            supportedLocales: TashilLocale.supported,
            localizationsDelegates: TashilLocale.delegates,
            theme: TashilTheme.light(),
            home: const CategoriesUnitsScreen(),
          ),
        );
        await tester.pumpWidget(cashierApp);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('catalog_readonly_banner')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('catalog_add_category_fab')), findsNothing);
        expect(
          find.byKey(const Key('category_menu_$catDrinksId')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'HomeScreen hides catalog entry for cashier and shows for manager',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final roleRepo = InMemoryRoleRepository();

        Widget buildHomeForRole({
          required MemberSessionNotifier Function() sessionBuilder,
          required String roleId,
        }) {
          return ProviderScope(
            key: ValueKey<String>('home_scope_$roleId'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              masterDataClientProvider.overrideWithValue(client),
              initialDeviceIdentityProvider.overrideWithValue(null),
              memberRepositoryProvider.overrideWithValue(
                InMemoryMemberRepository(),
              ),
              pinLockoutStoreProvider.overrideWithValue(
                InMemoryPinLockoutStore(),
              ),
              roleRepositoryProvider.overrideWithValue(roleRepo),
              sensitiveAuditRepositoryProvider.overrideWithValue(
                InMemorySensitiveAuditRepository(),
              ),
              memberSessionProvider.overrideWith(sessionBuilder),
              activeMemberRoleProvider.overrideWith(
                (_) => roleRepo.findById(roleId),
              ),
              lowStockProvider.overrideWith(
                (_) => Stream.value(const <LowStockItem>[]),
              ),
              pendingSyncCountProvider.overrideWith((_) => Stream.value(0)),
              syncStatusSnapshotProvider.overrideWith(
                (_) => Stream.value(const SyncStatusSnapshot(pendingCount: 0)),
              ),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const HomeScreen(),
            ),
          );
        }

        // Cashier lacks products.edit -> HomeScreen hides the entry completely.
        await tester.pumpWidget(
          buildHomeForRole(
            sessionBuilder: _SignedInCashierSession.new,
            roleId: SystemRoleId.cashier,
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('home_categories_units_tile')),
          findsNothing,
        );

        // Manager has products.edit -> HomeScreen displays the entry.
        await tester.pumpWidget(
          buildHomeForRole(
            sessionBuilder: _SignedInManagerSession.new,
            roleId: SystemRoleId.manager,
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(const Key('home_categories_units_tile')),
          120,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('home_categories_units_tile')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );
  });
}
