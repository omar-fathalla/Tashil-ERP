import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/auth/member.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/role.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/providers.dart';
import 'package:tashil_erp/features/parties/data/parties_repository.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';
import 'package:tashil_erp/features/parties/presentation/parties_provider.dart';

class _InMemoryPartiesCloud
    implements MasterDataClient, SyncPushTransport, SyncPullSource {
  final Map<String, Map<String, PullDocument>> _docs =
      <String, Map<String, PullDocument>>{};
  int _clock = 1700000100000;

  void seed(String collection, PullDocument doc) {
    _docs.putIfAbsent(collection, () => <String, PullDocument>{})[doc.id] = doc;
  }

  PullDocument? getDoc(String collection, String id) => _docs[collection]?[id];

  @override
  Future<UpsertMasterResult> upsert({
    required String collection,
    required String id,
    required Map<String, Object?> data,
    int? expectedRevision,
  }) async {
    final map = _docs.putIfAbsent(collection, () => <String, PullDocument>{});
    final prev = map[id];
    final nextRev = (prev?.revision ?? 0) + 1;
    _clock += 1000;
    map[id] = PullDocument(
      id: id,
      revision: nextRev,
      createdAtMs: prev?.createdAtMs ?? _clock,
      updatedAtMs: _clock,
      data: <String, Object?>{...data, 'id': id, 'revision': nextRev},
    );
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
    throw UnimplementedError();
  }

  @override
  Future<SyncPushResponse> pushBatch(SyncPushRequest request) async {
    final results = <SyncPushItemResult>[];
    for (final req in request.items) {
      if (req.collection == 'customers') {
        // Simulates server `syncPush` converting offline `customer_create`
        // into canonical reference document (`revision = 1`, normalized phone).
        _clock += 1000;
        final phone = normalizeEgyptianPhone(
          (req.payload['phone'] as String?) ?? '',
        );
        seed(
          'customers',
          PullDocument(
            id: req.docId,
            revision: 1,
            createdAtMs: _clock,
            updatedAtMs: _clock,
            data: <String, Object?>{
              ...req.payload,
              'id': req.docId,
              'phone': phone,
              'revision': 1,
              'deletedAt': null,
            },
          ),
        );
      }
      results.add(
        SyncPushItemResult(seq: req.seq, status: SyncPushItemStatus.created),
      );
    }
    return SyncPushResponse(
      serverTimeMs: _clock,
      clockOffsetMs: 0,
      clockSkew: false,
      deviceStatus: 'active',
      lastAckedSeq: results.isEmpty ? 0 : results.last.seq,
      results: results,
    );
  }

  @override
  Future<PullDocument?> fetchCompanyDoc({required String companyId}) async =>
      null;

  @override
  Future<PullDocument?> fetchBranchDoc({
    required String companyId,
    required String branchId,
  }) async => null;

  @override
  Future<PullPage> fetchCollectionPage({
    required String companyId,
    required PullCollectionSpec spec,
    required String branchId,
    required int windowStartUpdatedAtMs,
    required PullCursor? pageAfterCursor,
    required int pageSize,
  }) async {
    final list =
        (_docs[spec.collection]?.values ?? const <PullDocument>[])
            .where((d) => d.updatedAtMs >= windowStartUpdatedAtMs)
            .toList()
          ..sort((a, b) => a.cursor.compareTo(b.cursor));
    return PullPage(documents: list, hasMore: false);
  }
}

void main() {
  group(
    'PartyModels phone normalization & ETA validators (Step 08, TAS2-29)',
    () {
      test(
        'normalizes Egyptian phones across formats & Arabic-Indic digits',
        () {
          expect(normalizeEgyptianPhone(''), '');
          expect(normalizeEgyptianPhone('+20 100-123-4567'), '01001234567');
          expect(normalizeEgyptianPhone('0020 111 222 3333'), '01112223333');
          expect(normalizeEgyptianPhone('002001234567890'), '01234567890');
          expect(normalizeEgyptianPhone('201551234567'), '01551234567');
          expect(normalizeEgyptianPhone('2001551234567'), '01551234567');
          expect(normalizeEgyptianPhone('1001234567'), '01001234567');
          expect(normalizeEgyptianPhone('٠١٠١٢٣٤٥٦٧٨'), '01012345678');
          expect(normalizeEgyptianPhone('+20 2 2345 6789'), '0223456789');
          expect(normalizeEgyptianPhone('0020 2 2345 6789'), '0223456789');

          expect(validatePartyPhone(''), isNull);
          expect(validatePartyPhone('+20 100 123 4567'), isNull);
          expect(validatePartyPhone('0223456789'), isNull);
          expect(validatePartyPhone('01301234567'), isNotNull);
          expect(validatePartyPhone('123'), isNotNull);

          expect(extractSearchPhoneDigits('٠١٠-١٢٣'), '010123');
          expect(extractSearchPhoneDigits('+20100'), '0100');
        },
      );

      test(
        'validates ETA buyer types, taxId, nationalId, and PartyAddress',
        () {
          expect(EtaBuyerType.fromCode('B'), EtaBuyerType.business);
          expect(EtaBuyerType.fromCode('f'), EtaBuyerType.foreign);
          expect(EtaBuyerType.fromCode('unknown'), EtaBuyerType.person);

          expect(validateEtaTaxId(''), isNull);
          expect(validateEtaTaxId('123-456-789'), isNull);
          expect(validateEtaTaxId('12345'), isNotNull);

          expect(validateEtaNationalId(''), isNull);
          expect(validateEtaNationalId('٢٩٩٠١٠١٠١٠٠١٢٣'), isNull);
          expect(validateEtaNationalId('12345'), isNotNull);

          const addr = PartyAddress(
            country: 'EG',
            governorate: 'القاهرة',
            regionCity: 'المعادي',
            street: 'شارع 9',
            buildingNumber: '14',
          );
          final encoded = addr.encodeJson();
          final decoded = PartyAddress.decodeJson(encoded);
          expect(decoded, isNotNull);
          expect(decoded!.country, 'EG');
          expect(decoded.governorate, 'القاهرة');
          expect(decoded.formattedAr(), '14، شارع 9، المعادي، القاهرة');
          expect(PartyAddress.decodeJson('not-json'), isNull);
        },
      );
    },
  );

  group(
    'PartiesRepository offline/online sync, search & balances (TAS2-29)',
    () {
      test(
        'Step 08 AC #1: customer created offline on Device A syncs via '
        'customer_create outbox and appears in Cloud & Device B with SAME ULID',
        () async {
          final dbA = AppDatabase(NativeDatabase.memory());
          final dbB = AppDatabase(NativeDatabase.memory());
          addTearDown(dbA.close);
          addTearDown(dbB.close);

          final cloud = _InMemoryPartiesCloud();
          final repoA = PartiesRepository(dbA, masterClient: cloud);
          final repoB = PartiesRepository(dbB, masterClient: cloud);

          // 1. Create customer OFFLINE on Device A.
          final created = await repoA.createCustomer(
            name: 'أحمد محمود (أوفلاين)',
            isOnline: false,
            phone: '٠١٠٠-٨٨٨-٩٩٠٠',
            creditLimit: 50000,
            deviceId: '01J0000000DEV1CEA000000001',
            createdBy: '01J0000000MEMBER0000000001',
          );
          expect(created.queuedOffline, isTrue);
          expect(created.revision, 0);
          expect(created.outboxSeq, 1);

          // Verify local Drift row exists immediately (revision=0) & outbox row
          // has valid hash chain with docType='customer_create'.
          final localPending = await repoA.getCustomerById(created.customerId);
          expect(localPending, isNotNull);
          expect(localPending!.isPendingSync, isTrue);
          expect(localPending.phone, '01008889900');

          final chain = await OutboxWriter(dbA).verifyHashChain();
          expect(chain.isValid, isTrue);
          expect(chain.rowCount, 1);

          // Editing an offline-pending customer before first sync is rejected.
          await expectLater(
            repoA.updateCustomer(
              customerId: created.customerId,
              expectedRevision: 0,
              name: 'تعديل مبكر',
              isOnline: true,
            ),
            throwsA(isA<PartyIntegrityException>()),
          );

          // 2. Connectivity returns -> PushWorker pushes `customer_create`.
          final pushSummary = await PushWorker(dbA, transport: cloud).drain();
          expect(pushSummary.syncedCount, 1);

          final cloudDoc = cloud.getDoc('customers', created.customerId);
          expect(cloudDoc, isNotNull);
          expect(cloudDoc!.id, created.customerId);
          expect(cloudDoc.revision, 1);

          // 3. PullWorker pulls onto Device A (revision 0 -> 1) and Device B /
          //    Admin -> SAME ULID appears cleanly everywhere!
          final pullA = await PullWorker(dbA, source: cloud).pullAll(
            companyId: '01J0000000C0MPANY000000001',
            branchId: '01J0000000BRANCH0000000001',
            deviceId: '01J0000000DEV1CEA000000001',
            enabledModules: {AppModule.parties},
            forceFullSnapshot: true,
          );
          expect(pullA.hasErrors, isFalse);

          final syncedA = await repoA.getCustomerById(created.customerId);
          expect(syncedA!.revision, 1);
          expect(syncedA.isPendingSync, isFalse);

          final pullB = await PullWorker(dbB, source: cloud).pullAll(
            companyId: '01J0000000C0MPANY000000001',
            branchId: '01J0000000BRANCH0000000001',
            deviceId: '01J0000000DEV1CEB000000002',
            enabledModules: {AppModule.parties},
            forceFullSnapshot: true,
          );
          expect(pullB.hasErrors, isFalse);

          final syncedB = await repoB.getCustomerById(created.customerId);
          expect(syncedB, isNotNull);
          expect(syncedB!.id, created.customerId);
          expect(syncedB.name, 'أحمد محمود (أوفلاين)');
          expect(syncedB.phone, '01008889900');
          expect(syncedB.revision, 1);
        },
      );

      test(
        'Step 08 AC #2 & AC #3: Cash Customer pinned first & protected, Arabic '
        'normalized name & partial phone search, and read-only partyBalances',
        () async {
          final db = AppDatabase(NativeDatabase.memory());
          addTearDown(db.close);
          final cloud = _InMemoryPartiesCloud();
          final repo = PartiesRepository(db, masterClient: cloud);

          const now = 1700000000000;
          // Seed Cash Customer + regular customers + supplier + partyBalances
          // via PullWorker (strictly matching production read-only flow).
          cloud
            ..seed(
              'customers',
              const PullDocument(
                id: kCashCustomerId,
                revision: 1,
                createdAtMs: now,
                updatedAtMs: now,
                data: <String, Object?>{
                  'name': kCashCustomerName,
                  'phone': '',
                  'buyerType': 'P',
                  'creditLimit': 0,
                  'isActive': true,
                },
              ),
            )
            ..seed(
              'customers',
              const PullDocument(
                id: '01J0000000CVST0MER00000001',
                revision: 1,
                createdAtMs: now,
                updatedAtMs: now,
                data: <String, Object?>{
                  'name': 'أحمد مُصْطَفَى للشركة',
                  'phone': '01009991122',
                  'buyerType': 'B',
                  'creditLimit': 100000,
                  'isActive': true,
                },
              ),
            )
            ..seed(
              'suppliers',
              const PullDocument(
                id: '01J0000000SVPPL1ER00000001',
                revision: 1,
                createdAtMs: now,
                updatedAtMs: now,
                data: <String, Object?>{
                  'name': 'شركة النيل لتوريد الأغذية',
                  'phone': '01114445566',
                  'isActive': true,
                },
              ),
            )
            ..seed(
              'partyBalances',
              const PullDocument(
                id: 'customer_01J0000000CVST0MER00000001',
                revision: 2,
                createdAtMs: now,
                updatedAtMs: now,
                data: <String, Object?>{
                  'partyType': 'customer',
                  'partyId': '01J0000000CVST0MER00000001',
                  'balance': 34500,
                },
              ),
            )
            ..seed(
              'partyBalances',
              const PullDocument(
                id: 'supplier_01J0000000SVPPL1ER00000001',
                revision: 3,
                createdAtMs: now,
                updatedAtMs: now,
                data: <String, Object?>{
                  'partyType': 'supplier',
                  'partyId': '01J0000000SVPPL1ER00000001',
                  'balance': -120000,
                },
              ),
            );

          await PullWorker(db, source: cloud).pullAll(
            companyId: '01J0000000C0MPANY000000001',
            branchId: '01J0000000BRANCH0000000001',
            deviceId: '01J0000000DEV1CE0000000001',
            enabledModules: {AppModule.parties},
            forceFullSnapshot: true,
          );

          // Cash customer is always pinned first.
          final allCustomers = await repo.searchCustomers();
          expect(allCustomers, hasLength(2));
          expect(allCustomers.first.id, kCashCustomerId);
          expect(allCustomers.first.isCashCustomer, isTrue);
          expect(allCustomers[1].balancePiastres, 34500);

          // Arabic normalized name search (hamza, tashkeel, taa marbouta).
          final byNormalizedAr = await repo.searchCustomers(
            query: 'احمد مصطفي للشركه',
          );
          expect(byNormalizedAr, hasLength(1));
          expect(byNormalizedAr.single.id, '01J0000000CVST0MER00000001');

          // Partial phone search (Western & Arabic-Indic).
          expect(
            (await repo.searchCustomers(query: '99911')).single.id,
            '01J0000000CVST0MER00000001',
          );
          expect(
            (await repo.searchCustomers(query: '٠١٠٠٩٩٩')).single.id,
            '01J0000000CVST0MER00000001',
          );

          // Supplier search + cached balance.
          final suppliers = await repo.searchSuppliers(query: 'شركه النيل');
          expect(suppliers, hasLength(1));
          expect(suppliers.single.balancePiastres, -120000);
          expect(
            (await repo.searchSuppliers(query: '44455')).single.id,
            '01J0000000SVPPL1ER00000001',
          );

          // Cash customer cannot be deactivated or given a credit limit.
          await expectLater(
            repo.updateCustomer(
              customerId: kCashCustomerId,
              expectedRevision: 1,
              name: kCashCustomerName,
              isOnline: true,
              isActive: false,
            ),
            throwsA(isA<PartyIntegrityException>()),
          );
          await expectLater(
            repo.updateCustomer(
              customerId: kCashCustomerId,
              expectedRevision: 1,
              name: kCashCustomerName,
              isOnline: true,
              creditLimit: 5000,
            ),
            throwsA(isA<PartyIntegrityException>()),
          );

          // Supplier creation offline is blocked; online succeeds cleanly.
          await expectLater(
            repo.saveSupplier(name: 'مورد أوفلاين', isOnline: false),
            throwsA(isA<PartyIntegrityException>()),
          );
          final savedSup = await repo.saveSupplier(
            name: 'مورد جديد أونلاين',
            isOnline: true,
            phone: '+20 122 333 4444',
            taxId: '123-456-789',
          );
          expect(savedSup.revision, 1);
          final loadedSup = await repo.getSupplierById(savedSup.supplierId);
          expect(loadedSup!.phone, '01223334444');
          expect(loadedSup.taxId, '123456789');

          // Online customer edit increments revision cleanly.
          final updated = await repo.updateCustomer(
            customerId: '01J0000000CVST0MER00000001',
            expectedRevision: 1,
            name: 'أحمد مصطفى (محدّث)',
            isOnline: true,
            phone: '01009991122',
            creditLimit: 150000,
          );
          expect(updated.revision, 2);

          // Online customer creation hits upsertMaster directly (revision=1).
          final onlineCust = await repo.createCustomer(
            name: 'شركة النور التجارية',
            isOnline: true,
            phone: '02-23456789',
            buyerType: EtaBuyerType.business,
            taxId: '123456789',
            nationalId: '29001011234567',
            address: const PartyAddress(
              governorate: 'القاهرة',
              regionCity: 'مدينة نصر',
              street: 'شارع عباس العقاد',
              buildingNumber: '12',
            ),
            creditLimit: 300000,
          );
          expect(onlineCust.queuedOffline, isFalse);
          expect(onlineCust.revision, 1);

          // Online supplier update increments revision cleanly.
          final updatedSup = await repo.saveSupplier(
            supplierId: savedSup.supplierId,
            expectedRevision: savedSup.revision,
            name: 'مورد جديد أونلاين (محدّث)',
            isOnline: true,
            phone: '01223334444',
            taxId: '123456789',
            address: const PartyAddress(
              governorate: 'الجيزة',
              street: 'شارع الهرم',
            ),
            isActive: false,
          );
          expect(updatedSup.revision, 2);

          // Active vs inactive supplier queries & null lookups.
          final activeSupList = await repo.watchSuppliers().first;
          expect(
            activeSupList.any((s) => s.id == savedSup.supplierId),
            isFalse,
          );
          final allSupList = await repo
              .watchSuppliers(includeInactive: true)
              .first;
          expect(allSupList.any((s) => s.id == savedSup.supplierId), isTrue);
          expect(await repo.getCustomerById('missing-id'), isNull);
          expect(await repo.getSupplierById('missing-id'), isNull);

          // Validation errors & offline edit rejection.
          await expectLater(
            repo.createCustomer(name: '   ', isOnline: true),
            throwsA(isA<PartyIntegrityException>()),
          );
          await expectLater(
            repo.createCustomer(name: 'عميل', phone: '123', isOnline: true),
            throwsA(isA<PartyIntegrityException>()),
          );
          await expectLater(
            repo.createCustomer(name: 'عميل', creditLimit: -1, isOnline: true),
            throwsA(isA<PartyIntegrityException>()),
          );
          await expectLater(
            repo.createCustomer(
              name: 'شركة',
              buyerType: EtaBuyerType.business,
              taxId: '123',
              isOnline: true,
            ),
            throwsA(isA<PartyIntegrityException>()),
          );
          await expectLater(
            repo.createCustomer(name: 'فرد', nationalId: '999', isOnline: true),
            throwsA(isA<PartyIntegrityException>()),
          );
          await expectLater(
            repo.updateCustomer(
              customerId: onlineCust.customerId,
              expectedRevision: 1,
              name: 'أوفلاين',
              isOnline: false,
            ),
            throwsA(isA<PartyIntegrityException>()),
          );
          await expectLater(
            repo.saveSupplier(name: '   ', isOnline: true),
            throwsA(isA<PartyIntegrityException>()),
          );
          await expectLater(
            repo.saveSupplier(name: 'مورد', phone: '123', isOnline: true),
            throwsA(isA<PartyIntegrityException>()),
          );
          await expectLater(
            repo.saveSupplier(name: 'مورد', taxId: '12', isOnline: true),
            throwsA(isA<PartyIntegrityException>()),
          );

          expect(
            const PartyIntegrityException('خطأ').toString(),
            contains('خطأ'),
          );
          expect(normalizeEgyptianPhone('00201012345678'), '01012345678');
          expect(normalizeEgyptianPhone('201012345678'), '01012345678');
          expect(isValidEgyptianPhone('0223456789'), isTrue);
        },
      );

      test(
        'canViewPartiesProvider & canEditPartiesProvider enforce module + role',
        () async {
          final db = AppDatabase(NativeDatabase.memory());
          addTearDown(db.close);

          const member = Member(
            id: '01J0000000MEMBER0000000001',
            displayName: 'أحمد',
            roleId: 'role_viewer',
            branchIds: <String>['01J0000000BRANCH0000000001'],
            pinHash: 'h',
            status: MemberStatus.active,
            createdAtMs: 1700000000000,
            updatedAtMs: 1700000000000,
          );

          // Module disabled -> both false.
          final cDisabled = ProviderContainer(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              enabledModulesProvider.overrideWithValue({AppModule.core}),
            ],
          );
          addTearDown(cDisabled.dispose);
          expect(cDisabled.read(canViewPartiesProvider), isFalse);
          expect(cDisabled.read(canEditPartiesProvider), isFalse);

          // Viewer role -> view=true, edit=false.
          final cViewer = ProviderContainer(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              enabledModulesProvider.overrideWithValue({
                AppModule.core,
                AppModule.parties,
              }),
              memberSessionProvider.overrideWith(
                () => _FixedMemberSessionNotifier(
                  const MemberSessionState(activeMember: member),
                ),
              ),
              activeMemberRoleProvider.overrideWith(
                (_) => const Role(
                  id: 'role_viewer',
                  name: 'مشاهد أطراف',
                  permissions: <String>[AppPermission.partiesView],
                  maxDiscountBp: 0,
                  isSystem: false,
                  createdAtMs: 1700000000000,
                  updatedAtMs: 1700000000000,
                ),
              ),
            ],
          );
          addTearDown(cViewer.dispose);
          await cViewer.read(activeMemberRoleProvider.future);
          expect(cViewer.read(canViewPartiesProvider), isTrue);
          expect(cViewer.read(canEditPartiesProvider), isFalse);

          // Editor role -> view=true, edit=true.
          final cEditor = ProviderContainer(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              enabledModulesProvider.overrideWithValue({
                AppModule.core,
                AppModule.parties,
              }),
              memberSessionProvider.overrideWith(
                () => _FixedMemberSessionNotifier(
                  const MemberSessionState(activeMember: member),
                ),
              ),
              activeMemberRoleProvider.overrideWith(
                (_) => const Role(
                  id: 'role_editor',
                  name: 'محرر أطراف',
                  permissions: <String>[
                    AppPermission.partiesView,
                    AppPermission.partiesEdit,
                  ],
                  maxDiscountBp: 0,
                  isSystem: false,
                  createdAtMs: 1700000000000,
                  updatedAtMs: 1700000000000,
                ),
              ),
            ],
          );
          addTearDown(cEditor.dispose);
          await cEditor.read(activeMemberRoleProvider.future);
          expect(cEditor.read(canViewPartiesProvider), isTrue);
          expect(cEditor.read(canEditPartiesProvider), isTrue);
        },
      );
    },
  );
}

class _FixedMemberSessionNotifier extends MemberSessionNotifier {
  new(this._fixedState);
  final MemberSessionState _fixedState;

  @override
  MemberSessionState build() => _fixedState;
}
