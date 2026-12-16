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

    // Seed product doc in Firestore so server-side catalog price check runs.
    await getFirestore()
      .doc(`companies/${companyId}/products/${prodId}`)
      .set({
        id: prodId,
        companyId,
        name: "لبن 1 لتر",
        sellingPrice: 11400,
        costPrice: 8000,
        deletedAt: null,
        revision: 1,
      });
  });

  it("enforces cashier discount/override/void boundaries, forged priceOverridden=false, prefix match, split-payment void refunds, and double-void locks", async () => {
    const db = getFirestore();

    // 1) Cashier pushes a clean split-payment catalog sale -> created + claims documentNumbers!
    //    Total 11400 paid 6000 card + 6000 cash -> changeDue 600.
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
        payments: [
          { lineNo: 1, method: "card", amount: 6000 },
          { lineNo: 2, method: "cash", amount: 6000 },
        ],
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
        subTotal: 11400,
        discount: 500,
        invoiceDiscount: 0,
        tax: 0,
        total: 10900,
        paidTotal: 10900,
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
            unitPrice: 11400,
            unitCost: 8000,
            costPrice: 8000,
            priceOverridden: false,
            lineDiscount: 500,
            vatRateBp: 0,
            lineGross: 11400,
            lineNet: 10900,
            lineTax: 0,
            lineTotal: 10900,
            trackStock: true,
          },
        ],
        payments: [{ lineNo: 1, method: "cash", amount: 10900 }],
      },
      badDiscId
    );
    expect(badDiscRes.status).toBe(200);
    expect(badDiscRes.result?.results[0]).toMatchObject({
      status: "failed",
      reason: "pos_discount_forbidden",
    });

    // 2b) Cashier forges priceOverridden: false with lowered unitPrice (9000 < 11400)
    //     -> server catalog check STILL catches it and rejects with pos_price_override_forbidden!
    const forgedId = ulids.next();
    const forgedRes = await pushDoc(
      "sales",
      "sale",
      {
        invoiceNo: `${devicePrefix}-20261216-0003`,
        createdBy: cashierMemberId,
        cashierMemberId,
        customerId: "00000000000000000000000000",
        customerName: "عميل نقدي",
        pricesIncludeVat: true,
        subTotal: 9000,
        discount: 0,
        invoiceDiscount: 0,
        tax: 0,
        total: 9000,
        paidTotal: 9000,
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
            unitPrice: 9000,
            unitCost: 8000,
            costPrice: 8000,
            priceOverridden: false,
            lineDiscount: 0,
            vatRateBp: 0,
            lineGross: 9000,
            lineNet: 9000,
            lineTax: 0,
            lineTotal: 9000,
            trackStock: true,
          },
        ],
        payments: [{ lineNo: 1, method: "cash", amount: 9000 }],
      },
      forgedId
    );
    expect(forgedRes.status).toBe(200);
    expect(forgedRes.result?.results[0]).toMatchObject({
      status: "failed",
      reason: "pos_price_override_forbidden",
    });

    // 2c) Wrong invoice prefix (POS1 instead of device's reserved prefix) -> FAILED!
    const badPrefixId = ulids.next();
    const badPrefixRes = await pushDoc(
      "sales",
      "sale",
      {
        invoiceNo: "WRONG-20261216-0004",
        createdBy: cashierMemberId,
        cashierMemberId,
        customerId: "00000000000000000000000000",
        customerName: "عميل نقدي",
        pricesIncludeVat: true,
        subTotal: 11400,
        discount: 0,
        invoiceDiscount: 0,
        tax: 0,
        total: 11400,
        paidTotal: 11400,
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
            unitPrice: 11400,
            unitCost: 8000,
            costPrice: 8000,
            priceOverridden: false,
            lineDiscount: 0,
            vatRateBp: 0,
            lineGross: 11400,
            lineNet: 11400,
            lineTax: 0,
            lineTotal: 11400,
            trackStock: true,
          },
        ],
        payments: [{ lineNo: 1, method: "cash", amount: 11400 }],
      },
      badPrefixId
    );
    expect(badPrefixRes.status).toBe(200);
    expect(badPrefixRes.result?.results[0]).toMatchObject({
      status: "failed",
      reason: "sale_invoice_no_mismatch",
    });

    // 3) Cashier pushes discounted sale WITH manager approvedBy + below cost
    //    -> created with price_below_cost flag!
    const okDiscId = ulids.next();
    const okDiscRes = await pushDoc(
      "sales",
      "sale",
      {
        invoiceNo: `${devicePrefix}-20261216-0005`,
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
      returnNo: `${devicePrefix}-20261216-R-0006`,
      saleId,
      invoiceNo,
      createdBy: cashierMemberId,
      kind: "void",
      restock: true,
      customerId: "00000000000000000000000000",
      customerName: "عميل نقدي",
      pricesIncludeVat: true,
      reason: "إلغاء غير مصرح",
      refundMethod: "card",
      refunds: [
        { lineNo: 1, method: "card", amount: 6000 },
        { lineNo: 2, method: "cash", amount: 5400 },
      ],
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

    // 4b) Owner tries to void split sale refunding 100% to card instead of
    //     6000 card + 5400 cash -> rejected with sale_void_refund_split_mismatch!
    const badSplitVoidId = ulids.next();
    const badSplitVoidRes = await pushDoc(
      "saleReturns",
      "sale_return",
      {
        ...voidBody,
        returnNo: `${devicePrefix}-20261216-R-0007`,
        createdBy: ownerMemberId,
        refunds: [{ lineNo: 1, method: "card", amount: 11400 }],
      },
      badSplitVoidId
    );
    expect(badSplitVoidRes.status).toBe(200);
    expect(badSplitVoidRes.result?.results[0]).toMatchObject({
      status: "failed",
      reason: "sale_void_refund_split_mismatch",
    });

    // 5) Owner voids split sale with exact 6000 card + 5400 cash -> created +
    //    writes saleVoidLocks/{saleId}!
    const okVoidId = ulids.next();
    const okVoidRes = await pushDoc(
      "saleReturns",
      "sale_return",
      {
        ...voidBody,
        returnNo: `${devicePrefix}-20261216-R-0008`,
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
        returnNo: `${devicePrefix}-20261216-R-0009`,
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

  it("persists immutable offer revisions on upsertMaster and accepts offline sales against stale/deleted revisions with audit flag (TAS2-38)", async () => {
    const db = getFirestore();
    const offerId = ulids.next();
    const nowMs = Date.now();
    const startsAt = nowMs - 60_000;
    const endsAt = nowMs + 3_600_000;

    // 1) Create offer rev 1 (10% off prodId)
    const createOfferRes = await callFunction<{ revision: number }>(
      "upsertMaster",
      {
        collection: "offers",
        id: offerId,
        expectedRevision: 0,
        data: {
          name: "عرض 10%",
          kind: "percent",
          targetType: "product",
          targetId: prodId,
          discountBp: 1000,
          startsAt,
          endsAt,
          isActive: true,
        },
      },
      ownerToken
    );
    expect(createOfferRes.status).toBe(200);
    expect(createOfferRes.result?.revision).toBe(1);

    const rev1Snap = await db
      .doc(`companies/${companyId}/offers/${offerId}/revisions/1`)
      .get();
    expect(rev1Snap.exists).toBe(true);
    expect(rev1Snap.data()).toMatchObject({
      id: offerId,
      revision: 1,
      discountBp: 1000,
      isActive: true,
      deletedAt: null,
    });

    // 2) Edit offer -> rev 2 (5% off), then soft-delete -> rev 3
    const editOfferRes = await callFunction<{ revision: number }>(
      "upsertMaster",
      {
        collection: "offers",
        id: offerId,
        expectedRevision: 1,
        data: {
          name: "عرض 5%",
          kind: "percent",
          targetType: "product",
          targetId: prodId,
          discountBp: 500,
          startsAt,
          endsAt,
          isActive: true,
        },
      },
      ownerToken
    );
    expect(editOfferRes.status).toBe(200);
    expect(editOfferRes.result?.revision).toBe(2);

    const delOfferRes = await callFunction<{ revision: number }>(
      "upsertMaster",
      {
        collection: "offers",
        id: offerId,
        expectedRevision: 2,
        delete: true,
      },
      ownerToken
    );
    expect(delOfferRes.status).toBe(200);
    expect(delOfferRes.result?.revision).toBe(3);

    // Revision 1 snapshot remains immutable; revision 3 records deletion
    expect(
      (
        await db
          .doc(`companies/${companyId}/offers/${offerId}/revisions/1`)
          .get()
      ).data()?.discountBp
    ).toBe(1000);
    const rev3Data = (
      await db
        .doc(`companies/${companyId}/offers/${offerId}/revisions/3`)
        .get()
    ).data();
    expect(rev3Data?.isActive).toBe(false);
    expect(rev3Data?.deletedAt).not.toBeNull();

    // 3) Offline cashier sale committed with rev 1 (10% off 11400 = 1140)
    //    arrives after offer was edited & deleted -> ACCEPTED with stale flag + audit log!
    const offlineSaleId = ulids.next();
    const offlineSaleRes = await pushDoc(
      "sales",
      "sale",
      {
        invoiceNo: `${devicePrefix}-20261216-0010`,
        createdBy: cashierMemberId,
        cashierMemberId,
        customerId: "00000000000000000000000000",
        customerName: "عميل نقدي",
        pricesIncludeVat: true,
        subTotal: 11400,
        discount: 1140,
        invoiceDiscount: 0,
        tax: 0,
        total: 10260,
        paidTotal: 10260,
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
            unitPrice: 11400,
            unitCost: 8000,
            costPrice: 8000,
            priceOverridden: false,
            lineDiscount: 1140,
            offerId,
            offerName: "عرض 10%",
            offerDiscount: 1140,
            offerRevision: 1,
            vatRateBp: 0,
            lineGross: 11400,
            lineNet: 10260,
            lineTax: 0,
            lineTotal: 10260,
            trackStock: true,
          },
        ],
        payments: [{ lineNo: 1, method: "cash", amount: 10260 }],
      },
      offlineSaleId
    );
    expect(offlineSaleRes.status).toBe(200);
    expect(offlineSaleRes.result?.results[0]?.status).toBe("created");
    expect(offlineSaleRes.result?.results[0]?.flags).toContain(
      "stale_offer_revision"
    );

    const saleSnap = await db
      .doc(`companies/${companyId}/sales/${offlineSaleId}`)
      .get();
    expect(saleSnap.exists).toBe(true);
    expect(saleSnap.data()?.offerVerification).toBe("stale");

    const auditSnap = await db
      .collection(`companies/${companyId}/auditLogs`)
      .where("entityId", "==", offlineSaleId)
      .where("action", "==", "sale.offer_review_flag")
      .get();
    expect(auditSnap.size).toBe(1);
    expect(auditSnap.docs[0]?.data()?.flags).toContain(
      "stale_offer_revision"
    );
  });
});
