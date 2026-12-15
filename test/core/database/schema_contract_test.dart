import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/core/errors.dart';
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
          'sync_outbox',
          'sync_cursors',
          'sync_state',
          'local_settings',
          'products_fts',
        }),
      );
      expect(db.schemaVersion, 1);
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
            "AND name NOT LIKE 'products_fts_%'",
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
      final table = db.sensitiveAuditLogs;
      final colMap = {for (final c in table.$columns) c.name: c};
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
      for (final entry in expected.entries) {
        expect(colMap[entry.key]?.type, entry.value);
      }
      expect(colMap['synced_at']!.$nullable, isTrue);
      expect(table.$primaryKey.map((c) => c.name).toSet(), equals({'id'}));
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

    test('lowStockProvider and pendingSyncCountProvider query v1 schema '
        'correctly', () async {
      const now = 1700000000000;
      const unitId = '01J000000000000000000000U1';
      const lowProdId = '01J000000000000000000000P1';
      const okProdId = '01J000000000000000000000P2';
      const branchId = '01J000000000000000000000B1';

      await db
          .into(db.units)
          .insert(
            UnitsCompanion.insert(
              id: unitId,
              name: 'قطعة',
              revision: const Value(1),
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
              revision: const Value(1),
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
              revision: const Value(1),
              createdAt: now,
              updatedAt: now,
            ),
          );
      await db
          .into(db.stockSnapshot)
          .insert(
            StockSnapshotCompanion.insert(
              branchId: branchId,
              productId: lowProdId,
              quantityMilli: const Value(2000),
              updatedAt: now,
            ),
          );
      await db
          .into(db.stockSnapshot)
          .insert(
            StockSnapshotCompanion.insert(
              branchId: branchId,
              productId: okProdId,
              quantityMilli: const Value(12000),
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

      final container = ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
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

    test('core domain exceptions format Arabic messages cleanly', () {
      const stockErr = InsufficientStockException('لبن 1 لتر', 2000, 5000);
      expect(stockErr.toString(), contains('لبن 1 لتر'));
      expect(stockErr.toString(), contains('2000'));
      expect(stockErr.toString(), contains('5000'));

      const opErr = InvalidOperationException('عملية غير صالحة');
      expect(opErr.toString(), 'عملية غير صالحة');
    });
  });
}
