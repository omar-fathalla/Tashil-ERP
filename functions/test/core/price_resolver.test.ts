import * as fs from "node:fs";
import * as path from "node:path";
import { describe, expect, it } from "vitest";
import {
  PriceResolutionSource,
  resolveProductPrice,
} from "../../src/core/priceResolver";

const VECTORS_PATH = path.resolve(
  __dirname,
  "../../../shared/test-vectors/pricing.json"
);

interface PricingVector {
  name: string;
  input: {
    companyBasePrice: number;
    branchBasePrice: number | null;
    isPackagingUnit: boolean;
    factorMilli: number;
    productUnitPrice: number | null;
    branchUnitPrice: number | null;
  };
  expected: {
    pricePiastres: number;
    source: PriceResolutionSource;
  };
}

describe("shared/test-vectors/pricing.json (core-schema §3.6)", () => {
  const payload = JSON.parse(fs.readFileSync(VECTORS_PATH, "utf8")) as {
    vectors: PricingVector[];
  };

  it("matches every shared pricing vector", () => {
    expect(payload.vectors.length).toBeGreaterThanOrEqual(12);
    for (const tc of payload.vectors) {
      const actual = resolveProductPrice(tc.input);
      expect(actual, tc.name).toEqual(tc.expected);
    }
  });

  it("uses sensible defaults for optional fields", () => {
    expect(resolveProductPrice({ companyBasePrice: 2500 })).toEqual({
      pricePiastres: 2500,
      source: "companyBase",
    });
  });

  it("rejects negative, fractional, or non-positive inputs", () => {
    expect(() => resolveProductPrice({ companyBasePrice: -1 })).toThrow(
      RangeError
    );
    expect(() => resolveProductPrice({ companyBasePrice: 12.5 })).toThrow(
      RangeError
    );
    expect(() =>
      resolveProductPrice({ companyBasePrice: 100, branchBasePrice: -5 })
    ).toThrow(RangeError);
    expect(() =>
      resolveProductPrice({
        companyBasePrice: 100,
        isPackagingUnit: true,
        productUnitPrice: -1,
      })
    ).toThrow(RangeError);
    expect(() =>
      resolveProductPrice({
        companyBasePrice: 100,
        isPackagingUnit: true,
        branchUnitPrice: -1,
      })
    ).toThrow(RangeError);
    expect(() =>
      resolveProductPrice({
        companyBasePrice: 100,
        isPackagingUnit: true,
        factorMilli: 0,
      })
    ).toThrow(RangeError);
    expect(() =>
      resolveProductPrice({
        companyBasePrice: 100,
        isPackagingUnit: true,
        factorMilli: -1000,
      })
    ).toThrow(RangeError);
    expect(() =>
      resolveProductPrice({
        companyBasePrice: 100,
        isPackagingUnit: true,
        factorMilli: 1.5,
      })
    ).toThrow(RangeError);
  });
});
