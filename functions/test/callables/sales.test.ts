import { getApps, initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore } from "firebase-admin/firestore";
import { beforeAll, describe, expect, it } from "vitest";
import { computePayloadHash, HASH_VERSION } from "../../src/core/hash";
import { UlidFactory } from "../../src/core/ulid";
import {
  callFunction,
  freshIdTokenForUid,
  PROJECT_ID,
  signInWithCustomToken,
} from "../helpers/callable_client";

interface SyncPushResponse {
  results: Array<{
    seq: number;
    status: "created" | "duplicate" | "conflict" | "failed";
    reason?: string;
    flags?: string[];
  }>;
}

describe("POS sales & saleReturns via syncPush (Auth + Firestore + Functions Emulators, TAS2-21)", () => {
  const suffix = Date.now();
  const ownerUid = `pos_owner_${suffix}`;
  const ulids = new UlidFactory();
  const prodId = "01J0000000PR0DVCT000000091";

  let companyId = "";
  let branchId = "";
  let ownerMemberId = "";
  let cashierMemberId = "";
  let managerMemberId = "";
  let deviceId = "";
  let devicePrefix = "";
  let deviceToken = "";
  let ownerToken = "";

  let seq = 0;
  let prevHash = "";

  function pushDoc(
    collection: "sales" | "saleReturns",
    docType: string,
    payload: Record<string, unknown>,
    docId: string
  ) {
    const s = ++seq;
    const nowMs = Date.now();
    const fullPayload = {
      ...payload,
      id: docId,
      branchId,
      deviceId,
      deviceSeq: s,
      deviceTime: nowMs,
      businessDay: "20261216",
    };
    const hash = computePayloadHash(fullPayload);
    const item = {
      seq: s,
      collection,
      docType,
      docId,
      payload: fullPayload,
      hash,
      prevHash,
      deviceTime: nowMs,
      hashVersion: HASH_VERSION,
    };
    prevHash = hash;
    return callFunction<SyncPushResponse>(
      "syncPush",
      { docs: [item], deviceNowMs: nowMs },
      deviceToken
    );
  }

  beforeAll(async () => {
    if (getApps().length === 0) {
      initializeApp({ projectId: PROJECT_ID });
    }
    const auth = getAuth();
    await auth.createUser({
      uid: ownerUid,
      email: `${ownerUid}@tashil.test`,
    });
    ownerToken = await freshIdTokenForUid(ownerUid);

    const created = await callFunction<{
      companyId: string;
      branchId: string;
      memberId: string;
    }>(
      "createCompany",
      {
        code: `PS${String(suffix).slice(-6)}`,
        legalName: "شركة تسهيل لنقطة البيع",
        tradeName: "تسهيل POS",
        branchName: "الفرع الرئيسي",
        branchCode: "MAIN",
        ownerDisplayName: "مالك المتجر",
      },
      ownerToken
    );
    expect(created.status).toBe(200);
    companyId = created.result!.companyId;
    branchId = created.result!.branchId;
    ownerMemberId = created.result!.memberId;
    ownerToken = await freshIdTokenForUid(ownerUid);

    // Create a cashier and a manager via upsertMember.
    const cashierRes = await callFunction<{ memberId: string }>(
      "upsertMember",
      {
        companyId,
        displayName: "كاشير الفرع",
        roleId: "cashier",
        branchIds: [branchId],
        pin: "1234",
      },
      ownerToken
    );
    expect(cashierRes.status).toBe(200);
    cashierMemberId = cashierRes.result!.memberId;

    const managerRes = await callFunction<{ memberId: string }>(
      "upsertMember",
      {
        companyId,
        displayName: "مدير الفرع",
        roleId: "manager",
        branchIds: [branchId],
        pin: "5678",
      },
      ownerToken
    );
    expect(managerRes.status).toBe(200);
    managerMemberId = managerRes.result!.memberId;

    const activated = await callFunction<{
      deviceId: string;
      invoicePrefix: string;
      customToken: string;
    }>(
      "activateDevice",
      {
        branchId,
        label: "كاشير POS 1",
        serialNo: `SUNMI-POS-${suffix}`,
      },
      ownerToken
    );
    expect(activated.status).toBe(200);
    deviceId = activated.result!.deviceId;
    devicePrefix = activated.result!.invoicePrefix;
    deviceToken = await signInWithCustomToken(activated.result!.customToken);
  });

  it("enforces cashier discount/override/void boundaries on syncPush and locks double-void atomically", async () => {
    const db = getFirestore();

    // 1) Cashier pushes a clean catalog sale -> created + claims documentNumbers!
    const saleId = ulids.next();
    const invoiceNo = `${devicePrefix}-20261216-0001`;
    const okRes = await pushDoc(
      "sales",
      "sale",
      {
        invoiceNo,
        createdBy: cashierMemberId,
        cashierMemberId,
        customerId: "00000000000000000000000000",
        customerName: "عميل نقدي",
        pricesIncludeVat: true,
        subTotal: 11400,
        discount: 0,
        invoiceDiscount: 0,
        tax: 1400,
        total: 11400,
        paidTotal: 12000,
        changeDue: 600,
        items: [
          {
            lineNo: 1,
            productId: prodId,
            productName: "لبن 1 لتر",
            unitName: "قطعة",
            unitFactorMilli: 1000,
            quantityMilli: 1000,
            baseQuantityMilli: 1000,
            unitPrice: 11400,
            unitCost: 8000,
            costPrice: 8000,
            priceOverridden: false,
            lineDiscount: 0,
            vatRateBp: 1400,
            lineGross: 11400,
            lineNet: 11400,
            lineTax: 1400,
            lineTotal: 11400,
            trackStock: true,
          },
        ],
        payments: [{ lineNo: 1, method: "cash", amount: 12000 }],
      },
      saleId
    );
    expect(okRes.status).toBe(200);
    expect(okRes.result?.results[0]?.status).toBe("created");
    expect(
      (await db.doc(`companies/${companyId}/documentNumbers/${invoiceNo}`).get())
        .data()?.docId
    ).toBe(saleId);

    // 2) Cashier tries to push a discounted sale WITHOUT approvedBy -> FAILED!
    const badDiscId = ulids.next();
    const badDiscRes = await pushDoc(
      "sales",
      "sale",
      {
        invoiceNo: `${devicePrefix}-20261216-0002`,
        createdBy: cashierMemberId,
        cashierMemberId,
        customerId: "00000000000000000000000000",
        customerName: "عميل نقدي",
        pricesIncludeVat: true,
        subTotal: 10000,
        discount: 500,
        invoiceDiscount: 0,
        tax: 0,
        total: 9500,
        paidTotal: 9500,
        changeDue: 0,
        items: [
          {
            lineNo: 1,
            productId: prodId,
            productName: "لبن 1 لتر",
            unitName: "قطعة",
            unitFactorMilli: 1000,
            quantityMilli: 1000,
            baseQuantityMilli: 1000,
            unitPrice: 10000,
            unitCost: 8000,
            costPrice: 8000,
            priceOverridden: false,
            lineDiscount: 500,
            vatRateBp: 0,
            lineGross: 10000,
            lineNet: 9500,
            lineTax: 0,
            lineTotal: 9500,
            trackStock: true,
          },
        ],
        payments: [{ lineNo: 1, method: "cash", amount: 9500 }],
      },
      badDiscId
    );
    expect(badDiscRes.status).toBe(200);
    expect(badDiscRes.result?.results[0]).toMatchObject({
      status: "failed",
      reason: "pos_discount_forbidden",
    });

    // 3) Cashier pushes discounted sale WITH manager approvedBy + below cost
    //    -> created with price_below_cost flag!
    const okDiscId = ulids.next();
    const okDiscRes = await pushDoc(
      "sales",
      "sale",
      {
        invoiceNo: `${devicePrefix}-20261216-0003`,
        createdBy: cashierMemberId,
        cashierMemberId,
        approvedBy: managerMemberId,
        customerId: "00000000000000000000000000",
        customerName: "عميل نقدي",
        pricesIncludeVat: true,
        subTotal: 7000,
        discount: 500,
        invoiceDiscount: 0,
        tax: 0,
        total: 6500,
        paidTotal: 6500,
        changeDue: 0,
        items: [
          {
            lineNo: 1,
            productId: prodId,
            productName: "لبن 1 لتر",
            unitName: "قطعة",
            unitFactorMilli: 1000,
            quantityMilli: 1000,
            baseQuantityMilli: 1000,
            unitPrice: 7000,
            unitCost: 8000,
            costPrice: 8000,
            priceOverridden: true,
            lineDiscount: 500,
            vatRateBp: 0,
            lineGross: 7000,
            lineNet: 6500,
            lineTax: 0,
            lineTotal: 6500,
            trackStock: true,
          },
        ],
        payments: [{ lineNo: 1, method: "cash", amount: 6500 }],
      },
      okDiscId
    );
    expect(okDiscRes.status).toBe(200);
    expect(okDiscRes.result?.results[0]?.status).toBe("created");
    expect(okDiscRes.result?.results[0]?.flags).toContain("price_below_cost");

    // 4) Cashier tries to void sale WITHOUT approvedBy -> FAILED!
    const badVoidId = ulids.next();
    const voidBody = {
      returnNo: `${devicePrefix}-20261216-R-0004`,
      saleId,
      invoiceNo,
      createdBy: cashierMemberId,
      kind: "void",
      restock: true,
      customerId: "00000000000000000000000000",
      customerName: "عميل نقدي",
      pricesIncludeVat: true,
      reason: "إلغاء غير مصرح",
      refundMethod: "cash",
      subTotal: 11400,
      tax: 1400,
      total: 11400,
      items: [
        {
          lineNo: 1,
          saleLineNo: 1,
          productId: prodId,
          productName: "لبن 1 لتر",
          unitName: "قطعة",
          unitFactorMilli: 1000,
          quantityMilli: 1000,
          baseQuantityMilli: 1000,
          unitPrice: 11400,
          unitCost: 8000,
          costPrice: 8000,
          vatRateBp: 1400,
          lineNet: 11400,
          lineTax: 1400,
          lineTotal: 11400,
          trackStock: true,
          restock: true,
        },
      ],
    };
    const badVoidRes = await pushDoc("saleReturns", "sale_return", voidBody, badVoidId);
    expect(badVoidRes.status).toBe(200);
    expect(badVoidRes.result?.results[0]).toMatchObject({
      status: "failed",
      reason: "pos_cancel_forbidden",
    });

    // 5) Owner (or cashier with manager approvedBy) voids sale -> created +
    //    writes saleVoidLocks/{saleId}!
    const okVoidId = ulids.next();
    const okVoidRes = await pushDoc(
      "saleReturns",
      "sale_return",
      {
        ...voidBody,
        returnNo: `${devicePrefix}-20261216-R-0005`,
        createdBy: ownerMemberId,
        reason: "إلغاء معتمد",
      },
      okVoidId
    );
    expect(okVoidRes.status).toBe(200);
    expect(okVoidRes.result?.results[0]?.status).toBe("created");
    expect(
      (await db.doc(`companies/${companyId}/saleVoidLocks/${saleId}`).get())
        .data()?.voidId
    ).toBe(okVoidId);

    // 6) Second void for the same sale -> rejected as sale_already_voided!
    const dupVoidId = ulids.next();
    const dupVoidRes = await pushDoc(
      "saleReturns",
      "sale_return",
      {
        ...voidBody,
        returnNo: `${devicePrefix}-20261216-R-0006`,
        createdBy: ownerMemberId,
        reason: "محاولة إلغاء ثانية",
      },
      dupVoidId
    );
    expect(dupVoidRes.status).toBe(200);
    expect(dupVoidRes.result?.results[0]).toMatchObject({
      status: "failed",
      reason: "sale_already_voided",
    });
  });
});
