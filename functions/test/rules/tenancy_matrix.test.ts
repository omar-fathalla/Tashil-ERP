import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
  type RulesTestEnvironment,
} from "@firebase/rules-unit-testing";
import {
  Timestamp,
  collection,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  limit,
  orderBy,
  query,
  setDoc,
  setLogLevel,
  updateDoc,
  where,
} from "firebase/firestore";
import * as fs from "node:fs";
import * as path from "node:path";
import { afterAll, beforeAll, describe, it } from "vitest";
import {
  ALL_MODS,
  BRANCH_X,
  BRANCH_Y,
  CO_A,
  CO_B,
  DEV_INACTIVE,
  DEV_REVOKED,
  DEV_X,
  DEV_Y,
  FALLBACK_BRANCH_1,
  FALLBACK_BRANCH_21,
  MEM_CASHIER_X,
  MEM_CASHIER_Y,
  MEM_FALLBACK_21,
  MEM_FALLBACK_ALL,
  MEM_MANAGER_X,
  MEM_OTHER_CO,
  MEM_OWNER,
  MEM_STOREKEEPER_X,
  UNASSIGNED_BRANCH_22,
  seedTenancyMatrixFixture,
} from "../helpers/rules_fixtures";

const PROJECT_ID = process.env.GCLOUD_PROJECT ?? "tashil-erp-dev";
const FIRESTORE_HOST_PORT =
  process.env.FIRESTORE_EMULATOR_HOST ?? "127.0.0.1:8080";
const [HOST = "127.0.0.1", PORT_STR = "8080"] = FIRESTORE_HOST_PORT.split(":");
const PORT = Number(PORT_STR);

type ActorKey =
  | "owner"
  | "managerX"
  | "cashierX"
  | "storekeeperX"
  | "deviceX"
  | "deviceY"
  | "deviceRevoked"
  | "deviceInactive"
  | "anonymous"
  | "otherCompany";

const ALL_ACTORS: readonly ActorKey[] = [
  "owner",
  "managerX",
  "cashierX",
  "storekeeperX",
  "deviceX",
  "deviceY",
  "deviceRevoked",
  "deviceInactive",
  "anonymous",
  "otherCompany",
];

type MatrixRow = {
  label: string;
  docPath: string;
  /** Actors permitted to READ this document. All other actors must be DENIED. */
  allowRead: readonly ActorKey[];
};

const ALL_ACTIVE_TENANT: readonly ActorKey[] = [
  "owner",
  "managerX",
  "cashierX",
  "storekeeperX",
  "deviceX",
  "deviceY",
];

const BRANCH_X_ACTIVE: readonly ActorKey[] = [
  "owner",
  "managerX",
  "cashierX",
  "storekeeperX",
  "deviceX",
];

const BRANCH_Y_ACTIVE: readonly ActorKey[] = ["owner", "deviceY"];

const BRANCH_X_STAFF_ONLY: readonly ActorKey[] = [
  "owner",
  "managerX",
  "cashierX",
  "storekeeperX",
];

const TENANCY_MATRIX: readonly MatrixRow[] = [
  // Company root & company-wide core docs
  { label: "companies/{cid}", docPath: `companies/${CO_A}`, allowRead: ALL_ACTIVE_TENANT },
  { label: "subscription", docPath: `companies/${CO_A}/subscription/current`, allowRead: ["owner"] },
  { label: "modules", docPath: `companies/${CO_A}/modules/pos`, allowRead: ALL_ACTIVE_TENANT },
  { label: "roles", docPath: `companies/${CO_A}/roles/cashier`, allowRead: ALL_ACTIVE_TENANT },
  { label: "branches (branch X)", docPath: `companies/${CO_A}/branches/${BRANCH_X}`, allowRead: BRANCH_X_ACTIVE },
  { label: "branches (branch Y)", docPath: `companies/${CO_A}/branches/${BRANCH_Y}`, allowRead: BRANCH_Y_ACTIVE },

  // Members (pinHash protection)
  { label: "members (cashier X)", docPath: `companies/${CO_A}/members/${MEM_CASHIER_X}`, allowRead: ["owner", "managerX", "cashierX", "deviceX"] },
  { label: "members (cashier Y)", docPath: `companies/${CO_A}/members/${MEM_CASHIER_Y}`, allowRead: ["owner", "deviceY"] },
  { label: "members (storekeeper X)", docPath: `companies/${CO_A}/members/${MEM_STOREKEEPER_X}`, allowRead: ["owner", "managerX", "storekeeperX", "deviceX"] },
  { label: "members (owner all-branch)", docPath: `companies/${CO_A}/members/${MEM_OWNER}`, allowRead: ["owner", "deviceX", "deviceY"] },
  { label: "deviceActivations", docPath: `companies/${CO_A}/deviceActivations/act-hash-1`, allowRead: ["owner", "managerX"] },

  // Devices (revoked/inactive devices may read ONLY their own status doc)
  { label: "devices (device X)", docPath: `companies/${CO_A}/devices/${DEV_X}`, allowRead: BRANCH_X_ACTIVE },
  { label: "devices (device Y)", docPath: `companies/${CO_A}/devices/${DEV_Y}`, allowRead: BRANCH_Y_ACTIVE },
  { label: "devices (revoked on X)", docPath: `companies/${CO_A}/devices/${DEV_REVOKED}`, allowRead: [...BRANCH_X_STAFF_ONLY, "deviceRevoked"] },
  { label: "devices (inactive on X)", docPath: `companies/${CO_A}/devices/${DEV_INACTIVE}`, allowRead: [...BRANCH_X_STAFF_ONLY, "deviceInactive"] },

  // Sync admin / operational (owner-only among this actor set; managerX is branch-scoped)
  { label: "counters", docPath: `companies/${CO_A}/counters/devicePrefix`, allowRead: ["owner"] },
  { label: "auditLogs", docPath: `companies/${CO_A}/auditLogs/al1`, allowRead: ["owner"] },
  { label: "syncDeadLetters", docPath: `companies/${CO_A}/syncDeadLetters/dl1`, allowRead: ["owner"] },
  { label: "projectionFailures", docPath: `companies/${CO_A}/projectionFailures/pf1`, allowRead: ["owner"] },
  { label: "documentNumbers", docPath: `companies/${CO_A}/documentNumbers/dn1`, allowRead: ["owner"] },
  { label: "stockAlerts (branch X)", docPath: `companies/${CO_A}/stockAlerts/sa-x`, allowRead: BRANCH_X_STAFF_ONLY },
  { label: "stockAlerts (branch Y)", docPath: `companies/${CO_A}/stockAlerts/sa-y`, allowRead: ["owner"] },

  // Products
  { label: "categories", docPath: `companies/${CO_A}/categories/cat1`, allowRead: ALL_ACTIVE_TENANT },
  { label: "units", docPath: `companies/${CO_A}/units/u1`, allowRead: ALL_ACTIVE_TENANT },
  { label: "products", docPath: `companies/${CO_A}/products/p1`, allowRead: ALL_ACTIVE_TENANT },
  { label: "productBarcodes", docPath: `companies/${CO_A}/productBarcodes/6221000482910`, allowRead: ALL_ACTIVE_TENANT },
  { label: "productBranchPrices (branch X)", docPath: `companies/${CO_A}/productBranchPrices/pbp-x`, allowRead: BRANCH_X_ACTIVE },
  { label: "productBranchPrices (branch Y)", docPath: `companies/${CO_A}/productBranchPrices/pbp-y`, allowRead: BRANCH_Y_ACTIVE },
  { label: "priceChangeLogs (company-wide)", docPath: `companies/${CO_A}/priceChangeLogs/pcl-global`, allowRead: ["owner", "managerX"] },
  { label: "priceChangeLogs (branch X)", docPath: `companies/${CO_A}/priceChangeLogs/pcl-x`, allowRead: ["owner", "managerX"] },
  { label: "priceChangeLogs (branch Y)", docPath: `companies/${CO_A}/priceChangeLogs/pcl-y`, allowRead: ["owner"] },

  // Inventory
  { label: "stockMovements (branch X)", docPath: `companies/${CO_A}/stockMovements/sm-x`, allowRead: BRANCH_X_ACTIVE },
  { label: "stockMovements (branch Y)", docPath: `companies/${CO_A}/stockMovements/sm-y`, allowRead: BRANCH_Y_ACTIVE },
  { label: "stockLevels (branch X)", docPath: `companies/${CO_A}/stockLevels/sl-x`, allowRead: BRANCH_X_ACTIVE },
  { label: "stockLevels (branch Y)", docPath: `companies/${CO_A}/stockLevels/sl-y`, allowRead: BRANCH_Y_ACTIVE },
  { label: "stockCounts (branch X)", docPath: `companies/${CO_A}/stockCounts/sc-x`, allowRead: BRANCH_X_ACTIVE },
  { label: "stockCounts (branch Y)", docPath: `companies/${CO_A}/stockCounts/sc-y`, allowRead: BRANCH_Y_ACTIVE },
  { label: "stockCounts/items (branch X)", docPath: `companies/${CO_A}/stockCounts/sc-x/items/i1`, allowRead: BRANCH_X_ACTIVE },
  { label: "stockCounts/items (branch Y)", docPath: `companies/${CO_A}/stockCounts/sc-y/items/i1`, allowRead: BRANCH_Y_ACTIVE },
  { label: "stockCounts/items (orphan parent)", docPath: `companies/${CO_A}/stockCounts/sc-orphan/items/i1`, allowRead: [] },
  { label: "openingBalances (branch X)", docPath: `companies/${CO_A}/openingBalances/ob-x`, allowRead: BRANCH_X_ACTIVE },
  { label: "openingBalances (branch Y)", docPath: `companies/${CO_A}/openingBalances/ob-y`, allowRead: BRANCH_Y_ACTIVE },
  { label: "stockWaste (branch X)", docPath: `companies/${CO_A}/stockWaste/sw-x`, allowRead: BRANCH_X_ACTIVE },
  { label: "stockWaste (branch Y)", docPath: `companies/${CO_A}/stockWaste/sw-y`, allowRead: BRANCH_Y_ACTIVE },
  { label: "stockTransfers (X -> Y)", docPath: `companies/${CO_A}/stockTransfers/st-xy`, allowRead: ALL_ACTIVE_TENANT },
  { label: "stockTransfers (Y -> Z)", docPath: `companies/${CO_A}/stockTransfers/st-yz`, allowRead: BRANCH_Y_ACTIVE },
  { label: "transferReceipts (X -> Y)", docPath: `companies/${CO_A}/transferReceipts/tr-xy`, allowRead: ALL_ACTIVE_TENANT },
  { label: "transferReceipts (Y -> Z)", docPath: `companies/${CO_A}/transferReceipts/tr-yz`, allowRead: BRANCH_Y_ACTIVE },

  // Parties
  { label: "customers", docPath: `companies/${CO_A}/customers/c1`, allowRead: ALL_ACTIVE_TENANT },
  { label: "suppliers", docPath: `companies/${CO_A}/suppliers/sup1`, allowRead: ALL_ACTIVE_TENANT },
  { label: "partyBalances", docPath: `companies/${CO_A}/partyBalances/customer_c1`, allowRead: ALL_ACTIVE_TENANT },

  // Receiving
  { label: "purchases (branch X)", docPath: `companies/${CO_A}/purchases/po-x`, allowRead: BRANCH_X_ACTIVE },
  { label: "purchases (branch Y)", docPath: `companies/${CO_A}/purchases/po-y`, allowRead: BRANCH_Y_ACTIVE },
  { label: "purchases/items (branch X)", docPath: `companies/${CO_A}/purchases/po-x/items/1`, allowRead: BRANCH_X_ACTIVE },
  { label: "purchases/items (branch Y)", docPath: `companies/${CO_A}/purchases/po-y/items/1`, allowRead: BRANCH_Y_ACTIVE },
  { label: "purchaseVoids (branch X)", docPath: `companies/${CO_A}/purchaseVoids/pv-x`, allowRead: BRANCH_X_ACTIVE },
  { label: "purchaseVoids (branch Y)", docPath: `companies/${CO_A}/purchaseVoids/pv-y`, allowRead: BRANCH_Y_ACTIVE },
  { label: "purchaseReturns (branch X)", docPath: `companies/${CO_A}/purchaseReturns/pr-x`, allowRead: BRANCH_X_ACTIVE },
  { label: "purchaseReturns (branch Y)", docPath: `companies/${CO_A}/purchaseReturns/pr-y`, allowRead: BRANCH_Y_ACTIVE },

  // POS
  { label: "sales (branch X)", docPath: `companies/${CO_A}/sales/s-x`, allowRead: BRANCH_X_ACTIVE },
  { label: "sales (branch Y)", docPath: `companies/${CO_A}/sales/s-y`, allowRead: BRANCH_Y_ACTIVE },
  { label: "saleReturns (branch X)", docPath: `companies/${CO_A}/saleReturns/sr-x`, allowRead: BRANCH_X_ACTIVE },
  { label: "saleReturns (branch Y)", docPath: `companies/${CO_A}/saleReturns/sr-y`, allowRead: BRANCH_Y_ACTIVE },
  { label: "offers", docPath: `companies/${CO_A}/offers/off-1`, allowRead: ALL_ACTIVE_TENANT },

  // Cash Shifts
  { label: "shifts (branch X)", docPath: `companies/${CO_A}/shifts/sh-x`, allowRead: BRANCH_X_ACTIVE },
  { label: "shifts (branch Y)", docPath: `companies/${CO_A}/shifts/sh-y`, allowRead: BRANCH_Y_ACTIVE },
  { label: "shiftCloses (branch X)", docPath: `companies/${CO_A}/shiftCloses/shc-x`, allowRead: BRANCH_X_ACTIVE },
  { label: "shiftCloses (branch Y)", docPath: `companies/${CO_A}/shiftCloses/shc-y`, allowRead: BRANCH_Y_ACTIVE },
  { label: "cashMovements (branch X)", docPath: `companies/${CO_A}/cashMovements/cm-x`, allowRead: BRANCH_X_ACTIVE },
  { label: "cashMovements (branch Y)", docPath: `companies/${CO_A}/cashMovements/cm-y`, allowRead: BRANCH_Y_ACTIVE },

  // Credit
  { label: "vouchers (global)", docPath: `companies/${CO_A}/vouchers/v-global`, allowRead: ALL_ACTIVE_TENANT },
  { label: "vouchers (branch X)", docPath: `companies/${CO_A}/vouchers/v-x`, allowRead: BRANCH_X_ACTIVE },
  { label: "vouchers (branch Y)", docPath: `companies/${CO_A}/vouchers/v-y`, allowRead: BRANCH_Y_ACTIVE },
  { label: "accountEntries (global)", docPath: `companies/${CO_A}/accountEntries/ae-global`, allowRead: ALL_ACTIVE_TENANT },
  { label: "accountEntries (branch X)", docPath: `companies/${CO_A}/accountEntries/ae-x`, allowRead: BRANCH_X_ACTIVE },
  { label: "accountEntries (branch Y)", docPath: `companies/${CO_A}/accountEntries/ae-y`, allowRead: BRANCH_Y_ACTIVE },

  // Expenses
  { label: "expenseCategories", docPath: `companies/${CO_A}/expenseCategories/ec1`, allowRead: ALL_ACTIVE_TENANT },
  { label: "expenses (branch X)", docPath: `companies/${CO_A}/expenses/ex-x`, allowRead: BRANCH_X_ACTIVE },
  { label: "expenses (branch Y)", docPath: `companies/${CO_A}/expenses/ex-y`, allowRead: BRANCH_Y_ACTIVE },

  // ETA
  { label: "eta settings", docPath: `companies/${CO_A}/eta/settings`, allowRead: ["owner", "managerX"] },
  { label: "etaDocuments (branch X)", docPath: `companies/${CO_A}/etaDocuments/eta-x`, allowRead: BRANCH_X_ACTIVE },
  { label: "etaDocuments (branch Y)", docPath: `companies/${CO_A}/etaDocuments/eta-y`, allowRead: BRANCH_Y_ACTIVE },

  // Reports
  { label: "dailySummaries (branch X)", docPath: `companies/${CO_A}/dailySummaries/ds-x`, allowRead: BRANCH_X_STAFF_ONLY },
  { label: "dailySummaries (branch Y)", docPath: `companies/${CO_A}/dailySummaries/ds-y`, allowRead: ["owner"] },
  { label: "dailyProductSales (branch X)", docPath: `companies/${CO_A}/dailyProductSales/dps-x`, allowRead: BRANCH_X_STAFF_ONLY },
  { label: "dailyProductSales (branch Y)", docPath: `companies/${CO_A}/dailyProductSales/dps-y`, allowRead: ["owner"] },

  // Cross-tenant reverse check: Company B docs must only be readable by otherCompany
  { label: "Company B root", docPath: `companies/${CO_B}`, allowRead: ["otherCompany"] },
  { label: "Company B products", docPath: `companies/${CO_B}/products/pb1`, allowRead: ["otherCompany"] },
  { label: "Company B sales", docPath: `companies/${CO_B}/sales/sb1`, allowRead: ["otherCompany"] },
];

type ModuleGateRow = {
  moduleId: string;
  docPath: string;
  managerReadable: boolean;
  cashierReadable: boolean;
  deviceReadable: boolean;
};

const MODULE_GATING_MATRIX: readonly ModuleGateRow[] = [
  { moduleId: "products", docPath: `companies/${CO_A}/categories/cat1`, managerReadable: true, cashierReadable: true, deviceReadable: true },
  { moduleId: "products", docPath: `companies/${CO_A}/units/u1`, managerReadable: true, cashierReadable: true, deviceReadable: true },
  { moduleId: "products", docPath: `companies/${CO_A}/products/p1`, managerReadable: true, cashierReadable: true, deviceReadable: true },
  { moduleId: "products", docPath: `companies/${CO_A}/productBarcodes/6221000482910`, managerReadable: true, cashierReadable: true, deviceReadable: true },
  { moduleId: "products", docPath: `companies/${CO_A}/productBranchPrices/pbp-x`, managerReadable: true, cashierReadable: true, deviceReadable: true },
  { moduleId: "products", docPath: `companies/${CO_A}/priceChangeLogs/pcl-x`, managerReadable: true, cashierReadable: false, deviceReadable: false },
  { moduleId: "inventory", docPath: `companies/${CO_A}/stockAlerts/sa-x`, managerReadable: true, cashierReadable: true, deviceReadable: false },
  { moduleId: "inventory", docPath: `companies/${CO_A}/stockMovements/sm-x`, managerReadable: true, cashierReadable: true, deviceReadable: true },
  { moduleId: "inventory", docPath: `companies/${CO_A}/stockLevels/sl-x`, managerReadable: true, cashierReadable: true, deviceReadable: true },
  { moduleId: "inventory", docPath: `companies/${CO_A}/stockCounts/sc-x`, managerReadable: true, cashierReadable: true, deviceReadable: true },
  { moduleId: "inventory", docPath: `companies/${CO_A}/stockCounts/sc-x/items/i1`, managerReadable: true, cashierReadable: true, deviceReadable: true },
  { moduleId: "inventory", docPath: `companies/${CO_A}/openingBalances/ob-x`, managerReadable: true, cashierReadable: true, deviceReadable: true },
  { moduleId: "inventory", docPath: `companies/${CO_A}/stockWaste/sw-x`, managerReadable: true, cashierReadable: true, deviceReadable: true },
  { moduleId: "inventory", docPath: `companies/${CO_A}/stockTransfers/st-xy`, managerReadable: true, cashierReadable: true, deviceReadable: true },
  { moduleId: "inventory", docPath: `companies/${CO_A}/transferReceipts/tr-xy`, managerReadable: true, cashierReadable: true, deviceReadable: true },
  { moduleId: "parties", docPath: `companies/${CO_A}/customers/c1`, managerReadable: true, cashierReadable: true, deviceReadable: true },
  { moduleId: "parties", docPath: `companies/${CO_A}/suppliers/sup1`, managerReadable: true, cashierReadable: true, deviceReadable: true },
  { moduleId: "parties", docPath: `companies/${CO_A}/partyBalances/customer_c1`, managerReadable: true, cashierReadable: true, deviceReadable: true },
  { moduleId: "receiving", docPath: `companies/${CO_A}/purchases/po-x`, managerReadable: true, cashierReadable: true, deviceReadable: true },
  { moduleId: "receiving", docPath: `companies/${CO_A}/purchases/po-x/items/1`, managerReadable: true, cashierReadable: true, deviceReadable: true },
  { moduleId: "receiving", docPath: `companies/${CO_A}/purchaseVoids/pv-x`, managerReadable: true, cashierReadable: true, deviceReadable: true },
  { moduleId: "receiving", docPath: `companies/${CO_A}/purchaseReturns/pr-x`, managerReadable: true, cashierReadable: true, deviceReadable: true },
  { moduleId: "pos", docPath: `companies/${CO_A}/sales/s-x`, managerReadable: true, cashierReadable: true, deviceReadable: true },
  { moduleId: "pos", docPath: `companies/${CO_A}/saleReturns/sr-x`, managerReadable: true, cashierReadable: true, deviceReadable: true },
  { moduleId: "pos", docPath: `companies/${CO_A}/offers/off-1`, managerReadable: true, cashierReadable: true, deviceReadable: true },
  { moduleId: "cash_shifts", docPath: `companies/${CO_A}/shifts/sh-x`, managerReadable: true, cashierReadable: true, deviceReadable: true },
  { moduleId: "cash_shifts", docPath: `companies/${CO_A}/shiftCloses/shc-x`, managerReadable: true, cashierReadable: true, deviceReadable: true },
  { moduleId: "cash_shifts", docPath: `companies/${CO_A}/cashMovements/cm-x`, managerReadable: true, cashierReadable: true, deviceReadable: true },
  { moduleId: "credit", docPath: `companies/${CO_A}/vouchers/v-x`, managerReadable: true, cashierReadable: true, deviceReadable: true },
  { moduleId: "credit", docPath: `companies/${CO_A}/accountEntries/ae-x`, managerReadable: true, cashierReadable: true, deviceReadable: true },
  { moduleId: "expenses", docPath: `companies/${CO_A}/expenseCategories/ec1`, managerReadable: true, cashierReadable: true, deviceReadable: true },
  { moduleId: "expenses", docPath: `companies/${CO_A}/expenses/ex-x`, managerReadable: true, cashierReadable: true, deviceReadable: true },
  { moduleId: "eta", docPath: `companies/${CO_A}/eta/settings`, managerReadable: true, cashierReadable: false, deviceReadable: false },
  { moduleId: "eta", docPath: `companies/${CO_A}/etaDocuments/eta-x`, managerReadable: true, cashierReadable: true, deviceReadable: true },
  { moduleId: "reports", docPath: `companies/${CO_A}/dailySummaries/ds-x`, managerReadable: true, cashierReadable: true, deviceReadable: false },
  { moduleId: "reports", docPath: `companies/${CO_A}/dailyProductSales/dps-x`, managerReadable: true, cashierReadable: true, deviceReadable: false },
];

/**
 * Brand-new (non-existent) document paths covering every collection &
 * subcollection match block under `/companies/{cid}`, used to verify client
 * `create` denial distinctly from `update`/`delete` on seeded docs.
 */
const NEW_DOC_CREATE_PATHS: readonly string[] = [
  `companies/01JMATR1XNEWC0MPANY0000099`,
  `companies/${CO_A}/subscription/new-sub`,
  `companies/${CO_A}/modules/new-mod`,
  `companies/${CO_A}/branches/01JMATR1XNEWBRANCH00000099`,
  `companies/${CO_A}/roles/new-role`,
  `companies/${CO_A}/members/01JMATR1XNEWMEMBER00000099`,
  `companies/${CO_A}/devices/01JMATR1XNEWDEV1CE00000099`,
  `companies/${CO_A}/deviceActivations/new-act-hash`,
  `companies/${CO_A}/counters/new-counter`,
  `companies/${CO_A}/auditLogs/new-audit`,
  `companies/${CO_A}/syncDeadLetters/new-dl`,
  `companies/${CO_A}/projectionFailures/new-pf`,
  `companies/${CO_A}/documentNumbers/new-dn`,
  `companies/${CO_A}/stockAlerts/new-sa`,
  `companies/${CO_A}/categories/new-cat`,
  `companies/${CO_A}/units/new-unit`,
  `companies/${CO_A}/products/new-prod`,
  `companies/${CO_A}/productBarcodes/9999999999999`,
  `companies/${CO_A}/productBranchPrices/new-pbp`,
  `companies/${CO_A}/priceChangeLogs/new-pcl`,
  `companies/${CO_A}/stockMovements/new-sm`,
  `companies/${CO_A}/stockLevels/new-sl`,
  `companies/${CO_A}/stockCounts/new-sc`,
  `companies/${CO_A}/stockCounts/sc-x/items/new-item`,
  `companies/${CO_A}/openingBalances/new-ob`,
  `companies/${CO_A}/stockWaste/new-sw`,
  `companies/${CO_A}/stockTransfers/new-st`,
  `companies/${CO_A}/transferReceipts/new-tr`,
  `companies/${CO_A}/customers/new-cust`,
  `companies/${CO_A}/suppliers/new-sup`,
  `companies/${CO_A}/partyBalances/customer_new`,
  `companies/${CO_A}/purchases/new-po`,
  `companies/${CO_A}/purchases/po-x/items/99`,
  `companies/${CO_A}/purchaseVoids/new-pv`,
  `companies/${CO_A}/purchaseReturns/new-pr`,
  `companies/${CO_A}/sales/new-sale`,
  `companies/${CO_A}/saleReturns/new-sr`,
  `companies/${CO_A}/offers/new-off`,
  `companies/${CO_A}/shifts/new-sh`,
  `companies/${CO_A}/shiftCloses/new-shc`,
  `companies/${CO_A}/cashMovements/new-cm`,
  `companies/${CO_A}/vouchers/new-v`,
  `companies/${CO_A}/accountEntries/new-ae`,
  `companies/${CO_A}/expenseCategories/new-ec`,
  `companies/${CO_A}/expenses/new-ex`,
  `companies/${CO_A}/eta/new-eta`,
  `companies/${CO_A}/etaDocuments/new-etadoc`,
  `companies/${CO_A}/dailySummaries/new-ds`,
  `companies/${CO_A}/dailyProductSales/new-dps`,
];

describe("Table-driven tenancy matrix, module gating, and >20-branch fallback (TAS2-92)", () => {
  let testEnv: RulesTestEnvironment;
  type RulesFirestore = ReturnType<
    ReturnType<RulesTestEnvironment["authenticatedContext"]>["firestore"]
  >;
  const actorDbs = new Map<ActorKey, RulesFirestore>();
  const ownerWithoutModuleDbs = new Map<string, RulesFirestore>();
  const managerWithoutModuleDbs = new Map<string, RulesFirestore>();
  const cashierWithoutModuleDbs = new Map<string, RulesFirestore>();
  const deviceWithoutModuleDbs = new Map<string, RulesFirestore>();

  function dbForActor(actor: ActorKey): RulesFirestore {
    const cached = actorDbs.get(actor);
    if (!cached) {
      throw new Error(`Missing cached Firestore context for actor: ${actor}`);
    }
    return cached;
  }

  function createActorDb(actor: ActorKey): RulesFirestore {
    switch (actor) {
      case "owner":
        return testEnv
          .authenticatedContext("u-owner-a", {
            cid: CO_A,
            mid: MEM_OWNER,
            role: "owner",
            bids: [],
            mods: [...ALL_MODS],
            pv: 1,
          })
          .firestore();
      case "managerX":
        return testEnv
          .authenticatedContext("u-manager-x", {
            cid: CO_A,
            mid: MEM_MANAGER_X,
            role: "manager",
            bids: [BRANCH_X],
            mods: [...ALL_MODS],
            pv: 1,
          })
          .firestore();
      case "cashierX":
        return testEnv
          .authenticatedContext("u-cashier-x", {
            cid: CO_A,
            mid: MEM_CASHIER_X,
            role: "cashier",
            bids: [BRANCH_X],
            mods: [...ALL_MODS],
            pv: 1,
          })
          .firestore();
      case "storekeeperX":
        return testEnv
          .authenticatedContext("u-storekeeper-x", {
            cid: CO_A,
            mid: MEM_STOREKEEPER_X,
            role: "storekeeper",
            bids: [BRANCH_X],
            mods: [...ALL_MODS],
            pv: 1,
          })
          .firestore();
      case "deviceX":
        return testEnv
          .authenticatedContext(`device_${DEV_X}`, {
            cid: CO_A,
            role: "device",
            did: DEV_X,
            bid: BRANCH_X,
            mods: [...ALL_MODS],
            pv: 1,
          })
          .firestore();
      case "deviceY":
        return testEnv
          .authenticatedContext(`device_${DEV_Y}`, {
            cid: CO_A,
            role: "device",
            did: DEV_Y,
            bid: BRANCH_Y,
            mods: [...ALL_MODS],
            pv: 1,
          })
          .firestore();
      case "deviceRevoked":
        return testEnv
          .authenticatedContext(`device_${DEV_REVOKED}`, {
            cid: CO_A,
            role: "device",
            did: DEV_REVOKED,
            bid: BRANCH_X,
            mods: [...ALL_MODS],
            pv: 1,
          })
          .firestore();
      case "deviceInactive":
        return testEnv
          .authenticatedContext(`device_${DEV_INACTIVE}`, {
            cid: CO_A,
            role: "device",
            did: DEV_INACTIVE,
            bid: BRANCH_X,
            mods: [...ALL_MODS],
            pv: 1,
          })
          .firestore();
      case "anonymous":
        return testEnv.unauthenticatedContext().firestore();
      case "otherCompany":
        return testEnv
          .authenticatedContext("u-owner-b", {
            cid: CO_B,
            mid: MEM_OTHER_CO,
            role: "owner",
            bids: [],
            mods: [...ALL_MODS],
            pv: 1,
          })
          .firestore();
    }
  }

  beforeAll(async () => {
    // Suppress expected PERMISSION_DENIED gRPC log noise during matrix runs.
    setLogLevel("silent");
    const preloaded = process.env.FIRESTORE_RULES_PRELOADED === "1";
    const firestoreConfig = preloaded
      ? { host: HOST, port: PORT }
      : {
          host: HOST,
          port: PORT,
          rules: fs.readFileSync(
            path.resolve(__dirname, "../../../firestore.rules"),
            "utf8"
          ),
        };
    testEnv = await initializeTestEnvironment({
      projectId: PROJECT_ID,
      firestore: firestoreConfig,
    });
    await seedTenancyMatrixFixture(testEnv);
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await setDoc(doc(db, `companies/${CO_A}/partyBalances/customer_c1`), {
        partyType: "customer",
        partyId: "c1",
        balancePiastres: 12500,
        revision: 1,
      });
      await setDoc(doc(db, `companies/${CO_A}/purchaseReturns/pr-x`), {
        branchId: BRANCH_X,
      });
      await setDoc(doc(db, `companies/${CO_A}/purchaseReturns/pr-y`), {
        branchId: BRANCH_Y,
      });
      await setDoc(doc(db, `companies/${CO_A}/offers/off-1`), {
        name: "خصم 10%",
        branchId: null,
        isActive: true,
        revision: 1,
      });
      await setDoc(doc(db, `companies/${CO_A}/dailyProductSales/dps-x`), {
        branchId: BRANCH_X,
        businessDay: "20261214",
        productId: "p1",
        quantityMilli: 2000,
        revenue: 8400,
      });
      await setDoc(doc(db, `companies/${CO_A}/dailyProductSales/dps-y`), {
        branchId: BRANCH_Y,
        businessDay: "20261214",
        productId: "p1",
        quantityMilli: 1000,
        revenue: 4300,
      });
    });

    for (const actor of ALL_ACTORS) {
      actorDbs.set(actor, createActorDb(actor));
    }

    const gatedModuleIds = new Set(MODULE_GATING_MATRIX.map((r) => r.moduleId));
    for (const moduleId of gatedModuleIds) {
      const modsWithout = ALL_MODS.filter((m) => m !== moduleId);
      ownerWithoutModuleDbs.set(
        moduleId,
        testEnv
          .authenticatedContext(`u-owner-no-${moduleId}`, {
            cid: CO_A,
            mid: MEM_OWNER,
            role: "owner",
            bids: [],
            mods: modsWithout,
            pv: 1,
          })
          .firestore()
      );
      managerWithoutModuleDbs.set(
        moduleId,
        testEnv
          .authenticatedContext(`u-manager-no-${moduleId}`, {
            cid: CO_A,
            mid: MEM_MANAGER_X,
            role: "manager",
            bids: [BRANCH_X],
            mods: modsWithout,
            pv: 1,
          })
          .firestore()
      );
      cashierWithoutModuleDbs.set(
        moduleId,
        testEnv
          .authenticatedContext(`u-cashier-no-${moduleId}`, {
            cid: CO_A,
            mid: MEM_CASHIER_X,
            role: "cashier",
            bids: [BRANCH_X],
            mods: modsWithout,
            pv: 1,
          })
          .firestore()
      );
      deviceWithoutModuleDbs.set(
        moduleId,
        testEnv
          .authenticatedContext(`device_${DEV_X}_no_${moduleId}`, {
            cid: CO_A,
            role: "device",
            did: DEV_X,
            bid: BRANCH_X,
            mods: modsWithout,
            pv: 1,
          })
          .firestore()
      );
    }
  });

  afterAll(async () => {
    await testEnv.cleanup();
  });

  describe("Actors x Collections read isolation & universal client write denial", () => {
    it.each(TENANCY_MATRIX)(
      "$label: enforces read matrix across all 10 actors",
      async ({ docPath, allowRead }) => {
        const allowed = new Set<ActorKey>(allowRead);

        await Promise.all(
          ALL_ACTORS.map(async (actor) => {
            const db = dbForActor(actor);
            const ref = doc(db, docPath);

            if (allowed.has(actor)) {
              await assertSucceeds(getDoc(ref));
            } else {
              await assertFails(getDoc(ref));
            }
          })
        );
      }
    );

    it.each(ALL_ACTORS)(
      "actor '%s' is denied create (new doc), set, update, and delete on every collection under companies/{cid}",
      async (actor) => {
        // Fresh context per actor avoids Firestore SDK's exponential Write-stream
        // reconnect backoff across hundreds of sequential PERMISSION_DENIED writes.
        const db = createActorDb(actor);

        await Promise.all([
          ...TENANCY_MATRIX.map(async ({ docPath }) => {
            const ref = doc(db, docPath);
            await Promise.all([
              assertFails(setDoc(ref, { tampered: true })),
              assertFails(updateDoc(ref, { tampered: true })),
              assertFails(deleteDoc(ref)),
            ]);
          }),
          ...NEW_DOC_CREATE_PATHS.map((newDocPath) =>
            assertFails(setDoc(doc(db, newDocPath), { created: true }))
          ),
        ]);
      }
    );

    it("denies signed-in anonymous/claimless Firebase Auth user across all tenant collections", async () => {
      const anonSignedInDb = testEnv
        .authenticatedContext("anon-uid-no-claims", {
          firebase: { sign_in_provider: "anonymous" },
        })
        .firestore();

      await Promise.all(
        TENANCY_MATRIX.map(async ({ docPath }) => {
          const ref = doc(anonSignedInDb, docPath);
          await assertFails(getDoc(ref));
          await assertFails(setDoc(ref, { tampered: true }));
        })
      );
    });
  });

  describe("Module gating matrix (all 10 optional modules)", () => {
    it.each(MODULE_GATING_MATRIX)(
      "module '$moduleId' gates $docPath for owner, branch manager, cashier, and device",
      async ({
        moduleId,
        docPath,
        managerReadable,
        cashierReadable,
        deviceReadable,
      }) => {
        const ownerWithoutDb = ownerWithoutModuleDbs.get(moduleId)!;
        const ownerWithDb = dbForActor("owner");
        const managerWithoutDb = managerWithoutModuleDbs.get(moduleId)!;
        const managerWithDb = dbForActor("managerX");
        const cashierWithoutDb = cashierWithoutModuleDbs.get(moduleId)!;
        const cashierWithDb = dbForActor("cashierX");
        const devWithoutDb = deviceWithoutModuleDbs.get(moduleId)!;
        const devWithDb = dbForActor("deviceX");

        await Promise.all([
          assertFails(getDoc(doc(ownerWithoutDb, docPath))),
          assertSucceeds(getDoc(doc(ownerWithDb, docPath))),
          assertFails(getDoc(doc(managerWithoutDb, docPath))),
          managerReadable
            ? assertSucceeds(getDoc(doc(managerWithDb, docPath)))
            : assertFails(getDoc(doc(managerWithDb, docPath))),
          assertFails(getDoc(doc(cashierWithoutDb, docPath))),
          cashierReadable
            ? assertSucceeds(getDoc(doc(cashierWithDb, docPath)))
            : assertFails(getDoc(doc(cashierWithDb, docPath))),
          assertFails(getDoc(doc(devWithoutDb, docPath))),
          deviceReadable
            ? assertSucceeds(getDoc(doc(devWithDb, docPath)))
            : assertFails(getDoc(doc(devWithDb, docPath))),
        ]);
      }
    );
  });

  describe("Member-doc fallback when bids claim is omitted (>20 branches)", () => {
    const branchScopedPaths = (label: string, branchId: string) => [
      `companies/${CO_A}/branches/${branchId}`,
      `companies/${CO_A}/sales/s-${label}`,
      `companies/${CO_A}/stockLevels/sl-${label}`,
      `companies/${CO_A}/stockCounts/sc-${label}`,
      `companies/${CO_A}/stockCounts/sc-${label}/items/i1`,
      `companies/${CO_A}/purchases/po-${label}`,
      `companies/${CO_A}/purchases/po-${label}/items/1`,
      `companies/${CO_A}/devices/dev-${label}`,
      `companies/${CO_A}/members/mem-${label}`,
    ];

    it("resolves a 21-branch member via members/{mid}.branchIds when bids is absent", async () => {
      const mgr21Db = testEnv
        .authenticatedContext("u-mgr-21-branches", {
          cid: CO_A,
          mid: MEM_FALLBACK_21,
          role: "manager",
          // `bids` intentionally omitted because member has >20 branches.
          mods: [...ALL_MODS],
          pv: 1,
        })
        .firestore();

      // Assigned branches 1 and 21 are readable across every branch-scoped collection.
      for (const p of [
        ...branchScopedPaths("fb1", FALLBACK_BRANCH_1),
        ...branchScopedPaths("fb21", FALLBACK_BRANCH_21),
      ]) {
        await assertSucceeds(getDoc(doc(mgr21Db, p)));
      }

      // Unassigned 22nd branch is denied across every branch-scoped collection.
      for (const p of branchScopedPaths("fb22", UNASSIGNED_BRANCH_22)) {
        await assertFails(getDoc(doc(mgr21Db, p)));
      }

      // Branch-scoped fallback manager is still denied company-wide operational collections.
      await assertFails(getDoc(doc(mgr21Db, `companies/${CO_A}/auditLogs/al1`)));
      await assertFails(getDoc(doc(mgr21Db, `companies/${CO_A}/syncDeadLetters/dl1`)));
    });

    it("resolves an all-branch member (branchIds: []) via fallback when bids is absent", async () => {
      const mgrAllFallbackDb = testEnv
        .authenticatedContext("u-mgr-all-fallback", {
          cid: CO_A,
          mid: MEM_FALLBACK_ALL,
          role: "manager",
          // `bids` intentionally omitted; member doc has branchIds: [].
          mods: [...ALL_MODS],
          pv: 1,
        })
        .firestore();

      for (const p of [
        ...branchScopedPaths("fb1", FALLBACK_BRANCH_1),
        ...branchScopedPaths("fb22", UNASSIGNED_BRANCH_22),
        `companies/${CO_A}/counters/devicePrefix`,
        `companies/${CO_A}/auditLogs/al1`,
        `companies/${CO_A}/syncDeadLetters/dl1`,
        `companies/${CO_A}/projectionFailures/pf1`,
        `companies/${CO_A}/documentNumbers/dn1`,
      ]) {
        await assertSucceeds(getDoc(doc(mgrAllFallbackDb, p)));
      }
    });

    it("denies >20-branch fallback member immediately when token pv is stale (TAS2-111)", async () => {
      const staleFallbackDb = testEnv
        .authenticatedContext("u-mgr-21-stale", {
          cid: CO_A,
          mid: MEM_FALLBACK_21,
          role: "manager",
          mods: [...ALL_MODS],
          pv: 0,
        })
        .firestore();

      await assertFails(
        getDoc(doc(staleFallbackDb, `companies/${CO_A}/sales/s-fb1`))
      );
      await assertFails(
        getDoc(doc(staleFallbackDb, `companies/${CO_A}/branches/${FALLBACK_BRANCH_1}`))
      );
    });
  });

  describe("Top-level platform & user rules (TAS2-94 coverage findings / TAS2-111)", () => {
    it("enforces allow + deny on /platformAdmins/{uid}, /companyCodes/{code}, /users/{uid}, and /users/{uid}/companies/{cid}", async () => {
      const saDb = testEnv
        .authenticatedContext("u-sa", { sa: true })
        .firestore();
      const ownerDb = dbForActor("owner"); // uid: u-owner-a
      const cashierDb = dbForActor("cashierX"); // uid: u-cashier-x
      const deviceDb = dbForActor("deviceX"); // uid: device_${DEV_X}, role: device
      const anonDb = dbForActor("anonymous");

      // /platformAdmins/{uid}: superAdmin ALLOW, own staff user ALLOW, other user DENY, device DENY, anon DENY, write DENY.
      await assertSucceeds(getDoc(doc(saDb, "platformAdmins/u-owner-a")));
      await assertSucceeds(getDoc(doc(ownerDb, "platformAdmins/u-owner-a")));
      await assertFails(getDoc(doc(cashierDb, "platformAdmins/u-owner-a")));
      await assertFails(getDoc(doc(deviceDb, `platformAdmins/device_${DEV_X}`)));
      await assertFails(getDoc(doc(anonDb, "platformAdmins/u-sa")));
      await assertFails(
        setDoc(doc(saDb, "platformAdmins/u-new"), { role: "super_admin" })
      );

      // /companyCodes/{code}: superAdmin ALLOW, everyone else DENY, write DENY.
      await assertSucceeds(getDoc(doc(saDb, "companyCodes/ACME")));
      await assertFails(getDoc(doc(ownerDb, "companyCodes/ACME")));
      await assertFails(getDoc(doc(cashierDb, "companyCodes/ACME")));
      await assertFails(getDoc(doc(deviceDb, "companyCodes/ACME")));
      await assertFails(getDoc(doc(anonDb, "companyCodes/ACME")));
      await assertFails(
        setDoc(doc(saDb, "companyCodes/NEWCO"), { companyId: CO_A })
      );

      // /users/{uid} and /users/{uid}/companies/{cid}: superAdmin ALLOW, own staff ALLOW,
      // other user DENY, POS device (even matching uid!) DENY, anon DENY, write DENY.
      await assertSucceeds(getDoc(doc(saDb, `users/u-owner-a/companies/${CO_A}`)));
      await assertSucceeds(
        getDoc(doc(ownerDb, `users/u-owner-a/companies/${CO_A}`))
      );
      await assertFails(
        getDoc(doc(cashierDb, `users/u-owner-a/companies/${CO_A}`))
      );
      await assertFails(getDoc(doc(deviceDb, `users/device_${DEV_X}`)));
      await assertFails(
        getDoc(doc(deviceDb, `users/device_${DEV_X}/companies/${CO_A}`))
      );
      await assertFails(
        getDoc(doc(anonDb, `users/u-owner-a/companies/${CO_A}`))
      );
      await assertFails(
        setDoc(doc(ownerDb, `users/u-owner-a/companies/${CO_B}`), {
          roleId: "owner",
        })
      );
    });
  });

  describe("stockMovements filtered ledger queries (TAS2-16)", () => {
    it("allows branch-scoped date/type ledger queries for active inventory callers and denies cross-branch or client writes", async () => {
      const deviceXDb = dbForActor("deviceX");
      const deviceYDb = dbForActor("deviceY");
      const prodId = "01J000000000000000000000P1";
      const fromTs = Timestamp.fromMillis(Date.parse("2026-12-15T00:00:00.000Z"));
      const toTs = Timestamp.fromMillis(Date.parse("2026-12-15T23:59:59.999Z"));

      // Exact query shape used by FirestoreStockMovementsRemoteSource (date + type + limit).
      const allowedQuery = query(
        collection(deviceXDb, `companies/${CO_A}/stockMovements`),
        where("branchId", "==", BRANCH_X),
        where("productId", "==", prodId),
        where("sourceType", "==", "SALE"),
        where("occurredAt", ">=", fromTs),
        where("occurredAt", "<=", toTs),
        orderBy("occurredAt", "desc"),
        limit(51)
      );
      await assertSucceeds(getDocs(allowedQuery));

      // Cross-branch query by deviceY targeting BRANCH_X must be denied.
      const crossBranchQuery = query(
        collection(deviceYDb, `companies/${CO_A}/stockMovements`),
        where("branchId", "==", BRANCH_X),
        where("productId", "==", prodId),
        orderBy("occurredAt", "desc"),
        limit(51)
      );
      await assertFails(getDocs(crossBranchQuery));

      // Client write with forged createdBy must always be denied.
      await assertFails(
        setDoc(doc(deviceXDb, `companies/${CO_A}/stockMovements/forged-1`), {
          branchId: BRANCH_X,
          productId: prodId,
          createdBy: MEM_OWNER,
          quantityMilli: 1000,
        })
      );
    });
  });
});
