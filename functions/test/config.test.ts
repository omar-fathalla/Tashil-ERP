import { describe, expect, it } from "vitest";
import {
  DEFAULT_MAX_INSTANCES,
  REGION,
  shouldEnforceAppCheck,
} from "../src/core/config";

describe("functions core config", () => {
  it("locks region to europe-west1 and maxInstances to 10", () => {
    expect(REGION).toBe("europe-west1");
    expect(DEFAULT_MAX_INSTANCES).toBe(10);
  });

  it("enforces App Check in deployed runtimes and disables it only in emulator", () => {
    expect(shouldEnforceAppCheck({})).toBe(true);
    expect(shouldEnforceAppCheck({ FUNCTIONS_EMULATOR: "false" })).toBe(true);
    expect(shouldEnforceAppCheck({ FUNCTIONS_EMULATOR: "true" })).toBe(false);
  });
});
