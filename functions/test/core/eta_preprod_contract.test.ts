import { createHash } from "node:crypto";
import { existsSync, readFileSync } from "node:fs";
import { resolve } from "node:path";
import { describe, expect, it } from "vitest";
import { z } from "zod";
import {
  createSecretManagerLoader,
  EtaAuthClient,
  EtaAuthError,
  SECRET_MANAGER_REF_REGEX,
  type EtaHttpResponse,
  type EtaHttpTransport,
  type SecretLoader,
} from "../../src/core/etaAuth";
import {
  buildEtaReceiptV12,
  computeEtaReceiptUuid,
  ETA_ENDPOINTS,
  serializeEtaCanonical,
  type BuildEtaReceiptInput,
} from "../../src/core/etaCanonical";
import { EtaApiError, EtaReceiptApiClient } from "../../src/core/etaClient";

const SHA256_HEX_RE = /^[0-9a-f]{64}$/;
const UTC_ISO_SECONDS_RE = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/;

/**
 * Strict ETA e-Receipt v1.2 JSON schema validator derived from the official
 * ETA SDK v1.2 specification (`docs/eta.md` §3.1–§3.3, Decision #25).
 * Rejects any unexpected field, invalid casing, missing return `referenceUUID`,
 * or legacy `"CC"` payment method.
 */
const EtaReceiptV12Schema = z
  .object({
    header: z
      .object({
        dateTimeIssued: z.string().regex(UTC_ISO_SECONDS_RE),
        receiptNumber: z.string().min(1).max(50),
        uuid: z.string().regex(SHA256_HEX_RE),
        previousUUID: z.union([z.literal(""), z.string().regex(SHA256_HEX_RE)]),
        referenceUUID: z.string().regex(SHA256_HEX_RE).optional(),
        referenceOldUUID: z.string().regex(SHA256_HEX_RE).optional(),
        currency: z.literal("EGP"),
      })
      .strict(),
    documentType: z
      .object({
        receiptType: z.enum(["s", "r", "RWR"]),
        typeVersion: z.literal("1.2"),
      })
      .strict(),
    seller: z
      .object({
        rin: z.string().regex(/^\d{9}$/),
        companyTradeName: z.string().min(1),
        branchCode: z.string().min(1),
        branchAddress: z
          .object({
            country: z.literal("EG"),
            governorate: z.string().min(1),
            regionCity: z.string().min(1),
            street: z.string().min(1),
            buildingNumber: z.string().min(1),
          })
          .strict(),
        deviceSerialNumber: z.string().min(1),
        activityCode: z.string().regex(/^\d{4,6}$/),
      })
      .strict(),
    buyer: z
      .object({
        type: z.enum(["P", "B", "F"]),
        id: z.string().min(1).optional(),
        name: z.string().min(1).optional(),
      })
      .strict(),
    itemData: z
      .array(
        z
          .object({
            internalCode: z.string().min(1),
            description: z.string().min(1).max(500),
            itemType: z.enum(["EGS", "GS1"]),
            itemCode: z.string().min(1),
            unitType: z.string().min(1),
            quantity: z.number().positive(),
            unitPrice: z.number().nonnegative(),
            netSale: z.number().nonnegative(),
            totalSale: z.number().nonnegative(),
            total: z.number().nonnegative(),
            commercialDiscountData: z
              .array(
                z
                  .object({
                    amount: z.number().nonnegative(),
                    description: z.string().min(1),
                  })
                  .strict()
              )
              .optional(),
            taxableItems: z
              .array(
                z
                  .object({
                    taxType: z.string().regex(/^T\d+$/),
                    amount: z.number().nonnegative(),
                    subType: z.string().regex(/^V\d{3}$/),
                    rate: z.number().nonnegative().max(100),
                  })
                  .strict()
              )
              .optional(),
          })
          .strict()
      )
      .min(1),
    totalSales: z.number().nonnegative(),
    totalCommercialDiscount: z.number().nonnegative(),
    totalItemsDiscount: z.number().nonnegative(),
    extraReceiptDiscountData: z
      .array(
        z
          .object({
            amount: z.number().nonnegative(),
            description: z.string().min(1),
          })
          .strict()
      )
      .optional(),
    netAmount: z.number().nonnegative(),
    feesAmount: z.number().nonnegative(),
    totalAmount: z.number().nonnegative(),
    taxTotals: z.array(
      z
        .object({
          taxType: z.string().regex(/^T\d+$/),
          amount: z.number().nonnegative(),
        })
        .strict()
    ),
    paymentMethod: z.enum(["C", "V", "O"]),
  })
  .strict()
  .superRefine((doc, ctx) => {
    if (doc.documentType.receiptType === "r" && !doc.header.referenceUUID) {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        message: "Return receipt ('r') requires header.referenceUUID",
        path: ["header", "referenceUUID"],
      });
    }
    if (doc.documentType.receiptType !== "r" && doc.header.referenceUUID) {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        message: `Receipt type '${doc.documentType.receiptType}' must not carry header.referenceUUID`,
        path: ["header", "referenceUUID"],
      });
    }
    for (const [idx, item] of doc.itemData.entries()) {
      if (item.itemType === "EGS" && !/^EG-\d{9}-.+$/.test(item.itemCode)) {
        ctx.addIssue({
          code: z.ZodIssueCode.custom,
          message: `Invalid EGS itemCode: ${item.itemCode}`,
          path: ["itemData", idx, "itemCode"],
        });
      }
      if (item.itemType === "GS1" && !/^\d{8,14}$/.test(item.itemCode)) {
        ctx.addIssue({
          code: z.ZodIssueCode.custom,
          message: `Invalid GS1 itemCode: ${item.itemCode}`,
          path: ["itemData", idx, "itemCode"],
        });
      }
    }
  });

interface EtaVectorFile {
  readonly receipts: ReadonlyArray<{
    readonly name: string;
    readonly input: BuildEtaReceiptInput;
    readonly expectedUuid: string;
    readonly expectedTotalAmount: string;
    readonly expectedQrUrl: string;
  }>;
}

const vectors: EtaVectorFile = JSON.parse(
  readFileSync(
    resolve(__dirname, "../../../shared/test-vectors/eta.json"),
    "utf8"
  )
) as EtaVectorFile;

function toPiastres(num: number): number {
  return Math.round(num * 100);
}

describe("ETA e-Receipt v1.2 PreProd schema, signing & wire contract tests (TAS2-106)", () => {
  it("validates every shared receipt vector against strict ETA v1.2 JSON schema, 2-decimal money literals, and exact totals", () => {
    expect(vectors.receipts.length).toBeGreaterThanOrEqual(5);

    for (const vec of vectors.receipts) {
      const built = buildEtaReceiptV12(vec.input);
      expect(built.ok, vec.name).toBe(true);
      if (!built.ok) continue;

      // 1) Strict ETA v1.2 JSON schema conformance
      const parsedJson = JSON.parse(built.receiptJson) as unknown;
      const schemaResult = EtaReceiptV12Schema.safeParse(parsedJson);
      expect(
        schemaResult.success,
        `${vec.name}: ${schemaResult.success ? "" : JSON.stringify(schemaResult.error.issues)}`
      ).toBe(true);
      if (!schemaResult.success) continue;
      const doc = schemaResult.data;

      // 2) Exact 2-decimal literal serialization on wire JSON (zero float drift)
      for (const moneyKey of [
        "totalSales",
        "totalCommercialDiscount",
        "totalItemsDiscount",
        "netAmount",
        "feesAmount",
        "totalAmount",
      ]) {
        const re = new RegExp(`"${moneyKey}":(-?\\d+\\.\\d{2})(,|})`);
        expect(
          built.receiptJson,
          `${vec.name} ${moneyKey} must be exact 2-decimal literal`
        ).toMatch(re);
      }

      // 3) Receipt-level arithmetic invariants in exact integer piastres
      const sumTotalSales = doc.itemData.reduce(
        (s, i) => s + toPiastres(i.totalSale),
        0
      );
      const sumLineDiscounts = doc.itemData.reduce(
        (s, i) =>
          s +
          (i.commercialDiscountData ?? []).reduce(
            (ds, d) => ds + toPiastres(d.amount),
            0
          ),
        0
      );
      const sumNetSale = doc.itemData.reduce(
        (s, i) => s + toPiastres(i.netSale),
        0
      );
      const sumTaxTotals = doc.taxTotals.reduce(
        (s, t) => s + toPiastres(t.amount),
        0
      );
      const sumExtraDiscounts = (doc.extraReceiptDiscountData ?? []).reduce(
        (s, d) => s + toPiastres(d.amount),
        0
      );

      expect(toPiastres(doc.totalSales)).toBe(sumTotalSales);
      expect(toPiastres(doc.totalCommercialDiscount)).toBe(sumLineDiscounts);
      expect(toPiastres(doc.netAmount)).toBe(sumNetSale);
      expect(toPiastres(doc.totalAmount)).toBe(
        sumNetSale + sumTaxTotals - sumExtraDiscounts
      );

      // 4) Payment method never emits deprecated "CC"
      expect(built.receiptJson).not.toContain('"paymentMethod":"CC"');
      expect(doc.header.uuid).toBe(vec.expectedUuid);
      expect(built.qrUrl).toBe(vec.expectedQrUrl);
    }
  });

  it("enforces cryptographic SHA-256 canonical signing sensitivity and unbroken multi-receipt POS chain", () => {
    // Verify chain linkage across all 5 vectors: s1 -> s2 -> r1(ref s1) -> RWR -> s3(B2B)
    const builtReceipts = vectors.receipts.map((v) => {
      const res = buildEtaReceiptV12(v.input);
      if (!res.ok) throw new Error(`Vector ${v.name} failed to build`);
      return { vec: v, res };
    });

    expect(builtReceipts[0]!.vec.input.previousUuid).toBe("");
    for (let i = 1; i < builtReceipts.length; i++) {
      expect(builtReceipts[i]!.vec.input.previousUuid).toBe(
        builtReceipts[i - 1]!.res.uuid
      );
    }
    // Return receipt (`r`) references Sale #1 UUID
    expect(builtReceipts[2]!.vec.input.referenceUuid).toBe(
      builtReceipts[0]!.res.uuid
    );

    // Independently recompute SHA-256 over canonical uppercase serialization with uuid=""
    const first = builtReceipts[0]!.res;
    const canonical = serializeEtaCanonical({
      ...first.receipt,
      header: { ...first.receipt.header, uuid: "" },
    });
    expect(canonical).toContain('"HEADER""DATETIMEISSUED"');
    expect(canonical).toContain('"UUID"""');
    expect(canonical).toContain('"ITEMDATA""ITEMDATA"');
    const independentHash = createHash("sha256")
      .update(canonical, "utf8")
      .digest("hex");
    expect(independentHash).toBe(first.uuid);
    expect(computeEtaReceiptUuid(first.receipt)).toBe(first.uuid);

    // Tampering any single field (1 piastre, 1 second, or previousUUID) MUST alter UUID
    const baseInput = vectors.receipts[0]!.input;
    const tamperedPrice = buildEtaReceiptV12({
      ...baseInput,
      totalPiastres: baseInput.totalPiastres + 1,
    });
    const tamperedTime = buildEtaReceiptV12({
      ...baseInput,
      dateTimeIssuedUtc: "2026-12-17T10:15:31Z",
    });
    const tamperedPrev = buildEtaReceiptV12({
      ...baseInput,
      previousUuid: "f".repeat(64),
    });
    expect(tamperedPrice.ok && tamperedPrice.uuid).not.toBe(first.uuid);
    expect(tamperedTime.ok && tamperedTime.uuid).not.toBe(first.uuid);
    expect(tamperedPrev.ok && tamperedPrev.uuid).not.toBe(first.uuid);
  });

  it("enforces official ETA PreProd & Prod endpoints and POS OAuth 2.0 wire headers without plaintext secrets", async () => {
    expect(ETA_ENDPOINTS.preprod).toEqual({
      idBase: "https://id.preprod.eta.gov.eg",
      apiBase: "https://api.preprod.invoicing.eta.gov.eg",
      portalBase: "https://preprod.invoicing.eta.gov.eg",
    });
    expect(ETA_ENDPOINTS.prod).toEqual({
      idBase: "https://id.eta.gov.eg",
      apiBase: "https://api.invoicing.eta.gov.eg",
      portalBase: "https://invoicing.eta.gov.eg",
    });

    // Secret Manager ref validation rejects raw plaintext secrets
    expect(
      SECRET_MANAGER_REF_REGEX.test(
        "projects/tashil-erp-dev/secrets/eta-client-secret/versions/latest"
      )
    ).toBe(true);
    expect(SECRET_MANAGER_REF_REGEX.test("raw-plaintext-secret")).toBe(false);
    const smLoader = createSecretManagerLoader();
    await expect(smLoader.loadSecret("raw-plaintext-secret")).rejects.toThrow(
      /Invalid Secret Manager resource reference/
    );

    // POS OAuth 2.0 token request wire contract against PreProd
    const requests: Array<{
      url: string;
      method: string;
      headers: Readonly<Record<string, string>>;
      body?: string;
    }> = [];
    let currentMs = 1_700_000_000_000;
    const fakeSecrets: SecretLoader = {
      async loadSecret(ref) {
        return ref.includes("preshared") ? "psk-preprod-test" : "sec-preprod-test";
      },
    };
    const transport: EtaHttpTransport = {
      async request(params): Promise<EtaHttpResponse> {
        requests.push(params);
        return {
          status: 200,
          body: JSON.stringify({
            access_token: `tok-${requests.length}`,
            expires_in: 3600,
            token_type: "Bearer",
          }),
        };
      },
    };

    const auth = new EtaAuthClient(fakeSecrets, transport, () => currentMs);
    const reqBase = {
      companyId: "01J0000000C0MPANY000000001",
      deviceId: "01J0000000DEV1CE0000000001",
      environment: "preprod" as const,
      clientId: "preprod-pos-client-id",
      clientSecretRef:
        "projects/tashil-erp-dev/secrets/eta-client-secret/versions/latest",
      posSerial: "V3-TEST-0001",
      posOsVersion: "Android 13 Go",
      posModelFramework: "SUNMI V3",
      presharedKeyRef:
        "projects/tashil-erp-dev/secrets/eta-preshared-key/versions/latest",
    };

    const token1 = await auth.getPosAccessToken(reqBase);
    expect(token1).toBe("tok-1");
    expect(requests).toHaveLength(1);
    expect(requests[0]!.url).toBe(
      "https://id.preprod.eta.gov.eg/connect/token"
    );
    expect(requests[0]!.method).toBe("POST");
    expect(requests[0]!.headers["Content-Type"]).toBe(
      "application/x-www-form-urlencoded"
    );
    expect(requests[0]!.headers.posserial).toBe("V3-TEST-0001");
    expect(requests[0]!.headers.pososversion).toBe("Android 13 Go");
    expect(requests[0]!.headers.posmodelframework).toBe("SUNMI V3");
    expect(requests[0]!.headers.presharedkey).toBe("psk-preprod-test");
    expect(requests[0]!.body).toContain("grant_type=client_credentials");
    expect(requests[0]!.body).toContain("client_id=preprod-pos-client-id");
    expect(requests[0]!.body).toContain("client_secret=sec-preprod-test");

    // Cached inside safety window (3600s - 300s) -> zero extra HTTP calls
    currentMs += 30 * 60 * 1000;
    expect(await auth.getPosAccessToken(reqBase)).toBe("tok-1");
    expect(requests).toHaveLength(1);

    // Explicit forceRefresh (Late Submission Request) fetches fresh token
    expect(
      await auth.getPosAccessToken({ ...reqBase, forceRefresh: true })
    ).toBe("tok-2");
    expect(requests).toHaveLength(2);

    // Non-200 classification: 401 non-retryable, 429/503 retryable
    const failTransport = (status: number): EtaHttpTransport => ({
      async request() {
        return { status, body: '{"error":"invalid_client"}' };
      },
    });
    const auth401 = new EtaAuthClient(fakeSecrets, failTransport(401));
    await expect(auth401.getPosAccessToken(reqBase)).rejects.toMatchObject({
      name: EtaAuthError.name,
      statusCode: 401,
      retryable: false,
    });
    const auth429 = new EtaAuthClient(fakeSecrets, failTransport(429));
    await expect(auth429.getPosAccessToken(reqBase)).rejects.toMatchObject({
      name: EtaAuthError.name,
      statusCode: 429,
      retryable: true,
    });
  });

  it("enforces PreProd receiptsubmissions wire payload, Rule #24 batch size (1..100), polling, and orphan lookup", async () => {
    const built = buildEtaReceiptV12(vectors.receipts[0]!.input);
    if (!built.ok) throw new Error("Failed to build base receipt");

    const captured: Array<{
      url: string;
      method: string;
      headers: Readonly<Record<string, string>>;
      body?: string;
    }> = [];
    let nextResponse: EtaHttpResponse = {
      status: 202,
      body: JSON.stringify({
        submissionId: "SUB-PREPROD-001",
        acceptedDocuments: [
          {
            uuid: built.uuid,
            receiptNumber: vectors.receipts[0]!.input.receiptNumber,
            longId: "LONG-ID-001",
          },
        ],
        rejectedDocuments: [],
      }),
    };

    const client = new EtaReceiptApiClient({
      async request(params) {
        captured.push(params);
        return nextResponse;
      },
    });

    // Rule #24 batch size guard: 0 and 101 rejected before HTTP call
    await expect(
      client.submitPosBatch({
        environment: "preprod",
        accessToken: "tok",
        receipts: [],
      })
    ).rejects.toThrow(/1\.\.100/);
    const oversized = Array.from({ length: 101 }, (_, i) => ({
      receiptNumber: `R-${i}`,
      uuid: built.uuid,
      receiptJson: built.receiptJson,
    }));
    await expect(
      client.submitPosBatch({
        environment: "preprod",
        accessToken: "tok",
        receipts: oversized,
      })
    ).rejects.toThrow(/1\.\.100/);
    expect(captured).toHaveLength(0);

    // Valid single-POS PreProd batch preserves exact raw receiptJson decimals
    const submitRes = await client.submitPosBatch({
      environment: "preprod",
      accessToken: "preprod-bearer",
      receipts: [
        {
          receiptNumber: vectors.receipts[0]!.input.receiptNumber,
          uuid: built.uuid,
          receiptJson: built.receiptJson,
        },
      ],
    });
    expect(submitRes.submissionId).toBe("SUB-PREPROD-001");
    expect(submitRes.acceptedDocuments).toHaveLength(1);
    expect(captured[0]!.url).toBe(
      "https://api.preprod.invoicing.eta.gov.eg/api/v1/receiptsubmissions"
    );
    expect(captured[0]!.headers.Authorization).toBe("Bearer preprod-bearer");
    expect(captured[0]!.body).toBe(`{"receipts":[${built.receiptJson}]}`);

    // Polling submission details on PreProd
    nextResponse = {
      status: 200,
      body: JSON.stringify({
        submissionId: "SUB-PREPROD-001",
        status: "Valid",
        receipts: [
          {
            uuid: built.uuid,
            receiptNumber: vectors.receipts[0]!.input.receiptNumber,
            longId: "LONG-ID-001",
            status: "Valid",
            errors: [],
          },
        ],
      }),
    };
    const details = await client.getSubmissionDetails({
      environment: "preprod",
      accessToken: "preprod-bearer",
      submissionId: "SUB-PREPROD-001",
    });
    expect(details.status).toBe("Valid");
    expect(details.receipts[0]!.uuid).toBe(built.uuid);
    expect(captured[1]!.url).toBe(
      "https://api.preprod.invoicing.eta.gov.eg/api/v1/receiptsubmissions/SUB-PREPROD-001/details?pageNo=1&pageSize=100"
    );

    // Orphan recovery: 404 returns found: false; 200 returns receipt status
    nextResponse = { status: 404, body: "" };
    const missing = await client.getReceiptDetails({
      environment: "preprod",
      accessToken: "preprod-bearer",
      uuid: built.uuid,
    });
    expect(missing.found).toBe(false);
    expect(captured[2]!.url).toBe(
      `https://api.preprod.invoicing.eta.gov.eg/api/v1/receipts/${built.uuid}/details`
    );

    // 422 is non-retryable; 503 is retryable
    nextResponse = { status: 422, body: '{"error":"schema_invalid"}' };
    await expect(
      client.submitPosBatch({
        environment: "preprod",
        accessToken: "preprod-bearer",
        receipts: [
          {
            receiptNumber: vectors.receipts[0]!.input.receiptNumber,
            uuid: built.uuid,
            receiptJson: built.receiptJson,
          },
        ],
      })
    ).rejects.toMatchObject({
      name: EtaApiError.name,
      statusCode: 422,
      retryable: false,
    });

    nextResponse = { status: 503, body: "Service Unavailable" };
    await expect(
      client.getReceiptDetails({
        environment: "preprod",
        accessToken: "preprod-bearer",
        uuid: built.uuid,
      })
    ).rejects.toMatchObject({
      name: EtaApiError.name,
      statusCode: 503,
      retryable: true,
    });
  });

  it("ships a PreProd smoke harness that targets preprod only and contains zero hardcoded secrets", () => {
    const smokePath = resolve(
      __dirname,
      "../../scripts/eta_preprod_smoke.mjs"
    );
    expect(existsSync(smokePath)).toBe(true);
    const script = readFileSync(smokePath, "utf8");
    expect(script).toContain("preprod");
    expect(script).not.toContain("https://api.invoicing.eta.gov.eg");
    expect(script).not.toContain("https://id.eta.gov.eg");
    expect(script).toContain("process.env");
  });
});
