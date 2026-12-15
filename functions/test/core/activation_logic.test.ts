import { describe, expect, it } from "vitest";
import {
  ActivateDeviceSchema,
  hashActivationCode,
  mintActivationCode,
  validateActivationForConsume,
} from "../../src/core/activationLogic";
import { nextUlid } from "../../src/core/ulid";

describe("Core activationLogic unit tests (TAS2-111)", () => {
  const branchA = nextUlid();
  const branchB = nextUlid();

  it("mints high-entropy URL-safe codes and hashes deterministically", () => {
    const code1 = mintActivationCode();
    const code2 = mintActivationCode();
    expect(code1).not.toBe(code2);
    expect(code1.length).toBeGreaterThanOrEqual(32);
    expect(hashActivationCode(code1)).toBe(hashActivationCode(`  ${code1}  `));
    expect(hashActivationCode(code1)).toMatch(/^[0-9a-f]{64}$/);
  });

  it("validates ActivateDeviceSchema with and without activationCode", () => {
    expect(
      ActivateDeviceSchema.safeParse({
        branchId: branchA,
        label: "POS 1",
      }).success
    ).toBe(true);

    expect(
      ActivateDeviceSchema.safeParse({
        branchId: branchA,
        label: "POS 1",
        activationCode: "ACT-CODE-1234567890",
      }).success
    ).toBe(true);

    expect(
      ActivateDeviceSchema.safeParse({
        branchId: branchA,
        label: "POS 1",
        activationCode: "short",
      }).success
    ).toBe(false);

    expect(
      ActivateDeviceSchema.safeParse({
        branchId: branchA,
        label: "POS 1",
        activationCode: "bad code with spaces!!",
      }).success
    ).toBe(false);
  });

  it("enforces single-use, branch match, revocation, and expiry checks", () => {
    const nowMs = 1_750_000_000_000;

    // Missing doc -> first use creates the consumption record.
    expect(
      validateActivationForConsume({
        existing: undefined,
        branchId: branchA,
        nowMs,
      })
    ).toBe("create");

    // Pre-issued unused doc within expiry and matching branch -> consume.
    expect(
      validateActivationForConsume({
        existing: {
          status: "pending",
          usedAt: null,
          branchId: branchA,
          expiresAt: { toMillis: () => nowMs + 60_000 },
        },
        branchId: branchA,
        nowMs,
      })
    ).toBe("consume_existing");

    // Already consumed (`usedAt` set) -> already-exists.
    expect(() =>
      validateActivationForConsume({
        existing: {
          status: "used",
          usedAt: { toMillis: () => nowMs - 1_000 },
          branchId: branchA,
        },
        branchId: branchA,
        nowMs,
      })
    ).toThrow(/already been used/);

    // Failed provisioning doc -> already-exists (cannot replay).
    expect(() =>
      validateActivationForConsume({
        existing: { status: "failed", usedAt: null, branchId: branchA },
        branchId: branchA,
        nowMs,
      })
    ).toThrow(/already been used/);

    // Revoked activation code -> failed-precondition.
    expect(() =>
      validateActivationForConsume({
        existing: { status: "revoked", usedAt: null, branchId: branchA },
        branchId: branchA,
        nowMs,
      })
    ).toThrow(/revoked/);

    // Wrong branch -> failed-precondition.
    expect(() =>
      validateActivationForConsume({
        existing: { status: "pending", usedAt: null, branchId: branchB },
        branchId: branchA,
        nowMs,
      })
    ).toThrow(/different branch/);

    // Expired activation code (number / Date / Timestamp) -> failed-precondition.
    expect(() =>
      validateActivationForConsume({
        existing: {
          status: "pending",
          usedAt: null,
          branchId: branchA,
          expiresAt: nowMs - 1,
        },
        branchId: branchA,
        nowMs,
      })
    ).toThrow(/expired/);

    expect(() =>
      validateActivationForConsume({
        existing: {
          status: "pending",
          usedAt: null,
          branchId: branchA,
          expiresAt: new Date(nowMs - 1_000),
        },
        branchId: branchA,
        nowMs,
      })
    ).toThrow(/expired/);
  });
});
