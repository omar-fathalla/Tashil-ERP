import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/features/home/home_screen.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';
import 'package:tashil_erp/features/parties/presentation/parties_provider.dart';
import 'package:tashil_erp/features/parties/presentation/parties_screen.dart';
import 'package:tashil_erp/features/parties/presentation/party_form_screen.dart';
import 'package:tashil_erp/features/parties/presentation/party_picker_sheet.dart';

class _FakeMasterClient implements MasterDataClient {
  @override
  Future<UpsertMasterResult> upsert({
    required String collection,
    required String id,
    required Map<String, Object?> data,
    int? expectedRevision,
  }) async {
    return UpsertMasterResult(
      collection: collection,
      id: id,
      revision: (expectedRevision ?? 0) + 1,
      deleted: false,
    );
  }

  @override
  Future<UpsertMasterResult> tombstone({
    required String collection,
    required String id,
    required int expectedRevision,
  }) async {
    throw UnimplementedError();
  }
}

void main() {
  group('PartiesScreen, PartyFormScreen & PartyPickerSheet (SUNMI V3 360dp '
      'RTL, TAS2-29)', () {
    testWidgets(
      'PartiesScreen searches customers & suppliers by Arabic name and partial '
      'phone, shows cached balances, and allows offline customer add while '
      'gating suppliers online',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        const now = 1700000000000;

        await db
            .into(db.customers)
            .insert(
              CustomersCompanion.insert(
                id: kCashCustomerId,
                name: kCashCustomerName,
                phone: '',
                revision: 1,
                createdAt: now,
                updatedAt: now,
              ),
            );
        await db
            .into(db.customers)
            .insert(
              CustomersCompanion.insert(
                id: '01J0000000CVST0MER00000001',
                name: 'أحمد إبراهيم',
                phone: '01001234567',
                revision: 1,
                createdAt: now,
                updatedAt: now,
              ),
            );
        await db
            .into(db.partyBalances)
            .insert(
              PartyBalancesCompanion.insert(
                id: 'customer_01J0000000CVST0MER00000001',
                partyType: 'customer',
                partyId: '01J0000000CVST0MER00000001',
                updatedAt: now,
              ).copyWith(balance: const Value(12550)),
            );
        await db
            .into(db.suppliers)
            .insert(
              SuppliersCompanion.insert(
                id: '01J0000000SVPPL1ER00000001',
                name: 'شركة الدلتا للتوريدات',
                phone: '01229876543',
                revision: 1,
                createdAt: now,
                updatedAt: now,
              ),
            );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              isOnlineProvider.overrideWithValue(false),
              canViewPartiesProvider.overrideWithValue(true),
              canEditPartiesProvider.overrideWithValue(true),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const PartiesScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Both customers shown with cached balance & default badge.
        expect(find.text(kCashCustomerName), findsOneWidget);
        expect(find.text('افتراضي'), findsOneWidget);
        expect(find.text('أحمد إبراهيم'), findsOneWidget);
        expect(find.textContaining('125.50'), findsOneWidget);

        // Partial phone search works offline.
        await tester.enterText(
          find.byKey(const Key('parties_search_field')),
          '12345',
        );
        await tester.pumpAndSettle();
        expect(find.text('أحمد إبراهيم'), findsOneWidget);
        expect(find.text(kCashCustomerName), findsNothing);

        // Tap customer -> opens details sheet.
        await tester.tap(find.text('أحمد إبراهيم'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('customer_details_sheet')), findsOneWidget);
        Navigator.of(
          tester.element(find.byKey(const Key('customer_details_sheet'))),
        ).pop();
        await tester.pumpAndSettle();

        // Clear search & switch to Suppliers tab -> offline banner shown and
        // Add button disabled for suppliers while search still works.
        await tester.enterText(
          find.byKey(const Key('parties_search_field')),
          '',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('الموردون'));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('parties_supplier_offline_banner')),
          findsOneWidget,
        );
        expect(find.text('شركة الدلتا للتوريدات'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets('PartyFormScreen creates a new Customer OFFLINE (enqueues '
        'customer_create outbox) and creates a Supplier ONLINE', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final fakeMaster = _FakeMasterClient();

      // 1. Offline new customer creation.
      SavedCustomerResult? savedCustomer;
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('offline_customer_scope'),
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            isOnlineProvider.overrideWithValue(false),
            canEditPartiesProvider.overrideWithValue(true),
            masterDataClientProvider.overrideWithValue(fakeMaster),
          ],
          child: MaterialApp(
            locale: TashilLocale.arabic,
            supportedLocales: TashilLocale.supported,
            localizationsDelegates: TashilLocale.delegates,
            theme: TashilTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(
                body: FilledButton(
                  key: const Key('open_customer_form'),
                  onPressed: () async {
                    savedCustomer = await Navigator.of(context)
                        .push<SavedCustomerResult>(
                          MaterialPageRoute<SavedCustomerResult>(
                            builder: (_) =>
                                const PartyFormScreen(kind: PartyKind.customer),
                          ),
                        );
                  },
                  child: const Text('فتح نموذج العميل'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('open_customer_form')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('party_form_offline_queue_banner')),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const Key('party_form_name_field')),
        'خالد علي',
      );
      await tester.enterText(
        find.byKey(const Key('party_form_phone_field')),
        '+20 100 555 6677',
      );
      await tester.enterText(
        find.byKey(const Key('party_form_credit_limit_field')),
        '250.50',
      );

      final saveBtn = find.byKey(const Key('party_form_save_button'));
      await tester.scrollUntilVisible(
        saveBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(saveBtn);
      await tester.pumpAndSettle();
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(savedCustomer, isNotNull);
      expect(savedCustomer!.queuedOffline, isTrue);

      final customers = await db.select(db.customers).get();
      expect(customers, hasLength(1));
      expect(customers.single.name, 'خالد علي');
      expect(customers.single.phone, '01005556677');
      expect(customers.single.creditLimit, 25050);
      expect(customers.single.revision, 0);

      final outboxRows = await db.select(db.syncOutbox).get();
      expect(outboxRows, hasLength(1));
      expect(outboxRows.single.docType, 'customer_create');
      expect(outboxRows.single.docId, customers.single.id);

      // 2. Online supplier creation.
      SavedSupplierResult? savedSupplier;
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('online_supplier_scope'),
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            isOnlineProvider.overrideWithValue(true),
            canEditPartiesProvider.overrideWithValue(true),
            masterDataClientProvider.overrideWithValue(fakeMaster),
          ],
          child: MaterialApp(
            locale: TashilLocale.arabic,
            supportedLocales: TashilLocale.supported,
            localizationsDelegates: TashilLocale.delegates,
            theme: TashilTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(
                body: FilledButton(
                  key: const Key('open_supplier_form'),
                  onPressed: () async {
                    savedSupplier = await Navigator.of(context)
                        .push<SavedSupplierResult>(
                          MaterialPageRoute<SavedSupplierResult>(
                            builder: (_) => const PartyFormScreen(
                              key: ValueKey('new_supplier'),
                              kind: PartyKind.supplier,
                            ),
                          ),
                        );
                  },
                  child: const Text('فتح نموذج المورد'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('open_supplier_form')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('party_form_name_field')),
        'مورد الشرق',
      );
      await tester.enterText(
        find.byKey(const Key('party_form_phone_field')),
        '٠١١٢٢٣٣٤٤٥٥',
      );
      await tester.scrollUntilVisible(
        saveBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(saveBtn);
      await tester.pumpAndSettle();
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(savedSupplier, isNotNull);
      final suppliers = await db.select(db.suppliers).get();
      expect(suppliers, hasLength(1));
      expect(suppliers.single.name, 'مورد الشرق');
      expect(suppliers.single.phone, '01122334455');
      expect(suppliers.single.revision, 1);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    });

    testWidgets('PartyPickerSheet picks customers/suppliers and HomeScreen opens '
        'PartiesScreen', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      const now = 1700000000000;

      await db
          .into(db.customers)
          .insert(
            CustomersCompanion.insert(
              id: kCashCustomerId,
              name: kCashCustomerName,
              phone: '',
              revision: 1,
              createdAt: now,
              updatedAt: now,
            ),
          );
      await db
          .into(db.suppliers)
          .insert(
            SuppliersCompanion.insert(
              id: '01J0000000SVPPL1ER00000001',
              name: 'مورد الجملة',
              phone: '01001112233',
              revision: 1,
              createdAt: now,
              updatedAt: now,
            ),
          );

      CustomerView? pickedCustomer;
      SupplierView? pickedSupplier;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            isOnlineProvider.overrideWithValue(true),
            canEditPartiesProvider.overrideWithValue(true),
            enabledModulesProvider.overrideWithValue(AppModule.all),
          ],
          child: MaterialApp(
            locale: TashilLocale.arabic,
            supportedLocales: TashilLocale.supported,
            localizationsDelegates: TashilLocale.delegates,
            theme: TashilTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(
                body: Column(
                  children: [
                    FilledButton(
                      key: const Key('open_customer_picker'),
                      onPressed: () async {
                        pickedCustomer = await PartyPickerSheet.pickCustomer(
                          context,
                        );
                      },
                      child: const Text('اختيار عميل'),
                    ),
                    FilledButton(
                      key: const Key('open_supplier_picker'),
                      onPressed: () async {
                        pickedSupplier = await PartyPickerSheet.pickSupplier(
                          context,
                        );
                      },
                      child: const Text('اختيار مورد'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Pick Cash Customer.
      await tester.tap(find.byKey(const Key('open_customer_picker')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('party_picker_customer_$kCashCustomerId')),
      );
      await tester.pumpAndSettle();
      expect(pickedCustomer?.id, kCashCustomerId);

      // Pick Supplier.
      await tester.tap(find.byKey(const Key('open_supplier_picker')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(
          const Key('party_picker_supplier_01J0000000SVPPL1ER00000001'),
        ),
      );
      await tester.pumpAndSettle();
      expect(pickedSupplier?.name, 'مورد الجملة');

      // Verify HomeScreen shows `home_parties_tile` when parties module active.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('home_parties_scope'),
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            isOnlineProvider.overrideWithValue(true),
            enabledModulesProvider.overrideWithValue(AppModule.all),
          ],
          child: MaterialApp(
            locale: TashilLocale.arabic,
            supportedLocales: TashilLocale.supported,
            localizationsDelegates: TashilLocale.delegates,
            theme: TashilTheme.light(),
            home: const HomeScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final tile = find.byKey(const Key('home_parties_tile'));
      await tester.scrollUntilVisible(
        tile,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tile, findsOneWidget);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(find.byType(PartiesScreen), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    });

    testWidgets(
      'PartiesScreen opens details sheets, edits customer & supplier online, '
      'and toggles inactive filter + empty states',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final fakeMaster = _FakeMasterClient();
        const now = 1700000000000;

        await db
            .into(db.customers)
            .insert(
              CustomersCompanion.insert(
                id: '01J0000000CVST0MER00000010',
                name: 'شركة الفجر',
                phone: '01001234567',
                buyerType: const Value('B'),
                taxId: const Value('123456789'),
                nationalId: const Value('29001011234567'),
                addressJson: const Value(
                  '{"governorate":"القاهرة","regionCity":"المعادي",'
                  '"street":"شارع 9","buildingNumber":"15"}',
                ),
                creditLimit: const Value(50000),
                revision: 1,
                createdAt: now,
                updatedAt: now,
              ),
            );
        await db
            .into(db.customers)
            .insert(
              CustomersCompanion.insert(
                id: '01J0000000CVST0MER00000011',
                name: 'عميل موقوف',
                phone: '01009999999',
                isActive: const Value(false),
                revision: 1,
                createdAt: now,
                updatedAt: now,
              ),
            );
        await db
            .into(db.suppliers)
            .insert(
              SuppliersCompanion.insert(
                id: '01J0000000SVPPL1ER00000010',
                name: 'مورد الدلتا',
                phone: '01223334444',
                taxId: const Value('987654321'),
                addressJson: const Value(
                  '{"governorate":"الإسكندرية","street":"كورنيش"}',
                ),
                revision: 1,
                createdAt: now,
                updatedAt: now,
              ),
            );

        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('parties_details_edit_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              isOnlineProvider.overrideWithValue(true),
              canViewPartiesProvider.overrideWithValue(true),
              canEditPartiesProvider.overrideWithValue(true),
              masterDataClientProvider.overrideWithValue(fakeMaster),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const PartiesScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Inactive customer hidden until toggle chip tapped.
        expect(find.text('عميل موقوف'), findsNothing);
        await tester.tap(find.byKey(const Key('parties_show_inactive_chip')));
        await tester.pumpAndSettle();
        expect(find.text('عميل موقوف'), findsOneWidget);

        // Tap customer row -> details sheet -> edit -> save online.
        await tester.tap(
          find.byKey(const Key('customer_card_01J0000000CVST0MER00000010')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('customer_details_sheet')), findsOneWidget);
        expect(find.textContaining('123456789'), findsOneWidget);

        await tester.tap(find.byKey(const Key('party_details_edit_button')));
        await tester.pumpAndSettle();
        expect(find.text('تعديل بيانات عميل'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('party_form_name_field')),
          'شركة الفجر المحدثة',
        );
        final formScroll = find.descendant(
          of: find.byType(PartyFormScreen),
          matching: find.byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          ),
        );
        final saveBtn = find.byKey(const Key('party_form_save_button'));
        await tester.drag(formScroll, const Offset(0, -600));
        await tester.pumpAndSettle();
        await tester.ensureVisible(saveBtn);
        await tester.pumpAndSettle();
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();
        expect(find.text('شركة الفجر المحدثة'), findsOneWidget);

        // Search empty state for customers.
        await tester.enterText(
          find.byKey(const Key('parties_search_field')),
          'غير موجود إطلاقا',
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('parties_empty_state')), findsOneWidget);
        await tester.enterText(
          find.byKey(const Key('parties_search_field')),
          '',
        );
        await tester.pumpAndSettle();

        // Switch to Suppliers -> tap row -> details sheet -> edit -> save.
        await tester.tap(find.text('الموردون'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('supplier_card_01J0000000SVPPL1ER00000010')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('supplier_details_sheet')), findsOneWidget);

        await tester.tap(find.byKey(const Key('party_details_edit_button')));
        await tester.pumpAndSettle();
        expect(find.text('تعديل بيانات مورد'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('party_form_name_field')),
          'مورد الدلتا المحدث',
        );
        await tester.drag(formScroll, const Offset(0, -600));
        await tester.pumpAndSettle();
        await tester.ensureVisible(saveBtn);
        await tester.pumpAndSettle();
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();
        final dbSuppliers = await db.select(db.suppliers).get();
        expect(dbSuppliers.single.name, 'مورد الدلتا المحدث');
        expect(find.byType(PartyFormScreen), findsNothing);
        await tester.pumpAndSettle();
        expect(find.text('مورد الدلتا المحدث'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'PartyFormScreen shows offline/pending banners & validation errors, '
      'and PartyPickerSheet supports search + inline quick-create',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final fakeMaster = _FakeMasterClient();

        // 1. Offline edit banner + pending-sync banner.
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('form_blocked_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              isOnlineProvider.overrideWithValue(false),
              canEditPartiesProvider.overrideWithValue(true),
              masterDataClientProvider.overrideWithValue(fakeMaster),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const PartyFormScreen(kind: PartyKind.supplier),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('party_form_offline_blocked_banner')),
          findsOneWidget,
        );

        // 2. Pending-sync customer banner + validation error on empty name.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('form_validation_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              isOnlineProvider.overrideWithValue(true),
              canEditPartiesProvider.overrideWithValue(true),
              masterDataClientProvider.overrideWithValue(fakeMaster),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: const PartyFormScreen(kind: PartyKind.customer),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final formScroll = find.descendant(
          of: find.byType(PartyFormScreen),
          matching: find.byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          ),
        );
        final saveBtn = find.byKey(const Key('party_form_save_button'));
        await tester.drag(formScroll, const Offset(0, -600));
        await tester.pumpAndSettle();
        await tester.ensureVisible(saveBtn);
        await tester.pumpAndSettle();
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();
        await tester.drag(formScroll, const Offset(0, 600));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('party_form_error')), findsOneWidget);

        // 3. PartyPickerSheet search empty state + inline offline quick-create!
        CustomerView? quickCreated;
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('picker_quick_add_scope'),
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              isOnlineProvider.overrideWithValue(false),
              canEditPartiesProvider.overrideWithValue(true),
              masterDataClientProvider.overrideWithValue(fakeMaster),
            ],
            child: MaterialApp(
              locale: TashilLocale.arabic,
              supportedLocales: TashilLocale.supported,
              localizationsDelegates: TashilLocale.delegates,
              theme: TashilTheme.light(),
              home: Builder(
                builder: (context) => Scaffold(
                  body: FilledButton(
                    key: const Key('open_picker_for_quick_add'),
                    onPressed: () async {
                      quickCreated = await PartyPickerSheet.pickCustomer(
                        context,
                      );
                    },
                    child: const Text('فتح اختيار العميل'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('open_picker_for_quick_add')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('party_picker_search_field')),
          'لا يوجد',
        );
        await tester.pumpAndSettle();
        expect(find.text('لا يوجد عملاء مطابقون للبحث.'), findsOneWidget);

        await tester.tap(
          find.byKey(const Key('party_picker_quick_add_button')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('party_form_name_field')),
          'عميل سريع أوفلاين',
        );
        await tester.drag(formScroll, const Offset(0, -600));
        await tester.pumpAndSettle();
        await tester.ensureVisible(saveBtn);
        await tester.pumpAndSettle();
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        expect(quickCreated, isNotNull);
        expect(quickCreated!.name, 'عميل سريع أوفلاين');
        expect(quickCreated!.isPendingSync, isTrue);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );
  });
}
