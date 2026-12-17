import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
  RulesTestEnvironment,
} from "@firebase/rules-unit-testing";
import {
  collection,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  query,
  setDoc,
  updateDoc,
  where,
} from "firebase/firestore";
import * as fs from "node:fs";
import * as path from "node:path";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";

const PROJECT_ID = process.env.GCLOUD_PROJECT ?? "tashil-erp-dev";
const FIRESTORE_HOST_PORT =
  process.env.FIRESTORE_EMULATOR_HOST ?? "127.0.0.1:8080";
const [HOST = "127.0.0.1", PORT_STR = "8080"] = FIRESTORE_HOST_PORT.split(":");
const PORT = Number(PORT_STR);

const CO_A = "01JCOMPANYA000000000000001";
const CO_B = "01JCOMPANYB000000000000002";
const B1 = "01JBRANCH00000000000000001";
const B2 = "01JBRANCH00000000000000002";
const B3 = "01JBRANCH00000000000000003";
const DEV_ACTIVE = "01JDEVICE00000000000000001";
const DEV_REVOKED = "01JDEVICE00000000000000002";
const MEM_ACTIVE_FALLBACK = "01JMEMBER00000000000000001";
const MEM_DISABLED_FALLBACK = "01JMEMBER00000000000000002";
const MEM_DELETED_FALLBACK = "01JMEMBER00000000000000003";
const MEM_B1 = "01JMEMBER00000000000000004";
const MEM_B1_OTHER = "01JMEMBER00000000000000007";
const MEM_B2 = "01JMEMBER00000000000000005";
const MEM_ALL = "01JMEMBER00000000000000006";
const MEM_MGR_B1 = "01JMEMBER00000000000000008";
const MEM_CUSTOM_HR = "01JMEMBER00000000000000009";
const MEM_CUSTOM_HR_DISABLED = "01JMEMBER00000000000000010";
const MEM_CUSTOM_SETTINGS = "01JMEMBER00000000000000011";
const MEM_CUSTOM_PRICER = "01JMEMBER00000000000000012";
const MEM_CUSTOM_PRICER_DISABLED = "01JMEMBER00000000000000013";

const POS_MODS = [
  "core",
  "sync_admin",
  "products",
  "inventory",
  "cash_shifts",
  "pos",
];

describe("Step 03 multi-tenant firestore.rules (TAS2-31 / TAS2-57)", () => {
  let testEnv: RulesTestEnvironment;

  beforeAll(async () => {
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
  });

  beforeEach(async () => {
    await testEnv.clearFirestore();
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      // Platform & users
      await setDoc(doc(db, "platform/modules"), { count: 12 });
      await setDoc(doc(db, "companyCodes/ACME"), { companyId: CO_A });
      await setDoc(doc(db, "users/u-a"), { displayName: "Owner A" });
      await setDoc(doc(db, `users/u-a/companies/${CO_A}`), { roleId: "owner" });
      await setDoc(doc(db, "users/u-b"), { displayName: "Owner B" });

      // Companies A & B
      await setDoc(doc(db, `companies/${CO_A}`), {
        id: CO_A,
        status: "active",
        permissionsVersion: 1,
      });
      await setDoc(doc(db, `companies/${CO_B}`), {
        id: CO_B,
        status: "active",
        permissionsVersion: 1,
      });
      await setDoc(doc(db, `companies/${CO_A}/subscription/current`), { plan: "pro" });
      await setDoc(doc(db, `companies/${CO_A}/counters/devicePrefix`), { nextValue: 3 });
      await setDoc(doc(db, `companies/${CO_A}/auditLogs/a1`), { action: "device.revoke" });
      await setDoc(doc(db, `companies/${CO_A}/syncDeadLetters/dl1`), {
        docType: "sale",
        branchId: B2,
        reason: "hash_mismatch",
      });
      await setDoc(doc(db, `companies/${CO_A}/projectionFailures/pf1`), {
        docType: "sale",
        reason: "timeout",
      });
      await setDoc(doc(db, `companies/${CO_A}/documentNumbers/dn1`), {
        invoiceNo: "D1-000001",
      });

      // Roles
      await setDoc(doc(db, `companies/${CO_A}/roles/cashier`), {
        id: "cashier",
        permissions: ["pos.sell", "products.view"],
        deletedAt: null,
      });
      await setDoc(doc(db, `companies/${CO_A}/roles/manager`), {
        id: "manager",
        permissions: ["admin.members", "admin.devices", "pos.sell"],
        deletedAt: null,
      });
      await setDoc(doc(db, `companies/${CO_A}/roles/hr_admin`), {
        id: "hr_admin",
        permissions: ["admin.members"],
        deletedAt: null,
      });
      await setDoc(doc(db, `companies/${CO_A}/roles/settings_admin`), {
        id: "settings_admin",
        permissions: ["admin.settings"],
        deletedAt: null,
      });
      await setDoc(doc(db, `companies/${CO_A}/roles/pricer`), {
        id: "pricer",
        permissions: ["products.price_change"],
        deletedAt: null,
      });

      // Branches
      await setDoc(doc(db, `companies/${CO_A}/branches/${B1}`), { id: B1, kind: "store" });
      await setDoc(doc(db, `companies/${CO_A}/branches/${B2}`), { id: B2, kind: "store" });

      // Devices
      await setDoc(doc(db, `companies/${CO_A}/devices/${DEV_ACTIVE}`), {
        id: DEV_ACTIVE,
        branchId: B1,
        status: "active",
      });
      await setDoc(doc(db, `companies/${CO_A}/devices/${DEV_REVOKED}`), {
        id: DEV_REVOKED,
        branchId: B1,
        status: "revoked",
      });

      // Members (including bids-omitted fallback cases & branch-scoped PINs)
      await setDoc(doc(db, `companies/${CO_A}/members/${MEM_ACTIVE_FALLBACK}`), {
        id: MEM_ACTIVE_FALLBACK,
        status: "active",
        deletedAt: null,
        branchIds: [B1],
      });
      await setDoc(doc(db, `companies/${CO_A}/members/${MEM_DISABLED_FALLBACK}`), {
        id: MEM_DISABLED_FALLBACK,
        status: "disabled",
        deletedAt: null,
        branchIds: [B1],
      });
      await setDoc(doc(db, `companies/${CO_A}/members/${MEM_DELETED_FALLBACK}`), {
        id: MEM_DELETED_FALLBACK,
        status: "active",
        deletedAt: 1732722368491,
        branchIds: [B1],
      });
      await setDoc(doc(db, `companies/${CO_A}/members/${MEM_B1}`), {
        id: MEM_B1,
        roleId: "cashier",
        status: "active",
        deletedAt: null,
        branchIds: [B1],
        pinHash: "pbkdf2-sha256$100000$x$y",
      });
      await setDoc(doc(db, `companies/${CO_A}/members/${MEM_B1_OTHER}`), {
        id: MEM_B1_OTHER,
        roleId: "cashier",
        status: "active",
        deletedAt: null,
        branchIds: [B1],
        pinHash: "pbkdf2-sha256$100000$x$z",
      });
      await setDoc(doc(db, `companies/${CO_A}/members/${MEM_B2}`), {
        id: MEM_B2,
        roleId: "cashier",
        status: "active",
        deletedAt: null,
        branchIds: [B2],
        pinHash: "pbkdf2-sha256$100000$x$y",
      });
      await setDoc(doc(db, `companies/${CO_A}/members/${MEM_ALL}`), {
        id: MEM_ALL,
        roleId: "owner",
        status: "active",
        deletedAt: null,
        branchIds: [],
        pinHash: "pbkdf2-sha256$100000$x$y",
      });
      await setDoc(doc(db, `companies/${CO_A}/members/${MEM_MGR_B1}`), {
        id: MEM_MGR_B1,
        roleId: "manager",
        status: "active",
        deletedAt: null,
        branchIds: [B1],
        pinHash: "pbkdf2-sha256$100000$x$m",
      });
      await setDoc(doc(db, `companies/${CO_A}/members/${MEM_CUSTOM_HR}`), {
        id: MEM_CUSTOM_HR,
        roleId: "hr_admin",
        status: "active",
        deletedAt: null,
        branchIds: [B1],
      });
      await setDoc(doc(db, `companies/${CO_A}/members/${MEM_CUSTOM_HR_DISABLED}`), {
        id: MEM_CUSTOM_HR_DISABLED,
        roleId: "hr_admin",
        status: "disabled",
        deletedAt: null,
        branchIds: [B1],
      });
      await setDoc(doc(db, `companies/${CO_A}/members/${MEM_CUSTOM_SETTINGS}`), {
        id: MEM_CUSTOM_SETTINGS,
        roleId: "settings_admin",
        status: "active",
        deletedAt: null,
        branchIds: [B1],
      });
      await setDoc(doc(db, `companies/${CO_A}/members/${MEM_CUSTOM_PRICER}`), {
        id: MEM_CUSTOM_PRICER,
        roleId: "pricer",
        status: "active",
        deletedAt: null,
        branchIds: [B1],
      });
      await setDoc(doc(db, `companies/${CO_A}/members/${MEM_CUSTOM_PRICER_DISABLED}`), {
        id: MEM_CUSTOM_PRICER_DISABLED,
        roleId: "pricer",
        status: "disabled",
        deletedAt: null,
        branchIds: [B1],
      });

      // Module collections (Company A & B)
      await setDoc(doc(db, `companies/${CO_A}/products/p1`), { name: "Sugar" });
      await setDoc(doc(db, `companies/${CO_B}/products/p1`), { name: "Tea" });
      await setDoc(doc(db, `companies/${CO_A}/priceChangeLogs/pcl-global`), {
        id: "pcl-global",
        companyId: CO_A,
        productId: "p1",
        branchId: null,
        productUnitId: null,
        scope: "company_base",
        oldPrice: 4000,
        newPrice: 4200,
        changedBy: MEM_ALL,
        sourceCollection: "products",
        sourceRevision: 2,
      });
      await setDoc(doc(db, `companies/${CO_A}/priceChangeLogs/pcl-b1`), {
        id: "pcl-b1",
        companyId: CO_A,
        productId: "p1",
        branchId: B1,
        productUnitId: null,
        scope: "branch_base",
        oldPrice: 4100,
        newPrice: 4200,
        changedBy: MEM_MGR_B1,
        sourceCollection: "productBranchPrices",
        sourceRevision: 2,
      });
      await setDoc(doc(db, `companies/${CO_A}/priceChangeLogs/pcl-b2`), {
        id: "pcl-b2",
        companyId: CO_A,
        productId: "p1",
        branchId: B2,
        productUnitId: null,
        scope: "branch_base",
        oldPrice: 4200,
        newPrice: 4300,
        changedBy: MEM_ALL,
        sourceCollection: "productBranchPrices",
        sourceRevision: 2,
      });
      await setDoc(doc(db, `companies/${CO_B}/priceChangeLogs/pcl-co-b`), {
        id: "pcl-co-b",
        companyId: CO_B,
        productId: "p1",
        branchId: null,
        productUnitId: null,
        scope: "company_base",
        oldPrice: 1000,
        newPrice: 1200,
        changedBy: MEM_ALL,
        sourceCollection: "products",
        sourceRevision: 2,
      });
      await setDoc(doc(db, `companies/${CO_A}/sales/s1`), { branchId: B1, total: 1500 });
      await setDoc(doc(db, `companies/${CO_A}/sales/s2`), { branchId: B2, total: 2500 });
      await setDoc(doc(db, `companies/${CO_B}/sales/sb1`), { branchId: B1, total: 9900 });
      await setDoc(doc(db, `companies/${CO_A}/offers/off-1`), {
        id: "off-1",
        name: "عرض نهاية الأسبوع",
        branchId: null,
        isActive: true,
        revision: 1,
      });
      await setDoc(doc(db, `companies/${CO_B}/offers/off-b1`), {
        id: "off-b1",
        name: "عرض شركة أخرى",
        branchId: null,
        isActive: true,
        revision: 1,
      });
      await setDoc(doc(db, `companies/${CO_A}/stockLevels/${B1}_p1`), { branchId: B1, quantityMilli: 5000 });
      await setDoc(doc(db, `companies/${CO_A}/stockLevels/${B2}_p1`), { branchId: B2, quantityMilli: 3000 });
      await setDoc(doc(db, `companies/${CO_A}/stockTransfers/t1`), { fromBranchId: B1, toBranchId: B2 });
      await setDoc(doc(db, `companies/${CO_A}/purchases/po1`), { branchId: B1 });
      await setDoc(doc(db, `companies/${CO_A}/purchases/po1/items/1`), { quantityMilli: 2000 });
      await setDoc(doc(db, `companies/${CO_A}/purchases/orphan/items/1`), { quantityMilli: 1000 });
      await setDoc(doc(db, `companies/${CO_A}/purchaseReturns/pr-b1`), { branchId: B1, total: 2000 });
      await setDoc(doc(db, `companies/${CO_A}/purchaseReturns/pr-b2`), { branchId: B2, total: 3000 });
      await setDoc(doc(db, `companies/${CO_B}/purchaseReturns/pr-co-b`), { branchId: B1, total: 1500 });
      await setDoc(doc(db, `companies/${CO_A}/accountEntries/ae-global`), { customerId: "c1" });
      await setDoc(doc(db, `companies/${CO_A}/accountEntries/ae-b2`), { customerId: "c1", branchId: B2 });
      await setDoc(doc(db, `companies/${CO_A}/partyBalances/customer_01JPARTY000000000000000001`), {
        partyType: "customer",
        partyId: "01JPARTY000000000000000001",
        balancePiastres: 12500,
        revision: 1,
      });
      await setDoc(doc(db, `companies/${CO_A}/partyBalances/supplier_01JPARTY000000000000000002`), {
        partyType: "supplier",
        partyId: "01JPARTY000000000000000002",
        balancePiastres: -45000,
        revision: 1,
      });
      await setDoc(doc(db, `companies/${CO_B}/partyBalances/customer_01JPARTY000000000000000003`), {
        partyType: "customer",
        partyId: "01JPARTY000000000000000003",
        balancePiastres: 5000,
        revision: 1,
      });
      await setDoc(doc(db, `companies/${CO_A}/expenses/e1`), { branchId: B1, amount: 500 });
      await setDoc(doc(db, `companies/${CO_A}/dailySummaries/${B1}_20261214`), { branchId: B1, total: 10000 });
      await setDoc(doc(db, `companies/${CO_A}/dailyProductSales/${B1}_20261214_p1`), {
        branchId: B1,
        businessDay: "20261214",
        productId: "p1",
        quantityMilli: 3000,
        revenue: 4500,
      });
      await setDoc(doc(db, `companies/${CO_A}/dailyProductSales/${B2}_20261214_p1`), {
        branchId: B2,
        businessDay: "20261214",
        productId: "p1",
        quantityMilli: 1000,
        revenue: 1500,
      });
      await setDoc(doc(db, `companies/${CO_B}/dailyProductSales/${B1}_20261214_p1`), {
        branchId: B1,
        businessDay: "20261214",
        productId: "p1",
        quantityMilli: 1000,
        revenue: 1000,
      });
      await setDoc(doc(db, `companies/${CO_A}/eta/settings`), { env: "preprod" });
      await setDoc(doc(db, `companies/${CO_A}/unknownCollection/x1`), { secret: true });
    });
  });

  afterAll(async () => {
    await testEnv.cleanup();
  });

  it("denies all unauthenticated reads and writes", async () => {
    const db = testEnv.unauthenticatedContext().firestore();
    await assertFails(getDoc(doc(db, `companies/${CO_A}`)));
    await assertFails(getDoc(doc(db, `companies/${CO_A}/products/p1`)));
    await assertFails(getDoc(doc(db, "users/u-a")));
    await assertFails(setDoc(doc(db, `companies/${CO_A}/products/p2`), { name: "X" }));
  });

  it("denies every client write everywhere (owner, cashier, device, and super admin)", async () => {
    const ownerDb = testEnv
      .authenticatedContext("u-a", {
        cid: CO_A,
        mid: MEM_ALL,
        role: "owner",
        bids: [],
        mods: [...POS_MODS, "credit", "expenses", "reports", "eta"],
        pv: 1,
      })
      .firestore();
    const deviceDb = testEnv
      .authenticatedContext(`device_${DEV_ACTIVE}`, {
        cid: CO_A,
        role: "device",
        did: DEV_ACTIVE,
        bid: B1,
        mods: POS_MODS,
        pv: 1,
      })
      .firestore();
    const saDb = testEnv.authenticatedContext("sa-1", { sa: true }).firestore();

    await assertFails(setDoc(doc(ownerDb, `companies/${CO_A}/products/new`), { name: "X" }));
    await assertFails(updateDoc(doc(ownerDb, `companies/${CO_A}/sales/s1`), { total: 1 }));
    await assertFails(deleteDoc(doc(ownerDb, `companies/${CO_A}/sales/s1`)));
    await assertFails(setDoc(doc(deviceDb, `companies/${CO_A}/sales/new`), { branchId: B1, total: 100 }));
    await assertFails(updateDoc(doc(deviceDb, `companies/${CO_A}/devices/${DEV_ACTIVE}`), { status: "active" }));
    await assertFails(setDoc(doc(saDb, `companies/${CO_A}/products/sa-new`), { name: "SA" }));
    await assertFails(setDoc(doc(saDb, "platform/new"), { a: 1 }));
    await assertFails(setDoc(doc(ownerDb, "users/u-a"), { displayName: "Hacked" }));
  });

  it("enforces strict cross-tenant isolation between Company A and Company B", async () => {
    const ownerADb = testEnv
      .authenticatedContext("u-a", {
        cid: CO_A,
        mid: MEM_ALL,
        role: "owner",
        bids: [],
        mods: POS_MODS,
        pv: 1,
      })
      .firestore();

    await assertSucceeds(getDoc(doc(ownerADb, `companies/${CO_A}`)));
    await assertSucceeds(getDoc(doc(ownerADb, `companies/${CO_A}/products/p1`)));
    await assertSucceeds(getDoc(doc(ownerADb, `companies/${CO_A}/sales/s1`)));

    // Company B data is strictly denied.
    await assertFails(getDoc(doc(ownerADb, `companies/${CO_B}`)));
    await assertFails(getDoc(doc(ownerADb, `companies/${CO_B}/products/p1`)));
    await assertFails(getDoc(doc(ownerADb, `companies/${CO_B}/sales/sb1`)));

    // User profile isolation.
    await assertSucceeds(getDoc(doc(ownerADb, "users/u-a")));
    await assertSucceeds(getDoc(doc(ownerADb, `users/u-a/companies/${CO_A}`)));
    await assertFails(getDoc(doc(ownerADb, "users/u-b")));
    await assertFails(getDoc(doc(ownerADb, "platform/modules")));
    await assertFails(getDoc(doc(ownerADb, `companies/${CO_A}/unknownCollection/x1`)));
  });

  it("blocks reads to disabled modules and permits enabled modules", async () => {
    const cashierNoExpensesDb = testEnv
      .authenticatedContext("u-cashier", {
        cid: CO_A,
        mid: MEM_B1,
        role: "cashier",
        bids: [B1],
        mods: POS_MODS, // expenses, credit, reports, eta NOT enabled
        pv: 1,
      })
      .firestore();

    await assertSucceeds(getDoc(doc(cashierNoExpensesDb, `companies/${CO_A}/sales/s1`)));
    await assertFails(getDoc(doc(cashierNoExpensesDb, `companies/${CO_A}/expenses/e1`)));
    await assertFails(getDoc(doc(cashierNoExpensesDb, `companies/${CO_A}/accountEntries/ae-global`)));
    await assertFails(getDoc(doc(cashierNoExpensesDb, `companies/${CO_A}/dailySummaries/${B1}_20261214`)));
    await assertFails(getDoc(doc(cashierNoExpensesDb, `companies/${CO_A}/eta/settings`)));

    // Enabling credit & expenses via setCompanyModules bumps company permissionsVersion to 2.
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(doc(ctx.firestore(), `companies/${CO_A}`), {
        permissionsVersion: 2,
      });
    });

    const cashierWithCreditDb = testEnv
      .authenticatedContext("u-credit", {
        cid: CO_A,
        mid: MEM_B1,
        role: "cashier",
        bids: [B1],
        mods: [...POS_MODS, "parties", "credit", "expenses"],
        pv: 2,
      })
      .firestore();

    await assertSucceeds(getDoc(doc(cashierWithCreditDb, `companies/${CO_A}/expenses/e1`)));
    await assertSucceeds(getDoc(doc(cashierWithCreditDb, `companies/${CO_A}/accountEntries/ae-global`)));
    await assertFails(getDoc(doc(cashierWithCreditDb, `companies/${CO_A}/accountEntries/ae-b2`)));
  });

  it("enforces branch scope via bids claim and members/{mid} fallback when bids is omitted", async () => {
    const ownerAllBranchesDb = testEnv
      .authenticatedContext("u-owner", {
        cid: CO_A,
        mid: MEM_ALL,
        role: "owner",
        bids: [],
        mods: [...POS_MODS, "receiving", "parties"],
        pv: 1,
      })
      .firestore();

    await assertSucceeds(getDoc(doc(ownerAllBranchesDb, `companies/${CO_A}/sales/s1`)));
    await assertSucceeds(getDoc(doc(ownerAllBranchesDb, `companies/${CO_A}/sales/s2`)));
    await assertSucceeds(getDoc(doc(ownerAllBranchesDb, `companies/${CO_A}/purchases/po1/items/1`)));
    await assertFails(getDoc(doc(ownerAllBranchesDb, `companies/${CO_A}/purchases/orphan/items/1`)));

    const b1ManagerDb = testEnv
      .authenticatedContext("u-mgr-b1", {
        cid: CO_A,
        mid: MEM_B1,
        role: "manager",
        bids: [B1],
        mods: POS_MODS,
        pv: 1,
      })
      .firestore();

    await assertSucceeds(getDoc(doc(b1ManagerDb, `companies/${CO_A}/sales/s1`)));
    await assertFails(getDoc(doc(b1ManagerDb, `companies/${CO_A}/sales/s2`)));
    await assertSucceeds(getDoc(doc(b1ManagerDb, `companies/${CO_A}/stockTransfers/t1`)));

    // Third branch not involved in transfer t1 (B1 -> B2) is denied.
    const b3ManagerDb = testEnv
      .authenticatedContext("u-mgr-b3", {
        cid: CO_A,
        mid: MEM_B1,
        role: "manager",
        bids: [B3],
        mods: POS_MODS,
        pv: 1,
      })
      .firestore();
    await assertFails(getDoc(doc(b3ManagerDb, `companies/${CO_A}/stockTransfers/t1`)));

    // Fallback when `bids` omitted (>20 branches): active member reads B1, denied B2.
    const fallbackActiveDb = testEnv
      .authenticatedContext("u-fb-active", {
        cid: CO_A,
        mid: MEM_ACTIVE_FALLBACK,
        role: "manager",
        mods: POS_MODS,
        pv: 1,
      })
      .firestore();
    await assertSucceeds(getDoc(doc(fallbackActiveDb, `companies/${CO_A}/sales/s1`)));
    await assertFails(getDoc(doc(fallbackActiveDb, `companies/${CO_A}/sales/s2`)));

    // Disabled or soft-deleted member fails fallback check.
    const fallbackDisabledDb = testEnv
      .authenticatedContext("u-fb-disabled", {
        cid: CO_A,
        mid: MEM_DISABLED_FALLBACK,
        role: "manager",
        mods: POS_MODS,
        pv: 1,
      })
      .firestore();
    await assertFails(getDoc(doc(fallbackDisabledDb, `companies/${CO_A}/sales/s1`)));

    const fallbackDeletedDb = testEnv
      .authenticatedContext("u-fb-deleted", {
        cid: CO_A,
        mid: MEM_DELETED_FALLBACK,
        role: "manager",
        mods: POS_MODS,
        pv: 1,
      })
      .firestore();
    await assertFails(getDoc(doc(fallbackDeletedDb, `companies/${CO_A}/sales/s1`)));
  });

  it("restricts active devices to their branch & branch PINs and locks out revoked devices immediately", async () => {
    const activeDevDb = testEnv
      .authenticatedContext(`device_${DEV_ACTIVE}`, {
        cid: CO_A,
        role: "device",
        did: DEV_ACTIVE,
        bid: B1,
        mods: [...POS_MODS, "reports", "eta"],
        pv: 1,
      })
      .firestore();

    // Allowed reads for active device on B1:
    await assertSucceeds(getDoc(doc(activeDevDb, `companies/${CO_A}`)));
    await assertSucceeds(getDoc(doc(activeDevDb, `companies/${CO_A}/products/p1`)));
    await assertSucceeds(getDoc(doc(activeDevDb, `companies/${CO_A}/branches/${B1}`)));
    await assertSucceeds(getDoc(doc(activeDevDb, `companies/${CO_A}/sales/s1`)));
    await assertSucceeds(getDoc(doc(activeDevDb, `companies/${CO_A}/stockLevels/${B1}_p1`)));
    await assertSucceeds(getDoc(doc(activeDevDb, `companies/${CO_A}/devices/${DEV_ACTIVE}`)));
    await assertSucceeds(getDoc(doc(activeDevDb, `companies/${CO_A}/members/${MEM_B1}`)));
    await assertSucceeds(getDoc(doc(activeDevDb, `companies/${CO_A}/members/${MEM_ALL}`)));
    await assertSucceeds(
      getDocs(
        query(
          collection(activeDevDb, `companies/${CO_A}/sales`),
          where("branchId", "==", B1)
        )
      )
    );

    // Device members list queries: Step 05 pull requires two queries
    // (`array-contains` for branch members + `== []` for all-branch staff).
    const branchMembersSnap = await assertSucceeds(
      getDocs(
        query(
          collection(activeDevDb, `companies/${CO_A}/members`),
          where("branchIds", "array-contains", B1)
        )
      )
    );
    expect(branchMembersSnap.docs.map((d) => d.id)).toContain(MEM_B1);
    expect(branchMembersSnap.docs.map((d) => d.id)).not.toContain(MEM_B2);

    const allBranchMembersSnap = await assertSucceeds(
      getDocs(
        query(
          collection(activeDevDb, `companies/${CO_A}/members`),
          where("branchIds", "==", [])
        )
      )
    );
    expect(allBranchMembersSnap.docs.map((d) => d.id)).toContain(MEM_ALL);
    expect(allBranchMembersSnap.docs.map((d) => d.id)).not.toContain(MEM_B2);

    // Unfiltered list query on members is denied for devices.
    await assertFails(
      getDocs(collection(activeDevDb, `companies/${CO_A}/members`))
    );

    // Denied reads for active device on B1: other branch, other branch PINs, other devices, admin/staff docs.
    await assertFails(getDoc(doc(activeDevDb, `companies/${CO_A}/branches/${B2}`)));
    await assertFails(getDoc(doc(activeDevDb, `companies/${CO_A}/sales/s2`)));
    await assertFails(getDoc(doc(activeDevDb, `companies/${CO_A}/stockLevels/${B2}_p1`)));
    await assertFails(getDoc(doc(activeDevDb, `companies/${CO_A}/members/${MEM_B2}`)));
    await assertFails(getDoc(doc(activeDevDb, `companies/${CO_A}/devices/${DEV_REVOKED}`)));
    await assertFails(getDoc(doc(activeDevDb, `companies/${CO_A}/subscription/current`)));
    await assertFails(getDoc(doc(activeDevDb, `companies/${CO_A}/auditLogs/a1`)));
    await assertFails(getDoc(doc(activeDevDb, `companies/${CO_A}/counters/devicePrefix`)));
    await assertFails(getDoc(doc(activeDevDb, `companies/${CO_A}/dailySummaries/${B1}_20261214`)));
    await assertFails(getDoc(doc(activeDevDb, `companies/${CO_A}/eta/settings`)));

    // Revoked device is immediately locked out from operational reads, while still able
    // to read its own device doc so the app can observe revocation cleanly.
    const revokedDevDb = testEnv
      .authenticatedContext(`device_${DEV_REVOKED}`, {
        cid: CO_A,
        role: "device",
        did: DEV_REVOKED,
        bid: B1,
        mods: POS_MODS,
        pv: 1,
      })
      .firestore();

    await assertSucceeds(getDoc(doc(revokedDevDb, `companies/${CO_A}/devices/${DEV_REVOKED}`)));
    await assertFails(getDoc(doc(revokedDevDb, `companies/${CO_A}`)));
    await assertFails(getDoc(doc(revokedDevDb, `companies/${CO_A}/products/p1`)));
    await assertFails(getDoc(doc(revokedDevDb, `companies/${CO_A}/sales/s1`)));
    await assertFails(getDoc(doc(revokedDevDb, `companies/${CO_A}/members/${MEM_B1}`)));
  });

  it("restricts member docs (pinHash) by self, owner, and branch-scoped member admins", async () => {
    const cashierB1Db = testEnv
      .authenticatedContext("u-cashier-b1", {
        cid: CO_A,
        mid: MEM_B1,
        role: "cashier",
        bids: [B1],
        mods: POS_MODS,
        pv: 1,
      })
      .firestore();

    // Cashier scoped to B1 can read their own member doc, but cannot read
    // MEM_B2, the owner's doc (MEM_ALL), or another cashier in B1.
    await assertSucceeds(getDoc(doc(cashierB1Db, `companies/${CO_A}/members/${MEM_B1}`)));
    await assertFails(getDoc(doc(cashierB1Db, `companies/${CO_A}/members/${MEM_B2}`)));
    await assertFails(getDoc(doc(cashierB1Db, `companies/${CO_A}/members/${MEM_ALL}`)));
    await assertFails(getDoc(doc(cashierB1Db, `companies/${CO_A}/members/${MEM_B1_OTHER}`)));
    await assertFails(getDocs(collection(cashierB1Db, `companies/${CO_A}/members`)));

    // Branch-scoped manager (B1) reads B1 members (including via array-contains-any),
    // but cannot read B2 members or the company-wide owner doc.
    const mgrB1Db = testEnv
      .authenticatedContext("u-mgr-b1", {
        cid: CO_A,
        mid: MEM_MGR_B1,
        role: "manager",
        bids: [B1],
        mods: POS_MODS,
        pv: 1,
      })
      .firestore();

    await assertSucceeds(getDoc(doc(mgrB1Db, `companies/${CO_A}/members/${MEM_MGR_B1}`)));
    await assertSucceeds(getDoc(doc(mgrB1Db, `companies/${CO_A}/members/${MEM_B1}`)));
    await assertSucceeds(getDoc(doc(mgrB1Db, `companies/${CO_A}/members/${MEM_B1_OTHER}`)));
    await assertSucceeds(
      getDocs(
        query(
          collection(mgrB1Db, `companies/${CO_A}/members`),
          where("branchIds", "array-contains-any", [B1])
        )
      )
    );
    await assertFails(getDoc(doc(mgrB1Db, `companies/${CO_A}/members/${MEM_B2}`)));
    await assertFails(getDoc(doc(mgrB1Db, `companies/${CO_A}/members/${MEM_ALL}`)));

    // All-branch manager and owner can read every member in the company.
    const mgrAllDb = testEnv
      .authenticatedContext("u-mgr-all", {
        cid: CO_A,
        mid: MEM_MGR_B1,
        role: "manager",
        bids: [],
        mods: POS_MODS,
        pv: 1,
      })
      .firestore();
    const ownerDb = testEnv
      .authenticatedContext("u-owner", {
        cid: CO_A,
        mid: MEM_ALL,
        role: "owner",
        bids: [],
        mods: POS_MODS,
        pv: 1,
      })
      .firestore();

    for (const db of [mgrAllDb, ownerDb]) {
      await assertSucceeds(getDoc(doc(db, `companies/${CO_A}/members/${MEM_B1}`)));
      await assertSucceeds(getDoc(doc(db, `companies/${CO_A}/members/${MEM_B2}`)));
      await assertSucceeds(getDoc(doc(db, `companies/${CO_A}/members/${MEM_ALL}`)));
      await assertSucceeds(getDocs(collection(db, `companies/${CO_A}/members`)));
    }

    // Custom role with `admin.members` permission (`can(cid, 'admin.members')`):
    // active B1 HR admin reads B1 members only; disabled HR admin is denied.
    const hrActiveDb = testEnv
      .authenticatedContext("u-hr", {
        cid: CO_A,
        mid: MEM_CUSTOM_HR,
        role: "hr_admin",
        bids: [B1],
        mods: POS_MODS,
        pv: 1,
      })
      .firestore();
    const hrDisabledDb = testEnv
      .authenticatedContext("u-hr-disabled", {
        cid: CO_A,
        mid: MEM_CUSTOM_HR_DISABLED,
        role: "hr_admin",
        bids: [B1],
        mods: POS_MODS,
        pv: 1,
      })
      .firestore();

    await assertSucceeds(getDoc(doc(hrActiveDb, `companies/${CO_A}/members/${MEM_B1}`)));
    await assertFails(getDoc(doc(hrActiveDb, `companies/${CO_A}/members/${MEM_B2}`)));
    await assertFails(getDoc(doc(hrActiveDb, `companies/${CO_A}/members/${MEM_ALL}`)));
    await assertFails(getDoc(doc(hrDisabledDb, `companies/${CO_A}/members/${MEM_B1}`)));
  });

  it("gates company-wide admin and operational collections to owner/admin roles (denies cashiers and branch-scoped managers)", async () => {
    const adminPaths = [
      `companies/${CO_A}/counters/devicePrefix`,
      `companies/${CO_A}/auditLogs/a1`,
      `companies/${CO_A}/syncDeadLetters/dl1`,
      `companies/${CO_A}/projectionFailures/pf1`,
      `companies/${CO_A}/documentNumbers/dn1`,
    ];
    const subscriptionPath = `companies/${CO_A}/subscription/current`;
    const etaSettingsPath = `companies/${CO_A}/eta/settings`;

    const ownerDb = testEnv
      .authenticatedContext("u-owner", {
        cid: CO_A,
        mid: MEM_ALL,
        role: "owner",
        bids: [],
        mods: [...POS_MODS, "eta"],
        pv: 1,
      })
      .firestore();
    const cashierDb = testEnv
      .authenticatedContext("u-cashier", {
        cid: CO_A,
        mid: MEM_B1,
        role: "cashier",
        bids: [B1],
        mods: [...POS_MODS, "eta"],
        pv: 1,
      })
      .firestore();
    const mgrAllDb = testEnv
      .authenticatedContext("u-mgr-all", {
        cid: CO_A,
        mid: MEM_MGR_B1,
        role: "manager",
        bids: [],
        mods: [...POS_MODS, "eta"],
        pv: 1,
      })
      .firestore();
    const mgrB1Db = testEnv
      .authenticatedContext("u-mgr-b1", {
        cid: CO_A,
        mid: MEM_MGR_B1,
        role: "manager",
        bids: [B1],
        mods: [...POS_MODS, "eta"],
        pv: 1,
      })
      .firestore();
    const settingsAdminDb = testEnv
      .authenticatedContext("u-settings", {
        cid: CO_A,
        mid: MEM_CUSTOM_SETTINGS,
        role: "settings_admin",
        bids: [B1],
        mods: [...POS_MODS, "eta"],
        pv: 1,
      })
      .firestore();

    // Owner: allowed on subscription, all company-wide operational collections, and ETA settings.
    await assertSucceeds(getDoc(doc(ownerDb, subscriptionPath)));
    await assertSucceeds(getDoc(doc(ownerDb, etaSettingsPath)));
    for (const p of adminPaths) {
      await assertSucceeds(getDoc(doc(ownerDb, p)));
    }

    // Cashier: denied on every admin/operational collection and ETA settings.
    await assertFails(getDoc(doc(cashierDb, subscriptionPath)));
    await assertFails(getDoc(doc(cashierDb, etaSettingsPath)));
    for (const p of adminPaths) {
      await assertFails(getDoc(doc(cashierDb, p)));
    }

    // All-branch manager: allowed on operational collections & ETA settings, denied on subscription.
    await assertFails(getDoc(doc(mgrAllDb, subscriptionPath)));
    await assertSucceeds(getDoc(doc(mgrAllDb, etaSettingsPath)));
    for (const p of adminPaths) {
      await assertSucceeds(getDoc(doc(mgrAllDb, p)));
    }

    // Branch-scoped manager (B1): denied on company-wide operational collections & subscription
    // (cannot leak cross-branch dead letters or audit logs).
    await assertFails(getDoc(doc(mgrB1Db, subscriptionPath)));
    for (const p of adminPaths) {
      await assertFails(getDoc(doc(mgrB1Db, p)));
    }

    // Custom role with `admin.settings` permission: allowed on subscription, operational collections, and ETA settings.
    await assertSucceeds(getDoc(doc(settingsAdminDb, subscriptionPath)));
    await assertSucceeds(getDoc(doc(settingsAdminDb, etaSettingsPath)));
    for (const p of adminPaths) {
      await assertSucceeds(getDoc(doc(settingsAdminDb, p)));
    }
  });

  it("allows super admin read-only access across platform and all companies", async () => {
    const saDb = testEnv.authenticatedContext("sa-1", { sa: true }).firestore();
    await assertSucceeds(getDoc(doc(saDb, "platform/modules")));
    await assertSucceeds(getDoc(doc(saDb, "companyCodes/ACME")));
    await assertSucceeds(getDoc(doc(saDb, `companies/${CO_A}/sales/s1`)));
    await assertSucceeds(getDoc(doc(saDb, `companies/${CO_B}/sales/sb1`)));
  });

  it("enforces permissionsVersion (pv) immediately on reads/writes when bumped (TAS2-111)", async () => {
    const staffOldPv = testEnv
      .authenticatedContext("u-mgr-pv", {
        cid: CO_A,
        mid: MEM_MGR_B1,
        role: "manager",
        bids: [B1],
        mods: POS_MODS,
        pv: 1,
      })
      .firestore();
    const deviceOldPv = testEnv
      .authenticatedContext(`device_${DEV_ACTIVE}`, {
        cid: CO_A,
        role: "device",
        did: DEV_ACTIVE,
        bid: B1,
        mods: POS_MODS,
        pv: 1,
      })
      .firestore();
    const missingPv = testEnv
      .authenticatedContext("u-no-pv", {
        cid: CO_A,
        mid: MEM_ALL,
        role: "owner",
        bids: [],
        mods: POS_MODS,
      })
      .firestore();

    // While company permissionsVersion == 1, pv:1 tokens succeed and missing pv fails.
    await assertSucceeds(getDoc(doc(staffOldPv, `companies/${CO_A}/sales/s1`)));
    await assertSucceeds(getDoc(doc(deviceOldPv, `companies/${CO_A}/products/p1`)));
    await assertFails(getDoc(doc(missingPv, `companies/${CO_A}/sales/s1`)));

    // Simulate role change / module change bumping companies/{cid}.permissionsVersion -> 2.
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(doc(ctx.firestore(), `companies/${CO_A}`), {
        permissionsVersion: 2,
      });
    });

    // Old pv:1 tokens (staff + device) are IMMEDIATELY rejected on reads and writes.
    await assertFails(getDoc(doc(staffOldPv, `companies/${CO_A}`)));
    await assertFails(getDoc(doc(staffOldPv, `companies/${CO_A}/sales/s1`)));
    await assertFails(getDoc(doc(staffOldPv, `companies/${CO_A}/members/${MEM_MGR_B1}`)));
    await assertFails(setDoc(doc(staffOldPv, `companies/${CO_A}/sales/s-new`), { branchId: B1 }));
    await assertFails(getDoc(doc(deviceOldPv, `companies/${CO_A}/products/p1`)));
    await assertFails(getDoc(doc(deviceOldPv, `companies/${CO_A}/devices/${DEV_ACTIVE}`)));

    // Fresh pv:2 tokens are immediately allowed; superAdmin still bypasses pv.
    const staffFreshPv = testEnv
      .authenticatedContext("u-mgr-pv-fresh", {
        cid: CO_A,
        mid: MEM_MGR_B1,
        role: "manager",
        bids: [B1],
        mods: POS_MODS,
        pv: 2,
      })
      .firestore();
    const deviceFreshPv = testEnv
      .authenticatedContext(`device_${DEV_ACTIVE}`, {
        cid: CO_A,
        role: "device",
        did: DEV_ACTIVE,
        bid: B1,
        mods: POS_MODS,
        pv: 2,
      })
      .firestore();
    const saDb = testEnv.authenticatedContext("sa-pv", { sa: true }).firestore();

    await assertSucceeds(getDoc(doc(staffFreshPv, `companies/${CO_A}/sales/s1`)));
    await assertSucceeds(getDoc(doc(deviceFreshPv, `companies/${CO_A}/products/p1`)));
    await assertSucceeds(getDoc(doc(saDb, `companies/${CO_A}/sales/s1`)));
  });

  it("enforces parties module, tenant isolation, active device, and read-only rules on partyBalances (TAS2-78)", async () => {
    const custBalPath = `companies/${CO_A}/partyBalances/customer_01JPARTY000000000000000001`;
    const suppBalPath = `companies/${CO_A}/partyBalances/supplier_01JPARTY000000000000000002`;
    const coBBalPath = `companies/${CO_B}/partyBalances/customer_01JPARTY000000000000000003`;

    const activeDeviceWithParties = testEnv
      .authenticatedContext(`device_${DEV_ACTIVE}`, {
        cid: CO_A,
        role: "device",
        did: DEV_ACTIVE,
        bid: B1,
        mods: [...POS_MODS, "parties"],
        pv: 1,
      })
      .firestore();
    const activeDeviceWithoutParties = testEnv
      .authenticatedContext(`device_${DEV_ACTIVE}`, {
        cid: CO_A,
        role: "device",
        did: DEV_ACTIVE,
        bid: B1,
        mods: POS_MODS,
        pv: 1,
      })
      .firestore();
    const revokedDeviceWithParties = testEnv
      .authenticatedContext(`device_${DEV_REVOKED}`, {
        cid: CO_A,
        role: "device",
        did: DEV_REVOKED,
        bid: B1,
        mods: [...POS_MODS, "parties"],
        pv: 1,
      })
      .firestore();
    const staffWithParties = testEnv
      .authenticatedContext("u-cashier-parties", {
        cid: CO_A,
        mid: MEM_B1,
        role: "cashier",
        bids: [B1],
        mods: [...POS_MODS, "parties"],
        pv: 1,
      })
      .firestore();
    const staffWithoutParties = testEnv
      .authenticatedContext("u-cashier-no-parties", {
        cid: CO_A,
        mid: MEM_B1,
        role: "cashier",
        bids: [B1],
        mods: POS_MODS,
        pv: 1,
      })
      .firestore();
    const otherCompanyOwner = testEnv
      .authenticatedContext("u-b-parties", {
        cid: CO_B,
        mid: MEM_ALL,
        role: "owner",
        bids: [],
        mods: [...POS_MODS, "parties"],
        pv: 1,
      })
      .firestore();
    const saDb = testEnv.authenticatedContext("sa-parties", { sa: true }).firestore();
    const unauthDb = testEnv.unauthenticatedContext().firestore();

    // Allowed reads: active device & staff with `parties` module, plus superAdmin.
    await assertSucceeds(getDoc(doc(activeDeviceWithParties, custBalPath)));
    await assertSucceeds(getDoc(doc(activeDeviceWithParties, suppBalPath)));
    const pullSnap = await assertSucceeds(
      getDocs(collection(activeDeviceWithParties, `companies/${CO_A}/partyBalances`))
    );
    expect(pullSnap.size).toBe(2);
    await assertSucceeds(getDoc(doc(staffWithParties, custBalPath)));
    await assertSucceeds(getDoc(doc(staffWithParties, suppBalPath)));
    await assertSucceeds(getDoc(doc(saDb, custBalPath)));

    // Denied reads: missing `parties` module, revoked device, cross-tenant, unauthenticated.
    await assertFails(getDoc(doc(activeDeviceWithoutParties, custBalPath)));
    await assertFails(getDoc(doc(staffWithoutParties, custBalPath)));
    await assertFails(getDoc(doc(revokedDeviceWithParties, custBalPath)));
    await assertFails(getDoc(doc(otherCompanyOwner, custBalPath)));
    await assertFails(getDoc(doc(staffWithParties, coBBalPath)));
    await assertFails(getDoc(doc(activeDeviceWithParties, coBBalPath)));
    await assertFails(getDoc(doc(unauthDb, custBalPath)));

    // Denied direct client writes (create, update, delete) for staff, device, and superAdmin.
    for (const db of [staffWithParties, activeDeviceWithParties, saDb]) {
      await assertFails(
        setDoc(doc(db, `companies/${CO_A}/partyBalances/customer_new`), {
          balancePiastres: 0,
        })
      );
      await assertFails(updateDoc(doc(db, custBalPath), { balancePiastres: 0 }));
      await assertFails(deleteDoc(doc(db, custBalPath)));
    }
  });

  it("enforces products module, role/permission, branch scope, pv, and read-only rules on priceChangeLogs (TAS2-8)", async () => {
    const globalLogPath = `companies/${CO_A}/priceChangeLogs/pcl-global`;
    const b1LogPath = `companies/${CO_A}/priceChangeLogs/pcl-b1`;
    const b2LogPath = `companies/${CO_A}/priceChangeLogs/pcl-b2`;
    const coBLogPath = `companies/${CO_B}/priceChangeLogs/pcl-co-b`;

    const ownerDb = testEnv
      .authenticatedContext("u-owner-pcl", {
        cid: CO_A,
        mid: MEM_ALL,
        role: "owner",
        bids: [],
        mods: POS_MODS,
        pv: 1,
      })
      .firestore();
    const ownerNoProductsDb = testEnv
      .authenticatedContext("u-owner-no-prod", {
        cid: CO_A,
        mid: MEM_ALL,
        role: "owner",
        bids: [],
        mods: ["core", "sync_admin"],
        pv: 1,
      })
      .firestore();
    const ownerStalePvDb = testEnv
      .authenticatedContext("u-owner-stale-pcl", {
        cid: CO_A,
        mid: MEM_ALL,
        role: "owner",
        bids: [],
        mods: POS_MODS,
        pv: 99,
      })
      .firestore();
    const mgrB1Db = testEnv
      .authenticatedContext("u-mgr-b1-pcl", {
        cid: CO_A,
        mid: MEM_MGR_B1,
        role: "manager",
        bids: [B1],
        mods: POS_MODS,
        pv: 1,
      })
      .firestore();
    const pricerActiveDb = testEnv
      .authenticatedContext("u-pricer-pcl", {
        cid: CO_A,
        mid: MEM_CUSTOM_PRICER,
        role: "pricer",
        bids: [B1],
        mods: POS_MODS,
        pv: 1,
      })
      .firestore();
    const pricerDisabledDb = testEnv
      .authenticatedContext("u-pricer-dis-pcl", {
        cid: CO_A,
        mid: MEM_CUSTOM_PRICER_DISABLED,
        role: "pricer",
        bids: [B1],
        mods: POS_MODS,
        pv: 1,
      })
      .firestore();
    const settingsAdminDb = testEnv
      .authenticatedContext("u-settings-pcl", {
        cid: CO_A,
        mid: MEM_CUSTOM_SETTINGS,
        role: "settings_admin",
        bids: [B1],
        mods: POS_MODS,
        pv: 1,
      })
      .firestore();
    const cashierB1Db = testEnv
      .authenticatedContext("u-cashier-pcl", {
        cid: CO_A,
        mid: MEM_B1,
        role: "cashier",
        bids: [B1],
        mods: POS_MODS,
        pv: 1,
      })
      .firestore();
    const activeDeviceDb = testEnv
      .authenticatedContext(`device_${DEV_ACTIVE}`, {
        cid: CO_A,
        role: "device",
        did: DEV_ACTIVE,
        bid: B1,
        mods: POS_MODS,
        pv: 1,
      })
      .firestore();
    const otherCoOwnerDb = testEnv
      .authenticatedContext("u-other-pcl", {
        cid: CO_B,
        mid: MEM_ALL,
        role: "owner",
        bids: [],
        mods: POS_MODS,
        pv: 1,
      })
      .firestore();
    const saDb = testEnv.authenticatedContext("sa-pcl", { sa: true }).firestore();
    const unauthDb = testEnv.unauthenticatedContext().firestore();

    // SuperAdmin & owner: read all logs in Company A (including unfiltered list query).
    await assertSucceeds(getDoc(doc(saDb, globalLogPath)));
    await assertSucceeds(getDoc(doc(saDb, b2LogPath)));
    await assertSucceeds(getDoc(doc(ownerDb, globalLogPath)));
    await assertSucceeds(getDoc(doc(ownerDb, b1LogPath)));
    await assertSucceeds(getDoc(doc(ownerDb, b2LogPath)));
    const allLogsSnap = await assertSucceeds(
      getDocs(collection(ownerDb, `companies/${CO_A}/priceChangeLogs`))
    );
    expect(allLogsSnap.size).toBe(3);

    // Branch-scoped manager, custom `products.price_change` role, and `admin.settings` role:
    // read company-wide (`branchId == null`) and own branch (`B1`) logs; denied other branch (`B2`).
    for (const db of [mgrB1Db, pricerActiveDb, settingsAdminDb]) {
      await assertSucceeds(getDoc(doc(db, globalLogPath)));
      await assertSucceeds(getDoc(doc(db, b1LogPath)));
      await assertFails(getDoc(doc(db, b2LogPath)));
    }
    // Branch-scoped list queries succeed for `branchId == null` and `branchId == B1`, fail for `B2`/unfiltered.
    await assertSucceeds(
      getDocs(
        query(
          collection(mgrB1Db, `companies/${CO_A}/priceChangeLogs`),
          where("branchId", "==", null)
        )
      )
    );
    await assertSucceeds(
      getDocs(
        query(
          collection(mgrB1Db, `companies/${CO_A}/priceChangeLogs`),
          where("branchId", "==", B1)
        )
      )
    );
    await assertFails(
      getDocs(
        query(
          collection(mgrB1Db, `companies/${CO_A}/priceChangeLogs`),
          where("branchId", "==", B2)
        )
      )
    );
    await assertFails(
      getDocs(collection(mgrB1Db, `companies/${CO_A}/priceChangeLogs`))
    );

    // Denied reads: cashier, disabled custom pricer, POS device, missing `products` module,
    // stale `pv`, cross-tenant (`CO_B`), and unauthenticated.
    for (const db of [
      cashierB1Db,
      pricerDisabledDb,
      activeDeviceDb,
      ownerNoProductsDb,
      ownerStalePvDb,
      otherCoOwnerDb,
      unauthDb,
    ]) {
      await assertFails(getDoc(doc(db, globalLogPath)));
      await assertFails(getDoc(doc(db, b1LogPath)));
    }
    await assertFails(getDoc(doc(ownerDb, coBLogPath)));

    // Denied direct client writes (create, update, delete) for owner, pricer, device, and superAdmin.
    for (const db of [ownerDb, pricerActiveDb, activeDeviceDb, saDb]) {
      await assertFails(
        setDoc(doc(db, `companies/${CO_A}/priceChangeLogs/pcl-new`), {
          branchId: null,
          newPrice: 1,
        })
      );
      await assertFails(updateDoc(doc(db, globalLogPath), { newPrice: 1 }));
      await assertFails(deleteDoc(doc(db, globalLogPath)));
    }
  });

  it("enforces receiving module, branch scope, tenant isolation, active device, and read-only rules on purchaseReturns", async () => {
    const b1Path = `companies/${CO_A}/purchaseReturns/pr-b1`;
    const b2Path = `companies/${CO_A}/purchaseReturns/pr-b2`;
    const coBPath = `companies/${CO_B}/purchaseReturns/pr-co-b`;
    const receivingMods = [...POS_MODS, "parties", "receiving"];

    const b1StaffWithReceiving = testEnv
      .authenticatedContext("u-pr-b1", {
        cid: CO_A,
        mid: MEM_B1,
        role: "cashier",
        bids: [B1],
        mods: receivingMods,
        pv: 1,
      })
      .firestore();
    const b1StaffWithoutReceiving = testEnv
      .authenticatedContext("u-pr-no-rec", {
        cid: CO_A,
        mid: MEM_B1,
        role: "cashier",
        bids: [B1],
        mods: POS_MODS,
        pv: 1,
      })
      .firestore();
    const activeDeviceWithReceiving = testEnv
      .authenticatedContext(`device_${DEV_ACTIVE}`, {
        cid: CO_A,
        role: "device",
        did: DEV_ACTIVE,
        bid: B1,
        mods: receivingMods,
        pv: 1,
      })
      .firestore();
    const revokedDeviceWithReceiving = testEnv
      .authenticatedContext(`device_${DEV_REVOKED}`, {
        cid: CO_A,
        role: "device",
        did: DEV_REVOKED,
        bid: B1,
        mods: receivingMods,
        pv: 1,
      })
      .firestore();
    const otherCoOwner = testEnv
      .authenticatedContext("u-pr-co-b", {
        cid: CO_B,
        mid: MEM_ALL,
        role: "owner",
        bids: [],
        mods: receivingMods,
        pv: 1,
      })
      .firestore();
    const saDb = testEnv.authenticatedContext("sa-pr", { sa: true }).firestore();
    const unauthDb = testEnv.unauthenticatedContext().firestore();

    // Allowed reads: same company + assigned branch + `receiving` module (staff & active device), plus superAdmin.
    await assertSucceeds(getDoc(doc(b1StaffWithReceiving, b1Path)));
    await assertSucceeds(
      getDocs(
        query(
          collection(b1StaffWithReceiving, `companies/${CO_A}/purchaseReturns`),
          where("branchId", "==", B1)
        )
      )
    );
    await assertSucceeds(getDoc(doc(activeDeviceWithReceiving, b1Path)));
    await assertSucceeds(getDoc(doc(saDb, b1Path)));
    await assertSucceeds(getDoc(doc(saDb, b2Path)));

    // Denied reads: wrong branch, missing `receiving` module, revoked device, cross-tenant, unauthenticated.
    await assertFails(getDoc(doc(b1StaffWithReceiving, b2Path)));
    await assertFails(getDoc(doc(activeDeviceWithReceiving, b2Path)));
    await assertFails(getDoc(doc(b1StaffWithoutReceiving, b1Path)));
    await assertFails(getDoc(doc(revokedDeviceWithReceiving, b1Path)));
    await assertFails(getDoc(doc(otherCoOwner, b1Path)));
    await assertFails(getDoc(doc(b1StaffWithReceiving, coBPath)));
    await assertFails(getDoc(doc(unauthDb, b1Path)));

    // Denied direct client writes (create, update, delete) for staff, device, and superAdmin.
    for (const db of [b1StaffWithReceiving, activeDeviceWithReceiving, saDb]) {
      await assertFails(
        setDoc(doc(db, `companies/${CO_A}/purchaseReturns/pr-new`), {
          branchId: B1,
          total: 100,
        })
      );
      await assertFails(updateDoc(doc(db, b1Path), { total: 1 }));
      await assertFails(deleteDoc(doc(db, b1Path)));
    }
  });

  it("enforces pos module, tenant isolation, active device, pv, and read-only rules on offers (TAS2-38)", async () => {
    const offerPath = `companies/${CO_A}/offers/off-1`;
    const coBOfferPath = `companies/${CO_B}/offers/off-b1`;
    const modsWithoutPos = POS_MODS.filter((m) => m !== "pos");

    const staffWithPos = testEnv
      .authenticatedContext("u-off-staff", {
        cid: CO_A,
        mid: MEM_B1,
        role: "cashier",
        bids: [B1],
        mods: POS_MODS,
        pv: 1,
      })
      .firestore();
    const staffWithoutPos = testEnv
      .authenticatedContext("u-off-no-pos", {
        cid: CO_A,
        mid: MEM_B1,
        role: "cashier",
        bids: [B1],
        mods: modsWithoutPos,
        pv: 1,
      })
      .firestore();
    const staffStalePv = testEnv
      .authenticatedContext("u-off-stale-pv", {
        cid: CO_A,
        mid: MEM_B1,
        role: "cashier",
        bids: [B1],
        mods: POS_MODS,
        pv: 99,
      })
      .firestore();
    const activeDeviceWithPos = testEnv
      .authenticatedContext(`device_${DEV_ACTIVE}`, {
        cid: CO_A,
        role: "device",
        did: DEV_ACTIVE,
        bid: B1,
        mods: POS_MODS,
        pv: 1,
      })
      .firestore();
    const activeDeviceWithoutPos = testEnv
      .authenticatedContext(`device_${DEV_ACTIVE}`, {
        cid: CO_A,
        role: "device",
        did: DEV_ACTIVE,
        bid: B1,
        mods: modsWithoutPos,
        pv: 1,
      })
      .firestore();
    const activeDeviceStalePv = testEnv
      .authenticatedContext(`device_${DEV_ACTIVE}`, {
        cid: CO_A,
        role: "device",
        did: DEV_ACTIVE,
        bid: B1,
        mods: POS_MODS,
        pv: 99,
      })
      .firestore();
    const revokedDeviceWithPos = testEnv
      .authenticatedContext(`device_${DEV_REVOKED}`, {
        cid: CO_A,
        role: "device",
        did: DEV_REVOKED,
        bid: B1,
        mods: POS_MODS,
        pv: 1,
      })
      .firestore();
    const otherCoOwner = testEnv
      .authenticatedContext("u-off-co-b", {
        cid: CO_B,
        mid: MEM_ALL,
        role: "owner",
        bids: [],
        mods: POS_MODS,
        pv: 1,
      })
      .firestore();
    const saDb = testEnv.authenticatedContext("sa-off", { sa: true }).firestore();
    const unauthDb = testEnv.unauthenticatedContext().firestore();

    // Allowed reads: active staff & active POS device with `pos` module & valid `pv`
    // (both single-doc get and unfiltered companyCollection pull query), plus superAdmin.
    await assertSucceeds(getDoc(doc(staffWithPos, offerPath)));
    await assertSucceeds(getDoc(doc(activeDeviceWithPos, offerPath)));
    const pullSnap = await assertSucceeds(
      getDocs(collection(activeDeviceWithPos, `companies/${CO_A}/offers`))
    );
    expect(pullSnap.size).toBe(1);
    await assertSucceeds(getDoc(doc(saDb, offerPath)));

    // Denied reads: missing `pos` module, revoked device, cross-tenant, stale `pv`, unauthenticated.
    for (const db of [
      staffWithoutPos,
      activeDeviceWithoutPos,
      revokedDeviceWithPos,
      otherCoOwner,
      staffStalePv,
      activeDeviceStalePv,
      unauthDb,
    ]) {
      await assertFails(getDoc(doc(db, offerPath)));
    }
    await assertFails(getDoc(doc(staffWithPos, coBOfferPath)));
    await assertFails(getDoc(doc(activeDeviceWithPos, coBOfferPath)));

    // Denied direct client writes (create, update, delete) for staff, device, and superAdmin.
    for (const db of [staffWithPos, activeDeviceWithPos, saDb]) {
      await assertFails(
        setDoc(doc(db, `companies/${CO_A}/offers/off-new`), {
          name: "Tampered",
          isActive: true,
        })
      );
      await assertFails(updateDoc(doc(db, offerPath), { isActive: false }));
      await assertFails(deleteDoc(doc(db, offerPath)));
    }
  });

  it("enforces reports module, staff-only, branch scope, tenant isolation, pv, and read-only rules on dailyProductSales (TAS2-28)", async () => {
    const b1Path = `companies/${CO_A}/dailyProductSales/${B1}_20261214_p1`;
    const b2Path = `companies/${CO_A}/dailyProductSales/${B2}_20261214_p1`;
    const coBPath = `companies/${CO_B}/dailyProductSales/${B1}_20261214_p1`;
    const reportsMods = [...POS_MODS, "reports"];

    const ownerWithReports = testEnv
      .authenticatedContext("u-dps-owner", {
        cid: CO_A,
        mid: MEM_ALL,
        role: "owner",
        bids: [],
        mods: reportsMods,
        pv: 1,
      })
      .firestore();
    const ownerStalePv = testEnv
      .authenticatedContext("u-dps-stale-pv", {
        cid: CO_A,
        mid: MEM_ALL,
        role: "owner",
        bids: [],
        mods: reportsMods,
        pv: 99,
      })
      .firestore();
    const b1StaffWithReports = testEnv
      .authenticatedContext("u-dps-b1", {
        cid: CO_A,
        mid: MEM_MGR_B1,
        role: "manager",
        bids: [B1],
        mods: reportsMods,
        pv: 1,
      })
      .firestore();
    const b1StaffWithoutReports = testEnv
      .authenticatedContext("u-dps-no-rep", {
        cid: CO_A,
        mid: MEM_MGR_B1,
        role: "manager",
        bids: [B1],
        mods: POS_MODS,
        pv: 1,
      })
      .firestore();
    const activeDeviceWithReports = testEnv
      .authenticatedContext(`device_${DEV_ACTIVE}`, {
        cid: CO_A,
        role: "device",
        did: DEV_ACTIVE,
        bid: B1,
        mods: reportsMods,
        pv: 1,
      })
      .firestore();
    const otherCoOwner = testEnv
      .authenticatedContext("u-dps-co-b", {
        cid: CO_B,
        mid: MEM_ALL,
        role: "owner",
        bids: [],
        mods: reportsMods,
        pv: 1,
      })
      .firestore();
    const saDb = testEnv.authenticatedContext("sa-dps", { sa: true }).firestore();
    const unauthDb = testEnv.unauthenticatedContext().firestore();

    // Allowed reads: owner (all branches + unfiltered query), branch-scoped staff (assigned branch only), superAdmin.
    await assertSucceeds(getDoc(doc(ownerWithReports, b1Path)));
    await assertSucceeds(getDoc(doc(ownerWithReports, b2Path)));
    const ownerAllSnap = await assertSucceeds(
      getDocs(collection(ownerWithReports, `companies/${CO_A}/dailyProductSales`))
    );
    expect(ownerAllSnap.size).toBe(2);
    await assertSucceeds(getDoc(doc(b1StaffWithReports, b1Path)));
    await assertSucceeds(
      getDocs(
        query(
          collection(b1StaffWithReports, `companies/${CO_A}/dailyProductSales`),
          where("branchId", "==", B1)
        )
      )
    );
    await assertSucceeds(getDoc(doc(saDb, b1Path)));
    await assertSucceeds(getDoc(doc(saDb, b2Path)));

    // Denied reads: wrong branch, unfiltered query for branch-scoped staff, missing `reports` module,
    // POS device (even active with `reports` module), stale `pv`, cross-tenant, unauthenticated.
    await assertFails(getDoc(doc(b1StaffWithReports, b2Path)));
    await assertFails(
      getDocs(collection(b1StaffWithReports, `companies/${CO_A}/dailyProductSales`))
    );
    for (const db of [
      b1StaffWithoutReports,
      activeDeviceWithReports,
      ownerStalePv,
      otherCoOwner,
      unauthDb,
    ]) {
      await assertFails(getDoc(doc(db, b1Path)));
    }
    await assertFails(getDoc(doc(ownerWithReports, coBPath)));

    // Denied direct client writes (create, update, delete) for owner, staff, device, and superAdmin.
    for (const db of [ownerWithReports, b1StaffWithReports, activeDeviceWithReports, saDb]) {
      await assertFails(
        setDoc(doc(db, `companies/${CO_A}/dailyProductSales/${B1}_20261215_p1`), {
          branchId: B1,
          revenue: 100,
        })
      );
      await assertFails(updateDoc(doc(db, b1Path), { revenue: 1 }));
      await assertFails(deleteDoc(doc(db, b1Path)));
    }
  });
});
