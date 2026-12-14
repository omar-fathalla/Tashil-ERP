import * as fs from "node:fs";
import * as path from "node:path";
import { describe, expect, it } from "vitest";
import { canonicalJson } from "../../src/core/canonicalJson";
import {
  buildMemberClaims,
  claimsByteLength,
  MAX_CUSTOM_CLAIMS_BYTES,
} from "../../src/core/claims";
import { computePayloadHash } from "../../src/core/hash";
import { validateModules } from "../../src/core/modules";
import {
  computeInvoice,
  computeLine,
  LinePriceInput,
  LinePriceResult,
  roundDiv,
  roundMulDiv,
} from "../../src/core/money";
import { hasPermission, PERMISSIONS } from "../../src/core/permissions";
import { hashPin, verifyPin } from "../../src/core/pin";
import {
  encodeTimestamp,
  extractUlidTimestampMs,
  isValidUlid,
  nextUlid,
  UlidFactory,
} from "../../src/core/ulid";

const VECTORS_DIR = path.resolve(__dirname, "../../../shared/test-vectors");

describe("shared/test-vectors/money.json", () => {
  const vectors = JSON.parse(
    fs.readFileSync(path.join(VECTORS_DIR, "money.json"), "utf8")
  ) as {
    roundDiv: Array<{ numerator: number; denominator: number; expected: number }>;
    roundMulDiv: Array<{
      a: number;
      b: number;
      denominator: number;
      expected: number;
    }>;
    computeLine: Array<{
      name: string;
      unitPrice: number;
      quantityMilli: number;
      lineDiscount: number;
      vatRateBp: number;
      pricesIncludeVat: boolean;
      expected: LinePriceResult;
    }>;
    computeInvoice: Array<{
      name: string;
      pricesIncludeVat: boolean;
      invoiceDiscount: number;
      lines: LinePriceInput[];
      expected: {
        lines: LinePriceResult[];
        allocatedInvoiceDiscounts: number[];
        subTotal: number;
        discount: number;
        tax: number;
        total: number;
      };
    }>;
  };

  it("matches every roundDiv vector (half away from zero)", () => {
    for (const tc of vectors.roundDiv) {
      expect(roundDiv(tc.numerator, tc.denominator)).toBe(tc.expected);
    }
  });

  it("matches every roundMulDiv BigInt vector", () => {
    for (const tc of vectors.roundMulDiv) {
      expect(roundMulDiv(tc.a, tc.b, tc.denominator)).toBe(tc.expected);
    }
  });

  it("matches every computeLine vector", () => {
    for (const tc of vectors.computeLine) {
      const result = computeLine(
        {
          unitPrice: tc.unitPrice,
          quantityMilli: tc.quantityMilli,
          lineDiscount: tc.lineDiscount,
          vatRateBp: tc.vatRateBp,
        },
        tc.pricesIncludeVat
      );
      expect(result, tc.name).toEqual(tc.expected);
    }
  });

  it("matches every computeInvoice vector and total = sum of lines", () => {
    for (const tc of vectors.computeInvoice) {
      const result = computeInvoice({
        lines: tc.lines,
        invoiceDiscount: tc.invoiceDiscount,
        pricesIncludeVat: tc.pricesIncludeVat,
      });
      expect(result.lines, tc.name).toEqual(tc.expected.lines);
      expect(result.allocatedInvoiceDiscounts, tc.name).toEqual(
        tc.expected.allocatedInvoiceDiscounts
      );
      expect(result.subTotal, tc.name).toBe(tc.expected.subTotal);
      expect(result.discount, tc.name).toBe(tc.expected.discount);
      expect(result.tax, tc.name).toBe(tc.expected.tax);
      expect(result.total, tc.name).toBe(tc.expected.total);

      const sumGross = result.lines.reduce((s, l) => s + l.lineGross, 0);
      const sumTax = result.lines.reduce((s, l) => s + l.lineTax, 0);
      const sumTotal = result.lines.reduce((s, l) => s + l.lineTotal, 0);
      expect(result.subTotal, tc.name).toBe(sumGross);
      expect(result.tax, tc.name).toBe(sumTax);
      expect(result.total, tc.name).toBe(sumTotal);
    }
  });

  it("keeps integer-only BigInt money math and symmetric returns", () => {
    const moneySrc = fs.readFileSync(
      path.resolve(__dirname, "../../src/core/money.ts"),
      "utf8"
    );
    expect(moneySrc).not.toMatch(/\bparseFloat\b|Math\.round|Math\.floor/);

    let state = 95002;
    const nextRand = (max: number): number => {
      state = (state * 1664525 + 1013904223) >>> 0;
      return state % max;
    };

    for (let i = 0; i < 1000; i++) {
      const count = 1 + nextRand(5);
      const saleLines: LinePriceInput[] = [];
      const returnLines: LinePriceInput[] = [];
      let preNetTotal = 0;

      for (let j = 0; j < count; j++) {
        const unitPrice = 50 + nextRand(50000);
        const quantityMilli = j === 0 ? 5 : 1 + nextRand(5000);
        const gross = roundMulDiv(unitPrice, quantityMilli, 1000);
        const lineDiscount =
          gross > 20 ? nextRand(Math.trunc(gross / 2)) : 0;
        const vatRateBp = 1400;
        saleLines.push({ unitPrice, quantityMilli, lineDiscount, vatRateBp });
        returnLines.push({
          unitPrice,
          quantityMilli: -quantityMilli,
          lineDiscount: -lineDiscount,
          vatRateBp,
        });
        preNetTotal += gross - lineDiscount;
      }

      const invoiceDiscount =
        preNetTotal > 20 ? nextRand(Math.trunc(preNetTotal / 4)) : 0;
      const pricesIncludeVat = i % 2 === 0;

      const sale = computeInvoice({
        lines: saleLines,
        invoiceDiscount,
        pricesIncludeVat,
      });
      const ret = computeInvoice({
        lines: returnLines,
        invoiceDiscount: -invoiceDiscount,
        pricesIncludeVat,
      });

      const neg = (n: number): number => (n === 0 ? 0 : -n);
      expect(sale.total).toBe(sale.lines.reduce((s, l) => s + l.lineTotal, 0));
      expect(ret.subTotal).toBe(neg(sale.subTotal));
      expect(ret.discount).toBe(neg(sale.discount));
      expect(ret.tax).toBe(neg(sale.tax));
      expect(ret.total).toBe(neg(sale.total));
    }
  });
});

describe("shared/test-vectors/canonical-json.json", () => {
  const vectors = JSON.parse(
    fs.readFileSync(path.join(VECTORS_DIR, "canonical-json.json"), "utf8")
  ) as {
    hashVersion: string;
    cases: Array<{
      name: string;
      input: Record<string, unknown>;
      expectedCanonical: string;
      expectedSha256: string;
    }>;
  };

  it("produces byte-identical canonical JSON and SHA-256 digests", () => {
    for (const tc of vectors.cases) {
      expect(canonicalJson(tc.input), tc.name).toBe(tc.expectedCanonical);
      expect(computePayloadHash(tc.input), tc.name).toBe(tc.expectedSha256);
    }
  });

  it("rejects non-integer floating-point numbers and normalizes -0", () => {
    expect(() => canonicalJson({ price: 12.5 })).toThrow(RangeError);
    expect(canonicalJson({ negZero: -0 })).toBe('{"negZero":0}');
  });
});

describe("shared/test-vectors/ulid.json & monotonic UlidFactory", () => {
  const vectors = JSON.parse(
    fs.readFileSync(path.join(VECTORS_DIR, "ulid.json"), "utf8")
  ) as {
    valid: Array<{ ulid: string; timestampMs: number }>;
    invalid: string[];
  };

  it("validates ULIDs and extracts timestamps accurately", () => {
    for (const item of vectors.valid) {
      expect(isValidUlid(item.ulid)).toBe(true);
      expect(extractUlidTimestampMs(item.ulid)).toBe(item.timestampMs);
    }
    for (const bad of vectors.invalid) {
      expect(isValidUlid(bad), `expected invalid: ${bad}`).toBe(false);
    }
  });

  it("stays strictly monotonic even when the clock moves backwards", () => {
    let clock = 1732722368491;
    const factory = new UlidFactory({
      now: () => clock,
      randomBytes: () => new Uint8Array([0, 0, 0, 0, 0, 0, 0, 0, 0, 1]),
    });

    const id1 = factory.next();
    clock -= 5000; // simulate clock regression
    const id2 = factory.next();
    const id3 = factory.next();

    expect(isValidUlid(id1)).toBe(true);
    expect(id2 > id1).toBe(true);
    expect(id3 > id2).toBe(true);
    expect(extractUlidTimestampMs(id2)).toBe(1732722368491);
  });

  it("stays strictly monotonic inside the same millisecond", () => {
    const fixedMs = 1732722368491;
    const factory = new UlidFactory({ now: () => fixedMs });
    const ids = Array.from({ length: 256 }, () => factory.next());
    const expectedPrefix = encodeTimestamp(fixedMs);

    for (let i = 0; i < ids.length; i++) {
      const id = ids[i]!;
      expect(isValidUlid(id)).toBe(true);
      expect(id.slice(0, 10)).toBe(expectedPrefix);
      expect(extractUlidTimestampMs(id)).toBe(fixedMs);
      if (i > 0) {
        expect(id > ids[i - 1]!).toBe(true);
      }
    }
  });

  it("encodes a timestamp close to current device time", () => {
    const beforeMs = Date.now();
    const id = nextUlid();
    const afterMs = Date.now();

    expect(isValidUlid(id)).toBe(true);
    const encodedMs = extractUlidTimestampMs(id);
    expect(encodedMs).toBeGreaterThanOrEqual(beforeMs);
    expect(encodedMs).toBeLessThanOrEqual(afterMs);
  });
});

describe("modules, permissions, PIN hashing, and claims sizing", () => {
  it("rejects pos without products, inventory, and cash_shifts", () => {
    const res = validateModules(["core", "sync_admin", "pos"]);
    expect(res.valid).toBe(false);
    expect(res.missingDependencies).toEqual(
      expect.arrayContaining([
        { module: "pos", requires: "products" },
        { module: "pos", requires: "inventory" },
        { module: "pos", requires: "cash_shifts" },
      ])
    );
  });

  it("accepts valid module graph with dependencies satisfied", () => {
    const res = validateModules([
      "core",
      "sync_admin",
      "products",
      "inventory",
      "cash_shifts",
      "pos",
      "eta",
    ]);
    expect(res.valid).toBe(true);
  });

  it("ignores role permissions when their module is disabled", () => {
    expect(
      hasPermission({
        roleId: "owner",
        rolePermissions: [],
        enabledModules: ["core", "sync_admin"],
        permission: PERMISSIONS.posSell,
      })
    ).toBe(false);

    expect(
      hasPermission({
        roleId: "cashier",
        rolePermissions: [PERMISSIONS.posSell],
        enabledModules: [
          "core",
          "sync_admin",
          "products",
          "inventory",
          "cash_shifts",
          "pos",
        ],
        permission: PERMISSIONS.posSell,
      })
    ).toBe(true);
  });

  it("hashes and verifies 4-6 digit PINs using pbkdf2-sha256 format", () => {
    const encoded = hashPin("2580");
    expect(encoded).toMatch(
      /^pbkdf2-sha256\$100000\$[A-Za-z0-9+/=]+\$[A-Za-z0-9+/=]+$/
    );
    expect(verifyPin("2580", encoded)).toBe(true);
    expect(verifyPin("0000", encoded)).toBe(false);
    expect(() => hashPin("12")).toThrow();
  });

  it("omits bids from claims when branch count exceeds 20 to stay under 1000 bytes", () => {
    const manyBranches = Array.from(
      { length: 25 },
      (_, i) => `01JDQ4T7ZB5M8K2W9X3N6R1P${String(i).padStart(2, "0")}`
    );
    const claims = buildMemberClaims({
      companyId: "01JDQ4T7ZB5M8K2W9X3N6R1P0C",
      memberId: "01JDQ4T7ZB5M8K2W9X3N6R1P0D",
      roleId: "manager",
      branchIds: manyBranches,
      enabledModules: [
        "core",
        "sync_admin",
        "products",
        "inventory",
        "cash_shifts",
        "pos",
      ],
      permissionsVersion: 3,
    });
    expect(claims.bids).toBeUndefined();
    expect(
      claimsByteLength(claims as unknown as Record<string, unknown>)
    ).toBeLessThanOrEqual(MAX_CUSTOM_CLAIMS_BYTES);
  });
});
