import { getApps, initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore } from "firebase-admin/firestore";
import { beforeAll, describe, expect, it } from "vitest";
import { nextUlid } from "../../src/core/ulid";
import {
  callFunction,
  decodeJwtPayload,
  freshIdTokenForUid,
  PROJECT_ID,
  signInWithCustomToken,
  signInWithCustomTokenRaw,
} from "../helpers/callable_client";

describe("Callables contract tests — validation, auth, permissions, tenancy & claims lifecycle (TAS2-93)", () => {
  const suffix = `${Date.now()}_c`;
  const ownerAUid = `contract_owner_a_${suffix}`;
  const managerBUid = `contract_mgr_b_${suffix}`;
  const cashierAUid = `contract_cash_a_${suffix}`;
  const ownerBUid = `contract_owner_b_${suffix}`;
  const claimlessUid = `contract_bare_${suffix}`;
  const superAdminUid = `contract_sa_${suffix}`;

  let companyAId = "";
  let branchA1Id = "";
  let branchA2Id = "";
  let ownerAMemberId = "";
  let cashierAMemberId = "";
  let companyBId = "";
  let deviceA1Id = "";
  let deviceA1Token = "";

  beforeAll(async () => {
    if (getApps().length === 0) {
      initializeApp({ projectId: PROJECT_ID });
    }
    const auth = getAuth();
    const db = getFirestore();

    await Promise.all(
      [
        ownerAUid,
        managerBUid,
        cashierAUid,
        ownerBUid,
        claimlessUid,
        superAdminUid,
      ].map((uid) => auth.createUser({ uid, email: `${uid}@tashil.test` }))
    );
    await auth.setCustomUserClaims(superAdminUid, { sa: true });

    // Create Company A
    const ownerAToken0 = await freshIdTokenForUid(ownerAUid);
    const coARes = await callFunction<{
      companyId: string;
      branchId: string;
      memberId: string;
      claims: {
        cid: string;
        mid: string;
        role: string;
        mods: string[];
        pv: number;
      };
    }>(
      "createCompany",
      {
        code: `CA${String(Date.now()).slice(-7)}`,
        legalName: "Contract Company A",
        tradeName: "Company A",
        ownerDisplayName: "Owner A",
        ownerPin: "1122",
      },
      ownerAToken0
    );
    expect(coARes.status).toBe(200);
    companyAId = coARes.result!.companyId;
    branchA1Id = coARes.result!.branchId;
    ownerAMemberId = coARes.result!.memberId;

    // Seed second branch A2 inside Company A
    branchA2Id = nextUlid();
    await db.doc(`companies/${companyAId}/branches/${branchA2Id}`).set({
      id: branchA2Id,
      companyId: companyAId,
      name: "Branch A2",
      code: "BR2",
      kind: "store",
      isActive: true,
      deletedAt: null,
      revision: 1,
    });

    // Create manager scoped ONLY to branchA2 and cashier scoped to branchA1
    const ownerAToken = await freshIdTokenForUid(ownerAUid);
    const mgrRes = await callFunction<{ memberId: string }>(
      "upsertMember",
      {
        displayName: "Manager A2",
        uid: managerBUid,
        roleId: "manager",
        branchIds: [branchA2Id],
      },
      ownerAToken
    );
    expect(mgrRes.status).toBe(200);

    const cashRes = await callFunction<{ memberId: string }>(
      "upsertMember",
      {
        displayName: "Cashier A1",
        uid: cashierAUid,
        roleId: "cashier",
        branchIds: [branchA1Id],
      },
      ownerAToken
    );
    expect(cashRes.status).toBe(200);
    cashierAMemberId = cashRes.result!.memberId;

    // Activate one device on branchA1 inside Company A
    const devRes = await callFunction<{
      deviceId: string;
      customToken: string;
      claims: {
        cid: string;
        role: string;
        did: string;
        bid: string;
        mods: string[];
        pv: number;
      };
    }>(
      "activateDevice",
      {
        branchId: branchA1Id,
        label: "Contract Terminal A1",
        serialNo: "SN-A1",
      },
      ownerAToken
    );
    expect(devRes.status).toBe(200);
    deviceA1Id = devRes.result!.deviceId;
    deviceA1Token = devRes.result!.customToken;

    // Create Company B (separate tenant)
    const ownerBToken0 = await freshIdTokenForUid(ownerBUid);
    const coBRes = await callFunction<{ companyId: string }>(
      "createCompany",
      {
        code: `CB${String(Date.now()).slice(-7)}`,
        legalName: "Contract Company B",
        tradeName: "Company B",
        ownerDisplayName: "Owner B",
      },
      ownerBToken0
    );
    expect(coBRes.status).toBe(200);
    companyBId = coBRes.result!.companyId;
  }, 60_000);

  describe("1. Unauthenticated rejection across all callables", () => {
    it.each([
      {
        name: "createCompany",
        payload: () => ({
          code: "NOAUTH1",
          legalName: "No Auth",
          tradeName: "No Auth",
          ownerDisplayName: "Anon",
        }),
      },
      {
        name: "upsertMember",
        payload: () => ({
          displayName: "Anon Member",
          roleId: "cashier",
          branchIds: [branchA1Id],
        }),
      },
      {
        name: "setCompanyModules",
        payload: () => ({
          companyId: companyAId,
          modules: ["core", "sync_admin"],
        }),
      },
      {
        name: "activateDevice",
        payload: () => ({
          branchId: branchA1Id,
          label: "Anon POS",
        }),
      },
      {
        name: "revokeDevice",
        payload: () => ({
          deviceId: deviceA1Id,
          reason: "Anon revoke attempt",
        }),
      },
      {
        name: "refreshClaims",
        payload: () => ({}),
      },
    ])(
      "rejects unauthenticated call to $name with 401 UNAUTHENTICATED",
      async ({ name, payload }) => {
        const res = await callFunction(name, payload());
        expect(res.status).toBe(401);
        expect(res.error?.status).toBe("UNAUTHENTICATED");
      }
    );

    it("allows unauthenticated call to health smoke-test callable", async () => {
      const res = await callFunction<{ ok: boolean; region: string }>(
        "health",
        {}
      );
      expect(res.status).toBe(200);
      expect(res.result?.ok).toBe(true);
      expect(res.result?.region).toBe("europe-west1");
    });
  });

  describe("2. Zod invalid input rejection across all 7 callables", () => {
    it.each([
      {
        name: "health",
        payload: () => ({ echo: "x".repeat(65) }),
        actor: "none" as const,
      },
      {
        name: "createCompany",
        payload: () => ({
          code: "!",
          legalName: "",
          tradeName: "",
          ownerDisplayName: "",
          defaultVatRateBp: 99999,
        }),
        actor: "ownerA" as const,
      },
      {
        name: "upsertMember",
        payload: () => ({
          memberId: "not-a-ulid",
          displayName: "",
          roleId: "cashier",
          pin: "ab",
        }),
        actor: "ownerA" as const,
      },
      {
        name: "setCompanyModules",
        payload: () => ({
          companyId: "not-a-ulid",
          modules: [],
        }),
        actor: "superAdmin" as const,
      },
      {
        name: "activateDevice",
        payload: () => ({
          branchId: "not-a-ulid",
          label: "",
        }),
        actor: "ownerA" as const,
      },
      {
        name: "revokeDevice",
        payload: () => ({
          deviceId: "not-a-ulid",
          reason: "",
        }),
        actor: "ownerA" as const,
      },
      {
        name: "refreshClaims",
        payload: () => ({
          companyId: "not-a-ulid",
        }),
        actor: "ownerA" as const,
      },
    ])(
      "rejects invalid payload on $name with 400 INVALID_ARGUMENT",
      async ({ name, payload, actor }) => {
        const token =
          actor === "none"
            ? undefined
            : await freshIdTokenForUid(
                actor === "superAdmin" ? superAdminUid : ownerAUid
              );
        const res = await callFunction(name, payload(), token);
        expect(res.status).toBe(400);
        expect(res.error?.status).toBe("INVALID_ARGUMENT");
      }
    );
  });

  describe("3. Role and permission rejection across callables", () => {
    it("createCompany rejects non-super-admin specifying another ownerUid", async () => {
      const ownerAToken = await freshIdTokenForUid(ownerAUid);
      const res = await callFunction(
        "createCompany",
        {
          code: `HIJ${String(Date.now()).slice(-6)}`,
          legalName: "Hijack Co",
          tradeName: "Hijack Co",
          ownerDisplayName: "Victim",
          ownerUid: ownerBUid,
        },
        ownerAToken
      );
      expect(res.status).toBe(403);
      expect(res.error?.status).toBe("PERMISSION_DENIED");
    });

    it("upsertMember rejects cashier (missing admin.members) and manager assigning owner role", async () => {
      const cashierToken = await freshIdTokenForUid(cashierAUid);
      const cashierRes = await callFunction(
        "upsertMember",
        {
          displayName: "Unauthorized Add",
          roleId: "cashier",
          branchIds: [branchA1Id],
        },
        cashierToken
      );
      expect(cashierRes.status).toBe(403);
      expect(cashierRes.error?.status).toBe("PERMISSION_DENIED");

      const mgrToken = await freshIdTokenForUid(managerBUid);
      const escalateOwnerRes = await callFunction(
        "upsertMember",
        {
          displayName: "Fake Owner",
          roleId: "owner",
          branchIds: [branchA2Id],
        },
        mgrToken
      );
      expect(escalateOwnerRes.status).toBe(403);
      expect(escalateOwnerRes.error?.status).toBe("PERMISSION_DENIED");
    });

    it("setCompanyModules rejects non-super-admin roles (owner, manager, cashier)", async () => {
      for (const uid of [ownerAUid, managerBUid, cashierAUid]) {
        const token = await freshIdTokenForUid(uid);
        const res = await callFunction(
          "setCompanyModules",
          { companyId: companyAId, modules: ["core", "sync_admin"] },
          token
        );
        expect(res.status).toBe(403);
        expect(res.error?.status).toBe("PERMISSION_DENIED");
      }
    });

    it("activateDevice rejects cashier and branch-scoped manager targeting another branch", async () => {
      const cashierToken = await freshIdTokenForUid(cashierAUid);
      const cashRes = await callFunction(
        "activateDevice",
        { branchId: branchA1Id, label: "Cashier POS" },
        cashierToken
      );
      expect(cashRes.status).toBe(403);
      expect(cashRes.error?.status).toBe("PERMISSION_DENIED");

      const mgrA2Token = await freshIdTokenForUid(managerBUid);
      const wrongBranchRes = await callFunction(
        "activateDevice",
        { branchId: branchA1Id, label: "Cross-branch POS" },
        mgrA2Token
      );
      expect(wrongBranchRes.status).toBe(403);
      expect(wrongBranchRes.error?.status).toBe("PERMISSION_DENIED");
    });

    it("revokeDevice rejects cashier and branch-scoped manager revoking another branch device", async () => {
      const cashierToken = await freshIdTokenForUid(cashierAUid);
      const cashRes = await callFunction(
        "revokeDevice",
        { deviceId: deviceA1Id, reason: "Cashier revoke" },
        cashierToken
      );
      expect(cashRes.status).toBe(403);
      expect(cashRes.error?.status).toBe("PERMISSION_DENIED");

      const mgrA2Token = await freshIdTokenForUid(managerBUid);
      const wrongBranchRes = await callFunction(
        "revokeDevice",
        { deviceId: deviceA1Id, reason: "Wrong branch manager" },
        mgrA2Token
      );
      expect(wrongBranchRes.status).toBe(403);
      expect(wrongBranchRes.error?.status).toBe("PERMISSION_DENIED");
    });

    it("refreshClaims rejects claimless user without companyId and disabled member", async () => {
      const bareToken = await freshIdTokenForUid(claimlessUid);
      const noCidRes = await callFunction("refreshClaims", {}, bareToken);
      expect(noCidRes.status).toBe(400);
      expect(noCidRes.error?.status).toBe("FAILED_PRECONDITION");

      // Temporarily disable cashierA and verify refreshClaims denies.
      const memberRef = getFirestore().doc(
        `companies/${companyAId}/members/${cashierAMemberId}`
      );
      await memberRef.update({ status: "disabled" });
      try {
        const cashierToken = await freshIdTokenForUid(cashierAUid);
        const res = await callFunction(
          "refreshClaims",
          { companyId: companyAId },
          cashierToken
        );
        expect(res.status).toBe(403);
        expect(res.error?.status).toBe("PERMISSION_DENIED");
      } finally {
        await memberRef.update({ status: "active" });
      }
    });
  });

  describe("4. Cross-company (wrong tenant) rejection across callables", () => {
    it("prevents Company B owner from targeting Company A branches, devices, members, or claims", async () => {
      const ownerBToken = await freshIdTokenForUid(ownerBUid);

      // upsertMember referencing Company A branchId & ownerAMemberId -> rejected (branch not in Company B),
      // leaves Company A's owner untouched, and creates no doc under Company B.
      const upsertBranchRes = await callFunction(
        "upsertMember",
        {
          memberId: ownerAMemberId,
          displayName: "Hijacked",
          roleId: "cashier",
          branchIds: [branchA1Id],
        },
        ownerBToken
      );
      expect(upsertBranchRes.status).toBe(400);
      expect(upsertBranchRes.error?.status).toBe("INVALID_ARGUMENT");

      expect(companyBId).not.toBe(companyAId);
      const ownerASnapBefore = await getFirestore()
        .doc(`companies/${companyAId}/members/${ownerAMemberId}`)
        .get();
      expect(ownerASnapBefore.data()?.displayName).toBe("Owner A");
      expect(ownerASnapBefore.data()?.roleId).toBe("owner");

      const companyBUncreatedSnap = await getFirestore()
        .doc(`companies/${companyBId}/members/${ownerAMemberId}`)
        .get();
      expect(companyBUncreatedSnap.exists).toBe(false);

      // Even with a valid Company B branchIds=[] payload reusing Company A's ownerAMemberId,
      // upsertMember writes only inside caller's own companyBId namespace and NEVER mutates Company A.
      const sameUlidRes = await callFunction<{ companyId: string }>(
        "upsertMember",
        {
          memberId: ownerAMemberId,
          displayName: "Hijacked",
          roleId: "cashier",
          branchIds: [],
        },
        ownerBToken
      );
      expect(sameUlidRes.status).toBe(200);
      expect(sameUlidRes.result?.companyId).toBe(companyBId);

      const ownerASnapAfter = await getFirestore()
        .doc(`companies/${companyAId}/members/${ownerAMemberId}`)
        .get();
      expect(ownerASnapAfter.data()?.displayName).toBe("Owner A");
      expect(ownerASnapAfter.data()?.roleId).toBe("owner");

      // activateDevice referencing Company A branchId -> 404 NOT_FOUND in Company B
      const activateRes = await callFunction(
        "activateDevice",
        { branchId: branchA1Id, label: "Cross-tenant POS" },
        ownerBToken
      );
      expect(activateRes.status).toBe(404);
      expect(activateRes.error?.status).toBe("NOT_FOUND");

      // revokeDevice referencing Company A deviceId -> 404 NOT_FOUND; Company A device stays active
      const revokeRes = await callFunction(
        "revokeDevice",
        { deviceId: deviceA1Id, reason: "Cross-tenant attack" },
        ownerBToken
      );
      expect(revokeRes.status).toBe(404);
      expect(revokeRes.error?.status).toBe("NOT_FOUND");
      const devSnap = await getFirestore()
        .doc(`companies/${companyAId}/devices/${deviceA1Id}`)
        .get();
      expect(devSnap.data()?.status).toBe("active");

      // refreshClaims targeting Company A -> 403 PERMISSION_DENIED
      const refreshRes = await callFunction(
        "refreshClaims",
        { companyId: companyAId },
        ownerBToken
      );
      expect(refreshRes.status).toBe(403);
      expect(refreshRes.error?.status).toBe("PERMISSION_DENIED");

      // setCompanyModules targeting unknown ULID -> 404 NOT_FOUND
      const saToken = await freshIdTokenForUid(superAdminUid);
      const missingCoRes = await callFunction(
        "setCompanyModules",
        { companyId: nextUlid(), modules: ["core", "sync_admin"] },
        saToken
      );
      expect(missingCoRes.status).toBe(404);
      expect(missingCoRes.error?.status).toBe("NOT_FOUND");
    });
  });

  describe("5. Claims lifecycle: createCompany shape and pv invalidation via refreshClaims", () => {
    it("createCompany mints cid/mid/role/mods/pv and raising pv advances claims via refreshClaims", async () => {
      const freshOwnerUid = `pv_owner_${suffix}`;
      await getAuth().createUser({
        uid: freshOwnerUid,
        email: `${freshOwnerUid}@tashil.test`,
      });
      const initialToken = await freshIdTokenForUid(freshOwnerUid);

      const createRes = await callFunction<{
        companyId: string;
        memberId: string;
        claims: {
          cid: string;
          mid: string;
          role: string;
          mods: string[];
          pv: number;
        };
      }>(
        "createCompany",
        {
          code: `PV${String(Date.now()).slice(-7)}`,
          legalName: "PV Lifecycle Co",
          tradeName: "PV Co",
          ownerDisplayName: "PV Owner",
        },
        initialToken
      );
      expect(createRes.status).toBe(200);
      const { companyId: pvCid, memberId: pvMid, claims } = createRes.result!;
      expect(claims).toMatchObject({
        cid: pvCid,
        mid: pvMid,
        role: "owner",
        pv: 1,
      });
      expect(Array.isArray(claims.mods)).toBe(true);
      expect(claims.mods).toContain("pos");

      // Mint ID token while pv == 1
      const oldIdToken = await freshIdTokenForUid(freshOwnerUid);
      const oldDecoded = decodeJwtPayload(oldIdToken);
      expect(oldDecoded.pv).toBe(1);

      // Raise permissionsVersion directly in Firestore (e.g. role/policy bump)
      await getFirestore()
        .doc(`companies/${pvCid}`)
        .update({ permissionsVersion: 2 });

      // Calling refreshClaims recomputes claims with pv == 2, invalidating the stale pv == 1 token
      const refreshRes = await callFunction<{
        claims: { pv: number; cid: string; mid: string; role: string };
      }>("refreshClaims", { companyId: pvCid }, oldIdToken);
      expect(refreshRes.status).toBe(200);
      expect(refreshRes.result!.claims.pv).toBe(2);

      const newIdToken = await freshIdTokenForUid(freshOwnerUid);
      const newDecoded = decodeJwtPayload(newIdToken);
      expect(newDecoded.pv).toBe(2);
      expect(Number(newDecoded.pv)).toBeGreaterThan(Number(oldDecoded.pv));
    });
  });

  describe("6. Device activation single-use codes, expiry, claims shape, and revocation lockout (TAS2-111)", () => {
    it("atomically consumes activation codes on first use, stores usedAt+deviceId, and rejects replay & expired codes", async () => {
      const ownerAToken = await freshIdTokenForUid(ownerAUid);
      const db = getFirestore();

      // (a) Caller-supplied single-use activation code: first use succeeds, second fails with ALREADY_EXISTS.
      const oneTimeCode = `ONE-TIME-CODE-${suffix}-ALPHA`;
      const firstCall = await callFunction<{
        deviceId: string;
        activationCode: string;
        activationDocId: string;
        customToken: string;
      }>(
        "activateDevice",
        {
          branchId: branchA1Id,
          label: "Single-Use POS 1",
          activationCode: oneTimeCode,
        },
        ownerAToken
      );
      expect(firstCall.status).toBe(200);
      expect(firstCall.result!.activationCode).toBe(oneTimeCode);
      expect(firstCall.result!.activationDocId).toMatch(/^[0-9a-f]{64}$/);

      // Activation doc records usedAt + deviceId atomically.
      const actSnap = await db
        .doc(
          `companies/${companyAId}/deviceActivations/${firstCall.result!.activationDocId}`
        )
        .get();
      expect(actSnap.exists).toBe(true);
      expect(actSnap.data()?.status).toBe("used");
      expect(actSnap.data()?.deviceId).toBe(firstCall.result!.deviceId);
      expect(actSnap.data()?.usedAt).toBeDefined();

      // Replay while first customToken is still within its 1-hour validity -> 409 ALREADY_EXISTS.
      const replayCall = await callFunction(
        "activateDevice",
        {
          branchId: branchA1Id,
          label: "Replay POS",
          activationCode: oneTimeCode,
        },
        ownerAToken
      );
      expect(replayCall.status).toBe(409);
      expect(replayCall.error?.status).toBe("ALREADY_EXISTS");

      // (b) Auto-minted code returned by activateDevice cannot be replayed either.
      const autoCall = await callFunction<{
        deviceId: string;
        activationCode: string;
        activationDocId: string;
      }>(
        "activateDevice",
        {
          branchId: branchA1Id,
          label: "Auto-Code POS",
        },
        ownerAToken
      );
      expect(autoCall.status).toBe(200);
      expect(autoCall.result!.activationCode.length).toBeGreaterThanOrEqual(32);

      const autoReplay = await callFunction(
        "activateDevice",
        {
          branchId: branchA1Id,
          label: "Auto Replay",
          activationCode: autoCall.result!.activationCode,
        },
        ownerAToken
      );
      expect(autoReplay.status).toBe(409);
      expect(autoReplay.error?.status).toBe("ALREADY_EXISTS");

      // (c) Pre-issued expired activation doc is rejected with FAILED_PRECONDITION.
      const expiredCode = `EXPIRED-CODE-${suffix}-BETA`;
      const { hashActivationCode } = await import("../../src/core/activationLogic");
      const expiredDocId = hashActivationCode(expiredCode);
      await db
        .doc(`companies/${companyAId}/deviceActivations/${expiredDocId}`)
        .set({
          id: expiredDocId,
          companyId: companyAId,
          branchId: branchA1Id,
          status: "pending",
          usedAt: null,
          expiresAt: Date.now() - 60_000,
        });
      const expiredCall = await callFunction(
        "activateDevice",
        {
          branchId: branchA1Id,
          label: "Expired POS",
          activationCode: expiredCode,
        },
        ownerAToken
      );
      expect(expiredCall.status).toBe(400);
      expect(expiredCall.error?.status).toBe("FAILED_PRECONDITION");
    });

    it("mints device claims (role=device, did, bid), 1h customToken exp window, rejects malformed tokens, and blocks reuse after immediateLockout", async () => {
      // Inspect JWT minted by activateDevice in beforeAll
      const customTokenPayload = decodeJwtPayload(deviceA1Token);
      expect(customTokenPayload.uid).toBe(`device_${deviceA1Id}`);
      expect(customTokenPayload.claims).toMatchObject({
        cid: companyAId,
        role: "device",
        did: deviceA1Id,
        bid: branchA1Id,
      });
      // Verify 1-hour expiry window on the minted customToken JWT
      const nowSec = Math.floor(Date.now() / 1000);
      expect(Number(customTokenPayload.exp)).toBeGreaterThan(nowSec);
      expect(
        Number(customTokenPayload.exp) - Number(customTokenPayload.iat)
      ).toBe(3600);

      // Sign in with valid customToken -> ID token carries role=device, did, bid
      const deviceIdToken = await signInWithCustomToken(deviceA1Token);
      const decodedIdToken = decodeJwtPayload(deviceIdToken);
      expect(decodedIdToken.role).toBe("device");
      expect(decodedIdToken.did).toBe(deviceA1Id);
      expect(decodedIdToken.bid).toBe(branchA1Id);
      expect(decodedIdToken.cid).toBe(companyAId);

      // Malformed/invalid custom token must be rejected by Firebase Auth.
      // Note: the Firebase Auth Emulator issues unsigned (`alg: "none"`) custom
      // tokens and skips signature/`exp` validation on `signInWithCustomToken`,
      // so runtime expiry rejection cannot be tested on the emulator.
      const malformedSignIn = await signInWithCustomTokenRaw("invalid.jwt.token");
      expect(malformedSignIn.status).toBe(400);

      // Soft revoke blocks refreshClaims while preserving device Auth account
      const ownerAToken = await freshIdTokenForUid(ownerAUid);
      const softRevoke = await callFunction<{ status: string }>(
        "revokeDevice",
        {
          deviceId: deviceA1Id,
          reason: "Shift handoff revoke",
          immediateLockout: false,
        },
        ownerAToken
      );
      expect(softRevoke.status).toBe(200);
      expect(softRevoke.result?.status).toBe("revoked");

      const blockedRefresh = await callFunction(
        "refreshClaims",
        {},
        deviceIdToken
      );
      expect(blockedRefresh.status).toBe(403);
      expect(blockedRefresh.error?.status).toBe("PERMISSION_DENIED");

      // Immediate lockout disables Auth account and rejects subsequent customToken reuse
      const hardRevoke = await callFunction<{ immediateLockout: boolean }>(
        "revokeDevice",
        {
          deviceId: deviceA1Id,
          reason: "Stolen terminal lockout",
          immediateLockout: true,
        },
        ownerAToken
      );
      expect(hardRevoke.status).toBe(200);
      expect(hardRevoke.result?.immediateLockout).toBe(true);

      const reuseAfterLockout = await signInWithCustomTokenRaw(deviceA1Token);
      expect(reuseAfterLockout.status).toBe(400);
      expect(reuseAfterLockout.error?.message).toContain("USER_DISABLED");
    });
  });
});
