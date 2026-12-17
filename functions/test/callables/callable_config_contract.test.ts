import { EventEmitter } from "node:events";
import * as fs from "node:fs";
import * as path from "node:path";
import { afterAll, beforeAll, describe, expect, it, vi } from "vitest";
import { REGION } from "../../src/core/config";

interface CallableEndpointMeta {
  region?: string[];
  callableTrigger?: Record<string, unknown>;
}

type ExportedCallable = ((req: unknown, res: unknown) => Promise<void> | void) & {
  __endpoint?: CallableEndpointMeta;
};

const EXPECTED_CALLABLES = [
  "activateDevice",
  "createCompany",
  "ensureCashCustomer",
  "health",
  "listCompanyBranches",
  "refreshClaims",
  "resolveDeadLetter",
  "retryEtaDocument",
  "retryProjectionFailure",
  "revokeDevice",
  "setCompanyModules",
  "syncPush",
  "upsertEtaSettings",
  "upsertMaster",
  "upsertMember",
  "upsertRole",
] as const;

describe("Callable static & runtime metadata contracts — region & App Check (TAS2-93)", () => {
  const originalFunctionsEmulator = process.env.FUNCTIONS_EMULATOR;
  let exportedCallables: Record<string, ExportedCallable>;

  beforeAll(async () => {
    // Load index with FUNCTIONS_EMULATOR unset so shouldEnforceAppCheck() returns
    // true — verifying production App Check enforcement at runtime.
    delete process.env.FUNCTIONS_EMULATOR;
    vi.resetModules();
    exportedCallables = (await import("../../src/index")) as unknown as Record<
      string,
      ExportedCallable
    >;
  });

  afterAll(() => {
    if (originalFunctionsEmulator === undefined) {
      delete process.env.FUNCTIONS_EMULATOR;
    } else {
      process.env.FUNCTIONS_EMULATOR = originalFunctionsEmulator;
    }
    vi.resetModules();
  });

  it("exports every callable file under functions/src/callables/", () => {
    const callablesDir = path.resolve(__dirname, "../../src/callables");
    const fileNames = fs
      .readdirSync(callablesDir)
      .filter((f) => f.endsWith(".ts"))
      .map((f) => f.replace(/\.ts$/, ""))
      .sort();

    expect(fileNames).toEqual([...EXPECTED_CALLABLES].sort());
    for (const name of fileNames) {
      expect(typeof exportedCallables[name]).toBe("function");
    }
  });

  it.each(EXPECTED_CALLABLES)(
    "callable '%s' declares region europe-west1, callableTrigger, and App Check wiring",
    (name) => {
      const fn = exportedCallables[name];
      expect(fn).toBeDefined();
      expect(fn?.__endpoint?.region).toEqual([REGION]);
      expect(fn?.__endpoint?.callableTrigger).toBeDefined();

      // Static source check confirming REGION + shouldEnforceAppCheck() wiring.
      const source = fs.readFileSync(
        path.resolve(__dirname, `../../src/callables/${name}.ts`),
        "utf8"
      );
      expect(source).toContain("region: REGION");
      expect(source).toContain("enforceAppCheck: shouldEnforceAppCheck()");
    }
  );

  it.each(EXPECTED_CALLABLES)(
    "callable '%s' enforces App Check at runtime when FUNCTIONS_EMULATOR is unset",
    async (name) => {
      const fn = exportedCallables[name]!;
      const req = {
        method: "POST",
        headers: { "content-type": "application/json" },
        header(headerName: string) {
          return this.headers[
            headerName.toLowerCase() as keyof typeof this.headers
          ];
        },
        body: { data: {} },
      };

      const res = new EventEmitter() as EventEmitter & {
        statusCode: number;
        headers: Record<string, unknown>;
        body?: unknown;
        status: (code: number) => typeof res;
        setHeader: (k: string, v: unknown) => void;
        getHeader: (k: string) => unknown;
        send: (body: unknown) => typeof res;
        json: (body: unknown) => typeof res;
        end: () => typeof res;
      };
      res.statusCode = 200;
      res.headers = {};
      res.status = (code: number) => {
        res.statusCode = code;
        return res;
      };
      res.setHeader = (k: string, v: unknown) => {
        res.headers[k] = v;
      };
      res.getHeader = (k: string) => res.headers[k];
      res.send = (body: unknown) => {
        res.body = body;
        res.emit("finish");
        return res;
      };
      res.json = (body: unknown) => {
        res.body = body;
        res.emit("finish");
        return res;
      };
      res.end = () => {
        res.emit("finish");
        return res;
      };

      await fn(req, res);

      expect(res.statusCode).toBe(401);
      expect(res.body).toMatchObject({
        error: { status: "UNAUTHENTICATED" },
      });
    }
  );
});
