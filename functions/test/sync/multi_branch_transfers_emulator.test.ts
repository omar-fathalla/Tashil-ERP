import * as fs from "node:fs";
import * as path from "node:path";
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
  type RulesTestEnvironment,
} from "@firebase/rules-unit-testing";
import { getApps, initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore } from "firebase-admin/firestore";
import { doc, getDoc } from "firebase/firestore";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { computePayloadHash, HASH_VERSION } from "../../src/core/hash";
import { UlidFactory } from "../../src/core/ulid";
import { projectDeviceDocumentCore } from "../../src/projector/projectorEngine";
import {
  callFunction,
  freshIdTokenForUid,
  PROJECT_ID,
  signInWithCustomToken,
} from "../helpers/callable_client";

interface SyncPushResponse {
  serverTimeMs: number;
  results: Array<{
    seq: number;
    status: "created" | "duplicate" | "conflict" | "failed";
    reason?: string;
  }>;
}

const FIRESTORE_HOST_PORT =
  process.env.FIRESTORE_EMULATOR_HOST ?? "127.0.0.1:8080";
const [FS_HOST = "127.0.0.1", FS_PORT_STR = "8080"] =
  FIRESTORE_HOST_PORT.split(":");
const FS_PORT = Number(FS_PORT_STR);

describe("Multi-branch stock isolation, same-branch devices & inter-branch transfers emulator (TAS2-41)", () => {
  const suffix = Date.now();
  const ownerUid = `mb_owner_${suffix}`;
  const ulids = new UlidFactory();

  let companyId = "";
  let branchA = "";
  let branchB = "";
  let ownerMemberId = "";
  let cashierMemberId = "";
  let deviceA1 = "";
  let deviceA2 = "";
  let deviceB1 = "";
  let tokenA1 = "";
  let tokenA2 = "";
  let tokenB1 = "";
  let productId = "";
  let unitId = "";
  let rulesEnv: RulesTestEnvironment;

  const seqByDevice = new Map<string, number>();
  const hashByDevice = new Map<string, string>();

  async function pushOne(options: {
    token: string;
    deviceId: string;
    collection: string;
    docType: string;
    docId: string;
    payload: Record<string, unknown>;
    deviceTimeMs?: number;
  }): Promise<SyncPushResponse> {
    const seq = (seqByDevice.get(options.deviceId) ?? 0) + 1;
    const prevHash = hashByDevice.get(options.deviceId) ?? "";
    const deviceTimeMs = options.deviceTimeMs ?? Date.now();
    const fullPayload: Record<string, unknown> = {
      ...options.payload,
      id: options.docId,
      deviceId: options.deviceId,
      deviceSeq: seq,
      deviceTime: deviceTimeMs,
    };
    const hash = computePayloadHash(fullPayload);
    const callResp = await callFunction<SyncPushResponse>(
      "syncPush",
      {
        docs: [
          {
            seq,
            docType: options.docType,
            collection: options.collection,
            docId: options.docId,
            payload: fullPayload,
            hash,
            prevHash,
            deviceTime: deviceTimeMs,
            hashVersion: HASH_VERSION,
          },
        ],
        deviceNowMs: deviceTimeMs,
      },
      options.token
    );
    const resp = callResp.result!;
    if (resp.results[0]?.status === "created") {
      seqByDevice.set(options.deviceId, seq);
      hashByDevice.set(options.deviceId, hash);
    }
    return resp;
  }

  beforeAll(async () => {
    if (getApps().length === 0) {
      initializeApp({ projectId: PROJECT_ID });
    }
    const adminAuth = getAuth();
    const adminDb = getFirestore();

    await adminAuth.createUser({
      uid: ownerUid,
      email: `${ownerUid}@tashil.test`,
      password: "Password123!",
    });
    const ownerToken = await freshIdTokenForUid(ownerUid);

    const createdCall = await callFunction<{
      companyId: string;
      branchId: string;
      memberId: string;
    }>(
      "createCompany",
      {
        code: `MB${String(suffix).slice(-6)}`,
        legalName: "Multi Branch Trade LLC",
        tradeName: "Tashil Multi-Branch",
        branchName: "الفرع الرئيسي",
        branchCode: "MAIN",
        ownerDisplayName: "صاحب المتجر",
      },
      ownerToken
    );
    expect(createdCall.status).toBe(200);
    const created = createdCall.result!;
    companyId = created.companyId;
    branchA = created.branchId;
    ownerMemberId = created.memberId;

    const refreshedOwnerToken = await freshIdTokenForUid(ownerUid);

    // Create Branch B (second store) via upsertMaster.
    branchB = ulids.next();
    const branchBRes = await callFunction(
      "upsertMaster",
      {
        collection: "branches",
        id: branchB,
        expectedRevision: 0,
        data: {
          name: "فرع المعادي",
          code: "MAADI",
          kind: "store",
          isActive: true,
        },
      },
      refreshedOwnerToken
    );
    expect(branchBRes.status).toBe(200);

    // Create a cashier without `inventory.transfer` permission.
    cashierMemberId = ulids.next();
    const cashierRes = await callFunction(
      "upsertMember",
      {
        memberId: cashierMemberId,
        displayName: "كاشير الفرع",
        roleId: "cashier",
        branchIds: [branchA],
        pin: "5678",
        status: "active",
      },
      refreshedOwnerToken
    );
    expect(cashierRes.status).toBe(200);

    // Create unit + product via upsertMaster.
    unitId = ulids.next();
    const unitRes = await callFunction(
      "upsertMaster",
      {
        collection: "units",
        id: unitId,
        expectedRevision: 0,
        data: { name: "قطعة", decimals: 0 },
      },
      refreshedOwnerToken
    );
    expect(unitRes.status).toBe(200);

    productId = ulids.next();
    const prodRes = await callFunction(
      "upsertMaster",
      {
        collection: "products",
        id: productId,
        expectedRevision: 0,
        data: {
          name: "لبن جهينة 1 لتر",
          baseUnitId: unitId,
          sellingPrice: 4500,
          trackStock: true,
          isActive: true,
        },
      },
      refreshedOwnerToken
    );
    expect(prodRes.status).toBe(200);

    // Activate 2 devices in Branch A (A1, A2) and 1 device in Branch B (B1).
    const actA1Call = await callFunction<{
      deviceId: string;
      customToken: string;
    }>(
      "activateDevice",
      {
        branchId: branchA,
        label: "كاشير 1",
        serialNo: `SUNMI-A1-${suffix}`,
      },
      refreshedOwnerToken
    );
    expect(actA1Call.status).toBe(200);
    const actA1 = actA1Call.result!;
    deviceA1 = actA1.deviceId;
    tokenA1 = await signInWithCustomToken(actA1.customToken);

    const actA2Call = await callFunction<{
      deviceId: string;
      customToken: string;
    }>(
      "activateDevice",
      {
        branchId: branchA,
        label: "كاشير 2",
        serialNo: `SUNMI-A2-${suffix}`,
      },
      refreshedOwnerToken
    );
    expect(actA2Call.status).toBe(200);
    const actA2 = actA2Call.result!;
    deviceA2 = actA2.deviceId;
    tokenA2 = await signInWithCustomToken(actA2.customToken);

    const actB1Call = await callFunction<{
      deviceId: string;
      customToken: string;
    }>(
      "activateDevice",
      {
        branchId: branchB,
        label: "مخزن 1",
        serialNo: `SUNMI-B1-${suffix}`,
      },
      refreshedOwnerToken
    );
    expect(actB1Call.status).toBe(200);
    const actB1 = actB1Call.result!;
    deviceB1 = actB1.deviceId;
    tokenB1 = await signInWithCustomToken(actB1.customToken);

    // Verify branches exist in Firestore.
    expect(
      (await adminDb.doc(`companies/${companyId}/branches/${branchB}`).get())
        .exists
    ).toBe(true);

    const rulesSource = fs.readFileSync(
      path.resolve(__dirname, "../../../firestore.rules"),
      "utf8"
    );
    rulesEnv = await initializeTestEnvironment({
      projectId: PROJECT_ID,
      firestore: {
        host: FS_HOST,
        port: FS_PORT,
        rules: rulesSource,
      },
    });
  }, 60_000);

  afterAll(async () => {
    await rulesEnv?.cleanup();
  });

  it("listCompanyBranches exposes sibling branches to authenticated devices while Firestore rules keep /branches branch-scoped", async () => {
    const dirA1 = (
      await callFunction<{
        branches: Array<{ id: string; name: string; kind: string }>;
      }>("listCompanyBranches", {}, tokenA1)
    ).result!;
    const dirA2 = (
      await callFunction<{
        branches: Array<{ id: string; name: string; kind: string }>;
      }>("listCompanyBranches", {}, tokenA2)
    ).result!;

    expect(dirA1.branches.map((b) => b.id).sort()).toEqual(
      [branchA, branchB].sort()
    );
    expect(dirA2.branches.map((b) => b.id).sort()).toEqual(
      [branchA, branchB].sort()
    );

    // Rules still strictly scope direct `/branches/{id}` reads.
    const claimsA1 = (await getAuth().getUser(`device_${deviceA1}`))
      .customClaims as Record<string, unknown>;
    const devA1Fs = rulesEnv
      .authenticatedContext(`device_${deviceA1}`, claimsA1)
      .firestore();
    await assertSucceeds(
      getDoc(doc(devA1Fs, `companies/${companyId}/branches/${branchA}`))
    );
    await assertFails(
      getDoc(doc(devA1Fs, `companies/${companyId}/branches/${branchB}`))
    );
  });

  it("executes full multi-branch flow: branch stock isolation, Device A1/A2 sharing, TRANSFER_OUT -> TRANSFER_IN short receipt & duplicate lock", async () => {
    const adminDb = getFirestore();

    // 1. Device A1 posts opening balance +50 on Branch A -> projected into
    //    stockLevels/{branchA}_{productId} (Branch B stays absent / 0).
    const openId = ulids.next();
    const openResp = await pushOne({
      token: tokenA1,
      deviceId: deviceA1,
      collection: "openingBalances",
      docType: "opening_balance",
      docId: openId,
      payload: {
        branchId: branchA,
        businessDay: "20261215",
        createdBy: ownerMemberId,
        lines: [
          {
            lineNo: 1,
            productId,
            productName: "لبن جهينة 1 لتر",
            quantityMilli: 50000,
            unitCost: 3800,
          },
        ],
        lineCount: 1,
      },
    });
    expect(openResp.results[0]?.status).toBe("created");

    const openSnap = await adminDb
      .doc(`companies/${companyId}/openingBalances/${openId}`)
      .get();
    const openProj = await projectDeviceDocumentCore(adminDb, {
      companyId,
      collection: "openingBalances",
      docId: openId,
      data: openSnap.data() as Record<string, unknown>,
    });
    expect(["applied", "already_applied"]).toContain(openProj.outcome);

    // Device A2 in Branch A reads the exact same product & Branch A stockLevel
    // via Firestore rules; Device B1 in Branch B is denied Branch A stockLevel.
    const claimsA2 = (await getAuth().getUser(`device_${deviceA2}`))
      .customClaims as Record<string, unknown>;
    const claimsB1 = (await getAuth().getUser(`device_${deviceB1}`))
      .customClaims as Record<string, unknown>;
    const devA2Fs = rulesEnv
      .authenticatedContext(`device_${deviceA2}`, claimsA2)
      .firestore();
    const devB1Fs = rulesEnv
      .authenticatedContext(`device_${deviceB1}`, claimsB1)
      .firestore();

    const prodSnapA2 = await assertSucceeds(
      getDoc(doc(devA2Fs, `companies/${companyId}/products/${productId}`))
    );
    expect(prodSnapA2.exists()).toBe(true);
    const levelA2 = await assertSucceeds(
      getDoc(
        doc(
          devA2Fs,
          `companies/${companyId}/stockLevels/${branchA}_${productId}`
        )
      )
    );
    expect(levelA2.data()?.quantityMilli).toBe(50000);
    await assertFails(
      getDoc(
        doc(
          devB1Fs,
          `companies/${companyId}/stockLevels/${branchA}_${productId}`
        )
      )
    );

    // 2. Unauthorized actor (cashier without `inventory.transfer`) is rejected.
    const forbiddenTransferId = ulids.next();
    const forbiddenResp = await pushOne({
      token: tokenA1,
      deviceId: deviceA1,
      collection: "stockTransfers",
      docType: "stock_transfer",
      docId: forbiddenTransferId,
      payload: {
        transferNo: "TR-BAD-000001",
        branchId: branchA,
        fromBranchId: branchA,
        toBranchId: branchB,
        businessDay: "20261215",
        createdBy: cashierMemberId,
        lines: [
          {
            lineNo: 1,
            productId,
            productName: "لبن جهينة 1 لتر",
            quantityMilli: 10000,
            unitCost: 3800,
          },
        ],
      },
    });
    expect(forbiddenResp.results[0]).toMatchObject({
      status: "failed",
      reason: "inventory_transfer_forbidden",
    });

    // 3. Device A1 sends 20 units from Branch A -> Branch B.
    const transferId = ulids.next();
    const sendResp = await pushOne({
      token: tokenA1,
      deviceId: deviceA1,
      collection: "stockTransfers",
      docType: "stock_transfer",
      docId: transferId,
      payload: {
        transferNo: "TR-A1-000001",
        branchId: branchA,
        fromBranchId: branchA,
        toBranchId: branchB,
        businessDay: "20261215",
        createdBy: ownerMemberId,
        lines: [
          {
            lineNo: 1,
            productId,
            productName: "لبن جهينة 1 لتر",
            quantityMilli: 20000,
            unitCost: 3800,
          },
        ],
        lineCount: 1,
        totalSentMilli: 20000,
        totalCostPiastres: 76000,
      },
    });
    expect(sendResp.results[0]?.status).toBe("created");

    const transferSnap = await adminDb
      .doc(`companies/${companyId}/stockTransfers/${transferId}`)
      .get();
    expect(transferSnap.data()?.updatedAt).toBeDefined();
    const sendProj = await projectDeviceDocumentCore(adminDb, {
      companyId,
      collection: "stockTransfers",
      docId: transferId,
      data: transferSnap.data() as Record<string, unknown>,
    });
    expect(["applied", "already_applied"]).toContain(sendProj.outcome);

    // Branch A stock is now 30,000; Branch B still has NO stockLevel yet.
    const levelAAfterSend = await adminDb
      .doc(`companies/${companyId}/stockLevels/${branchA}_${productId}`)
      .get();
    expect(levelAAfterSend.data()?.quantityMilli).toBe(30000);
    const levelBBeforeReceive = await adminDb
      .doc(`companies/${companyId}/stockLevels/${branchB}_${productId}`)
      .get();
    expect(levelBBeforeReceive.exists).toBe(false);

    // Device B1 can read the incoming transfer via Firestore rules.
    const transferForB1 = await assertSucceeds(
      getDoc(doc(devB1Fs, `companies/${companyId}/stockTransfers/${transferId}`))
    );
    expect(transferForB1.exists()).toBe(true);

    // 4. Device B1 confirms a short receipt (18 received out of 20 sent, 2 short).
    const receiptId = ulids.next();
    const recvResp = await pushOne({
      token: tokenB1,
      deviceId: deviceB1,
      collection: "transferReceipts",
      docType: "transfer_receipt",
      docId: receiptId,
      payload: {
        transferId,
        branchId: branchB,
        fromBranchId: branchA,
        toBranchId: branchB,
        businessDay: "20261215",
        createdBy: ownerMemberId,
        lines: [
          {
            lineNo: 1,
            productId,
            productName: "لبن جهينة 1 لتر",
            sentQuantityMilli: 20000,
            quantityMilli: 18000,
            discrepancyMilli: 2000,
            unitCost: 3800,
          },
        ],
        lineCount: 1,
        totalSentMilli: 20000,
        totalReceivedMilli: 18000,
        totalDiscrepancyMilli: 2000,
      },
    });
    expect(recvResp.results[0]?.status).toBe("created");

    const receiptSnap = await adminDb
      .doc(`companies/${companyId}/transferReceipts/${receiptId}`)
      .get();
    expect(receiptSnap.data()?.updatedAt).toBeDefined();
    const recvProj = await projectDeviceDocumentCore(adminDb, {
      companyId,
      collection: "transferReceipts",
      docId: receiptId,
      data: receiptSnap.data() as Record<string, unknown>,
    });
    expect(["applied", "already_applied"]).toContain(recvProj.outcome);

    // Branch B now holds exactly +18,000; Branch A stays 30,000.
    const levelBAfterReceive = await adminDb
      .doc(`companies/${companyId}/stockLevels/${branchB}_${productId}`)
      .get();
    expect(levelBAfterReceive.data()?.quantityMilli).toBe(18000);
    const levelAFinal = await adminDb
      .doc(`companies/${companyId}/stockLevels/${branchA}_${productId}`)
      .get();
    expect(levelAFinal.data()?.quantityMilli).toBe(30000);

    // 5. Duplicate receipt for the same transferId is rejected by lock!
    const dupReceiptId = ulids.next();
    const dupResp = await pushOne({
      token: tokenB1,
      deviceId: deviceB1,
      collection: "transferReceipts",
      docType: "transfer_receipt",
      docId: dupReceiptId,
      payload: {
        transferId,
        branchId: branchB,
        fromBranchId: branchA,
        toBranchId: branchB,
        businessDay: "20261215",
        createdBy: ownerMemberId,
        lines: [
          {
            lineNo: 1,
            productId,
            productName: "لبن جهينة 1 لتر",
            sentQuantityMilli: 20000,
            quantityMilli: 18000,
            discrepancyMilli: 2000,
            unitCost: 3800,
          },
        ],
      },
    });
    expect(dupResp.results[0]).toMatchObject({
      status: "failed",
      reason: "transfer_already_received",
    });
  }, 60_000);
});
