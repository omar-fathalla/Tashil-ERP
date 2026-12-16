import { getAuth } from "firebase-admin/auth";
import { FieldValue, getFirestore } from "firebase-admin/firestore";
import { HttpsError, onCall } from "firebase-functions/v2/https";
import { z } from "zod";
import { applyCustomClaims, buildMemberClaims } from "../core/claims";
import { REGION, shouldEnforceAppCheck } from "../core/config";
import {
  DEFAULT_STARTER_MODULES,
  validateModules,
} from "../core/modules";
import { buildCashCustomerDoc, CASH_CUSTOMER_ID } from "../core/parties";
import { SYSTEM_ROLES } from "../core/permissions";
import { derivePinApprovalSecret, hashPin, PIN_REGEX } from "../core/pin";
import { nextUlid } from "../core/ulid";

const CreateCompanySchema = z.object({
  code: z
    .string()
    .trim()
    .toUpperCase()
    .regex(/^[A-Z0-9-]{3,16}$/, "Company code must be 3–16 alphanumeric/hyphen chars."),
  legalName: z.string().trim().min(1).max(160),
  tradeName: z.string().trim().min(1).max(160),
  branchName: z.string().trim().min(1).max(120).default("الفرع الرئيسي"),
  branchCode: z
    .string()
    .trim()
    .toUpperCase()
    .regex(/^[A-Z0-9-]{2,16}$/)
    .default("MAIN"),
  ownerDisplayName: z.string().trim().min(1).max(120),
  ownerPin: z.string().regex(PIN_REGEX).optional(),
  ownerUid: z.string().trim().min(1).optional(),
  modules: z.array(z.string()).optional(),
  pricesIncludeVat: z.boolean().default(true),
  defaultVatRateBp: z.number().int().min(0).max(10000).default(1400),
  maxOfflineHours: z.number().int().min(1).max(720).default(24),
});

export const createCompany = onCall(
  {
    region: REGION,
    enforceAppCheck: shouldEnforceAppCheck(),
  },
  async (request) => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Authentication is required.");
    }

    const parsed = CreateCompanySchema.safeParse(request.data);
    if (!parsed.success) {
      throw new HttpsError(
        "invalid-argument",
        "Invalid createCompany payload.",
        parsed.error.flatten()
      );
    }

    const input = parsed.data;
    const isCallerSuperAdmin = request.auth.token.sa === true;
    if (input.ownerUid && input.ownerUid !== request.auth.uid && !isCallerSuperAdmin) {
      throw new HttpsError(
        "permission-denied",
        "Only super admins can create a company for another user."
      );
    }
    const ownerUid = input.ownerUid ?? request.auth.uid;

    const requestedModules = input.modules ?? [...DEFAULT_STARTER_MODULES];
    const moduleCheck = validateModules(requestedModules, {
      autoIncludeCore: true,
    });
    if (!moduleCheck.valid) {
      throw new HttpsError("failed-precondition", "Invalid module configuration.", {
        unknownModules: moduleCheck.unknownModules,
        missingDependencies: moduleCheck.missingDependencies,
      });
    }

    const db = getFirestore();
    const auth = getAuth();
    const companyId = nextUlid();
    const branchId = nextUlid();
    const memberId = nextUlid();
    const pinHash = input.ownerPin ? hashPin(input.ownerPin) : null;
    const pinApprovalSecret = input.ownerPin
      ? derivePinApprovalSecret(input.ownerPin)
      : null;

    let ownerUserRecord;
    try {
      ownerUserRecord = await auth.getUser(ownerUid);
    } catch {
      throw new HttpsError("not-found", "Target owner Auth user does not exist.");
    }
    const isOwnerSuperAdmin = ownerUserRecord.customClaims?.sa === true;

    await db.runTransaction(async (tx) => {
      const codeRef = db.doc(`companyCodes/${input.code}`);
      const userRef = db.doc(`users/${ownerUid}`);
      const [codeSnap, userSnap] = await Promise.all([
        tx.get(codeRef),
        tx.get(userRef),
      ]);

      if (codeSnap.exists) {
        throw new HttpsError(
          "already-exists",
          `Company code '${input.code}' is already in use.`
        );
      }

      const now = FieldValue.serverTimestamp();

      tx.create(codeRef, {
        companyId,
        createdAt: now,
      });

      tx.create(db.doc(`companies/${companyId}`), {
        id: companyId,
        code: input.code,
        legalName: input.legalName,
        tradeName: input.tradeName,
        status: "active",
        currency: "EGP",
        timezone: "Africa/Cairo",
        pricesIncludeVat: input.pricesIncludeVat,
        defaultVatRateBp: input.defaultVatRateBp,
        maxOfflineHours: input.maxOfflineHours,
        databaseId: "(default)",
        permissionsVersion: 1,
        revision: 1,
        createdAt: now,
        updatedAt: now,
        updatedBy: memberId,
      });

      for (const modId of moduleCheck.modules) {
        tx.create(db.doc(`companies/${companyId}/modules/${modId}`), {
          id: modId,
          companyId,
          enabled: true,
          revision: 1,
          createdAt: now,
          updatedAt: now,
          updatedBy: memberId,
        });
      }

      for (const role of SYSTEM_ROLES) {
        tx.create(db.doc(`companies/${companyId}/roles/${role.id}`), {
          id: role.id,
          companyId,
          name: role.name,
          nameEn: role.nameEn,
          isSystem: true,
          permissions: [...role.permissions],
          maxDiscountBp: role.maxDiscountBp,
          revision: 1,
          createdAt: now,
          updatedAt: now,
          deletedAt: null,
          updatedBy: memberId,
        });
      }

      tx.create(db.doc(`companies/${companyId}/branches/${branchId}`), {
        id: branchId,
        companyId,
        name: input.branchName,
        code: input.branchCode,
        kind: "store",
        isActive: true,
        revision: 1,
        createdAt: now,
        updatedAt: now,
        deletedAt: null,
        updatedBy: memberId,
      });

      tx.create(db.doc(`companies/${companyId}/members/${memberId}`), {
        id: memberId,
        companyId,
        uid: ownerUid,
        displayName: input.ownerDisplayName,
        phone: ownerUserRecord.phoneNumber ?? null,
        roleId: "owner",
        branchIds: [],
        pinHash,
        pinApprovalParams: pinApprovalSecret?.pinApprovalParams ?? null,
        status: "active",
        revision: 1,
        createdAt: now,
        updatedAt: now,
        deletedAt: null,
        updatedBy: memberId,
      });

      if (pinApprovalSecret) {
        tx.create(
          db.doc(`companies/${companyId}/memberApprovalSecrets/${memberId}`),
          {
            memberId,
            companyId,
            approvalKeyB64: pinApprovalSecret.approvalKeyB64,
            pinApprovalParams: pinApprovalSecret.pinApprovalParams,
            updatedAt: now,
          }
        );
      }

      tx.create(db.doc(`companies/${companyId}/counters/devicePrefix`), {
        nextValue: 1,
        updatedAt: now,
      });

      // Default Cash Customer (`عميل نقدي`) exists for every company (`Step 08`).
      tx.create(
        db.doc(`companies/${companyId}/customers/${CASH_CUSTOMER_ID}`),
        buildCashCustomerDoc({ companyId, actorId: memberId, now })
      );

      const existingDefaultCompanyId = userSnap.exists
        ? (userSnap.data()?.defaultCompanyId as string | undefined)
        : undefined;

      tx.set(
        userRef,
        {
          displayName: input.ownerDisplayName,
          email: ownerUserRecord.email ?? null,
          phone: ownerUserRecord.phoneNumber ?? null,
          defaultCompanyId: existingDefaultCompanyId ?? companyId,
          updatedAt: now,
          ...(userSnap.exists ? {} : { createdAt: now }),
        },
        { merge: true }
      );

      tx.create(db.doc(`users/${ownerUid}/companies/${companyId}`), {
        companyId,
        memberId,
        companyName: input.tradeName,
        roleId: "owner",
        status: "active",
        createdAt: now,
        updatedAt: now,
      });
    });

    // Recovery note: if applyCustomClaims fails transiently after the Firestore
    // transaction commits, the owner can call `refreshClaims({ companyId })`
    // idempotently to populate their initial owner claims.
    const claims = buildMemberClaims({
      companyId,
      memberId,
      roleId: "owner",
      branchIds: [],
      enabledModules: moduleCheck.modules,
      permissionsVersion: 1,
      isSuperAdmin: isOwnerSuperAdmin,
    });
    await applyCustomClaims(auth, ownerUid, claims);

    return {
      companyId,
      branchId,
      memberId,
      cashCustomerId: CASH_CUSTOMER_ID,
      code: input.code,
      modules: moduleCheck.modules,
      claims,
    };
  }
);
