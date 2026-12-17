import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/database/app_database.dart';
import 'package:tashil_erp/features/parties/data/parties_repository.dart';

import 'generated_migrations/schema.dart';

void main() {
  group('Drift v1 SchemaVerifier & migration harness (TAS2-107)', () {
    late SchemaVerifier verifier;

    setUpAll(() {
      verifier = SchemaVerifier(GeneratedHelper());
    });

    test(
      'drift_schema_v18.json matches live AppDatabase at version 18',
      () async {
        final connection = await verifier.startAt(18);
        final db = AppDatabase(connection);
        addTearDown(db.close);

        await verifier.migrateAndValidate(db, 18);
      },
    );

    test(
      'migrates cleanly from v1 to v18 preserving existing data (TAS2-41)',
      () async {
        final connection = await verifier.startAt(1);
        final db = AppDatabase(connection);
        addTearDown(db.close);

        await verifier.migrateAndValidate(db, 18);
      },
    );

    test('migrates cleanly from v17 to v18 adding stock_transfers and '
        'transfer_receipts tables (TAS2-41)', () async {
      final connection = await verifier.startAt(17);
      final db = AppDatabase(connection);
      addTearDown(db.close);

      await verifier.migrateAndValidate(db, 18);
    });

    test(
      'drift_schema_v17.json matches live AppDatabase at version 17',
      () async {
        final connection = await verifier.startAt(17);
        final db = AppDatabase(connection);
        addTearDown(db.close);

        await verifier.migrateAndValidate(db, 17);
      },
    );

    test(
      'migrates cleanly from v1 to v17 preserving existing data (TAS2-113)',
      () async {
        final connection = await verifier.startAt(1);
        final db = AppDatabase(connection);
        addTearDown(db.close);

        await verifier.migrateAndValidate(db, 17);
      },
    );

    test('migrates cleanly from v16 to v17 backfilling name_norm and FTS5 '
        'for existing customers & suppliers (TAS2-113)', () async {
      final schema = await verifier.schemaAt(16);
      final rawDb = schema.newConnection();
      final db = AppDatabase(rawDb);
      schema.rawDatabase.execute('''
          INSERT INTO customers (
            id, name, phone, buyer_type, credit_limit, is_active,
            revision, created_at, updated_at
          ) VALUES (
            '01J0000000CVST0MER00000001',
            'أحمد مُصْطَفَى للشركة',
            '01009991122',
            'B',
            100000,
            1,
            2,
            1700000000000,
            1700000000000
          )
        ''');
      schema.rawDatabase.execute('''
          INSERT INTO suppliers (
            id, name, phone, is_active, revision, created_at, updated_at
          ) VALUES (
            '01J0000000SVPPL1ER00000001',
            'مؤسسة النيل للأغذية',
            '01114445566',
            1,
            3,
            1700000000000,
            1700000000000
          )
        ''');
      addTearDown(db.close);

      await verifier.migrateAndValidate(db, 17);

      final custRow = await db.select(db.customers).getSingle();
      expect(custRow.nameNorm, 'احمد مصطفي للشركه');
      final suppRow = await db.select(db.suppliers).getSingle();
      expect(suppRow.nameNorm, 'موسسه النيل للاغذيه');

      final repo = PartiesRepository(db);
      final matchedCust = await repo.searchCustomers(query: 'احمد للشركه');
      expect(matchedCust, hasLength(1));
      expect(matchedCust.single.id, '01J0000000CVST0MER00000001');

      final matchedSupp = await repo.searchSuppliers(query: 'موسسه النيل');
      expect(matchedSupp, hasLength(1));
      expect(matchedSupp.single.id, '01J0000000SVPPL1ER00000001');
    });

    test('migrates cleanly from v15 to v16 adding eta_receipt_status table '
        '(TAS2-42)', () async {
      final connection = await verifier.startAt(15);
      final db = AppDatabase(connection);
      addTearDown(db.close);

      await verifier.migrateAndValidate(db, 16);
    });

    test(
      'migrates cleanly from v14 to v15 adding stock_snapshot.last_sale_at_ms '
      '(TAS2-27)',
      () async {
        final schema = await verifier.schemaAt(14);
        final rawDb = schema.newConnection();
        final db = AppDatabase(rawDb);
        schema.rawDatabase.execute('''
          INSERT INTO stock_snapshot (
            branch_id, product_id, quantity_milli, applied_seq, revision, updated_at
          ) VALUES (
            '01J0000000BRANCH0000000001',
            '01J0000000PR0DCT0000000001',
            5000,
            2,
            3,
            1700000000000
          )
        ''');
        addTearDown(db.close);

        await verifier.migrateAndValidate(db, 15);

        final row = await db.select(db.stockSnapshot).getSingle();
        expect(row.quantityMilli, 5000);
        expect(row.lastSaleAtMs, isNull);
      },
    );

    test('migrates cleanly from v13 to v14 adding expense_categories and '
        'expenses tables (TAS2-40)', () async {
      final connection = await verifier.startAt(13);
      final db = AppDatabase(connection);
      addTearDown(db.close);

      await verifier.migrateAndValidate(db, 14);
    });

    test(
      'migrates cleanly from v2 to v3 preserving legacy local_stock_movements '
      'with null createdBy (TAS2-16)',
      () async {
        final schema = await verifier.schemaAt(2);
        final rawDb = schema.newConnection();
        final legacyDb = AppDatabase(rawDb);
        // Seed a legacy v2 row directly before upgrading to v3.
        schema.rawDatabase.execute('''
          INSERT INTO local_stock_movements (
            id, branch_id, product_id, quantity_milli,
            source_type, source_id, line_no, device_seq, device_time
          ) VALUES (
            '01J0000000LEGACYM0VE000001',
            '01J0000000BRANCH0000000001',
            '01J0000000PR0DCT0000000001',
            -1000,
            'SALE',
            '01J0000000LEGACYSALE000001',
            1,
            1,
            1700000000000
          )
        ''');
        addTearDown(legacyDb.close);

        await verifier.migrateAndValidate(legacyDb, 5);

        final rows = await legacyDb.select(legacyDb.localStockMovements).get();
        expect(rows, hasLength(1));
        expect(rows.single.id, '01J0000000LEGACYM0VE000001');
        expect(rows.single.createdBy, isNull);
      },
    );

    test(
      'enables PRAGMA foreign_keys = ON and creates all canonical indexes',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);

        final fkRow = await db.customSelect('PRAGMA foreign_keys').getSingle();
        expect(fkRow.read<int>('foreign_keys'), 1);

        final indexRows = await db
            .customSelect(
              "SELECT name FROM sqlite_master WHERE type = 'index' "
              "AND name NOT LIKE 'sqlite_autoindex_%'",
            )
            .get();
        final indexNames = indexRows.map((r) => r.read<String>('name')).toSet();

        expect(
          indexNames,
          containsAll(<String>{
            'idx_products_category',
            'idx_product_units_product',
            'idx_product_barcodes_product',
            'idx_branch_prices_lookup',
            'idx_customers_phone',
            'idx_customers_name_norm',
            'idx_suppliers_phone',
            'idx_suppliers_name_norm',
            'idx_local_movements_product_seq',
            'idx_outbox_status_seq',
            'idx_sensitive_audit_occurred',
            'idx_opening_balances_branch_time',
            'idx_stock_counts_branch_time',
            'idx_stock_waste_branch_time',
            'idx_stock_count_drafts_branch_updated',
            'idx_stock_alerts_branch_resolved',
            'idx_stock_transfers_from_branch_time',
            'idx_stock_transfers_to_branch_time',
            'idx_transfer_receipts_transfer',
            'idx_transfer_receipts_to_branch_time',
            'idx_purchases_branch_time',
            'idx_purchases_supplier_time',
            'idx_purchase_drafts_branch_updated',
            'idx_purchase_voids_branch_time',
            'idx_purchase_returns_branch_time',
            'idx_purchase_returns_purchase',
            'idx_sales_branch_time',
            'idx_sales_invoice_no',
            'idx_sales_shift_time',
            'idx_sales_customer_time',
            'idx_sale_returns_branch_time',
            'idx_sale_returns_sale',
            'idx_sale_returns_shift_time',
            'idx_offers_active_window',
            'idx_offers_target',
            'idx_expense_categories_active',
            'idx_expenses_branch_time',
            'idx_expenses_shift_time',
            'idx_expenses_category_time',
            'idx_expenses_branch_day',
            'idx_eta_receipt_status_branch_updated',
          }),
        );
      },
    );

    test(
      'round-trips rows across all core-schema §6.1 tables cleanly',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);

        const now = 1700000000000;
        const cid = '01J000000000000000000000C1';
        const bid = '01J000000000000000000000B1';
        const rid = 'owner';
        const mid = '01J000000000000000000000M1';
        const catId = '01J000000000000000000000K1';
        const unitId = '01J000000000000000000000U1';
        const prodId = '01J000000000000000000000P1';
        const pUnitId = '01J0000000000000000000PU01';
        const custId = '01J0000000000000000000CU01';
        const suppId = '01J0000000000000000000SU01';

        await db
            .into(db.company)
            .insert(
              CompanyCompanion.insert(
                id: cid,
                code: 'TSH-01',
                legalName: 'شركة تسهيل للتجارة',
                tradeName: 'تسهيل ماركت',
                createdAt: now,
                updatedAt: now,
              ),
            );
        await db
            .into(db.branches)
            .insert(
              BranchesCompanion.insert(
                id: bid,
                name: 'الفرع الرئيسي',
                code: 'MAIN',
                revision: 1,
                createdAt: now,
                updatedAt: now,
              ),
            );
        await db
            .into(db.roles)
            .insert(
              RolesCompanion.insert(
                id: rid,
                name: 'مالك',
                isSystem: const Value(true),
                maxDiscountBp: const Value(10000),
                revision: 1,
                createdAt: now,
                updatedAt: now,
              ),
            );
        await db
            .into(db.members)
            .insert(
              MembersCompanion.insert(
                id: mid,
                displayName: 'أحمد علي',
                roleId: rid,
                revision: 1,
                createdAt: now,
                updatedAt: now,
              ),
            );
        await db
            .into(db.pinLockouts)
            .insert(PinLockoutsCompanion.insert(memberId: mid));
        await db
            .into(db.categories)
            .insert(
              CategoriesCompanion.insert(
                id: catId,
                name: 'ألبان',
                revision: 1,
                createdAt: now,
                updatedAt: now,
              ),
            );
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
                id: prodId,
                name: 'لبن 1 لتر',
                categoryId: const Value(catId),
                baseUnitId: unitId,
                sellingPrice: 4500,
                revision: 1,
                createdAt: now,
                updatedAt: now,
              ),
            );
        await db
            .into(db.productUnits)
            .insert(
              ProductUnitsCompanion.insert(
                id: pUnitId,
                productId: prodId,
                name: 'كرتونة 12',
                factorMilli: 12000,
                sellingPrice: const Value(52000),
              ),
            );
        await db
            .into(db.productBarcodes)
            .insert(
              ProductBarcodesCompanion.insert(
                barcode: '6221234567890',
                productId: prodId,
                productUnitId: const Value(pUnitId),
                createdAt: now,
                updatedAt: now,
              ),
            );
        await db
            .into(db.productBranchPrices)
            .insert(
              ProductBranchPricesCompanion.insert(
                id: '${bid}_${prodId}_base',
                branchId: bid,
                productId: prodId,
                sellingPrice: 4600,
                revision: 1,
                createdAt: now,
                updatedAt: now,
              ),
            );
        await db
            .into(db.customers)
            .insert(
              CustomersCompanion.insert(
                id: custId,
                name: 'محمود سعيد',
                phone: '01001234567',
                creditLimit: const Value(500000),
                revision: 1,
                createdAt: now,
                updatedAt: now,
              ),
            );
        await db
            .into(db.suppliers)
            .insert(
              SuppliersCompanion.insert(
                id: suppId,
                name: 'شركة النيل للتوريدات',
                phone: '01112345678',
                revision: 1,
                createdAt: now,
                updatedAt: now,
              ),
            );
        await db
            .into(db.partyBalances)
            .insert(
              PartyBalancesCompanion.insert(
                id: 'customer_$custId',
                partyType: 'customer',
                partyId: custId,
                balance: const Value(12500),
                updatedAt: now,
              ),
            );
        await db
            .into(db.stockSnapshot)
            .insert(
              StockSnapshotCompanion.insert(
                branchId: bid,
                productId: prodId,
                quantityMilli: const Value(24000),
                appliedSeq: const Value(5),
                revision: const Value(3),
                updatedAt: now,
              ),
            );
        await db
            .into(db.localStockMovements)
            .insert(
              LocalStockMovementsCompanion.insert(
                id: '01J0000000000000000000MV01',
                branchId: bid,
                productId: prodId,
                quantityMilli: -2000,
                sourceType: 'SALE',
                sourceId: '01J0000000000000000000SL01',
                lineNo: 1,
                deviceSeq: 6,
                deviceTime: now,
              ),
            );
        await db
            .into(db.syncCursors)
            .insert(
              SyncCursorsCompanion.insert(
                collection: 'products',
                updatedAt: const Value(now),
                docId: const Value(prodId),
              ),
            );
        await db
            .into(db.syncState)
            .insert(
              SyncStateCompanion.insert(
                key: 'next_seq',
                value: '7',
                updatedAt: now,
              ),
            );
        await db
            .into(db.localSettings)
            .insert(
              LocalSettingsCompanion.insert(
                key: 'printer_paper_mm',
                value: '58',
                updatedAt: now,
              ),
            );

        expect(
          (await db.select(db.company).getSingle()).defaultVatRateBp,
          1400,
        );
        expect((await db.select(db.branches).getSingle()).kind, 'store');
        expect((await db.select(db.products).getSingle()).sellingPrice, 4500);
        expect(
          (await db.select(db.productUnits).getSingle()).factorMilli,
          12000,
        );
        expect(
          (await db.select(db.productBarcodes).getSingle()).barcode,
          '6221234567890',
        );
        expect(
          (await db.select(db.productBranchPrices).getSingle()).sellingPrice,
          4600,
        );
        expect((await db.select(db.customers).getSingle()).buyerType, 'P');
        expect((await db.select(db.suppliers).getSingle()).name, isNotEmpty);
        expect((await db.select(db.partyBalances).getSingle()).balance, 12500);
        expect((await db.select(db.stockSnapshot).getSingle()).appliedSeq, 5);
        expect(
          (await db.select(db.localStockMovements).getSingle()).quantityMilli,
          -2000,
        );
        expect((await db.select(db.syncCursors).getSingle()).docId, prodId);
        expect((await db.select(db.syncState).getSingle()).value, '7');
        expect((await db.select(db.localSettings).getSingle()).value, '58');
      },
    );
  });
}
