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
import { afterAll, beforeAll, beforeEach, describe, it } from "vitest";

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
const MEM_B2 = "01JMEMBER00000000000000005";
const MEM_ALL = "01JMEMBER00000000000000006";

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
    const rules = fs.readFileSync(
      path.resolve(__dirname, "../../../firestore.rules"),
      "utf8"
    );
    testEnv = await initializeTestEnvironment({
      projectId: PROJECT_ID,
      firestore: {
        host: HOST,
        port: PORT,
        rules,
      },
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
      await setDoc(doc(db, `companies/${CO_A}`), { id: CO_A, status: "active" });
      await setDoc(doc(db, `companies/${CO_B}`), { id: CO_B, status: "active" });
      await setDoc(doc(db, `companies/${CO_A}/subscription/current`), { plan: "pro" });
      await setDoc(doc(db, `companies/${CO_A}/counters/devicePrefix`), { nextValue: 3 });
      await setDoc(doc(db, `companies/${CO_A}/auditLogs/a1`), { action: "device.revoke" });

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
        status: "active",
        branchIds: [B1],
        pinHash: "pbkdf2-sha256$100000$x$y",
      });
      await setDoc(doc(db, `companies/${CO_A}/members/${MEM_B2}`), {
        id: MEM_B2,
        status: "active",
        branchIds: [B2],
        pinHash: "pbkdf2-sha256$100000$x$y",
      });
      await setDoc(doc(db, `companies/${CO_A}/members/${MEM_ALL}`), {
        id: MEM_ALL,
        status: "active",
        branchIds: [],
        pinHash: "pbkdf2-sha256$100000$x$y",
      });

      // Module collections (Company A & B)
      await setDoc(doc(db, `companies/${CO_A}/products/p1`), { name: "Sugar" });
      await setDoc(doc(db, `companies/${CO_B}/products/p1`), { name: "Tea" });
      await setDoc(doc(db, `companies/${CO_A}/sales/s1`), { branchId: B1, total: 1500 });
      await setDoc(doc(db, `companies/${CO_A}/sales/s2`), { branchId: B2, total: 2500 });
      await setDoc(doc(db, `companies/${CO_B}/sales/sb1`), { branchId: B1, total: 9900 });
      await setDoc(doc(db, `companies/${CO_A}/stockLevels/${B1}_p1`), { branchId: B1, quantityMilli: 5000 });
      await setDoc(doc(db, `companies/${CO_A}/stockLevels/${B2}_p1`), { branchId: B2, quantityMilli: 3000 });
      await setDoc(doc(db, `companies/${CO_A}/stockTransfers/t1`), { fromBranchId: B1, toBranchId: B2 });
      await setDoc(doc(db, `companies/${CO_A}/purchases/po1`), { branchId: B1 });
      await setDoc(doc(db, `companies/${CO_A}/purchases/po1/items/1`), { quantityMilli: 2000 });
      await setDoc(doc(db, `companies/${CO_A}/purchases/orphan/items/1`), { quantityMilli: 1000 });
      await setDoc(doc(db, `companies/${CO_A}/accountEntries/ae-global`), { customerId: "c1" });
      await setDoc(doc(db, `companies/${CO_A}/accountEntries/ae-b2`), { customerId: "c1", branchId: B2 });
      await setDoc(doc(db, `companies/${CO_A}/expenses/e1`), { branchId: B1, amount: 500 });
      await setDoc(doc(db, `companies/${CO_A}/dailySummaries/${B1}_20261214`), { branchId: B1, total: 10000 });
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

  it("allows super admin read-only access across platform and all companies", async () => {
    const saDb = testEnv.authenticatedContext("sa-1", { sa: true }).firestore();
    await assertSucceeds(getDoc(doc(saDb, "platform/modules")));
    await assertSucceeds(getDoc(doc(saDb, "companyCodes/ACME")));
    await assertSucceeds(getDoc(doc(saDb, `companies/${CO_A}/sales/s1`)));
    await assertSucceeds(getDoc(doc(saDb, `companies/${CO_B}/sales/sb1`)));
  });
});
