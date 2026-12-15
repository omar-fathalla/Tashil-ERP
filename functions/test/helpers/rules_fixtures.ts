import type { RulesTestEnvironment } from "@firebase/rules-unit-testing";
import { doc, setDoc } from "firebase/firestore";

export const CO_A = "01JMATR1XC0MPANYA000000001";
export const CO_B = "01JMATR1XC0MPANYB000000002";

export const BRANCH_X = "01JMATR1XBRANCHX0000000001";
export const BRANCH_Y = "01JMATR1XBRANCHY0000000002";
export const BRANCH_Z = "01JMATR1XBRANCHZ0000000003";

// 22 deterministic branch ULIDs for the >20-branch member-doc fallback suite.
export const FALLBACK_BRANCHES: readonly string[] = Array.from(
  { length: 22 },
  (_, i) => `01JMATR1XFALLBACKBR00000${String(i + 1).padStart(2, "0")}`
);
export const ASSIGNED_21_BRANCHES: readonly string[] = FALLBACK_BRANCHES.slice(
  0,
  21
);
export const FALLBACK_BRANCH_1 = "01JMATR1XFALLBACKBR0000001";
export const FALLBACK_BRANCH_21 = "01JMATR1XFALLBACKBR0000021";
export const UNASSIGNED_BRANCH_22 = "01JMATR1XFALLBACKBR0000022";

export const DEV_X = "01JMATR1XDEV1CEX0000000001";
export const DEV_Y = "01JMATR1XDEV1CEY0000000002";
export const DEV_REVOKED = "01JMATR1XDEV1CEREV0KED0003";
export const DEV_INACTIVE = "01JMATR1XDEV1CE1NACT1VE004";

export const MEM_OWNER = "01JMATR1XMEMBER0WNER000001";
export const MEM_MANAGER_X = "01JMATR1XMEMBERMGRX0000002";
export const MEM_CASHIER_X = "01JMATR1XMEMBERCASHX000003";
export const MEM_CASHIER_Y = "01JMATR1XMEMBERCASHY000004";
export const MEM_STOREKEEPER_X = "01JMATR1XMEMBERST0RE000005";
export const MEM_FALLBACK_21 = "01JMATR1XMEMBERFB21BR00006";
export const MEM_FALLBACK_ALL = "01JMATR1XMEMBERFBALL000007";
export const MEM_OTHER_CO = "01JMATR1XMEMBERC0B00000008";

export const ALL_MODS: readonly string[] = [
  "core",
  "sync_admin",
  "products",
  "inventory",
  "parties",
  "receiving",
  "pos",
  "cash_shifts",
  "credit",
  "expenses",
  "eta",
  "reports",
];

/**
 * Seeds a complete two-tenant Firestore fixture covering every match block
 * under `/companies/{cid}` in `firestore.rules`, including Branch X, Branch Y,
 * Branch Z, and >20-branch fallback members.
 */
export async function seedTenancyMatrixFixture(
  testEnv: RulesTestEnvironment
): Promise<void> {
  await testEnv.clearFirestore();
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    const put = (docPath: string, data: Record<string, unknown>) =>
      setDoc(doc(db, docPath), data);

    // Platform & user top-level docs (for TAS2-94 / TAS2-111 rules coverage)
    await put("platform/modules", { count: 12 });
    await put("platformAdmins/u-sa", { role: "super_admin" });
    await put("platformAdmins/u-owner-a", { role: "support" });
    await put(`platformAdmins/device_${DEV_X}`, { role: "support" });
    await put("companyCodes/ACME", { companyId: CO_A });
    await put("users/u-owner-a", { displayName: "Owner A" });
    await put(`users/u-owner-a/companies/${CO_A}`, { roleId: "owner" });
    await put("users/u-cashier-x", { displayName: "Cashier X" });
    await put(`users/u-cashier-x/companies/${CO_A}`, { roleId: "cashier" });
    await put(`users/device_${DEV_X}`, { displayName: "Fake Device Profile" });
    await put(`users/device_${DEV_X}/companies/${CO_A}`, { roleId: "device" });

    // Company A & B root docs
    await put(`companies/${CO_A}`, {
      id: CO_A,
      status: "active",
      permissionsVersion: 1,
    });
    await put(`companies/${CO_B}`, {
      id: CO_B,
      status: "active",
      permissionsVersion: 1,
    });
    await put(`companies/${CO_B}/products/pb1`, { name: "Company B Tea" });
    await put(`companies/${CO_B}/sales/sb1`, { branchId: BRANCH_X, total: 500 });
    await put(`companies/${CO_B}/branches/${BRANCH_X}`, {
      id: BRANCH_X,
      kind: "store",
    });

    // Core & Sync Admin
    await put(`companies/${CO_A}/subscription/current`, { plan: "pro" });
    await put(`companies/${CO_A}/modules/pos`, { id: "pos", enabled: true });
    await put(`companies/${CO_A}/branches/${BRANCH_X}`, {
      id: BRANCH_X,
      kind: "store",
    });
    await put(`companies/${CO_A}/branches/${BRANCH_Y}`, {
      id: BRANCH_Y,
      kind: "store",
    });
    await put(`companies/${CO_A}/branches/${BRANCH_Z}`, {
      id: BRANCH_Z,
      kind: "store",
    });
    for (const bid of FALLBACK_BRANCHES) {
      await put(`companies/${CO_A}/branches/${bid}`, { id: bid, kind: "store" });
    }

    // Roles
    await put(`companies/${CO_A}/roles/owner`, {
      id: "owner",
      permissions: ["*"],
      deletedAt: null,
    });
    await put(`companies/${CO_A}/roles/manager`, {
      id: "manager",
      permissions: ["admin.members", "admin.devices", "pos.sell"],
      deletedAt: null,
    });
    await put(`companies/${CO_A}/roles/cashier`, {
      id: "cashier",
      permissions: ["pos.sell", "products.view"],
      deletedAt: null,
    });
    await put(`companies/${CO_A}/roles/storekeeper`, {
      id: "storekeeper",
      permissions: ["inventory.count", "products.view", "receiving.create"],
      deletedAt: null,
    });

    // Members
    await put(`companies/${CO_A}/members/${MEM_OWNER}`, {
      id: MEM_OWNER,
      roleId: "owner",
      status: "active",
      deletedAt: null,
      branchIds: [],
      pinHash: "pbkdf2-sha256$100000$s$owner",
    });
    await put(`companies/${CO_A}/members/${MEM_MANAGER_X}`, {
      id: MEM_MANAGER_X,
      roleId: "manager",
      status: "active",
      deletedAt: null,
      branchIds: [BRANCH_X],
      pinHash: "pbkdf2-sha256$100000$s$mgrx",
    });
    await put(`companies/${CO_A}/members/${MEM_CASHIER_X}`, {
      id: MEM_CASHIER_X,
      roleId: "cashier",
      status: "active",
      deletedAt: null,
      branchIds: [BRANCH_X],
      pinHash: "pbkdf2-sha256$100000$s$cashx",
    });
    await put(`companies/${CO_A}/members/${MEM_CASHIER_Y}`, {
      id: MEM_CASHIER_Y,
      roleId: "cashier",
      status: "active",
      deletedAt: null,
      branchIds: [BRANCH_Y],
      pinHash: "pbkdf2-sha256$100000$s$cashy",
    });
    await put(`companies/${CO_A}/members/${MEM_STOREKEEPER_X}`, {
      id: MEM_STOREKEEPER_X,
      roleId: "storekeeper",
      status: "active",
      deletedAt: null,
      branchIds: [BRANCH_X],
      pinHash: "pbkdf2-sha256$100000$s$storex",
    });
    await put(`companies/${CO_A}/members/${MEM_FALLBACK_21}`, {
      id: MEM_FALLBACK_21,
      roleId: "manager",
      status: "active",
      deletedAt: null,
      branchIds: [...ASSIGNED_21_BRANCHES],
    });
    await put(`companies/${CO_A}/members/${MEM_FALLBACK_ALL}`, {
      id: MEM_FALLBACK_ALL,
      roleId: "manager",
      status: "active",
      deletedAt: null,
      branchIds: [],
    });

    // Devices
    await put(`companies/${CO_A}/devices/${DEV_X}`, {
      id: DEV_X,
      branchId: BRANCH_X,
      status: "active",
    });
    await put(`companies/${CO_A}/devices/${DEV_Y}`, {
      id: DEV_Y,
      branchId: BRANCH_Y,
      status: "active",
    });
    await put(`companies/${CO_A}/devices/${DEV_REVOKED}`, {
      id: DEV_REVOKED,
      branchId: BRANCH_X,
      status: "revoked",
    });
    await put(`companies/${CO_A}/devices/${DEV_INACTIVE}`, {
      id: DEV_INACTIVE,
      branchId: BRANCH_X,
      status: "inactive",
    });
    await put(`companies/${CO_A}/deviceActivations/act-hash-1`, {
      id: "act-hash-1",
      companyId: CO_A,
      branchId: BRANCH_X,
      deviceId: DEV_X,
      status: "used",
    });

    // Sync Admin / Operational
    await put(`companies/${CO_A}/counters/devicePrefix`, { nextValue: 5 });
    await put(`companies/${CO_A}/auditLogs/al1`, { action: "member.upsert" });
    await put(`companies/${CO_A}/syncDeadLetters/dl1`, { reason: "poison" });
    await put(`companies/${CO_A}/projectionFailures/pf1`, { reason: "err" });
    await put(`companies/${CO_A}/documentNumbers/dn1`, { invoiceNo: "D1-1" });
    await put(`companies/${CO_A}/stockAlerts/sa-x`, { branchId: BRANCH_X });
    await put(`companies/${CO_A}/stockAlerts/sa-y`, { branchId: BRANCH_Y });

    // Products module
    await put(`companies/${CO_A}/categories/cat1`, { name: "بقالة" });
    await put(`companies/${CO_A}/units/u1`, { name: "قطعة" });
    await put(`companies/${CO_A}/products/p1`, { name: "لبن 1 لتر" });
    await put(`companies/${CO_A}/productBarcodes/6221000482910`, {
      productId: "p1",
    });
    await put(`companies/${CO_A}/productBranchPrices/pbp-x`, {
      branchId: BRANCH_X,
      pricePiastres: 4200,
    });
    await put(`companies/${CO_A}/productBranchPrices/pbp-y`, {
      branchId: BRANCH_Y,
      pricePiastres: 4300,
    });
    await put(`companies/${CO_A}/priceChangeLogs/pcl-global`, {
      id: "pcl-global",
      companyId: CO_A,
      productId: "p1",
      branchId: null,
      productUnitId: null,
      scope: "company_base",
      oldPrice: 4000,
      newPrice: 4200,
      changedBy: MEM_OWNER,
      sourceCollection: "products",
      sourceRevision: 2,
    });
    await put(`companies/${CO_A}/priceChangeLogs/pcl-x`, {
      id: "pcl-x",
      companyId: CO_A,
      productId: "p1",
      branchId: BRANCH_X,
      productUnitId: null,
      scope: "branch_base",
      oldPrice: 4100,
      newPrice: 4200,
      changedBy: MEM_MANAGER_X,
      sourceCollection: "productBranchPrices",
      sourceRevision: 2,
    });
    await put(`companies/${CO_A}/priceChangeLogs/pcl-y`, {
      id: "pcl-y",
      companyId: CO_A,
      productId: "p1",
      branchId: BRANCH_Y,
      productUnitId: null,
      scope: "branch_base",
      oldPrice: 4200,
      newPrice: 4300,
      changedBy: MEM_OWNER,
      sourceCollection: "productBranchPrices",
      sourceRevision: 2,
    });

    // Inventory module
    await put(`companies/${CO_A}/stockMovements/sm-x`, {
      branchId: BRANCH_X,
      productId: "01J000000000000000000000P1",
      sourceType: "SALE",
      sourceId: "01J000000000000000000000S1",
      lineNo: 1,
      quantityMilli: -1000,
      unitCost: 2000,
      createdBy: MEM_CASHIER_X,
      occurredAt: new Date("2026-12-15T10:00:00.000Z"),
    });
    await put(`companies/${CO_A}/stockMovements/sm-y`, {
      branchId: BRANCH_Y,
      productId: "01J000000000000000000000P1",
      sourceType: "SALE",
      sourceId: "01J000000000000000000000S2",
      lineNo: 1,
      quantityMilli: -1000,
      unitCost: 2000,
      createdBy: MEM_CASHIER_Y,
      occurredAt: new Date("2026-12-15T10:00:00.000Z"),
    });
    await put(`companies/${CO_A}/stockLevels/sl-x`, {
      branchId: BRANCH_X,
      quantityMilli: 12000,
    });
    await put(`companies/${CO_A}/stockLevels/sl-y`, {
      branchId: BRANCH_Y,
      quantityMilli: 8000,
    });
    await put(`companies/${CO_A}/stockCounts/sc-x`, { branchId: BRANCH_X });
    await put(`companies/${CO_A}/stockCounts/sc-x/items/i1`, {
      countedMilli: 12000,
    });
    await put(`companies/${CO_A}/stockCounts/sc-y`, { branchId: BRANCH_Y });
    await put(`companies/${CO_A}/stockCounts/sc-y/items/i1`, {
      countedMilli: 8000,
    });
    await put(`companies/${CO_A}/stockCounts/sc-orphan/items/i1`, {
      countedMilli: 0,
    });
    await put(`companies/${CO_A}/openingBalances/ob-x`, {
      branchId: BRANCH_X,
    });
    await put(`companies/${CO_A}/openingBalances/ob-y`, {
      branchId: BRANCH_Y,
    });
    await put(`companies/${CO_A}/stockWaste/sw-x`, {
      branchId: BRANCH_X,
    });
    await put(`companies/${CO_A}/stockWaste/sw-y`, {
      branchId: BRANCH_Y,
    });
    await put(`companies/${CO_A}/stockTransfers/st-xy`, {
      fromBranchId: BRANCH_X,
      toBranchId: BRANCH_Y,
    });
    await put(`companies/${CO_A}/stockTransfers/st-yz`, {
      fromBranchId: BRANCH_Y,
      toBranchId: BRANCH_Z,
    });
    await put(`companies/${CO_A}/transferReceipts/tr-xy`, {
      fromBranchId: BRANCH_X,
      toBranchId: BRANCH_Y,
    });
    await put(`companies/${CO_A}/transferReceipts/tr-yz`, {
      fromBranchId: BRANCH_Y,
      toBranchId: BRANCH_Z,
    });

    // Parties module
    await put(`companies/${CO_A}/customers/c1`, { name: "عميل نقدي" });
    await put(`companies/${CO_A}/suppliers/sup1`, { name: "مورد الجملة" });

    // Receiving module
    await put(`companies/${CO_A}/purchases/po-x`, { branchId: BRANCH_X });
    await put(`companies/${CO_A}/purchases/po-x/items/1`, {
      quantityMilli: 5000,
    });
    await put(`companies/${CO_A}/purchases/po-y`, { branchId: BRANCH_Y });
    await put(`companies/${CO_A}/purchases/po-y/items/1`, {
      quantityMilli: 5000,
    });
    await put(`companies/${CO_A}/purchaseVoids/pv-x`, { branchId: BRANCH_X });
    await put(`companies/${CO_A}/purchaseVoids/pv-y`, { branchId: BRANCH_Y });

    // POS module
    await put(`companies/${CO_A}/sales/s-x`, {
      branchId: BRANCH_X,
      totalPiastres: 4200,
    });
    await put(`companies/${CO_A}/sales/s-y`, {
      branchId: BRANCH_Y,
      totalPiastres: 8400,
    });
    await put(`companies/${CO_A}/saleReturns/sr-x`, {
      branchId: BRANCH_X,
      totalPiastres: 4200,
    });
    await put(`companies/${CO_A}/saleReturns/sr-y`, {
      branchId: BRANCH_Y,
      totalPiastres: 4200,
    });

    // Cash Shifts module
    await put(`companies/${CO_A}/shifts/sh-x`, { branchId: BRANCH_X });
    await put(`companies/${CO_A}/shifts/sh-y`, { branchId: BRANCH_Y });
    await put(`companies/${CO_A}/shiftCloses/shc-x`, { branchId: BRANCH_X });
    await put(`companies/${CO_A}/shiftCloses/shc-y`, { branchId: BRANCH_Y });
    await put(`companies/${CO_A}/cashMovements/cm-x`, { branchId: BRANCH_X });
    await put(`companies/${CO_A}/cashMovements/cm-y`, { branchId: BRANCH_Y });

    // Credit module
    await put(`companies/${CO_A}/vouchers/v-global`, { amountPiastres: 1000 });
    await put(`companies/${CO_A}/vouchers/v-x`, {
      branchId: BRANCH_X,
      amountPiastres: 1000,
    });
    await put(`companies/${CO_A}/vouchers/v-y`, {
      branchId: BRANCH_Y,
      amountPiastres: 1000,
    });
    await put(`companies/${CO_A}/accountEntries/ae-global`, {
      deltaPiastres: 1000,
    });
    await put(`companies/${CO_A}/accountEntries/ae-x`, {
      branchId: BRANCH_X,
      deltaPiastres: 1000,
    });
    await put(`companies/${CO_A}/accountEntries/ae-y`, {
      branchId: BRANCH_Y,
      deltaPiastres: 1000,
    });

    // Expenses module
    await put(`companies/${CO_A}/expenseCategories/ec1`, { name: "كهرباء" });
    await put(`companies/${CO_A}/expenses/ex-x`, {
      branchId: BRANCH_X,
      amountPiastres: 50000,
    });
    await put(`companies/${CO_A}/expenses/ex-y`, {
      branchId: BRANCH_Y,
      amountPiastres: 50000,
    });

    // ETA module
    await put(`companies/${CO_A}/eta/settings`, { env: "preprod" });
    await put(`companies/${CO_A}/etaDocuments/eta-x`, { branchId: BRANCH_X });
    await put(`companies/${CO_A}/etaDocuments/eta-y`, { branchId: BRANCH_Y });

    // Reports module
    await put(`companies/${CO_A}/dailySummaries/ds-x`, { branchId: BRANCH_X });
    await put(`companies/${CO_A}/dailySummaries/ds-y`, { branchId: BRANCH_Y });

    // >20-branch fallback sample docs (branch 1, branch 21, and unassigned branch 22)
    for (const [label, bid] of [
      ["fb1", FALLBACK_BRANCH_1],
      ["fb21", FALLBACK_BRANCH_21],
      ["fb22", UNASSIGNED_BRANCH_22],
    ] as const) {
      await put(`companies/${CO_A}/sales/s-${label}`, { branchId: bid });
      await put(`companies/${CO_A}/stockLevels/sl-${label}`, { branchId: bid });
      await put(`companies/${CO_A}/stockCounts/sc-${label}`, { branchId: bid });
      await put(`companies/${CO_A}/stockCounts/sc-${label}/items/i1`, {
        countedMilli: 1000,
      });
      await put(`companies/${CO_A}/purchases/po-${label}`, { branchId: bid });
      await put(`companies/${CO_A}/purchases/po-${label}/items/1`, {
        quantityMilli: 1000,
      });
      await put(`companies/${CO_A}/devices/dev-${label}`, {
        id: `dev-${label}`,
        branchId: bid,
        status: "active",
      });
      await put(`companies/${CO_A}/members/mem-${label}`, {
        id: `mem-${label}`,
        roleId: "cashier",
        status: "active",
        deletedAt: null,
        branchIds: [bid],
      });
    }
  });
}
