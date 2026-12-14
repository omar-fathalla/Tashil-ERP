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
  roundDiv,
} from "../../src/core/money";
import { hasPermission, PERMISSIONS } from "../../src/core/permissions";
import { hashPin, verifyPin } from "../../src/core/pin";
import {
  extractUlidTimestampMs,
  isValidUlid,
  UlidFactory,
} from "../../src/core/ulid";

const VECTORS_DIR = path.resolve(__dirname, "../../../shared/test-vectors");

describe("shared/test-vectors/money.json", () => {
  const vectors = JSON.parse(
    fs.readFileSync(path.join(VECTORS_DIR, "money.json"), "utf8")
  ) as {
    roundDiv: Array<{ numerator: number; denominator: number; expected: number }>;
    computeLine: Array<{
      name: string;
      unitPrice: number;
      quantityMilli: number;
      lineDiscount: number;
      vatRateBp: number;
      pricesIncludeVat: boolean;
      expected: {
        lineGross: number;
        lineNet: number;
        lineTax: number;
        lineTotal: number;
      };
    }>;
    computeInvoice: Array<{
      name: string;
      pricesIncludeVat: boolean;
      invoiceDiscount: number;
      lines: LinePriceInput[];
      expected: {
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

  it("matches every computeInvoice vector", () => {
    for (const tc of vectors.computeInvoice) {
      const result = computeInvoice({
        lines: tc.lines,
        invoiceDiscount: tc.invoiceDiscount,
        pricesIncludeVat: tc.pricesIncludeVat,
      });
      expect(result.allocatedInvoiceDiscounts, tc.name).toEqual(
        tc.expected.allocatedInvoiceDiscounts
      );
      expect(result.subTotal, tc.name).toBe(tc.expected.subTotal);
      expect(result.discount, tc.name).toBe(tc.expected.discount);
      expect(result.tax, tc.name).toBe(tc.expected.tax);
      expect(result.total, tc.name).toBe(tc.expected.total);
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

  it("rejects non-integer floating-point numbers", () => {
    expect(() => canonicalJson({ price: 12.5 })).toThrow(RangeError);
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
        enabledModules: ["core", "sync_admin", "products", "inventory", "cash_shifts", "pos"],
        permission: PERMISSIONS.posSell,
      })
    ).toBe(true);
  });

  it("hashes and verifies 4-6 digit PINs using pbkdf2-sha256 format", () => {
    const encoded = hashPin("2580");
    expect(encoded).toMatch(/^pbkdf2-sha256\$100000\$[A-Za-z0-9+/=]+\$[A-Za-z0-9+/=]+$/);
    expect(verifyPin("2580", encoded)).toBe(true);
    expect(verifyPin("0000", encoded)).toBe(false);
    expect(() => hashPin("12")).toThrow();
  });

  it("omits bids from claims when branch count exceeds 20 to stay under 1000 bytes", () => {
    const manyBranches = Array.from({ length: 25 }, (_, i) =>
      `01JDQ4T7ZB5M8K2W9X3N6R1P${String(i).padStart(2, "0")}`
    );
    const claims = buildMemberClaims({
      companyId: "01JDQ4T7ZB5M8K2W9X3N6R1P0C",
      memberId: "01JDQ4T7ZB5M8K2W9X3N6R1P0D",
      roleId: "manager",
      branchIds: manyBranches,
      enabledModules: ["core", "sync_admin", "products", "inventory", "cash_shifts", "pos"],
      permissionsVersion: 3,
    });
    expect(claims.bids).toBeUndefined();
    expect(claimsByteLength(claims as unknown as Record<string, unknown>)).toBeLessThanOrEqual(
      MAX_CUSTOM_CLAIMS_BYTES
    );
  });
});
