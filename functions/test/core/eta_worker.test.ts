import { getApps, initializeApp } from "firebase-admin/app";
import { FieldValue, getFirestore, Timestamp } from "firebase-admin/firestore";
import { beforeAll, describe, expect, it } from "vitest";
import {
  createSecretManagerLoader,
  EtaAuthClient,
  EtaAuthError,
  SECRET_MANAGER_REF_REGEX,
  type EtaHttpResponse,
  type EtaHttpTransport,
  type SecretLoader,
} from "../../src/core/etaAuth";
import { EtaApiError, EtaReceiptApiClient } from "../../src/core/etaClient";
import {
  enqueueEtaDocumentForSale,
  processEtaQueueCore,
  processEtaQueueForCompany,
  retryEtaDocumentCore,
  sanitizeEtaInternalId,
  upsertEtaSettingsCore,
} from "../../src/core/etaWorkerCore";
import { nextUlid } from "../../src/core/ulid";

const PROJECT_ID = process.env.GCLOUD_PROJECT ?? "tashil-erp-dev";

interface RecordedRequest {
  url: string;
  method: "GET" | "POST";
  headers: Readonly<Record<string, string>>;
  body?: string;
}

class MockEtaTransport implements EtaHttpTransport {
  readonly requests: RecordedRequest[] = [];
  private handlers: Array<
    (req: RecordedRequest) => EtaHttpResponse | Promise<EtaHttpResponse>
  > = [];

  queue(
    handler: (req: RecordedRequest) => EtaHttpResponse | Promise<EtaHttpResponse>
  ): void {
    this.handlers.push(handler);
  }

  async request(params: {
    readonly url: string;
    readonly method: "GET" | "POST";
    readonly headers: Readonly<Record<string, string>>;
    readonly body?: string;
  }): Promise<EtaHttpResponse> {
    const rec: RecordedRequest = {
      url: params.url,
      method: params.method,
      headers: params.headers,
      body: params.body,
    };
    this.requests.push(rec);
    const handler = this.handlers.shift();
    if (!handler) {
      throw new Error(`Unexpected HTTP call: ${params.method} ${params.url}`);
    }
    return handler(rec);
  }
}

const VALID_CLIENT_SECRET_REF =
  "projects/tashil-erp-dev/secrets/eta-client-secret/versions/1";
const VALID_PSK_REF =
  "projects/tashil-erp-dev/secrets/eta-pos-psk-sunmi01/versions/1";

function createFakeSecretLoader(): SecretLoader {
  return {
    async loadSecret(ref: string): Promise<string> {
      if (!SECRET_MANAGER_REF_REGEX.test(ref)) {
        throw new Error(`Invalid ref: ${ref}`);
      }
      if (ref.includes("client-secret")) return "fake-eta-client-secret";
      return "fake-pos-preshared-key";
    },
  };
}

describe("ETA Auth, Client & Worker Core (TAS2-42)", () => {
  beforeAll(() => {
    if (getApps().length === 0) {
      initializeApp({ projectId: PROJECT_ID });
    }
  });

  async function seedCompanyAndAdmin() {
    const db = getFirestore();
    const companyId = nextUlid();
    const branchId = nextUlid();
    const deviceId = nextUlid();
    const memberId = nextUlid();
    const uid = `uid-${memberId}`;

    await db.doc(`companies/${companyId}`).set({
      id: companyId,
      tradeName: "Tashil Test Store",
      status: "active",
      permissionsVersion: 1,
    });
    await db.doc(`companies/${companyId}/modules/core`).set({
      id: "core",
      enabled: true,
    });
    await db.doc(`companies/${companyId}/modules/eta`).set({
      id: "eta",
      enabled: true,
    });
    await db.doc(`companies/${companyId}/branches/${branchId}`).set({
      id: branchId,
      code: "0",
      etaBranchId: "0",
      name: "Main Branch",
      address: {
        country: "EG",
        governorate: "Cairo",
        regionCity: "Nasr City",
        street: "Abbas El Akkad St",
        buildingNumber: "12",
      },
    });
    await db.doc(`companies/${companyId}/members/${memberId}`).set({
      id: memberId,
      uid,
      companyId,
      roleId: "owner",
      branchIds: [branchId],
      status: "active",
    });

    const auth = {
      uid,
      token: {
        cid: companyId,
        mid: memberId,
        role: "owner",
        bids: [branchId],
        mods: ["pos", "inventory", "eta"],
        pv: 1,
      },
    };

    return { db, companyId, branchId, deviceId, memberId, uid, auth };
  }

  it("caches POS OAuth tokens, supports forceRefresh, and maps HTTP failures cleanly", async () => {
    let clock = Date.UTC(2026, 11, 17, 10, 0, 0);
    const transport = new MockEtaTransport();
    const authClient = new EtaAuthClient(
      createFakeSecretLoader(),
      transport,
      () => clock
    );

    transport.queue(() => ({
      status: 200,
      body: JSON.stringify({ access_token: "tok-1", expires_in: 3600 }),
    }));
    const t1 = await authClient.getPosAccessToken({
      companyId: "c1",
      deviceId: "d1",
      environment: "preprod",
      clientId: "cid-1",
      clientSecretRef: VALID_CLIENT_SECRET_REF,
      posSerial: "V3-001",
      posOsVersion: "Android 13",
      posModelFramework: "1",
      presharedKeyRef: VALID_PSK_REF,
    });
    expect(t1).toBe("tok-1");
    expect(transport.requests).toHaveLength(1);
    expect(transport.requests[0]!.headers.posserial).toBe("V3-001");
    expect(transport.requests[0]!.headers.presharedkey).toBe(
      "fake-pos-preshared-key"
    );

    // Cache hit within TTL - 5m buffer.
    const t2 = await authClient.getPosAccessToken({
      companyId: "c1",
      deviceId: "d1",
      environment: "preprod",
      clientId: "cid-1",
      clientSecretRef: VALID_CLIENT_SECRET_REF,
      posSerial: "V3-001",
      posOsVersion: "Android 13",
      posModelFramework: "1",
      presharedKeyRef: VALID_PSK_REF,
    });
    expect(t2).toBe("tok-1");
    expect(transport.requests).toHaveLength(1);

    // Forced refresh (Late Submission Request flow) bypasses cache.
    transport.queue(() => ({
      status: 200,
      body: JSON.stringify({ access_token: "tok-2", expires_in: 3600 }),
    }));
    const t3 = await authClient.getPosAccessToken({
      companyId: "c1",
      deviceId: "d1",
      environment: "preprod",
      clientId: "cid-1",
      clientSecretRef: VALID_CLIENT_SECRET_REF,
      posSerial: "V3-001",
      posOsVersion: "Android 13",
      posModelFramework: "1",
      presharedKeyRef: VALID_PSK_REF,
      forceRefresh: true,
    });
    expect(t3).toBe("tok-2");
    expect(transport.requests).toHaveLength(2);

    // Clear cache and verify non-retryable 400 vs retryable 503 vs missing access_token.
    authClient.clearCache("c1", "d1");
    transport.queue(() => ({ status: 400, body: '{"error":"invalid_client"}' }));
    await expect(
      authClient.getPosAccessToken({
        companyId: "c1",
        deviceId: "d1",
        environment: "preprod",
        clientId: "cid-1",
        clientSecretRef: VALID_CLIENT_SECRET_REF,
        posSerial: "V3-001",
        posOsVersion: "Android 13",
        posModelFramework: "1",
        presharedKeyRef: VALID_PSK_REF,
      })
    ).rejects.toMatchObject({ name: "EtaAuthError", retryable: false, statusCode: 400 });

    transport.queue(() => ({ status: 503, body: "unavailable" }));
    await expect(
      authClient.getPosAccessToken({
        companyId: "c1",
        deviceId: "d1",
        environment: "preprod",
        clientId: "cid-1",
        clientSecretRef: VALID_CLIENT_SECRET_REF,
        posSerial: "V3-001",
        posOsVersion: "Android 13",
        posModelFramework: "1",
        presharedKeyRef: VALID_PSK_REF,
      })
    ).rejects.toBeInstanceOf(EtaAuthError);

    transport.queue(() => ({ status: 200, body: "{}" }));
    await expect(
      authClient.getPosAccessToken({
        companyId: "c1",
        deviceId: "d1",
        environment: "preprod",
        clientId: "cid-1",
        clientSecretRef: VALID_CLIENT_SECRET_REF,
        posSerial: "V3-001",
        posOsVersion: "Android 13",
        posModelFramework: "1",
        presharedKeyRef: VALID_PSK_REF,
      })
    ).rejects.toMatchObject({ statusCode: 502, retryable: true });

    // Secret Manager loader validates ref format before calling ADC.
    const smLoader = createSecretManagerLoader(transport);
    await expect(smLoader.loadSecret("raw-secret-not-allowed")).rejects.toThrow(
      /Invalid Secret Manager/
    );
    clock += 1000;
    authClient.clearCache();
  });

  it("validates EtaReceiptApiClient batch size and HTTP error classification", async () => {
    const transport = new MockEtaTransport();
    const api = new EtaReceiptApiClient(transport);

    await expect(
      api.submitPosBatch({
        environment: "preprod",
        accessToken: "t",
        receipts: [],
      })
    ).rejects.toThrow(/1\.\.100/);

    transport.queue(() => ({ status: 429, body: "rate limited" }));
    await expect(
      api.submitPosBatch({
        environment: "preprod",
        accessToken: "t",
        receipts: [{ receiptNumber: "R1", uuid: "u1", receiptJson: "{}" }],
      })
    ).rejects.toMatchObject({ statusCode: 429, retryable: true });

    transport.queue(() => ({ status: 400, body: "bad schema" }));
    await expect(
      api.getSubmissionDetails({
        environment: "preprod",
        accessToken: "t",
        submissionId: "sub-1",
      })
    ).rejects.toBeInstanceOf(EtaApiError);
  });

  it("rejects raw secrets in upsertEtaSettingsCore and preserves per-device chain cursors", async () => {
    const { db, companyId, deviceId, auth } = await seedCompanyAndAdmin();

    // Raw secret rejected.
    await expect(
      upsertEtaSettingsCore(db, auth, {
        companyId,
        enabled: true,
        environment: "preprod",
        taxpayerRin: "123456789",
        activityCode: "4711",
        clientId: "eta-client-1",
        clientSecretRef: "raw-secret-value-not-sm-ref",
        posSerials: {},
      })
    ).rejects.toThrow(/Invalid upsertEtaSettings payload/);

    // Unauthenticated rejected.
    await expect(
      upsertEtaSettingsCore(db, undefined, {
        companyId,
        enabled: true,
        environment: "preprod",
        taxpayerRin: "123456789",
        activityCode: "4711",
        clientId: "eta-client-1",
        clientSecretRef: VALID_CLIENT_SECRET_REF,
        posSerials: {},
      })
    ).rejects.toThrow(/Authentication is required/);

    const r1 = await upsertEtaSettingsCore(db, auth, {
      companyId,
      enabled: true,
      environment: "preprod",
      taxpayerRin: "123456789",
      activityCode: "4711",
      clientId: "eta-client-1",
      clientSecretRef: VALID_CLIENT_SECRET_REF,
      submissionDeadlineHours: 24,
      offlineWarningHours: 18,
      posSerials: {
        [deviceId]: {
          serialNo: "V3-SUNMI-01",
          osVersion: "Android 13",
          modelFramework: "1",
          presharedKeyRef: VALID_PSK_REF,
        },
      },
    });
    expect(r1.revision).toBe(1);
    expect(r1.enabled).toBe(true);

    // Simulate worker having submitted seq 7 with a chain UUID.
    const chainUuid = "a".repeat(64);
    await db.doc(`companies/${companyId}/eta/settings`).set(
      {
        posSerials: {
          [deviceId]: {
            lastSubmittedUuid: chainUuid,
            lastSubmittedSeq: 7,
          },
        },
      },
      { merge: true }
    );

    // Updating settings preserves chain cursor.
    const r2 = await upsertEtaSettingsCore(db, auth, {
      companyId,
      enabled: true,
      environment: "preprod",
      taxpayerRin: "123456789",
      activityCode: "4712",
      clientId: "eta-client-1",
      clientSecretRef: VALID_CLIENT_SECRET_REF,
      posSerials: {
        [deviceId]: {
          serialNo: "V3-SUNMI-01",
          osVersion: "Android 13",
          modelFramework: "1",
          presharedKeyRef: VALID_PSK_REF,
        },
      },
    });
    expect(r2.revision).toBe(2);
    const saved = (
      await db.doc(`companies/${companyId}/eta/settings`).get()
    ).data()!;
    expect(saved.posSerials[deviceId].lastSubmittedUuid).toBe(chainUuid);
    expect(saved.posSerials[deviceId].lastSubmittedSeq).toBe(7);
  });

  it("runs cash sale (s/C) -> card sale (s/V chained) -> return (r/C) -> poll valid end-to-end", async () => {
    const { db, companyId, branchId, deviceId, auth } =
      await seedCompanyAndAdmin();

    await upsertEtaSettingsCore(db, auth, {
      companyId,
      enabled: true,
      environment: "preprod",
      taxpayerRin: "123456789",
      activityCode: "4711",
      clientId: "eta-client-1",
      clientSecretRef: VALID_CLIENT_SECRET_REF,
      posSerials: {
        [deviceId]: {
          serialNo: "V3-SUNMI-01",
          osVersion: "Android 13",
          modelFramework: "1",
          presharedKeyRef: VALID_PSK_REF,
        },
      },
    });

    const nowMs = Date.UTC(2026, 11, 17, 11, 0, 0);
    const sale1Id = nextUlid();
    const sale2Id = nextUlid();
    const retId = nextUlid();

    const sale1Data = {
      id: sale1Id,
      companyId,
      branchId,
      deviceId,
      deviceSeq: 1,
      invoiceNo: "SUNMI01-20261217-0001",
      deviceTimeMs: Date.UTC(2026, 11, 17, 10, 15, 30),
      discount: 0,
      total: 11400,
      payments: [{ method: "cash", amount: 11400 }],
      items: [
        {
          lineNo: 1,
          productId: "p1",
          productName: "Coffee 250g",
          quantityMilli: 2000,
          unitPrice: 5000,
          lineDiscount: 0,
          lineTax: 1400,
          lineTotal: 11400,
          vatRateBp: 1400,
          etaItemType: "EGS",
          etaItemCode: "EG-123456789-COFFEE",
          etaUnitCode: "EA",
        },
      ],
    };

    const sale2Data = {
      id: sale2Id,
      companyId,
      branchId,
      deviceId,
      deviceSeq: 2,
      invoiceNo: "SUNMI01-20261217-0002",
      deviceTimeMs: Date.UTC(2026, 11, 17, 10, 20, 5),
      discount: 0,
      total: 5700,
      payments: [{ method: "card", amount: 5700 }],
      items: [
        {
          lineNo: 1,
          productId: "p1",
          productName: "Coffee 250g",
          quantityMilli: 1000,
          unitPrice: 5000,
          lineDiscount: 0,
          lineTax: 700,
          lineTotal: 5700,
          vatRateBp: 1400,
          etaItemType: "EGS",
          etaItemCode: "EG-123456789-COFFEE",
          etaUnitCode: "EA",
        },
      ],
    };

    const retData = {
      id: retId,
      companyId,
      branchId,
      deviceId,
      deviceSeq: 3,
      saleId: sale1Id,
      invoiceNo: "SUNMI01-20261217-0001",
      returnNo: "RET-SUNMI01-20261217-0001",
      deviceTimeMs: Date.UTC(2026, 11, 17, 10, 25, 0),
      discount: 0,
      total: 5700,
      refunds: [{ method: "cash", amount: 5700 }],
      items: [
        {
          lineNo: 1,
          productId: "p1",
          productName: "Coffee 250g",
          quantityMilli: 1000,
          unitPrice: 5000,
          lineDiscount: 0,
          lineTax: 700,
          lineTotal: 5700,
          vatRateBp: 1400,
          etaItemType: "EGS",
          etaItemCode: "EG-123456789-COFFEE",
          etaUnitCode: "EA",
        },
      ],
    };

    await db.doc(`companies/${companyId}/sales/${sale1Id}`).set(sale1Data);
    await db.doc(`companies/${companyId}/sales/${sale2Id}`).set(sale2Data);
    await db.doc(`companies/${companyId}/saleReturns/${retId}`).set(retData);

    const e1 = await enqueueEtaDocumentForSale(db, {
      companyId,
      collection: "sales",
      docId: sale1Id,
      data: sale1Data,
    });
    expect(e1).toMatchObject({ enqueued: true, internalId: "SUNMI01-20261217-0001" });
    // Idempotent duplicate enqueue is a no-op.
    const e1Dup = await enqueueEtaDocumentForSale(db, {
      companyId,
      collection: "sales",
      docId: sale1Id,
      data: sale1Data,
    });
    expect(e1Dup.enqueued).toBe(false);

    await enqueueEtaDocumentForSale(db, {
      companyId,
      collection: "sales",
      docId: sale2Id,
      data: sale2Data,
    });
    await enqueueEtaDocumentForSale(db, {
      companyId,
      collection: "saleReturns",
      docId: retId,
      data: retData,
    });

    const transport = new MockEtaTransport();
    const submittedPayloads: Array<{ receiptType: string; paymentMethod: string; previousUUID: string; referenceUUID?: string; uuid: string }> = [];

    // 1 token call + 3 single-receipt submissions
    transport.queue(() => ({
      status: 200,
      body: JSON.stringify({ access_token: "pos-token-1", expires_in: 3600 }),
    }));
    for (let i = 1; i <= 3; i++) {
      transport.queue((req) => {
        const parsed = JSON.parse(req.body!) as {
          receipts: Array<{
            header: { uuid: string; receiptNumber: string; previousUUID: string; referenceUUID?: string };
            documentType: { receiptType: string };
            paymentMethod: string;
          }>;
        };
        const r = parsed.receipts[0]!;
        submittedPayloads.push({
          receiptType: r.documentType.receiptType,
          paymentMethod: r.paymentMethod,
          previousUUID: r.header.previousUUID,
          referenceUUID: r.header.referenceUUID,
          uuid: r.header.uuid,
        });
        return {
          status: 202,
          body: JSON.stringify({
            submissionId: `sub-${i}`,
            acceptedDocuments: [
              { uuid: r.header.uuid, receiptNumber: r.header.receiptNumber },
            ],
            rejectedDocuments: [],
          }),
        };
      });
    }

    const secretLoader = createFakeSecretLoader();
    const authClient = new EtaAuthClient(secretLoader, transport, () => nowMs);
    const apiClient = new EtaReceiptApiClient(transport);

    const run1 = await processEtaQueueCore(db, {
      secretLoader,
      transport,
      authClient,
      apiClient,
      now: () => nowMs,
    });

    const coSummary = run1.find((s) => s.companyId === companyId);
    expect(coSummary).toMatchObject({ companyId, submitted: 3, invalid: 0, expired: 0 });
    expect(submittedPayloads[0]!.receiptType).toBe("s");
    expect(submittedPayloads[0]!.paymentMethod).toBe("C");
    expect(submittedPayloads[0]!.previousUUID).toBe("");

    expect(submittedPayloads[1]!.receiptType).toBe("s");
    expect(submittedPayloads[1]!.paymentMethod).toBe("V");
    expect(submittedPayloads[1]!.previousUUID).toBe(submittedPayloads[0]!.uuid);

    // Return receipt dynamically resolved referenceUUID to sale 1's UUID!
    expect(submittedPayloads[2]!.receiptType).toBe("r");
    expect(submittedPayloads[2]!.paymentMethod).toBe("C");
    expect(submittedPayloads[2]!.previousUUID).toBe(submittedPayloads[1]!.uuid);
    expect(submittedPayloads[2]!.referenceUUID).toBe(submittedPayloads[0]!.uuid);

    // Step 2: Next worker tick polls submission details and marks all 3 `valid`.
    const bySubId = new Map<string, { uuid: string; receiptNumber: string; longId: string }>([
      ["sub-1", { uuid: submittedPayloads[0]!.uuid, receiptNumber: "R-1", longId: "LONG-1" }],
      ["sub-2", { uuid: submittedPayloads[1]!.uuid, receiptNumber: "R-2", longId: "LONG-2" }],
      ["sub-3", { uuid: submittedPayloads[2]!.uuid, receiptNumber: "R-3", longId: "LONG-3" }],
    ]);
    for (let i = 0; i < 3; i++) {
      transport.queue((req) => {
        const match = /receiptsubmissions\/([^/]+)\/details/.exec(req.url);
        const subId = match?.[1] ?? "";
        const entry = bySubId.get(subId)!;
        return {
          status: 200,
          body: JSON.stringify({
            submissionId: subId,
            status: "Valid",
            receipts: [
              {
                uuid: entry.uuid,
                receiptNumber: entry.receiptNumber,
                longId: entry.longId,
                status: "Valid",
                errors: [],
              },
            ],
          }),
        };
      });
    }

    const run2 = await processEtaQueueForCompany(db, companyId, {
      deps: { secretLoader, transport, authClient, apiClient, now: () => nowMs + 60_000 },
    });
    expect(run2.validated).toBe(3);

    const doc1 = (
      await db.doc(`companies/${companyId}/etaDocuments/SUNMI01-20261217-0001`).get()
    ).data()!;
    expect(doc1.status).toBe("valid");
    expect(doc1.etaLongId).toBe("LONG-1");
    expect(doc1.qrUrl).toContain("#Total:114.00,IssuerRIN:123456789");
  });

  it("handles transient 503 backoff, submission deadline expiration, and manual Late Submission retry with forced token refresh", async () => {
    const { db, companyId, branchId, deviceId, auth } =
      await seedCompanyAndAdmin();

    await upsertEtaSettingsCore(db, auth, {
      companyId,
      enabled: true,
      environment: "preprod",
      taxpayerRin: "123456789",
      activityCode: "4711",
      clientId: "eta-client-1",
      clientSecretRef: VALID_CLIENT_SECRET_REF,
      submissionDeadlineHours: 24,
      posSerials: {
        [deviceId]: {
          serialNo: "V3-SUNMI-01",
          osVersion: "Android 13",
          modelFramework: "1",
          presharedKeyRef: VALID_PSK_REF,
        },
      },
    });

    const issuedMs = Date.UTC(2026, 11, 16, 10, 0, 0);
    const saleId = nextUlid();
    const saleData = {
      id: saleId,
      companyId,
      branchId,
      deviceId,
      deviceSeq: 1,
      invoiceNo: "SUNMI01-20261216-0001",
      deviceTimeMs: issuedMs,
      discount: 0,
      total: 11400,
      payments: [{ method: "cash", amount: 11400 }],
      items: [
        {
          lineNo: 1,
          productId: "p1",
          productName: "Coffee 250g",
          quantityMilli: 2000,
          unitPrice: 5000,
          lineDiscount: 0,
          lineTax: 1400,
          lineTotal: 11400,
          vatRateBp: 1400,
          etaItemType: "EGS",
          etaItemCode: "EG-123456789-COFFEE",
          etaUnitCode: "EA",
        },
      ],
    };
    await db.doc(`companies/${companyId}/sales/${saleId}`).set(saleData);
    await enqueueEtaDocumentForSale(db, {
      companyId,
      collection: "sales",
      docId: saleId,
      data: saleData,
    });

    const transport = new MockEtaTransport();
    const secretLoader = createFakeSecretLoader();
    let clock = issuedMs + 30 * 60 * 1000; // +30m (within 24h)
    const authClient = new EtaAuthClient(secretLoader, transport, () => clock);
    const apiClient = new EtaReceiptApiClient(transport);

    // 1) Transient 503 schedules backoff retry (1 minute).
    transport.queue(() => ({
      status: 200,
      body: JSON.stringify({ access_token: "tok-initial", expires_in: 3600 }),
    }));
    transport.queue(() => ({ status: 503, body: "service unavailable" }));

    const r1 = await processEtaQueueForCompany(db, companyId, {
      deps: { secretLoader, transport, authClient, apiClient, now: () => clock },
    });
    expect(r1.retriedLater).toBe(1);
    const after503 = (
      await db.doc(`companies/${companyId}/etaDocuments/SUNMI01-20261216-0001`).get()
    ).data()!;
    expect(after503.status).toBe("queued");
    expect(after503.nextRetryAt).toBeInstanceOf(Timestamp);

    // 2) Advance past 24h deadline -> marks invalid + SUBMISSION_DEADLINE_EXCEEDED + audit log.
    clock = issuedMs + 25 * 60 * 60 * 1000;
    const r2 = await processEtaQueueForCompany(db, companyId, {
      deps: { secretLoader, transport, authClient, apiClient, now: () => clock },
    });
    expect(r2.expired).toBe(1);
    const afterExp = (
      await db.doc(`companies/${companyId}/etaDocuments/SUNMI01-20261216-0001`).get()
    ).data()!;
    expect(afterExp.status).toBe("invalid");
    expect(afterExp.errors[0].code).toBe("SUBMISSION_DEADLINE_EXCEEDED");

    // 3) Admin triggers retryEtaDocumentCore({ forceTokenRefresh: true }) after Late Submission Request.
    transport.queue(() => ({
      status: 200,
      body: JSON.stringify({ access_token: "tok-late-refreshed", expires_in: 3600 }),
    }));
    transport.queue((req) => {
      expect(req.headers.Authorization).toBe("Bearer tok-late-refreshed");
      const parsed = JSON.parse(req.body!) as {
        receipts: Array<{ header: { uuid: string; receiptNumber: string } }>;
      };
      return {
        status: 202,
        body: JSON.stringify({
          submissionId: "sub-late-1",
          acceptedDocuments: [
            {
              uuid: parsed.receipts[0]!.header.uuid,
              receiptNumber: parsed.receipts[0]!.header.receiptNumber,
              longId: "LONG-LATE-1",
            },
          ],
          rejectedDocuments: [],
        }),
      };
    });

    const retried = await retryEtaDocumentCore(
      db,
      auth,
      {
        companyId,
        internalId: "SUNMI01-20261216-0001",
        forceTokenRefresh: true,
      },
      { secretLoader, transport, authClient, apiClient, now: () => clock }
    );
    expect(retried.status).toBe("valid");
    expect(retried.etaUuid).toHaveLength(64);
    expect(retried.qrUrl).toContain("#Total:114.00,IssuerRIN:123456789");

    // Calling retry on already-valid receipt is idempotent.
    const noopRetry = await retryEtaDocumentCore(db, auth, {
      companyId,
      internalId: "SUNMI01-20261216-0001",
    });
    expect(noopRetry.status).toBe("valid");
  });

  it("marks missing etaItemCode, unregistered POS, or ETA-rejected receipts invalid without blocking", async () => {
    const { db, companyId, branchId, deviceId, auth } =
      await seedCompanyAndAdmin();

    await upsertEtaSettingsCore(db, auth, {
      companyId,
      enabled: true,
      environment: "preprod",
      taxpayerRin: "123456789",
      activityCode: "4711",
      clientId: "eta-client-1",
      clientSecretRef: VALID_CLIENT_SECRET_REF,
      posSerials: {
        [deviceId]: {
          serialNo: "V3-SUNMI-01",
          osVersion: "Android 13",
          modelFramework: "1",
          presharedKeyRef: VALID_PSK_REF,
        },
      },
    });

    const nowMs = Date.UTC(2026, 11, 17, 11, 0, 0);
    // 1. Missing etaItemCode
    const badProdSaleId = nextUlid();
    const badProdSale = {
      id: badProdSaleId,
      companyId,
      branchId,
      deviceId,
      deviceSeq: 1,
      invoiceNo: "INV-BAD-ITEM",
      deviceTimeMs: nowMs,
      total: 1000,
      payments: [{ method: "cash", amount: 1000 }],
      items: [
        {
          lineNo: 1,
          productId: "p-nocode",
          productName: "No EGS Product",
          quantityMilli: 1000,
          unitPrice: 1000,
          lineDiscount: 0,
          lineTax: 0,
          lineTotal: 1000,
          vatRateBp: 0,
        },
      ],
    };
    await db.doc(`companies/${companyId}/sales/${badProdSaleId}`).set(badProdSale);
    await enqueueEtaDocumentForSale(db, {
      companyId,
      collection: "sales",
      docId: badProdSaleId,
      data: badProdSale,
    });

    // 2. Unregistered POS device
    const unregSaleId = nextUlid();
    const unregSale = {
      ...badProdSale,
      id: unregSaleId,
      deviceId: nextUlid(),
      invoiceNo: "INV-UNREG-POS",
    };
    await db.doc(`companies/${companyId}/sales/${unregSaleId}`).set(unregSale);
    await enqueueEtaDocumentForSale(db, {
      companyId,
      collection: "sales",
      docId: unregSaleId,
      data: unregSale,
    });

    // 3. ETA-rejected receipt
    const rejSaleId = nextUlid();
    const rejSale = {
      ...badProdSale,
      id: rejSaleId,
      deviceSeq: 2,
      invoiceNo: "INV-ETA-REJ",
      items: [
        {
          ...badProdSale.items[0]!,
          etaItemCode: "EG-123456789-ITEM",
          etaUnitCode: "EA",
        },
      ],
    };
    await db.doc(`companies/${companyId}/sales/${rejSaleId}`).set(rejSale);
    await enqueueEtaDocumentForSale(db, {
      companyId,
      collection: "sales",
      docId: rejSaleId,
      data: rejSale,
    });

    const transport = new MockEtaTransport();
    transport.queue(() => ({
      status: 200,
      body: JSON.stringify({ access_token: "tok", expires_in: 3600 }),
    }));
    transport.queue(() => ({
      status: 202,
      body: JSON.stringify({
        submissionId: "sub-rej",
        acceptedDocuments: [],
        rejectedDocuments: [
          {
            receiptNumber: "INV-ETA-REJ",
            error: {
              code: "CV001",
              message: "Invalid item code",
              details: [{ code: "CV001", message: "Unknown EGS code", target: "itemCode" }],
            },
          },
        ],
      }),
    }));

    const summary = await processEtaQueueForCompany(db, companyId, {
      deps: {
        secretLoader: createFakeSecretLoader(),
        transport,
        now: () => nowMs,
      },
    });
    expect(summary.invalid).toBe(3);

    const badDoc = (
      await db.doc(`companies/${companyId}/etaDocuments/INV-BAD-ITEM`).get()
    ).data()!;
    expect(badDoc.status).toBe("invalid");
    expect(badDoc.errors[0].code).toBe("MISSING_ETA_ITEM_CODE");

    const unregDoc = (
      await db.doc(`companies/${companyId}/etaDocuments/INV-UNREG-POS`).get()
    ).data()!;
    expect(unregDoc.status).toBe("invalid");
    expect(unregDoc.errors[0].code).toBe("POS_NOT_REGISTERED_FOR_ETA");

    const rejDoc = (
      await db.doc(`companies/${companyId}/etaDocuments/INV-ETA-REJ`).get()
    ).data()!;
    expect(rejDoc.status).toBe("invalid");
    expect(rejDoc.lastRejectedUuid).toHaveLength(64);
    expect(rejDoc.errors[0].code).toBe("CV001");

    // sanitizeEtaInternalId handles special characters & empty strings safely.
    expect(sanitizeEtaInternalId("INV/01 #2", "fallback")).toBe("INV_01__2");
    expect(sanitizeEtaInternalId("   ", "fb-1")).toBe("fb-1");

    // Rejects path traversal internalId in retryEtaDocumentCore.
    await expect(
      retryEtaDocumentCore(db, auth, {
        companyId,
        internalId: "../other/doc",
      })
    ).rejects.toThrow(/Invalid retryEtaDocument payload/);
    expect(FieldValue.serverTimestamp()).toBeDefined();
  });
});
