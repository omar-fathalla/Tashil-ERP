import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/auth/authorization_service.dart';
import 'package:tashil_erp/core/auth/device_activation_provider.dart';
import 'package:tashil_erp/core/auth/device_identity.dart';
import 'package:tashil_erp/core/auth/drift_member_store.dart';
import 'package:tashil_erp/core/auth/drift_role_store.dart';
import 'package:tashil_erp/core/auth/member_session_service.dart';
import 'package:tashil_erp/core/auth/permissions.dart';
import 'package:tashil_erp/core/auth/pin_hasher.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/errors.dart';
import 'package:tashil_erp/core/ids/ulid_factory.dart';
import 'package:tashil_erp/core/providers.dart';

void main() {
  group('Drift schema v1 contract (core-schema §6, TAS2-107)', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    test('declares the exact canonical core-schema §6.1 table set', () {
      final actualNames = db.allTables.map((t) => t.actualTableName).toSet();

      expect(
        actualNames,
        equals(<String>{
          'company',
          'branches',
          'roles',
          'members',
          'pin_lockouts',
          'sensitive_audit_logs',
          'categories',
          'units',
          'products',
          'product_units',
          'product_barcodes',
          'product_branch_prices',
          'customers',
          'suppliers',
          'party_balances',
          'stock_snapshot',
          'local_stock_movements',
          'opening_balances',
          'stock_counts',
          'stock_waste',
          'stock_count_drafts',
          'stock_alerts',
          'stock_transfers',
          'transfer_receipts',
          'purchases',
          'purchase_drafts',
          'purchase_voids',
          'purchase_returns',
          'sales',
          'sale_returns',
          'offers',
          'shifts',
          'shift_closes',
          'cash_movements',
          'vouchers',
          'expense_categories',
          'expenses',
          'sync_outbox',
          'sync_cursors',
          'sync_state',
          'local_settings',
          'eta_receipt_status',
          'products_fts',
          'customers_fts',
          'suppliers_fts',
        }),
      );
      expect(db.schemaVersion, 18);
    });

    test('enforces zero REAL columns and zero AUTOINCREMENT across '
        'every table', () async {
      for (final table in db.allTables) {
        for (final col in table.$columns) {
          expect(
            col.type,
            isNot(DriftSqlType.double),
            reason:
                '${table.actualTableName}.${col.name} must not use REAL/double '
                '(core-schema §1.1: integer piastres / *Milli / basis points)',
          );
          expect(
            col.type,
            isNot(DriftSqlType.dateTime),
            reason:
                '${table.actualTableName}.${col.name} must store INTEGER epoch '
                'ms UTC (core-schema §1.2)',
          );
        }
      }

      // Inspect live SQLite DDL in sqlite_master as defense-in-depth.
      final ddlRows = await db
          .customSelect(
            "SELECT name, sql FROM sqlite_master WHERE type = 'table' "
            "AND name NOT LIKE 'sqlite_%' "
            "AND name NOT LIKE 'products_fts_%' "
            "AND name NOT LIKE 'customers_fts_%' "
            "AND name NOT LIKE 'suppliers_fts_%'",
          )
          .get();
      expect(ddlRows, isNotEmpty);

      final forbiddenTypes = RegExp(
        r'\b(REAL|DOUBLE|FLOAT|AUTOINCREMENT)\b',
        caseSensitive: false,
      );
      for (final row in ddlRows) {
        final name = row.read<String>('name');
        final sql = row.read<String>('sql');
        expect(
          forbiddenTypes.hasMatch(sql),
          isFalse,
          reason: 'Table $name DDL contains forbidden keyword:\n$sql',
        );
      }
    });

    test('all ReferenceColumns tables expose canonical reference fields and '
        'TEXT primary key', () {
      const referenceTables = <String>{
        'branches',
        'roles',
        'members',
        'categories',
        'units',
        'products',
        'product_branch_prices',
        'customers',
        'suppliers',
        'expense_categories',
      };

      const requiredCols = <String>{
        'id',
        'revision',
        'created_at',
        'updated_at',
        'deleted_at',
      };

      for (final tableName in referenceTables) {
        final table = db.allTables.firstWhere(
          (t) => t.actualTableName == tableName,
        );
        final colMap = {for (final c in table.$columns) c.name: c};
        for (final req in requiredCols) {
          expect(
            colMap.containsKey(req),
            isTrue,
            reason: '$tableName missing ReferenceColumns field "$req"',
          );
        }
        expect(colMap['id']!.type, DriftSqlType.string);
        expect(colMap['revision']!.type, DriftSqlType.int);
        expect(colMap['created_at']!.type, DriftSqlType.int);
        expect(colMap['updated_at']!.type, DriftSqlType.int);
        expect(colMap['deleted_at']!.type, DriftSqlType.int);
        expect(colMap['deleted_at']!.$nullable, isTrue);
        expect(table.$primaryKey.map((c) => c.name).toSet(), equals({'id'}));
      }
    });

    test('DocumentColumns tables carry immutable document + outbox fields', () {
      const expected = <String, DriftSqlType>{
        'id': DriftSqlType.string,
        'branch_id': DriftSqlType.string,
        'device_id': DriftSqlType.string,
        'device_seq': DriftSqlType.int,
        'device_time': DriftSqlType.int,
        'business_day': DriftSqlType.string,
        'created_by': DriftSqlType.string,
        'payload_hash': DriftSqlType.string,
        'sync_status': DriftSqlType.string,
        'synced_at': DriftSqlType.int,
      };
      for (final table in <TableInfo<Table, Object?>>[
        db.sensitiveAuditLogs,
        db.openingBalances,
        db.stockCounts,
        db.stockWaste,
        db.stockTransfers,
        db.transferReceipts,
        db.sales,
        db.saleReturns,
        db.vouchers,
        db.expenses,
      ]) {
        final colMap = {for (final c in table.$columns) c.name: c};
        for (final entry in expected.entries) {
          expect(
            colMap[entry.key]?.type,
            entry.value,
            reason: '${table.actualTableName}.${entry.key}',
          );
        }
        expect(colMap['synced_at']!.$nullable, isTrue);
        expect(table.$primaryKey.map((c) => c.name).toSet(), equals({'id'}));
      }
    });

    test('sync_outbox matches core-schema §6.3 exactly (no operation column, '
        'PK seq, unique collection+doc_id)', () async {
      final outbox = db.syncOutbox;
      final colNames = outbox.$columns.map((c) => c.name).toSet();
      expect(
        colNames,
        equals(<String>{
          'seq',
          'doc_type',
          'collection',
          'doc_id',
          'payload_json',
          'payload_hash',
          'prev_hash',
          'status',
          'attempts',
          'next_attempt_at',
          'last_error',
          'created_at',
          'acked_at',
        }),
      );
      expect(colNames.contains('operation'), isFalse);
      expect(outbox.$primaryKey.map((c) => c.name).toSet(), equals({'seq'}));

      // Verify UNIQUE(collection, doc_id) rejects duplicate documents.
      await db
          .into(db.syncOutbox)
          .insert(
            SyncOutboxCompanion.insert(
              seq: const Value(1),
              docType: 'sale',
              collection: 'sales',
              docId: '01J00000000000000000000001',
              payloadJson: '{}',
              payloadHash: 'a' * 64,
              prevHash: '',
              createdAt: 1700000000000,
            ),
          );
      await expectLater(
        () => db
            .into(db.syncOutbox)
            .insert(
              SyncOutboxCompanion.insert(
                seq: const Value(2),
                docType: 'sale',
                collection: 'sales',
                docId: '01J00000000000000000000001',
                payloadJson: '{}',
                payloadHash: 'a' * 64,
                prevHash: 'a' * 64,
                createdAt: 1700000001000,
              ),
            ),
        throwsA(isA<SqliteException>()),
      );
    });

    test(
      'products carries no stock column and uses integer money/qty/rates',
      () {
        final colMap = {for (final c in db.products.$columns) c.name: c};
        expect(colMap.containsKey('current_stock'), isFalse);
        expect(colMap.containsKey('min_stock'), isFalse);
        expect(colMap['selling_price']!.type, DriftSqlType.int);
        expect(colMap['cost_price']!.type, DriftSqlType.int);
        expect(colMap['vat_rate_bp']!.type, DriftSqlType.int);
        expect(colMap['vat_rate_bp']!.$nullable, isTrue);
        expect(colMap['min_stock_milli']!.type, DriftSqlType.int);
      },
    );

    test(
      'products_fts FTS5 virtual table indexes and matches queries',
      () async {
        await db.customInsert(
          'INSERT INTO products_fts (product_id, name, name_en, sku) '
          'VALUES (?, ?, ?, ?)',
          variables: const [
            Variable<String>('01J00000000000000000000100'),
            Variable<String>('مكرونه ريجينا 400 جم'),
            Variable<String>('regina pasta 400g'),
            Variable<String>('REG-400'),
          ],
        );

        final matches = await db
            .customSelect(
              'SELECT product_id FROM products_fts WHERE products_fts MATCH ?',
              variables: const [Variable<String>('مكرونه*')],
            )
            .get();
        expect(matches, hasLength(1));
        expect(
          matches.single.read<String>('product_id'),
          '01J00000000000000000000100',
        );
      },
    );

    test('databaseNameForCompany & databaseFileNameForCompany follow '
        'tashil_{companyId}.sqlite', () {
      expect(
        databaseNameForCompany('01J0000000C0MPANYA00000001'),
        'tashil_01J0000000C0MPANYA00000001',
      );
      expect(
        databaseFileNameForCompany('01J0000000C0MPANYA00000001'),
        'tashil_01J0000000C0MPANYA00000001.sqlite',
      );
      expect(databaseNameForCompany(null), 'tashil_offline');
      expect(databaseFileNameForCompany('   '), 'tashil_offline.sqlite');
      expect(databaseFileNameForCompany('../bad/id!'), 'tashil_offline.sqlite');
    });

    test('enforces TEXT ULID/string type on every id and *_id column across '
        'all tables and verifies repositories mint valid ULIDs', () async {
      // Documented non-ULID natural-key / key-value tables:
      // - product_barcodes: PK is natural key `barcode` (TEXT)
      // - party_balances: PK is composite `customer_<id>` / `supplier_<id>`
      // - product_branch_prices: PK is `{branchId}_{productId}_{unitId|base}`
      // - roles: system role ids (`owner`, `manager`, ...) + custom ULIDs
      // - sync_cursors, sync_state, local_settings, pin_lockouts, sync_outbox,
      //   stock_snapshot: natural/composite keys (no autoincrement integer id)
      const allowedNonStandardPkTables = <String>{
        'product_barcodes',
        'sync_outbox',
        'sync_cursors',
        'sync_state',
        'local_settings',
        'pin_lockouts',
        'stock_snapshot',
        'eta_receipt_status',
        'products_fts',
        'customers_fts',
        'suppliers_fts',
      };

      for (final table in db.allTables) {
        final name = table.actualTableName;
        for (final col in table.$columns) {
          if (col.name == 'id' || col.name.endsWith('_id')) {
            expect(
              col.type,
              DriftSqlType.string,
              reason:
                  '$name.${col.name} must be TEXT (ULID or documented '
                  'natural key), never INTEGER',
            );
          }
        }
        if (!allowedNonStandardPkTables.contains(name)) {
          final pkCols = table.$primaryKey.map((c) => c.name).toSet();
          expect(
            pkCols,
            equals({'id'}),
            reason: '$name must use TEXT `id` primary key',
          );
        }
      }

      // Round-trip check: repositories persist valid 26-char Crockford ULIDs.
      final now = DateTime.utc(2026, 12, 15, 10);
      final memberRepo = DriftMemberRepository(db);
      final lockoutStore = DriftPinLockoutStore(db);
      final roleRepo = DriftRoleRepository(db, now: () => now);
      final auditRepo = DriftSensitiveAuditRepository(
        db,
        branchId: () => '01J0000000BRANCH0000000001',
        deviceId: () => '01J0000000DEV1CE0000000001',
        now: () => now,
      );
      final sessionService = MemberSessionService(
        repository: memberRepo,
        lockoutStore: lockoutStore,
        now: () => now,
        hashIterations: kMinPinIterations,
      );
      final owner = await sessionService.createInitialManager(
        displayName: 'مدير المتجر',
        pin: '1234',
      );
      expect(isValidUlid(owner.id), isTrue);

      final authService = AuthorizationService(
        roleRepository: roleRepo,
        auditRepository: auditRepo,
        sessionService: sessionService,
        enabledModules: () => AppModule.all,
        now: () => now,
      );
      final customRole = await authService.saveLocalRole(
        actor: owner,
        name: 'مشرف وردية',
        permissions: const [AppPermission.posSell],
        maxDiscountBp: 500,
        deviceActivated: false,
      );
      expect(isValidUlid(customRole.id), isTrue);

      final auditRows = await db.select(db.sensitiveAuditLogs).get();
      expect(auditRows, hasLength(1));
      expect(isValidUlid(auditRows.single.id), isTrue);
      final outboxRows = await db.select(db.syncOutbox).get();
      expect(outboxRows, hasLength(1));
      expect(isValidUlid(outboxRows.single.docId), isTrue);
    });

    test('lowStockProvider filters by active branch without duplicates and '
        'pendingSyncCountProvider watches sync_outbox', () async {
      const now = 1700000000000;
      const unitId = '01J000000000000000000000U1';
      const lowProdId = '01J000000000000000000000P1';
      const okProdId = '01J000000000000000000000P2';
      const branchA = '01J0000000BRANCH0000000001';
      const branchB = '01J0000000BRANCH0000000002';

      await db
          .into(db.units)
          .insert(
            UnitsCompanion.insert(
              id: unitId,
              name: 'قطعة',
              revision: 1,
              createdAt: now,
              updatedAt: now,
            ),
          );
      await db
          .into(db.products)
          .insert(
            ProductsCompanion.insert(
              id: lowProdId,
              name: 'لبن جهينة 1 لتر',
              baseUnitId: unitId,
              sellingPrice: 4500,
              minStockMilli: const Value(5000),
              revision: 1,
              createdAt: now,
              updatedAt: now,
            ),
          );
      await db
          .into(db.products)
          .insert(
            ProductsCompanion.insert(
              id: okProdId,
              name: 'سكر 1 كجم',
              baseUnitId: unitId,
              sellingPrice: 3500,
              minStockMilli: const Value(5000),
              revision: 1,
              createdAt: now,
              updatedAt: now,
            ),
          );
      // Branch A has low stock on lowProdId and healthy stock on okProdId.
      await db
          .into(db.stockSnapshot)
          .insert(
            StockSnapshotCompanion.insert(
              branchId: branchA,
              productId: lowProdId,
              quantityMilli: const Value(2000),
              updatedAt: now,
            ),
          );
      await db
          .into(db.stockSnapshot)
          .insert(
            StockSnapshotCompanion.insert(
              branchId: branchA,
              productId: okProdId,
              quantityMilli: const Value(12000),
              updatedAt: now,
            ),
          );
      // Branch B has different stock for BOTH products: must not duplicate
      // products or leak branch B stock into branch A's low-stock list.
      await db
          .into(db.stockSnapshot)
          .insert(
            StockSnapshotCompanion.insert(
              branchId: branchB,
              productId: lowProdId,
              quantityMilli: const Value(9000),
              updatedAt: now,
            ),
          );
      await db
          .into(db.stockSnapshot)
          .insert(
            StockSnapshotCompanion.insert(
              branchId: branchB,
              productId: okProdId,
              quantityMilli: const Value(1000),
              updatedAt: now,
            ),
          );
      await db
          .into(db.syncOutbox)
          .insert(
            SyncOutboxCompanion.insert(
              seq: const Value(1),
              docType: 'audit_log',
              collection: 'auditLogs',
              docId: '01J000000000000000000000A1',
              payloadJson: '{}',
              payloadHash: 'b' * 64,
              prevHash: '',
              createdAt: now,
            ),
          );
      await db
          .into(db.syncOutbox)
          .insert(
            SyncOutboxCompanion.insert(
              seq: const Value(2),
              docType: 'audit_log',
              collection: 'auditLogs',
              docId: '01J000000000000000000000A2',
              payloadJson: '{}',
              payloadHash: 'c' * 64,
              prevHash: 'b' * 64,
              status: const Value('synced'),
              createdAt: now,
            ),
          );

      final identityBranchA = DeviceIdentity(
        companyId: '01J0000000C0MPANYA00000001',
        deviceId: '01J0000000DEV1CE0000000001',
        branchId: branchA,
        invoicePrefix: 'D1',
        label: 'كاشير 1',
        activatedAtMs: now,
      );

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          initialDeviceIdentityProvider.overrideWithValue(identityBranchA),
        ],
      );
      addTearDown(container.dispose);

      final lowSub = container.listen(lowStockProvider, (_, _) {});
      final pendingSub = container.listen(pendingSyncCountProvider, (_, _) {});
      addTearDown(lowSub.close);
      addTearDown(pendingSub.close);

      final lowItems = await container.read(lowStockProvider.future);
      expect(lowItems, hasLength(1));
      expect(lowItems.single.productId, lowProdId);
      expect(lowItems.single.availableMilli, 2000);
      expect(lowItems.single.minStockMilli, 5000);
      expect(lowItems.single.unitName, 'قطعة');

      final pendingCount = await container.read(
        pendingSyncCountProvider.future,
      );
      expect(pendingCount, 1);
    });

    test('core domain exceptions format human-readable units cleanly', () {
      const stockErr = InsufficientStockException('لبن 1 لتر', 2000, 5500);
      expect(stockErr.toString(), contains('لبن 1 لتر'));
      expect(stockErr.toString(), contains('المتاح 2،'));
      expect(stockErr.toString(), contains('المطلوب 5.5'));

      const negErr = InsufficientStockException('زيت', -250, 1000);
      expect(negErr.toString(), contains('المتاح -0.25،'));

      const opErr = InvalidOperationException('عملية غير صالحة');
      expect(opErr.toString(), 'عملية غير صالحة');
    });
  });
}
