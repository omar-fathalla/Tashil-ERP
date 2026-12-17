import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/database/arabic_fts.dart';
import 'package:tashil_erp/features/parties/data/parties_repository.dart';
import 'package:tashil_erp/features/parties/domain/party_models.dart';

void main() {
  group('Parties SQL/FTS5 search & 5,000+ row benchmark (TAS2-113)', () {
    late AppDatabase db;
    late PartiesRepository repo;

    const totalCustomers = 5200;
    const totalSuppliers = 5100;
    const nowMs = 1765000000000;

    setUpAll(() async {
      db = AppDatabase(NativeDatabase.memory());
      repo = PartiesRepository(db);

      final firstNames = <String>[
        'محمد',
        'أحمد',
        'إبراهيم',
        'آدم',
        'مصطفى',
        'عمر',
        'يوسف',
        'علي',
        'حسن',
        'خالد',
        'محمود',
        'سعيد',
        'طارق',
        'ياسر',
        'كريم',
        'لؤي',
      ];
      final lastNames = <String>[
        'السيد',
        'حسين',
        'الشافعي',
        'المنشاوي',
        'الشرقاوي',
        'عبدالله',
        'عبدالرحمن',
        'فايز',
        'صالح',
        'سليمان',
        'الشركة',
        'مؤسسة النور',
      ];

      await db.transaction(() async {
        // Seed Cash Customer (pinned first).
        await db
            .into(db.customers)
            .insert(
              CustomersCompanion.insert(
                id: kCashCustomerId,
                name: kCashCustomerName,
                nameNorm: Value(normalizeArabicForFts(kCashCustomerName)),
                phone: '',
                revision: 1,
                createdAt: nowMs,
                updatedAt: nowMs,
              ),
            );
        await db.customInsert(
          'INSERT INTO customers_fts (customer_id, name_norm, phone) '
          'VALUES (?, ?, ?)',
          variables: [
            const Variable<String>(kCashCustomerId),
            Variable<String>(normalizeArabicForFts(kCashCustomerName)),
            const Variable<String>(''),
          ],
        );

        // Seed special needle customers for normalization & edge-case checks.
        final needles = <(String, String, String, bool, int?)>[
          (
            '01J0000000NEEDLECUST000001',
            'أَحْمَد مُصْطَفَى إِبْرَاهِيم للمَكتَبَة',
            '01009998877',
            true,
            null,
          ),
          (
            '01J0000000NEEDLECUST000002',
            'آية لؤي فؤاد الشاطئ',
            '01227776655',
            true,
            null,
          ),
          (
            '01J0000000NEEDLECUST000003',
            'عميل جملة مميز',
            '01554443322',
            true,
            null,
          ),
          (
            '01J0000000NEEDLECUST000004',
            'أحمد غير نشط خاص',
            '01113332211',
            false,
            null,
          ),
          (
            '01J0000000NEEDLECUST000005',
            'أحمد محذوف خاص',
            '01001112233',
            true,
            nowMs,
          ),
        ];

        for (final (id, name, phone, active, deletedAt) in needles) {
          final norm = normalizeArabicForFts(name);
          await db
              .into(db.customers)
              .insert(
                CustomersCompanion.insert(
                  id: id,
                  name: name,
                  nameNorm: Value(norm),
                  phone: phone,
                  isActive: Value(active),
                  revision: 1,
                  createdAt: nowMs,
                  updatedAt: nowMs,
                  deletedAt: Value(deletedAt),
                ),
              );
          if (deletedAt == null) {
            await db.customInsert(
              'INSERT INTO customers_fts (customer_id, name_norm, phone) '
              'VALUES (?, ?, ?)',
              variables: [
                Variable<String>(id),
                Variable<String>(norm),
                Variable<String>(phone),
              ],
            );
          }
          await db
              .into(db.partyBalances)
              .insert(
                PartyBalancesCompanion.insert(
                  id: 'customer_$id',
                  partyType: 'customer',
                  partyId: id,
                  balance: const Value(42500),
                  updatedAt: nowMs,
                ),
              );
        }

        // Bulk-seed remaining customers to exceed 5,000 rows + balances.
        for (var i = 0; i < totalCustomers; i++) {
          final id = '01J0000000C${i.toString().padLeft(15, '0')}';
          final f = firstNames[i % firstNames.length];
          final l = lastNames[(i ~/ firstNames.length) % lastNames.length];
          final name = '$f $l رقم $i';
          final norm = normalizeArabicForFts(name);
          final phone = '010${(10000000 + i).toString().padLeft(8, '0')}';
          await db
              .into(db.customers)
              .insert(
                CustomersCompanion.insert(
                  id: id,
                  name: name,
                  nameNorm: Value(norm),
                  phone: phone,
                  revision: 1,
                  createdAt: nowMs,
                  updatedAt: nowMs,
                ),
              );
          await db.customInsert(
            'INSERT INTO customers_fts (customer_id, name_norm, phone) '
            'VALUES (?, ?, ?)',
            variables: [
              Variable<String>(id),
              Variable<String>(norm),
              Variable<String>(phone),
            ],
          );
          if (i % 4 == 0) {
            await db
                .into(db.partyBalances)
                .insert(
                  PartyBalancesCompanion.insert(
                    id: 'customer_$id',
                    partyType: 'customer',
                    partyId: id,
                    balance: Value((i % 200) * 100),
                    updatedAt: nowMs,
                  ),
                );
          }
        }

        // Seed special needle supplier + 5,100 suppliers.
        const needleSupplierId = '01J0000000NEEDLESVPP000001';
        const needleSupplierName = 'مُؤَسَّسَة الأمل لتوريد الأغذية والمائدة';
        final needleSupplierNorm = normalizeArabicForFts(needleSupplierName);
        await db
            .into(db.suppliers)
            .insert(
              SuppliersCompanion.insert(
                id: needleSupplierId,
                name: needleSupplierName,
                nameNorm: Value(needleSupplierNorm),
                phone: '01159876543',
                revision: 1,
                createdAt: nowMs,
                updatedAt: nowMs,
              ),
            );
        await db.customInsert(
          'INSERT INTO suppliers_fts (supplier_id, name_norm, phone) '
          'VALUES (?, ?, ?)',
          variables: [
            const Variable<String>(needleSupplierId),
            Variable<String>(needleSupplierNorm),
            const Variable<String>('01159876543'),
          ],
        );
        await db
            .into(db.partyBalances)
            .insert(
              PartyBalancesCompanion.insert(
                id: 'supplier_$needleSupplierId',
                partyType: 'supplier',
                partyId: needleSupplierId,
                balance: const Value(-88000),
                updatedAt: nowMs,
              ),
            );

        for (var i = 0; i < totalSuppliers; i++) {
          final id = '01J0000000S${i.toString().padLeft(15, '0')}';
          final f = firstNames[i % firstNames.length];
          final l = lastNames[(i ~/ firstNames.length) % lastNames.length];
          final name = 'مورد $f $l $i';
          final norm = normalizeArabicForFts(name);
          final phone = '011${(20000000 + i).toString().padLeft(8, '0')}';
          await db
              .into(db.suppliers)
              .insert(
                SuppliersCompanion.insert(
                  id: id,
                  name: name,
                  nameNorm: Value(norm),
                  phone: phone,
                  revision: 1,
                  createdAt: nowMs,
                  updatedAt: nowMs,
                ),
              );
          await db.customInsert(
            'INSERT INTO suppliers_fts (supplier_id, name_norm, phone) '
            'VALUES (?, ?, ?)',
            variables: [
              Variable<String>(id),
              Variable<String>(norm),
              Variable<String>(phone),
            ],
          );
        }
      });
    });

    tearDownAll(() async {
      await db.close();
    });

    test('preserves Arabic normalization (أ/إ/آ→ا, ة→ه, ى/ئ→ي, ؤ→و, tashkeel) '
        'and partial normalized phone matching across 5,000+ rows', () async {
      // Hamza + tashkeel + ta-marbuta + alef-maqsura normalization.
      final c1 = await repo.searchCustomers(
        query: 'احمد مصطفي ابراهيم للمكتبه',
      );
      expect(c1, hasLength(1));
      expect(c1.single.id, '01J0000000NEEDLECUST000001');
      expect(c1.single.balancePiastres, 42500);

      // Alef-madda + waw-hamza + ya-hamza normalization.
      final c2 = await repo.searchCustomers(query: 'ايه لوي فواد الشاطي');
      expect(c2, hasLength(1));
      expect(c2.single.id, '01J0000000NEEDLECUST000002');

      // Mid-word Arabic substring match.
      final cMid = await repo.searchCustomers(query: 'الشاطي');
      expect(cMid.any((c) => c.id == '01J0000000NEEDLECUST000002'), isTrue);

      // Partial normalized phone: prefix, suffix, +20, Arabic-Indic digits.
      expect(
        (await repo.searchCustomers(query: '9998877')).single.id,
        '01J0000000NEEDLECUST000001',
      );
      expect(
        (await repo.searchCustomers(query: '+20 100 999 8877')).single.id,
        '01J0000000NEEDLECUST000001',
      );
      expect(
        (await repo.searchCustomers(query: '٠١٢٢-٧٧٧٦٦')).single.id,
        '01J0000000NEEDLECUST000002',
      );

      // Inactive excluded by default, included when includeInactive: true;
      // deleted always excluded.
      expect(await repo.searchCustomers(query: 'غير نشط خاص'), isEmpty);
      expect(
        (await repo.searchCustomers(
          query: 'غير نشط خاص',
          includeInactive: true,
        )).single.id,
        '01J0000000NEEDLECUST000004',
      );
      expect(
        await repo.searchCustomers(query: 'محذوف خاص', includeInactive: true),
        isEmpty,
      );

      // Supplier Arabic normalization + partial phone + balance.
      final s1 = await repo.searchSuppliers(
        query: 'موسسه الامل لتوريد الاغذيه والمايده',
      );
      expect(s1, hasLength(1));
      expect(s1.single.id, '01J0000000NEEDLESVPP000001');
      expect(s1.single.balancePiastres, -88000);

      expect(
        (await repo.searchSuppliers(query: '9876543')).single.id,
        '01J0000000NEEDLESVPP000001',
      );
    });

    test('always pins Cash Customer first when matching and respects '
        'SQL LIMIT', () async {
      // Empty query returns LIMIT rows with Cash Customer pinned at index 0.
      final defaultList = await repo.searchCustomers(limit: 50);
      expect(defaultList, hasLength(50));
      expect(defaultList.first.id, kCashCustomerId);
      expect(defaultList.first.isCashCustomer, isTrue);

      // Query matching Cash Customer + other customer pins Cash Customer first.
      final cashQuery = await repo.searchCustomers(query: 'عميل', limit: 20);
      expect(cashQuery.length, greaterThanOrEqualTo(2));
      expect(cashQuery.first.id, kCashCustomerId);
      expect(
        cashQuery.any((c) => c.id == '01J0000000NEEDLECUST000003'),
        isTrue,
      );

      // Non-matching query does NOT force Cash Customer into results.
      final nonCash = await repo.searchCustomers(query: 'للمكتبه', limit: 20);
      expect(nonCash.any((c) => c.isCashCustomer), isFalse);

      // Suppliers respect LIMIT cleanly.
      final topSuppliers = await repo.searchSuppliers(limit: 30);
      expect(topSuppliers, hasLength(30));
    });

    test('lazily backfills rows inserted directly without name_norm', () async {
      const rawId = '01J0000000RAWINSERTC000001';
      await db
          .into(db.customers)
          .insert(
            CustomersCompanion.insert(
              id: rawId,
              name: 'أشرف المكاوي المباشر',
              phone: '01099118822',
              revision: 1,
              createdAt: nowMs,
              updatedAt: nowMs,
            ),
          );

      final found = await repo.searchCustomers(query: 'اشرف المكاوي');
      expect(found, hasLength(1));
      expect(found.single.id, rawId);
    });

    test(
      'benchmark: customer & supplier search stays under 20ms with 5,000+ rows',
      () async {
        // Warm up SQLite page cache and prepared statements (just like a live
        // POS session after app launch).
        await repo.searchCustomers();
        await repo.searchCustomers(query: 'احمد مصطفي');
        await repo.searchSuppliers();
        await repo.searchSuppliers(query: 'موسسه الامل');

        Future<double> measureMedianMs(
          Future<Object?> Function() action, {
          int runs = 7,
        }) async {
          final samplesUs = <int>[];
          for (var i = 0; i < runs; i++) {
            final sw = Stopwatch()..start();
            await action();
            sw.stop();
            samplesUs.add(sw.elapsedMicroseconds);
          }
          samplesUs.sort();
          return samplesUs[samplesUs.length ~/ 2] / 1000.0;
        }

        final cases = <(String, Future<Object?> Function())>[
          ('customers empty (LIMIT 200)', () => repo.searchCustomers()),
          (
            'customers Arabic normalized prefix',
            () => repo.searchCustomers(query: 'احمد مصطفي'),
          ),
          (
            'customers broad Arabic query (LIMIT 200)',
            () => repo.searchCustomers(query: 'محمد'),
          ),
          (
            'customers partial phone suffix',
            () => repo.searchCustomers(query: '9998877'),
          ),
          (
            'customers Arabic-Indic phone prefix',
            () => repo.searchCustomers(query: '٠١٠٠٩٩٩'),
          ),
          ('suppliers empty (LIMIT 200)', () => repo.searchSuppliers()),
          (
            'suppliers Arabic normalized prefix',
            () => repo.searchSuppliers(query: 'موسسه الامل'),
          ),
          (
            'suppliers broad Arabic query (LIMIT 200)',
            () => repo.searchSuppliers(query: 'مورد محمد'),
          ),
          (
            'suppliers partial phone suffix',
            () => repo.searchSuppliers(query: '9876543'),
          ),
        ];

        for (final (label, fn) in cases) {
          final medianMs = await measureMedianMs(fn);
          expect(
            medianMs,
            lessThan(20.0),
            reason:
                '$label median took ${medianMs.toStringAsFixed(2)}ms '
                '(budget < 20.0ms for 5,000+ rows)',
          );
        }
      },
    );
  });
}
