import 'dart:async';

import 'package:drift/drift.dart';

import 'package:tashil_erp/core/database/arabic_fts.dart';
import 'package:tashil_erp/core/database/tables/core_tables.dart';
import 'package:tashil_erp/core/database/tables/credit_tables.dart';
import 'package:tashil_erp/core/database/tables/expense_tables.dart';
import 'package:tashil_erp/core/database/tables/inventory_tables.dart';
import 'package:tashil_erp/core/database/tables/parties_tables.dart';
import 'package:tashil_erp/core/database/tables/pos_tables.dart';
import 'package:tashil_erp/core/database/tables/products_tables.dart';
import 'package:tashil_erp/core/database/tables/receiving_tables.dart';
import 'package:tashil_erp/core/database/tables/shift_tables.dart';
import 'package:tashil_erp/core/database/tables/stock_sync_tables.dart';

export 'tables/core_tables.dart';
export 'tables/credit_tables.dart';
export 'tables/expense_tables.dart';
export 'tables/inventory_tables.dart';
export 'tables/mixins.dart';
export 'tables/parties_tables.dart';
export 'tables/pos_tables.dart';
export 'tables/products_tables.dart';
export 'tables/receiving_tables.dart';
export 'tables/shift_tables.dart';
export 'tables/stock_sync_tables.dart';

part 'app_database.g.dart';

/// Canonical device-side SQLite database (`core-schema §6`, `TAS2-107`).
///
/// One SQLite file per company (`tashil_{companyId}.sqlite`). All money values
/// are integer piastres, all quantities are integer thousandths (`*Milli`),
/// all rates are basis points, all timestamps are epoch ms UTC, and all entity
/// identifiers are text ULIDs or natural keys (zero `REAL` columns, zero
/// `AUTOINCREMENT`, zero UUID v4).
@DriftDatabase(
  tables: [
    Company,
    Branches,
    Roles,
    Members,
    PinLockouts,
    SensitiveAuditLogs,
    Categories,
    Units,
    Products,
    ProductUnits,
    ProductBarcodes,
    ProductBranchPrices,
    Customers,
    Suppliers,
    PartyBalances,
    StockSnapshot,
    LocalStockMovements,
    OpeningBalances,
    StockCounts,
    StockWaste,
    StockCountDrafts,
    StockAlerts,
    StockTransfers,
    TransferReceipts,
    Purchases,
    PurchaseDrafts,
    PurchaseVoids,
    PurchaseReturns,
    Sales,
    SaleReturns,
    Offers,
    Shifts,
    ShiftCloses,
    CashMovements,
    Vouchers,
    ExpenseCategories,
    Expenses,
    SyncOutbox,
    SyncCursors,
    SyncState,
    LocalSettings,
    EtaReceiptStatus,
  ],
  include: {'tables/products_fts.drift', 'tables/parties_fts.drift'},
)
class AppDatabase extends _$AppDatabase {
  new(super.e);

  static final Object _inTransactionZoneKey = Object();

  /// Whether the current async [Zone] is inside an active [transaction] on
  /// this [AppDatabase] instance.
  bool get isInTransaction => Zone.current[_inTransactionZoneKey] == this;

  @override
  Future<T> transaction<T>(
    Future<T> Function() action, {
    bool requireNew = false,
  }) {
    return super.transaction(
      () => runZoned(
        action,
        zoneValues: <Object, Object>{_inTransactionZoneKey: this},
      ),
      requireNew: requireNew,
    );
  }

  /// Starts at `1` on the canonical `core-schema §6` layout (`§6.4`).
  /// Version `2` (`TAS2-15`, Step 09): adds `opening_balances`, `stock_counts`,
  /// `stock_waste`, `stock_count_drafts`, and `stock_alerts`.
  /// Version `3` (`TAS2-16`, Step 09): adds nullable `created_by` to
  /// `local_stock_movements` (`docs/decisions.md` #22).
  /// Version `4` (`TAS2-18`, Step 10): adds `purchases` and `purchase_drafts`.
  /// Version `5` (`TAS2-20`, Step 10): adds `purchase_voids`.
  /// Version `6` (`TAS2-43`, Step 10): adds `purchase_returns`.
  /// Version `7` (`TAS2-21`, Step 11): adds `sales` and `sale_returns`.
  /// Version `8` (`TAS2-35`, Step 11): adds `shifts` and `shift_closes`.
  /// Version `9` (`TAS2-44`, Step 11): adds `cash_movements`.
  /// Version `10` (`TAS2-44` hardening): adds nullable
  /// `members.pin_approval_params` (public salt + iterations only, no secret).
  /// Version `11` (`TAS2-38`, Step 11): adds `offers` scheduled promotions
  /// reference table.
  /// Version `12` (`TAS2-39`, Step 13): adds `party_balances.applied_seq`
  /// tracking the highest projected `device_seq` for this device.
  /// Version `13` (`TAS2-46`, Step 13): adds `vouchers` immutable receipt and
  /// payment documents table.
  /// Version `14` (`TAS2-40`, Step 14): adds `expense_categories` reference
  /// table and `expenses` immutable drawer/safe expense documents table.
  /// Version `15` (`TAS2-27`, Step 15): adds nullable `last_sale_at_ms` to
  /// `stock_snapshot` to mirror server `stockLevels.lastSaleAt` for
  /// branch-wide stagnant stock detection across devices.
  /// Version `16` (`TAS2-42`, Step 17): adds `eta_receipt_status` projection
  /// table mirroring `companies/{cid}/etaDocuments` for ETA QR printing and
  /// invoice status badges.
  /// Version `17` (`TAS2-113`): adds `name_norm` + search indices on
  /// `customers` and `suppliers`, plus `customers_fts` and `suppliers_fts`
  /// FTS5 virtual tables for sub-20ms SQL-prefiltered search on Android Go.
  /// Version `18` (`TAS2-41`): adds `stock_transfers` and `transfer_receipts`
  /// immutable document tables for inter-branch stock transfers.
  @override
  int get schemaVersion => 18;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.createTable(openingBalances);
        await m.createIndex(idxOpeningBalancesBranchTime);
        await m.createTable(stockCounts);
        await m.createIndex(idxStockCountsBranchTime);
        await m.createTable(stockWaste);
        await m.createIndex(idxStockWasteBranchTime);
        await m.createTable(stockCountDrafts);
        await m.createIndex(idxStockCountDraftsBranchUpdated);
        await m.createTable(stockAlerts);
        await m.createIndex(idxStockAlertsBranchResolved);
      }
      if (from < 3) {
        await m.addColumn(localStockMovements, localStockMovements.createdBy);
      }
      if (from < 4) {
        await m.createTable(purchases);
        await m.createIndex(idxPurchasesBranchTime);
        await m.createIndex(idxPurchasesSupplierTime);
        await m.createTable(purchaseDrafts);
        await m.createIndex(idxPurchaseDraftsBranchUpdated);
      }
      if (from < 5) {
        await m.createTable(purchaseVoids);
        await m.createIndex(idxPurchaseVoidsBranchTime);
      }
      if (from < 6) {
        await m.createTable(purchaseReturns);
        await m.createIndex(idxPurchaseReturnsBranchTime);
        await m.createIndex(idxPurchaseReturnsPurchase);
      }
      if (from < 7) {
        await m.createTable(sales);
        await m.createIndex(idxSalesBranchTime);
        await m.createIndex(idxSalesInvoiceNo);
        await m.createIndex(idxSalesShiftTime);
        await m.createIndex(idxSalesCustomerTime);
        await m.createTable(saleReturns);
        await m.createIndex(idxSaleReturnsBranchTime);
        await m.createIndex(idxSaleReturnsSale);
        await m.createIndex(idxSaleReturnsShiftTime);
      }
      if (from < 8) {
        await m.createTable(shifts);
        await m.createIndex(idxShiftsBranchTime);
        await m.createIndex(idxShiftsDeviceTime);
        await m.createTable(shiftCloses);
        await m.createIndex(idxShiftClosesBranchTime);
        await m.createIndex(idxShiftClosesShift);
      }
      if (from < 9) {
        await m.createTable(cashMovements);
        await m.createIndex(idxCashMovementsShiftTime);
        await m.createIndex(idxCashMovementsBranchTime);
      }
      if (from < 10 && to >= 10) {
        await m.addColumn(members, members.pinApprovalParams);
      }
      if (from < 11 && to >= 11) {
        await m.createTable(offers);
        await m.createIndex(idxOffersActiveWindow);
        await m.createIndex(idxOffersTarget);
      }
      if (from < 12 && to >= 12) {
        await m.addColumn(partyBalances, partyBalances.appliedSeq);
      }
      if (from < 13 && to >= 13) {
        await m.createTable(vouchers);
        await m.createIndex(idxVouchersBranchTime);
        await m.createIndex(idxVouchersCustomerTime);
        await m.createIndex(idxVouchersSupplierTime);
        await m.createIndex(idxVouchersShiftTime);
      }
      if (from < 14 && to >= 14) {
        await m.createTable(expenseCategories);
        await m.createIndex(idxExpenseCategoriesActive);
        await m.createTable(expenses);
        await m.createIndex(idxExpensesBranchTime);
        await m.createIndex(idxExpensesShiftTime);
        await m.createIndex(idxExpensesCategoryTime);
        await m.createIndex(idxExpensesBranchDay);
      }
      if (from < 15 && to >= 15) {
        await m.addColumn(stockSnapshot, stockSnapshot.lastSaleAtMs);
      }
      if (from < 16 && to >= 16) {
        await m.createTable(etaReceiptStatus);
        await m.createIndex(idxEtaReceiptStatusBranchUpdated);
      }
      if (from < 17 && to >= 17) {
        await m.addColumn(customers, customers.nameNorm);
        await m.createIndex(idxCustomersNameNorm);
        await m.addColumn(suppliers, suppliers.nameNorm);
        await m.createIndex(idxSuppliersPhone);
        await m.createIndex(idxSuppliersNameNorm);
        await m.createTable(customersFts);
        await m.createTable(suppliersFts);
        await PartiesFtsIndex(this).ensureUpToDate();
      }
      if (from < 18 && to >= 18) {
        await m.createTable(stockTransfers);
        await m.createIndex(idxStockTransfersFromBranchTime);
        await m.createIndex(idxStockTransfersToBranchTime);
        await m.createTable(transferReceipts);
        await m.createIndex(idxTransferReceiptsTransfer);
        await m.createIndex(idxTransferReceiptsToBranchTime);
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
      if (!details.wasCreated) {
        await ProductsFtsIndex(this).ensureUpToDate();
        if (details.versionNow >= 17) {
          await PartiesFtsIndex(this).ensureUpToDate();
        }
      }
    },
  );
}
