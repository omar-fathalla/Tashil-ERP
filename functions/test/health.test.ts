import { describe, expect, it } from "vitest";
import { REGION } from "../src/core/config";

const PROJECT_ID = process.env.GCLOUD_PROJECT ?? "tashil-erp-dev";
const FUNCTIONS_HOST =
  process.env.FUNCTIONS_EMULATOR_HOST ?? "127.0.0.1:5001";
const HEALTH_URL = `http://${FUNCTIONS_HOST}/${PROJECT_ID}/${REGION}/health`;

describe("health callable (Functions Emulator)", () => {
  it("returns ok=true with europe-west1 region and integer timestampMs", async () => {
    const res = await fetch(HEALTH_URL, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ data: {} }),
    });

    expect(res.status).toBe(200);
    const json = (await res.json()) as {
      result: {
        ok: boolean;
        region: string;
        projectId: string;
        timestampMs: number;
      };
    };

    expect(json.result.ok).toBe(true);
    expect(json.result.region).toBe("europe-west1");
    expect(json.result.projectId).toBe(PROJECT_ID);
    expect(Number.isInteger(json.result.timestampMs)).toBe(true);
  });

  it("echoes a valid optional echo string", async () => {
    const res = await fetch(HEALTH_URL, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ data: { echo: "sunmi-v3" } }),
    });

    expect(res.status).toBe(200);
    const json = (await res.json()) as { result: { echo?: string } };
    expect(json.result.echo).toBe("sunmi-v3");
  });

  it("rejects invalid payloads with INVALID_ARGUMENT", async () => {
    const res = await fetch(HEALTH_URL, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ data: { echo: 12345 } }),
    });

    expect(res.status).toBe(400);
    const json = (await res.json()) as { error?: { status?: string } };
    expect(json.error?.status).toBe("INVALID_ARGUMENT");
  });
});
