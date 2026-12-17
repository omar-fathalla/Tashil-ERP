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

  it("stops device chain at head-of-line backoff so higher deviceSeq never jumps ahead (Finding 1)", async () => {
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

    const baseMs = Date.UTC(2026, 11, 17, 10, 0, 0);
    const makeSale = (seq: number) => ({
      id: nextUlid(),
      companyId,
      branchId,
      deviceId,
      deviceSeq: seq,
      invoiceNo: `INV-CHAIN-${seq}`,
      deviceTimeMs: baseMs + seq * 1000,
      discount: 0,
      total: 11400,
      payments: [{ method: "cash", amount: 11400 }],
      items: [
        {
          lineNo: 1,
          productId: "p1",
          productName: "Coffee",
          quantityMilli: 1000,
          unitPrice: 10000,
          lineDiscount: 0,
          lineTax: 1400,
          lineTotal: 11400,
          vatRateBp: 1400,
          etaItemType: "EGS",
          etaItemCode: "EG-123456789-COFFEE",
          etaUnitCode: "EA",
        },
      ],
    });

    const s1 = makeSale(1);
    const s2 = makeSale(2);
    await db.doc(`companies/${companyId}/sales/${s1.id}`).set(s1);
    await db.doc(`companies/${companyId}/sales/${s2.id}`).set(s2);
    await enqueueEtaDocumentForSale(db, {
      companyId,
      collection: "sales",
      docId: s1.id,
      data: s1,
    });
    await enqueueEtaDocumentForSale(db, {
      companyId,
      collection: "sales",
      docId: s2.id,
      data: s2,
    });

    let clock = baseMs + 10_000;
    const transport = new MockEtaTransport();
    const secretLoader = createFakeSecretLoader();
    const authClient = new EtaAuthClient(secretLoader, transport, () => clock);
    const apiClient = new EtaReceiptApiClient(transport);

    // Run 1: seq 1 hits 503 -> nextRetryAt = clock + 60s.
    transport.queue(() => ({
      status: 200,
      body: JSON.stringify({ access_token: "tok-1", expires_in: 3600 }),
    }));
    transport.queue(() => ({ status: 503, body: "busy" }));

    const run1 = await processEtaQueueForCompany(db, companyId, {
      deps: { secretLoader, transport, authClient, apiClient, now: () => clock },
    });
    expect(run1.retriedLater).toBe(1);
    expect(run1.submitted).toBe(0);

    // Run 2 at clock + 30s (before seq 1 nextRetryAt): MUST submit 0 docs so seq 2 never jumps ahead!
    clock += 30_000;
    const run2 = await processEtaQueueForCompany(db, companyId, {
      deps: { secretLoader, transport, authClient, apiClient, now: () => clock },
    });
    expect(run2.submitted).toBe(0);
    expect(transport.requests).toHaveLength(2); // No HTTP calls at all!

    // Run 3 at clock + 35s (after seq 1 nextRetryAt): submits seq 1 then seq 2 chained cleanly.
    clock += 35_000;
    const seen: Array<{ receiptNumber: string; uuid: string; previousUUID: string }> = [];
    for (let i = 0; i < 2; i++) {
      transport.queue((req) => {
        const parsed = JSON.parse(req.body!) as {
          receipts: Array<{ header: { receiptNumber: string; uuid: string; previousUUID: string } }>;
        };
        const h = parsed.receipts[0]!.header;
        seen.push(h);
        return {
          status: 202,
          body: JSON.stringify({
            submissionId: `sub-${i + 1}`,
            acceptedDocuments: [
              { uuid: h.uuid, receiptNumber: h.receiptNumber, longId: `L-${i + 1}` },
            ],
            rejectedDocuments: [],
          }),
        };
      });
    }

    const run3 = await processEtaQueueForCompany(db, companyId, {
      deps: { secretLoader, transport, authClient, apiClient, now: () => clock },
    });
    expect(run3.submitted).toBe(2);
    expect(seen.map((s) => s.receiptNumber)).toEqual(["INV-CHAIN-1", "INV-CHAIN-2"]);
    expect(seen[0]!.previousUUID).toBe("");
    expect(seen[1]!.previousUUID).toBe(seen[0]!.uuid);
  });

  it("processes >100 queued offline receipts strictly in deviceSeq ASC order across batches (Finding 2)", async () => {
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

    const baseMs = Date.UTC(2026, 11, 17, 10, 0, 0);
    // Write 105 queued receipts in reverse seq order (105..1) to verify
    // Firestore `orderBy("deviceSeq", "asc")` processes 1..100 first, then 101..105.
    const batch = db.batch();
    for (let seq = 105; seq >= 1; seq--) {
      const saleId = nextUlid();
      const internalId = `INV-BULK-${String(seq).padStart(4, "0")}`;
      const issuedAtMs = baseMs + seq * 1000;
      batch.set(db.doc(`companies/${companyId}/sales/${saleId}`), {
        id: saleId,
        companyId,
        branchId,
        deviceId,
        deviceSeq: seq,
        invoiceNo: internalId,
        deviceTimeMs: issuedAtMs,
        discount: 0,
        total: 11400,
        payments: [{ method: "cash", amount: 11400 }],
        items: [
          {
            lineNo: 1,
            productId: "p1",
            productName: "Coffee",
            quantityMilli: 1000,
            unitPrice: 10000,
            lineDiscount: 0,
            lineTax: 1400,
            lineTotal: 11400,
            vatRateBp: 1400,
            etaItemType: "EGS",
            etaItemCode: "EG-123456789-COFFEE",
            etaUnitCode: "EA",
          },
        ],
      });
      batch.set(db.doc(`companies/${companyId}/etaDocuments/${internalId}`), {
        id: internalId,
        internalId,
        companyId,
        branchId,
        deviceId,
        deviceSeq: seq,
        saleId,
        saleReturnId: null,
        sourceCollection: "sales",
        sourceDocId: saleId,
        receiptNumber: internalId,
        docType: "receipt",
        etaReceiptType: "s",
        dateTimeIssuedUtc: new Date(issuedAtMs).toISOString().replace(/\.\d{3}Z$/, "Z"),
        issuedAtMs,
        previousUuid: "",
        originalEtaUuid: null,
        etaUuid: null,
        qrUrl: null,
        status: "queued",
        errors: [],
        attempts: 0,
        nextRetryAt: null,
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();

    const nowMs = baseMs + 200_000;
    const submittedOrder: Array<{ receiptNumber: string; uuid: string; previousUUID: string }> = [];
    const transport: EtaHttpTransport = {
      async request(params) {
        if (params.url.includes("/connect/token")) {
          return {
            status: 200,
            body: JSON.stringify({ access_token: "tok-bulk", expires_in: 3600 }),
          };
        }
        const parsed = JSON.parse(params.body!) as {
          receipts: Array<{ header: { receiptNumber: string; uuid: string; previousUUID: string } }>;
        };
        const h = parsed.receipts[0]!.header;
        submittedOrder.push(h);
        return {
          status: 202,
          body: JSON.stringify({
            submissionId: `sub-${h.receiptNumber}`,
            acceptedDocuments: [
              { uuid: h.uuid, receiptNumber: h.receiptNumber, longId: `L-${h.receiptNumber}` },
            ],
            rejectedDocuments: [],
          }),
        };
      },
    };
    const secretLoader = createFakeSecretLoader();
    const authClient = new EtaAuthClient(secretLoader, transport, () => nowMs);
    const apiClient = new EtaReceiptApiClient(transport);

    const run1 = await processEtaQueueForCompany(db, companyId, {
      deps: { secretLoader, transport, authClient, apiClient, now: () => nowMs },
    });
    expect(run1.submitted).toBe(100);
    expect(submittedOrder[0]!.receiptNumber).toBe("INV-BULK-0001");
    expect(submittedOrder[99]!.receiptNumber).toBe("INV-BULK-0100");

    const run2 = await processEtaQueueForCompany(db, companyId, {
      deps: { secretLoader, transport, authClient, apiClient, now: () => nowMs + 1000 },
    });
    expect(run2.submitted).toBe(5);
    expect(submittedOrder).toHaveLength(105);
    expect(submittedOrder[100]!.receiptNumber).toBe("INV-BULK-0101");
    expect(submittedOrder[100]!.previousUUID).toBe(submittedOrder[99]!.uuid);
    expect(submittedOrder[104]!.receiptNumber).toBe("INV-BULK-0105");
    for (let i = 1; i < submittedOrder.length; i++) {
      expect(submittedOrder[i]!.previousUUID).toBe(submittedOrder[i - 1]!.uuid);
    }
  });

  it("enforces per-device lease, recovers orphaned submitting docs (200 & 404), and blocks retry on in-flight docs (Findings 3 & 4)", async () => {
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

    const baseMs = Date.UTC(2026, 11, 17, 10, 0, 0);
    const orphanUuid = "b".repeat(64);
    const s1Id = nextUlid();
    const s2Id = nextUlid();
    const makeSaleDoc = (id: string, seq: number, inv: string) => ({
      id,
      companyId,
      branchId,
      deviceId,
      deviceSeq: seq,
      invoiceNo: inv,
      deviceTimeMs: baseMs + seq * 1000,
      discount: 0,
      total: 11400,
      payments: [{ method: "cash", amount: 11400 }],
      items: [
        {
          lineNo: 1,
          productId: "p1",
          productName: "Coffee",
          quantityMilli: 1000,
          unitPrice: 10000,
          lineDiscount: 0,
          lineTax: 1400,
          lineTotal: 11400,
          vatRateBp: 1400,
          etaItemType: "EGS",
          etaItemCode: "EG-123456789-COFFEE",
          etaUnitCode: "EA",
        },
      ],
    });
    await db.doc(`companies/${companyId}/sales/${s1Id}`).set(makeSaleDoc(s1Id, 1, "INV-ORPHAN-1"));
    await db.doc(`companies/${companyId}/sales/${s2Id}`).set(makeSaleDoc(s2Id, 2, "INV-ORPHAN-2"));

    // Seed seq 1 stuck in `submitting` from 10 minutes ago, and seq 2 `queued`.
    await db.doc(`companies/${companyId}/etaDocuments/INV-ORPHAN-1`).set({
      id: "INV-ORPHAN-1",
      internalId: "INV-ORPHAN-1",
      companyId,
      branchId,
      deviceId,
      deviceSeq: 1,
      sourceCollection: "sales",
      sourceDocId: s1Id,
      receiptNumber: "INV-ORPHAN-1",
      docType: "receipt",
      etaReceiptType: "s",
      dateTimeIssuedUtc: "2026-12-17T10:00:01Z",
      issuedAtMs: baseMs + 1000,
      etaUuid: orphanUuid,
      qrUrl: "https://preprod.invoicing.eta.gov.eg/receipts/search/bbb",
      status: "submitting",
      submittingAtMs: baseMs + 1000,
      errors: [],
      attempts: 1,
      updatedAt: FieldValue.serverTimestamp(),
    });
    await enqueueEtaDocumentForSale(db, {
      companyId,
      collection: "sales",
      docId: s2Id,
      data: makeSaleDoc(s2Id, 2, "INV-ORPHAN-2"),
    });

    // Finding 4: retryEtaDocumentCore MUST reject `submitting` (and `submitted`) with failed-precondition,
    // and treat `queued` as a no-op without mutating.
    await expect(
      retryEtaDocumentCore(db, auth, { companyId, internalId: "INV-ORPHAN-1" })
    ).rejects.toMatchObject({ code: "failed-precondition" });

    const queuedNoop = await retryEtaDocumentCore(db, auth, {
      companyId,
      internalId: "INV-ORPHAN-2",
    });
    expect(queuedNoop.status).toBe("queued");

    // Finding 3a: Active per-device lease skips device cleanly.
    const nowMs = baseMs + 10 * 60 * 1000;
    await db.doc(`companies/${companyId}/eta/settings`).set(
      {
        posSerials: {
          [deviceId]: {
            leaseUntilMs: nowMs + 60_000,
            leaseOwner: "other_worker",
          },
        },
      },
      { merge: true }
    );
    const transport = new MockEtaTransport();
    const secretLoader = createFakeSecretLoader();
    const authClient = new EtaAuthClient(secretLoader, transport, () => nowMs);
    const apiClient = new EtaReceiptApiClient(transport);

    const lockedRun = await processEtaQueueForCompany(db, companyId, {
      deps: { secretLoader, transport, authClient, apiClient, now: () => nowMs },
    });
    expect(lockedRun.skippedLockedDevices).toBe(1);
    expect(lockedRun.submitted).toBe(0);
    expect(transport.requests).toHaveLength(0);

    // Clear lease -> Finding 3b: stale `submitting` seq 1 recovers via GET /receipts/{uuid}/details (200 Valid),
    // advances lastSubmittedUuid = orphanUuid, and chains seq 2 from orphanUuid!
    await db.doc(`companies/${companyId}/eta/settings`).set(
      { posSerials: { [deviceId]: { leaseUntilMs: 0, leaseOwner: "" } } },
      { merge: true }
    );
    transport.queue(() => ({
      status: 200,
      body: JSON.stringify({ access_token: "tok-rec", expires_in: 3600 }),
    }));
    transport.queue((req) => {
      expect(req.url).toContain(`/api/v1/receipts/${orphanUuid}/details`);
      return {
        status: 200,
        body: JSON.stringify({
          receipt: { uuid: orphanUuid, status: "Valid", longId: "LONG-ORPHAN-1", errors: [] },
        }),
      };
    });
    let seq2PrevUuid = "";
    transport.queue((req) => {
      const parsed = JSON.parse(req.body!) as {
        receipts: Array<{ header: { uuid: string; receiptNumber: string; previousUUID: string } }>;
      };
      const h = parsed.receipts[0]!.header;
      seq2PrevUuid = h.previousUUID;
      return {
        status: 202,
        body: JSON.stringify({
          submissionId: "sub-seq2",
          acceptedDocuments: [{ uuid: h.uuid, receiptNumber: h.receiptNumber }],
          rejectedDocuments: [],
        }),
      };
    });

    const recoveredRun = await processEtaQueueForCompany(db, companyId, {
      deps: { secretLoader, transport, authClient, apiClient, now: () => nowMs },
    });
    expect(recoveredRun.recovered).toBe(1);
    expect(recoveredRun.validated).toBe(1);
    expect(recoveredRun.submitted).toBe(1);
    expect(seq2PrevUuid).toBe(orphanUuid);

    // Finding 4: `submitted` doc (seq 2) ALSO rejects retryEtaDocumentCore with failed-precondition.
    await expect(
      retryEtaDocumentCore(db, auth, { companyId, internalId: "INV-ORPHAN-2" })
    ).rejects.toMatchObject({ code: "failed-precondition" });

    // Finding 3c: Orphaned `submitting` doc returning 404 from ETA is re-queued and submitted cleanly.
    const s3Id = nextUlid();
    await db.doc(`companies/${companyId}/sales/${s3Id}`).set(makeSaleDoc(s3Id, 3, "INV-ORPHAN-3"));
    await db.doc(`companies/${companyId}/etaDocuments/INV-ORPHAN-3`).set({
      id: "INV-ORPHAN-3",
      internalId: "INV-ORPHAN-3",
      companyId,
      branchId,
      deviceId,
      deviceSeq: 3,
      sourceCollection: "sales",
      sourceDocId: s3Id,
      receiptNumber: "INV-ORPHAN-3",
      docType: "receipt",
      etaReceiptType: "s",
      dateTimeIssuedUtc: "2026-12-17T10:00:03Z",
      issuedAtMs: baseMs + 3000,
      etaUuid: "c".repeat(64),
      status: "submitting",
      submittingAtMs: baseMs + 3000,
      errors: [],
      attempts: 1,
      updatedAt: FieldValue.serverTimestamp(),
    });
    // Step 1 polls `sub-seq2` (still `submitted`), then Step 2a looks up seq 3 -> 404 -> re-queues & submits!
    transport.queue((req) => {
      expect(req.url).toContain("/api/v1/receiptsubmissions/sub-seq2/details");
      return {
        status: 200,
        body: JSON.stringify({ submissionId: "sub-seq2", status: "InProgress", receipts: [] }),
      };
    });
    transport.queue((req) => {
      expect(req.url).toContain("/api/v1/receipts/");
      return { status: 404, body: "not found" };
    });
    transport.queue((req) => {
      const parsed = JSON.parse(req.body!) as {
        receipts: Array<{ header: { uuid: string; receiptNumber: string } }>;
      };
      const h = parsed.receipts[0]!.header;
      return {
        status: 202,
        body: JSON.stringify({
          submissionId: "sub-seq3",
          acceptedDocuments: [
            { uuid: h.uuid, receiptNumber: h.receiptNumber, longId: "LONG-3" },
          ],
          rejectedDocuments: [],
        }),
      };
    });

    const requeueRun = await processEtaQueueForCompany(db, companyId, {
      deps: {
        secretLoader,
        transport,
        authClient,
        apiClient,
        now: () => nowMs + 1000,
      },
      onlyInternalId: undefined,
    });
    expect(requeueRun.recovered).toBe(1);
    expect(requeueRun.submitted).toBe(1);

    // Lease was released cleanly in finally.
    const settingsAfter = (
      await db.doc(`companies/${companyId}/eta/settings`).get()
    ).data()!;
    expect(settingsAfter.posSerials[deviceId].leaseUntilMs).toBe(0);
  });

  it("polls submissionId-less submitted docs (including recovered InProgress orphans) by etaUuid to Valid and Invalid", async () => {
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

    const baseMs = Date.UTC(2026, 11, 17, 10, 0, 0);
    const uuidValid = "d".repeat(64);
    const uuidInvalid = "e".repeat(64);

    // Seed stale `submitting` orphan (seq 1) with no submissionId.
    await db.doc(`companies/${companyId}/etaDocuments/INV-INPROG-1`).set({
      id: "INV-INPROG-1",
      internalId: "INV-INPROG-1",
      companyId,
      branchId,
      deviceId,
      deviceSeq: 1,
      sourceCollection: "sales",
      sourceDocId: nextUlid(),
      receiptNumber: "INV-INPROG-1",
      docType: "receipt",
      etaReceiptType: "s",
      dateTimeIssuedUtc: "2026-12-17T10:00:01Z",
      issuedAtMs: baseMs + 1000,
      etaUuid: uuidValid,
      submissionId: null,
      status: "submitting",
      submittingAtMs: baseMs + 1000,
      errors: [],
      attempts: 1,
      updatedAt: FieldValue.serverTimestamp(),
    });

    const nowMs = baseMs + 10 * 60 * 1000;
    const transport = new MockEtaTransport();
    const secretLoader = createFakeSecretLoader();
    const authClient = new EtaAuthClient(secretLoader, transport, () => nowMs);
    const apiClient = new EtaReceiptApiClient(transport);

    // Run 1: orphan lookup returns `InProgress` -> becomes `submitted` (submissionId still null).
    transport.queue(() => ({
      status: 200,
      body: JSON.stringify({ access_token: "tok-inprog", expires_in: 3600 }),
    }));
    transport.queue((req) => {
      expect(req.url).toContain(`/api/v1/receipts/${uuidValid}/details`);
      return {
        status: 200,
        body: JSON.stringify({
          receipt: { uuid: uuidValid, status: "InProgress", errors: [] },
        }),
      };
    });

    const r1 = await processEtaQueueForCompany(db, companyId, {
      deps: { secretLoader, transport, authClient, apiClient, now: () => nowMs },
    });
    expect(r1.recovered).toBe(1);
    expect(r1.validated).toBe(0);
    const afterR1 = (
      await db.doc(`companies/${companyId}/etaDocuments/INV-INPROG-1`).get()
    ).data()!;
    expect(afterR1.status).toBe("submitted");
    expect(afterR1.submissionId ?? null).toBeNull();

    // Also seed a second `submitted` doc without submissionId that will become `Invalid`.
    await db.doc(`companies/${companyId}/etaDocuments/INV-INPROG-2`).set({
      id: "INV-INPROG-2",
      internalId: "INV-INPROG-2",
      companyId,
      branchId,
      deviceId,
      deviceSeq: 2,
      sourceCollection: "sales",
      sourceDocId: nextUlid(),
      receiptNumber: "INV-INPROG-2",
      docType: "receipt",
      etaReceiptType: "s",
      dateTimeIssuedUtc: "2026-12-17T10:00:02Z",
      issuedAtMs: baseMs + 2000,
      etaUuid: uuidInvalid,
      submissionId: null,
      status: "submitted",
      errors: [],
      attempts: 1,
      updatedAt: FieldValue.serverTimestamp(),
    });

    // Run 2: Step 1 polls both submissionId-less `submitted` docs by `etaUuid` ->
    // `INV-INPROG-1` becomes `valid`, `INV-INPROG-2` becomes `invalid`.
    for (let i = 0; i < 2; i++) {
      transport.queue((req) => {
        if (req.url.includes(uuidValid)) {
          return {
            status: 200,
            body: JSON.stringify({
              receipt: {
                uuid: uuidValid,
                status: "Valid",
                longId: "LONG-INPROG-1",
                errors: [],
              },
            }),
          };
        }
        return {
          status: 200,
          body: JSON.stringify({
            receipt: {
              uuid: uuidInvalid,
              status: "Invalid",
              errors: [
                {
                  code: "CV999",
                  message: "Delayed rejection",
                  target: "totalAmount",
                },
              ],
            },
          }),
        };
      });
    }

    const r2 = await processEtaQueueForCompany(db, companyId, {
      deps: {
        secretLoader,
        transport,
        authClient,
        apiClient,
        now: () => nowMs + 60_000,
      },
    });
    expect(r2.validated).toBe(1);
    expect(r2.invalid).toBe(1);

    const doc1 = (
      await db.doc(`companies/${companyId}/etaDocuments/INV-INPROG-1`).get()
    ).data()!;
    expect(doc1.status).toBe("valid");
    expect(doc1.etaLongId).toBe("LONG-INPROG-1");

    const doc2 = (
      await db.doc(`companies/${companyId}/etaDocuments/INV-INPROG-2`).get()
    ).data()!;
    expect(doc2.status).toBe("invalid");
    expect(doc2.lastRejectedUuid).toBe(uuidInvalid);
    expect(doc2.errors[0].code).toBe("CV999");
  });
});
