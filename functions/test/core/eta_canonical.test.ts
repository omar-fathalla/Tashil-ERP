import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { describe, expect, it } from "vitest";
import {
  buildEtaQrString,
  buildEtaReceiptV12,
  computeEtaReceiptUuid,
  etaDecimal,
  formatBasisPointsEtaDecimal,
  formatEtaQrDateTime,
  formatEtaUtcDateTime,
  formatMilliEtaDecimal,
  formatPiastresEtaDecimal,
  mapPaymentMethodToEta,
  serializeEtaCanonical,
  stringifyEtaJson,
  type BuildEtaReceiptInput,
  type EtaValue,
} from "../../src/core/etaCanonical";

interface EtaVectorFile {
  readonly piastresFormat: ReadonlyArray<{ piastres: number; expected: string }>;
  readonly milliFormat: ReadonlyArray<{ milli: number; expected: string }>;
  readonly basisPointsFormat: ReadonlyArray<{ bp: number; expected: string }>;
  readonly qrDateTime: ReadonlyArray<{ fullUtc: string; expectedQr: string }>;
  readonly canonicalSimple: { input: EtaValue; expected: string };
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

describe("ETA e-Receipt v1.2 canonicalization & shared test vectors (TAS2-42)", () => {
  it("formats piastres, milli quantities, and basis points identically to vectors", () => {
    for (const v of vectors.piastresFormat) {
      expect(formatPiastresEtaDecimal(v.piastres)).toBe(v.expected);
    }
    for (const v of vectors.milliFormat) {
      expect(formatMilliEtaDecimal(v.milli)).toBe(v.expected);
    }
    for (const v of vectors.basisPointsFormat) {
      expect(formatBasisPointsEtaDecimal(v.bp)).toBe(v.expected);
    }
    expect(() => formatPiastresEtaDecimal(12.5)).toThrow();
    expect(() => formatMilliEtaDecimal(1.2)).toThrow();
    expect(() => formatBasisPointsEtaDecimal(14.5)).toThrow();
  });

  it("formats full UTC timestamps and QR minute-precision timestamps", () => {
    expect(formatEtaUtcDateTime(Date.UTC(2026, 11, 17, 10, 15, 30))).toBe(
      "2026-12-17T10:15:30Z"
    );
    expect(() => formatEtaUtcDateTime(Number.NaN)).toThrow();
    for (const v of vectors.qrDateTime) {
      expect(formatEtaQrDateTime(v.fullUtc)).toBe(v.expectedQr);
    }
    expect(() => formatEtaQrDateTime("not-a-timestamp")).toThrow();
  });

  it("matches ETA canonical serialization for nested objects, arrays, and decimals", () => {
    expect(serializeEtaCanonical(vectors.canonicalSimple.input)).toBe(
      vectors.canonicalSimple.expected
    );
    expect(serializeEtaCanonical(null)).toBe('""');
    expect(serializeEtaCanonical(42)).toBe('"42"');
    expect(serializeEtaCanonical(true)).toBe('"true"');
    expect(serializeEtaCanonical(etaDecimal("114.00"))).toBe('"114.00"');
    expect(serializeEtaCanonical(["a", "b"])).toBe('"a""b"');
  });

  it("serializes exact JSON decimal literals without float drift", () => {
    const json = stringifyEtaJson({
      totalAmount: etaDecimal("1000.00"),
      empty: null,
      count: 2,
      flag: false,
      arr: [etaDecimal("12.50"), "ok"],
      skipped: undefined,
    });
    expect(json).toBe(
      '{"totalAmount":1000.00,"empty":null,"count":2,"flag":false,"arr":[12.50,"ok"]}'
    );
  });

  it("matches every shared receipt vector (s, r, RWR, exact casing, UUID, QR #Total)", () => {
    for (const vec of vectors.receipts) {
      const built = buildEtaReceiptV12(vec.input);
      expect(built.ok, vec.name).toBe(true);
      if (!built.ok) continue;

      expect(built.uuid, `${vec.name} uuid`).toBe(vec.expectedUuid);
      expect(built.qrUrl, `${vec.name} qrUrl`).toBe(vec.expectedQrUrl);
      expect(built.receiptJson, `${vec.name} totalAmount in JSON`).toContain(
        `"totalAmount":${vec.expectedTotalAmount}`
      );
      expect(built.receiptJson, `${vec.name} exact receiptType casing`).toContain(
        `"receiptType":"${vec.input.receiptType}"`
      );
      expect(computeEtaReceiptUuid(built.receipt)).toBe(vec.expectedUuid);
    }
  });

  it("maps payment tenders to ETA codes (card -> V never CC, dominant tender wins)", () => {
    expect(mapPaymentMethodToEta(undefined)).toBe("C");
    expect(mapPaymentMethodToEta([])).toBe("C");
    expect(mapPaymentMethodToEta([{ method: "cash", amount: 5000 }])).toBe("C");
    expect(mapPaymentMethodToEta([{ method: "card", amount: 5000 }])).toBe("V");
    expect(mapPaymentMethodToEta([{ method: "wallet", amount: 5000 }])).toBe("O");
    expect(mapPaymentMethodToEta([{ method: "credit", amount: 5000 }])).toBe("O");
    expect(
      mapPaymentMethodToEta([
        { method: "cash", amount: 2000 },
        { method: "card", amount: 8000 },
      ])
    ).toBe("V");
  });

  it("returns structured validation errors (never throws) on missing ETA product/branch codes", () => {
    const res = buildEtaReceiptV12({
      environment: "preprod",
      receiptType: "r",
      receiptNumber: "RET-001",
      dateTimeIssuedUtc: "2026-12-17T10:15:30Z",
      previousUuid: "",
      referenceUuid: "short",
      sellerRin: "123",
      companyTradeName: "Shop",
      branchCode: "",
      branchAddress: {},
      deviceSerialNumber: "",
      activityCode: "",
      items: [
        {
          lineNo: 1,
          productId: "p1",
          productName: "Uncoded Item",
          quantityMilli: 1000,
          unitPrice: 1000,
          lineDiscount: 0,
          lineTax: 0,
          lineTotal: 1000,
          vatRateBp: 0,
          etaItemType: "BAD",
          etaItemCode: "",
          etaUnitCode: "",
        },
      ],
      invoiceDiscountPiastres: 100,
      totalPiastres: 900,
      paymentMethod: "C",
    });

    expect(res.ok).toBe(false);
    if (res.ok) return;
    const codes = res.errors.map((e) => e.code);
    expect(codes).toContain("MISSING_SELLER_RIN");
    expect(codes).toContain("MISSING_ACTIVITY_CODE");
    expect(codes).toContain("MISSING_BRANCH_CODE");
    expect(codes).toContain("MISSING_POS_SERIAL");
    expect(codes).toContain("MISSING_REFERENCE_UUID");
    expect(codes).toContain("INVALID_ETA_ITEM_TYPE");
    expect(codes).toContain("MISSING_ETA_ITEM_CODE");
    expect(codes).toContain("MISSING_ETA_UNIT_CODE");
  });

  it("includes extraReceiptDiscountData without double-counting totalCommercialDiscount", () => {
    const built = buildEtaReceiptV12({
      ...vectors.receipts[0]!.input,
      invoiceDiscountPiastres: 400,
      totalPiastres: 11000,
      buyerId: "29801011234567",
      buyerName: "Ahmed",
      referenceOldUuid: "a".repeat(64),
    });
    expect(built.ok).toBe(true);
    if (!built.ok) return;
    expect(built.receiptJson).toContain('"totalCommercialDiscount":0.00');
    expect(built.receiptJson).toContain('"extraReceiptDiscountData":[{"amount":4.00,"description":"Invoice Discount"}]');
    expect(built.receiptJson).toContain('"referenceOldUUID":"' + "a".repeat(64) + '"');
    expect(
      buildEtaQrString({
        environment: "prod",
        uuid: built.uuid,
        dateTimeIssuedUtc: "2026-12-17T10:15:30Z",
        totalPiastres: 11000,
        issuerRin: "123456789",
      })
    ).toContain("#Total:110.00,IssuerRIN:123456789");
  });
});
