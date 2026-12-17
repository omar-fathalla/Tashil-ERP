import {
  FieldValue,
  Timestamp,
  type Firestore,
} from "firebase-admin/firestore";
import { HttpsError } from "firebase-functions/v2/https";
import { z } from "zod";
import { getEnabledCompanyModules, requireCallerPermission } from "./claims";
import {
  buildEtaReceiptV12,
  formatEtaUtcDateTime,
  mapPaymentMethodToEta,
  type EtaBranchAddressInput,
  type EtaEnvironment,
  type EtaLineSnapshotInput,
  type EtaReceiptTypeCode,
  type EtaValidationErrorItem,
} from "./etaCanonical";
import {
  createSecretManagerLoader,
  defaultEtaHttpTransport,
  EtaAuthClient,
  EtaAuthError,
  SECRET_MANAGER_REF_REGEX,
  type EtaHttpTransport,
  type SecretLoader,
} from "./etaAuth";
import { EtaApiError, EtaReceiptApiClient } from "./etaClient";
import { isValidUlid, nextUlid } from "./ulid";

const SAFE_DOC_ID_REGEX = /^[A-Za-z0-9_-]+$/;

/** Exponential backoff schedule (in minutes) for transient ETA submission failures. */
const RETRY_BACKOFF_MINUTES = [1, 5, 15, 30, 60] as const;

/** Per-device transactional lease TTL (4 minutes) to prevent concurrent runs. */
const DEVICE_LEASE_TTL_MS = 4 * 60 * 1000;

/** Age threshold (5 minutes) after which a `submitting` doc is treated as orphaned. */
const DEFAULT_STALE_SUBMITTING_MS = 5 * 60 * 1000;

export interface EtaPosSerialSettings {
  readonly serialNo: string;
  readonly osVersion: string;
  readonly modelFramework: string;
  readonly presharedKeyRef: string;
  readonly lastSubmittedUuid: string;
  readonly lastSubmittedSeq: number;
  readonly leaseUntilMs?: number;
  readonly leaseOwner?: string;
}

export interface EtaCompanySettings {
  readonly enabled: boolean;
  readonly environment: EtaEnvironment;
  readonly taxpayerRin: string;
  readonly activityCode: string;
  readonly clientId: string;
  readonly clientSecretRef: string;
  readonly defaultItemType: "EGS" | "GS1";
  readonly defaultTaxType: string;
  readonly defaultTaxSubtype: string;
  readonly defaultUnitCode: string;
  readonly submissionDeadlineHours: number;
  readonly offlineWarningHours: number;
  readonly posSerials: Readonly<Record<string, EtaPosSerialSettings>>;
  readonly revision: number;
}

const PosSerialInputSchema = z.object({
  serialNo: z.string().trim().min(1).max(120),
  osVersion: z.string().trim().min(1).max(60).default("Android 13"),
  modelFramework: z.string().trim().min(1).max(40).default("1"),
  presharedKeyRef: z
    .string()
    .trim()
    .regex(
      SECRET_MANAGER_REF_REGEX,
      "presharedKeyRef must be a Secret Manager version resource name."
    ),
});

export const UpsertEtaSettingsSchema = z.object({
  companyId: z
    .string()
    .refine(isValidUlid, "companyId must be a valid ULID.")
    .optional(),
  enabled: z.boolean(),
  environment: z.enum(["preprod", "prod"]),
  taxpayerRin: z
    .string()
    .trim()
    .regex(/^\d{9}$/, "taxpayerRin must be a 9-digit number."),
  activityCode: z.string().trim().min(1).max(20),
  clientId: z.string().trim().min(1).max(160),
  clientSecretRef: z
    .string()
    .trim()
    .regex(
      SECRET_MANAGER_REF_REGEX,
      "clientSecretRef must be a Secret Manager version resource name."
    ),
  defaultItemType: z.enum(["EGS", "GS1"]).default("EGS"),
  defaultTaxType: z.string().trim().min(1).max(16).default("T1"),
  defaultTaxSubtype: z.string().trim().min(1).max(16).default("V009"),
  defaultUnitCode: z.string().trim().min(1).max(16).default("EA"),
  submissionDeadlineHours: z.number().int().min(1).max(168).default(24),
  offlineWarningHours: z.number().int().min(1).max(168).default(18),
  posSerials: z.record(z.string().min(1).max(120), PosSerialInputSchema).default({}),
});

export const RetryEtaDocumentSchema = z.object({
  companyId: z
    .string()
    .refine(isValidUlid, "companyId must be a valid ULID.")
    .optional(),
  internalId: z
    .string()
    .trim()
    .min(1)
    .max(160)
    .regex(SAFE_DOC_ID_REGEX, "internalId must be a single safe document ID."),
  forceTokenRefresh: z.boolean().default(false),
});

export interface EtaAuthContext {
  readonly uid: string;
  readonly token: Record<string, unknown>;
}

export interface EtaWorkerDeps {
  readonly secretLoader?: SecretLoader;
  readonly transport?: EtaHttpTransport;
  readonly authClient?: EtaAuthClient;
  readonly apiClient?: EtaReceiptApiClient;
  readonly now?: () => number;
  readonly staleSubmittingMs?: number;
}

/**
 * Sanitises a human invoice/return number (`SUNMI01-20261217-0001`) into a
 * guaranteed single-segment Firestore document ID matching `SAFE_DOC_ID_REGEX`.
 */
export function sanitizeEtaInternalId(rawNumber: string, fallbackDocId: string): string {
  const cleaned = rawNumber.trim().replace(/[^A-Za-z0-9_-]/g, "_");
  if (cleaned.length > 0 && cleaned.length <= 160) {
    return cleaned;
  }
  return fallbackDocId.replace(/[^A-Za-z0-9_-]/g, "_");
}

function asNonEmptyString(val: unknown): string {
  return typeof val === "string" ? val.trim() : "";
}

function asInt(val: unknown, fallback = 0): number {
  return typeof val === "number" && Number.isFinite(val)
    ? Math.trunc(val)
    : fallback;
}

function timestampToMs(val: unknown): number | null {
  if (val instanceof Timestamp) {
    return val.toMillis();
  }
  if (typeof val === "number" && Number.isFinite(val)) {
    return Math.trunc(val);
  }
  return null;
}

function parseEtaSettingsDoc(
  data: Record<string, unknown> | undefined
): EtaCompanySettings | null {
  if (!data) return null;
  const rawSerials =
    typeof data.posSerials === "object" &&
    data.posSerials !== null &&
    !Array.isArray(data.posSerials)
      ? (data.posSerials as Record<string, unknown>)
      : {};
  const posSerials: Record<string, EtaPosSerialSettings> = {};
  for (const [devId, entry] of Object.entries(rawSerials)) {
    if (typeof entry !== "object" || entry === null) continue;
    const obj = entry as Record<string, unknown>;
    posSerials[devId] = {
      serialNo: asNonEmptyString(obj.serialNo),
      osVersion: asNonEmptyString(obj.osVersion) || "Android 13",
      modelFramework: asNonEmptyString(obj.modelFramework) || "1",
      presharedKeyRef: asNonEmptyString(obj.presharedKeyRef),
      lastSubmittedUuid: asNonEmptyString(obj.lastSubmittedUuid),
      lastSubmittedSeq: asInt(obj.lastSubmittedSeq, 0),
      leaseUntilMs: asInt(obj.leaseUntilMs, 0),
      leaseOwner: asNonEmptyString(obj.leaseOwner),
    };
  }

  return {
    enabled: data.enabled === true,
    environment: data.environment === "prod" ? "prod" : "preprod",
    taxpayerRin: asNonEmptyString(data.taxpayerRin),
    activityCode: asNonEmptyString(data.activityCode),
    clientId: asNonEmptyString(data.clientId),
    clientSecretRef: asNonEmptyString(data.clientSecretRef),
    defaultItemType: data.defaultItemType === "GS1" ? "GS1" : "EGS",
    defaultTaxType: asNonEmptyString(data.defaultTaxType) || "T1",
    defaultTaxSubtype: asNonEmptyString(data.defaultTaxSubtype) || "V009",
    defaultUnitCode: asNonEmptyString(data.defaultUnitCode) || "EA",
    submissionDeadlineHours: Math.max(1, asInt(data.submissionDeadlineHours, 24)),
    offlineWarningHours: Math.max(1, asInt(data.offlineWarningHours, 18)),
    posSerials,
    revision: Math.max(1, asInt(data.revision, 1)),
  };
}

function parseSaleLineSnapshots(raw: unknown): EtaLineSnapshotInput[] {
  if (!Array.isArray(raw)) return [];
  const out: EtaLineSnapshotInput[] = [];
  for (let i = 0; i < raw.length; i++) {
    const item = raw[i];
    if (typeof item !== "object" || item === null) continue;
    const obj = item as Record<string, unknown>;
    const lineNo = asInt(obj.lineNo, i + 1);
    const productId = asNonEmptyString(obj.productId);
    const productName = asNonEmptyString(obj.productName) || productId;
    const quantityMilli = asInt(obj.quantityMilli, 1000);
    const unitPrice = asInt(obj.unitPrice, 0);
    const lineDiscount =
      asInt(obj.lineDiscount, 0) + asInt(obj.offerDiscount, 0);
    const lineTax = asInt(obj.lineTax, 0);
    const lineTotal = asInt(obj.lineTotal, 0);
    const vatRateBp = asInt(obj.vatRateBp, 0);
    out.push({
      lineNo,
      productId,
      productName,
      quantityMilli,
      unitPrice,
      lineDiscount,
      lineTax,
      lineTotal,
      vatRateBp,
      etaItemType: asNonEmptyString(obj.etaItemType) || null,
      etaItemCode: asNonEmptyString(obj.etaItemCode) || null,
      etaTaxType: asNonEmptyString(obj.etaTaxType) || null,
      etaTaxSubtype: asNonEmptyString(obj.etaTaxSubtype) || null,
      etaUnitCode: asNonEmptyString(obj.etaUnitCode) || null,
    });
  }
  return out;
}

/**
 * Enqueues an immutable `sales` or `saleReturns` document into
 * `companies/{cid}/etaDocuments/{internalId}` when the tenant has `eta` module
 * + `eta/settings.enabled == true` (`docs/eta.md` §4.2).
 *
 * Idempotent: if `etaDocuments/{internalId}` already exists, leaves it intact.
 * Non-blocking: never blocks POS checkout or stock projection.
 */
export async function enqueueEtaDocumentForSale(
  db: Firestore,
  params: {
    readonly companyId: string;
    readonly collection: "sales" | "saleReturns";
    readonly docId: string;
    readonly data: Record<string, unknown>;
  }
): Promise<{ enqueued: boolean; internalId?: string; status?: string }> {
  const { companyId, collection, docId, data } = params;
  const enabledModules = await getEnabledCompanyModules(db, companyId);
  if (!enabledModules.includes("eta")) {
    return { enqueued: false };
  }

  const settingsSnap = await db.doc(`companies/${companyId}/eta/settings`).get();
  const settings = parseEtaSettingsDoc(
    settingsSnap.exists ? (settingsSnap.data() as Record<string, unknown>) : undefined
  );
  if (!settings || !settings.enabled) {
    return { enqueued: false };
  }

  const branchId = asNonEmptyString(data.branchId);
  const deviceId = asNonEmptyString(data.deviceId);
  const deviceSeq = asInt(data.deviceSeq, 0);
  const rawNumber =
    collection === "sales"
      ? asNonEmptyString(data.invoiceNo)
      : asNonEmptyString(data.returnNo);
  const internalId = sanitizeEtaInternalId(rawNumber, docId);
  const etaDocRef = db.doc(`companies/${companyId}/etaDocuments/${internalId}`);
  const existing = await etaDocRef.get();
  if (existing.exists) {
    return {
      enqueued: false,
      internalId,
      status: String(existing.data()?.status ?? "queued"),
    };
  }

  const deviceTimeMs =
    timestampToMs(data.deviceTimeMs) ??
    timestampToMs(data.deviceTime) ??
    Date.now();
  const dateTimeIssuedUtc = formatEtaUtcDateTime(deviceTimeMs);

  let docType: "receipt" | "return_receipt" = "receipt";
  let etaReceiptType: EtaReceiptTypeCode = "s";
  let originalEtaUuid: string | null = null;

  if (collection === "saleReturns") {
    docType = "return_receipt";
    const origInvoiceNo = asNonEmptyString(data.invoiceNo);
    const origSaleId = asNonEmptyString(data.saleId);
    if (origInvoiceNo) {
      const origInternalId = sanitizeEtaInternalId(origInvoiceNo, origSaleId);
      const origEtaSnap = await db
        .doc(`companies/${companyId}/etaDocuments/${origInternalId}`)
        .get();
      const origUuid = origEtaSnap.exists
        ? asNonEmptyString(origEtaSnap.data()?.etaUuid)
        : "";
      if (origUuid.length === 64) {
        etaReceiptType = "r";
        originalEtaUuid = origUuid;
      } else {
        etaReceiptType = "RWR";
      }
    } else {
      etaReceiptType = "RWR";
    }
  }

  const nowTs = FieldValue.serverTimestamp();
  await etaDocRef.create({
    id: internalId,
    internalId,
    companyId,
    branchId,
    deviceId,
    deviceSeq,
    saleId: collection === "sales" ? docId : asNonEmptyString(data.saleId) || null,
    saleReturnId: collection === "saleReturns" ? docId : null,
    sourceCollection: collection,
    sourceDocId: docId,
    receiptNumber: rawNumber || internalId,
    docType,
    etaReceiptType,
    dateTimeIssuedUtc,
    issuedAtMs: deviceTimeMs,
    previousUuid: "",
    originalEtaUuid,
    etaUuid: null,
    qrUrl: null,
    etaLongId: null,
    submissionId: null,
    signedPayloadPath: null,
    status: "queued",
    errors: [],
    attempts: 0,
    nextRetryAt: null,
    submittedAt: null,
    createdAt: nowTs,
    updatedAt: nowTs,
  });

  return { enqueued: true, internalId, status: "queued" };
}

export interface ProcessEtaCompanySummary {
  readonly companyId: string;
  readonly submitted: number;
  readonly validated: number;
  readonly invalid: number;
  readonly expired: number;
  readonly retriedLater: number;
  readonly recovered: number;
  readonly skippedLockedDevices: number;
}

async function acquireDeviceLease(
  db: Firestore,
  companyId: string,
  deviceId: string,
  nowMs: number,
  leaseOwner: string
): Promise<{ acquired: boolean; posCfg?: EtaPosSerialSettings }> {
  const settingsRef = db.doc(`companies/${companyId}/eta/settings`);
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(settingsRef);
    const parsed = parseEtaSettingsDoc(
      snap.exists ? (snap.data() as Record<string, unknown>) : undefined
    );
    if (!parsed || !parsed.enabled) {
      return { acquired: false };
    }
    const posCfg = parsed.posSerials[deviceId];
    if (!posCfg || !posCfg.serialNo || !posCfg.presharedKeyRef) {
      return { acquired: false };
    }
    const existingUntil = posCfg.leaseUntilMs ?? 0;
    const existingOwner = posCfg.leaseOwner ?? "";
    if (existingUntil > nowMs && existingOwner !== leaseOwner) {
      return { acquired: false };
    }
    tx.set(
      settingsRef,
      {
        posSerials: {
          [deviceId]: {
            leaseUntilMs: nowMs + DEVICE_LEASE_TTL_MS,
            leaseOwner,
          },
        },
      },
      { merge: true }
    );
    return { acquired: true, posCfg };
  });
}

async function releaseDeviceLease(
  db: Firestore,
  companyId: string,
  deviceId: string,
  leaseOwner: string
): Promise<void> {
  const settingsRef = db.doc(`companies/${companyId}/eta/settings`);
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(settingsRef);
    const parsed = parseEtaSettingsDoc(
      snap.exists ? (snap.data() as Record<string, unknown>) : undefined
    );
    const posCfg = parsed?.posSerials[deviceId];
    if (!posCfg || posCfg.leaseOwner !== leaseOwner) {
      return;
    }
    tx.set(
      settingsRef,
      {
        posSerials: {
          [deviceId]: {
            leaseUntilMs: 0,
            leaseOwner: "",
          },
        },
      },
      { merge: true }
    );
  });
}

function nextBackoffMs(attempts: number): number {
  const idx = Math.min(
    Math.max(0, attempts - 1),
    RETRY_BACKOFF_MINUTES.length - 1
  );
  return RETRY_BACKOFF_MINUTES[idx]! * 60 * 1000;
}

async function writeEtaAuditLog(
  db: Firestore,
  params: {
    readonly companyId: string;
    readonly branchId: string | null;
    readonly action: string;
    readonly targetId: string;
    readonly actorMemberId: string;
    readonly details: Record<string, unknown>;
  }
): Promise<void> {
  const auditId = nextUlid();
  await db.doc(`companies/${params.companyId}/auditLogs/${auditId}`).create({
    id: auditId,
    companyId: params.companyId,
    branchId: params.branchId,
    action: params.action,
    targetType: "etaDocuments",
    targetId: params.targetId,
    actorMemberId: params.actorMemberId,
    details: params.details,
    createdAt: FieldValue.serverTimestamp(),
  });
}

/**
 * Processes queued & submitted `etaDocuments` for one company:
 * 1. Polls any `submitted` documents via `getSubmissionDetails` to update to
 *    `valid` / `invalid`.
 * 2. Groups `queued` documents by `deviceId` (strictly single-POS batches per
 *    ETA FAQ Rule #24) ordered by `deviceSeq ASC` so `previousUUID` chains
 *    never break.
 * 3. Stops auto-retrying and raises an `eta.submission_deadline_exceeded` alert
 *    once `now >= issuedAtMs + submissionDeadlineHours` (unless manually
 *    retried with `forceTokenRefresh: true` after a Late Submission Request).
 */
export async function processEtaQueueForCompany(
  db: Firestore,
  companyId: string,
  options?: {
    readonly deps?: EtaWorkerDeps;
    readonly forceTokenRefresh?: boolean;
    readonly onlyInternalId?: string;
    readonly bypassDeadlineCheck?: boolean;
  }
): Promise<ProcessEtaCompanySummary> {
  const nowFn = options?.deps?.now ?? Date.now;
  const nowMs = nowFn();
  const transport = options?.deps?.transport ?? defaultEtaHttpTransport;
  const secretLoader =
    options?.deps?.secretLoader ?? createSecretManagerLoader(transport);
  const authClient =
    options?.deps?.authClient ?? new EtaAuthClient(secretLoader, transport, nowFn);
  const apiClient = options?.deps?.apiClient ?? new EtaReceiptApiClient(transport);

  const staleSubmittingMs =
    options?.deps?.staleSubmittingMs ?? DEFAULT_STALE_SUBMITTING_MS;

  let submitted = 0;
  let validated = 0;
  let invalid = 0;
  let expired = 0;
  let retriedLater = 0;
  let recovered = 0;
  let skippedLockedDevices = 0;

  const [companySnap, settingsSnap] = await Promise.all([
    db.doc(`companies/${companyId}`).get(),
    db.doc(`companies/${companyId}/eta/settings`).get(),
  ]);
  if (!companySnap.exists || companySnap.data()?.status !== "active") {
    return {
      companyId,
      submitted,
      validated,
      invalid,
      expired,
      retriedLater,
      recovered,
      skippedLockedDevices,
    };
  }
  const settings = parseEtaSettingsDoc(
    settingsSnap.exists ? (settingsSnap.data() as Record<string, unknown>) : undefined
  );
  if (!settings || !settings.enabled) {
    return {
      companyId,
      submitted,
      validated,
      invalid,
      expired,
      retriedLater,
      recovered,
      skippedLockedDevices,
    };
  }

  const companyTradeName =
    asNonEmptyString(companySnap.data()?.tradeName) ||
    asNonEmptyString(companySnap.data()?.legalName) ||
    companyId;

  // Step 1: Poll already-submitted batches (`status == "submitted"`).
  if (!options?.onlyInternalId) {
    const submittedSnap = await db
      .collection(`companies/${companyId}/etaDocuments`)
      .where("status", "==", "submitted")
      .limit(100)
      .get();

    const bySubKey = new Map<
      string,
      { deviceId: string; submissionId: string; docs: FirebaseFirestore.QueryDocumentSnapshot[] }
    >();
    const withoutSubIdByDevice = new Map<
      string,
      FirebaseFirestore.QueryDocumentSnapshot[]
    >();
    for (const d of submittedSnap.docs) {
      const data = d.data();
      const subId = asNonEmptyString(data.submissionId);
      const devId = asNonEmptyString(data.deviceId);
      if (!devId) continue;
      if (!subId) {
        const uuid = asNonEmptyString(data.etaUuid);
        if (uuid.length === 64) {
          const list = withoutSubIdByDevice.get(devId) ?? [];
          list.push(d);
          withoutSubIdByDevice.set(devId, list);
        }
        continue;
      }
      const key = `${devId}::${subId}`;
      const group = bySubKey.get(key) ?? { deviceId: devId, submissionId: subId, docs: [] };
      group.docs.push(d);
      bySubKey.set(key, group);
    }

    for (const group of bySubKey.values()) {
      const posCfg = settings.posSerials[group.deviceId];
      if (!posCfg || !posCfg.serialNo || !posCfg.presharedKeyRef) continue;
      try {
        const token = await authClient.getPosAccessToken({
          companyId,
          deviceId: group.deviceId,
          environment: settings.environment,
          clientId: settings.clientId,
          clientSecretRef: settings.clientSecretRef,
          posSerial: posCfg.serialNo,
          posOsVersion: posCfg.osVersion,
          posModelFramework: posCfg.modelFramework,
          presharedKeyRef: posCfg.presharedKeyRef,
        });
        const details = await apiClient.getSubmissionDetails({
          environment: settings.environment,
          accessToken: token,
          submissionId: group.submissionId,
        });
        const byUuid = new Map(details.receipts.map((r) => [r.uuid, r]));
        for (const docSnap of group.docs) {
          const dData = docSnap.data();
          const uuid = asNonEmptyString(dData.etaUuid);
          const match = byUuid.get(uuid);
          if (!match) continue;
          const lowerStatus = match.status.toLowerCase();
          if (lowerStatus === "valid") {
            await docSnap.ref.set(
              {
                status: "valid",
                etaLongId: match.longId ?? null,
                errors: [],
                updatedAt: FieldValue.serverTimestamp(),
              },
              { merge: true }
            );
            validated++;
          } else if (lowerStatus === "invalid") {
            await docSnap.ref.set(
              {
                status: "invalid",
                lastRejectedUuid: uuid,
                errors: match.errors,
                updatedAt: FieldValue.serverTimestamp(),
              },
              { merge: true }
            );
            invalid++;
          }
        }
      } catch {
        // Polling failure is transient; next scheduled run will retry.
      }
    }

    // Also poll `submitted` docs that have no `submissionId` (e.g. recovered
    // `InProgress` orphans or submissions where ETA returned an empty
    // submissionId) by their `etaUuid` via `GET /api/v1/receipts/{uuid}/details`.
    for (const [devId, docs] of withoutSubIdByDevice.entries()) {
      const posCfg = settings.posSerials[devId];
      if (!posCfg || !posCfg.serialNo || !posCfg.presharedKeyRef) continue;
      try {
        const token = await authClient.getPosAccessToken({
          companyId,
          deviceId: devId,
          environment: settings.environment,
          clientId: settings.clientId,
          clientSecretRef: settings.clientSecretRef,
          posSerial: posCfg.serialNo,
          posOsVersion: posCfg.osVersion,
          posModelFramework: posCfg.modelFramework,
          presharedKeyRef: posCfg.presharedKeyRef,
        });
        for (const docSnap of docs) {
          const uuid = asNonEmptyString(docSnap.data().etaUuid);
          const lookup = await apiClient.getReceiptDetails({
            environment: settings.environment,
            accessToken: token,
            uuid,
          });
          if (!lookup.found) continue;
          const lowerStatus = (lookup.status ?? "").toLowerCase();
          if (lowerStatus === "valid") {
            await docSnap.ref.set(
              {
                status: "valid",
                etaLongId: lookup.longId ?? null,
                errors: [],
                updatedAt: FieldValue.serverTimestamp(),
              },
              { merge: true }
            );
            validated++;
          } else if (lowerStatus === "invalid") {
            await docSnap.ref.set(
              {
                status: "invalid",
                lastRejectedUuid: uuid,
                errors: lookup.errors,
                updatedAt: FieldValue.serverTimestamp(),
              },
              { merge: true }
            );
            invalid++;
          }
        }
      } catch {
        // Polling failure is transient; next scheduled run will retry.
      }
    }
  }

  const branchCache = new Map<string, Record<string, unknown> | null>();
  const loadBranch = async (branchId: string): Promise<Record<string, unknown> | null> => {
    if (branchCache.has(branchId)) return branchCache.get(branchId) ?? null;
    const bSnap = await db.doc(`companies/${companyId}/branches/${branchId}`).get();
    const bData = bSnap.exists ? (bSnap.data() as Record<string, unknown>) : null;
    branchCache.set(branchId, bData);
    return bData;
  };

  const deadlineMs = settings.submissionDeadlineHours * 60 * 60 * 1000;
  const leaseOwner = `worker_${nextUlid()}`;

  // Determine target device IDs to process.
  let targetDeviceIds: string[];
  let singleTargetDoc: FirebaseFirestore.DocumentSnapshot | null = null;
  if (options?.onlyInternalId) {
    const single = await db
      .doc(`companies/${companyId}/etaDocuments/${options.onlyInternalId}`)
      .get();
    if (!single.exists || single.data()?.status !== "queued") {
      return {
        companyId,
        submitted,
        validated,
        invalid,
        expired,
        retriedLater,
        recovered,
        skippedLockedDevices,
      };
    }
    singleTargetDoc = single;
    targetDeviceIds = [asNonEmptyString(single.data()?.deviceId)];
  } else {
    targetDeviceIds = Object.keys(settings.posSerials);
  }

  for (const deviceId of targetDeviceIds) {
    const cfgCheck = settings.posSerials[deviceId];
    if (!cfgCheck || !cfgCheck.serialNo || !cfgCheck.presharedKeyRef) {
      if (singleTargetDoc) {
        const dData = singleTargetDoc.data()!;
        const errItem: EtaValidationErrorItem = {
          code: "POS_NOT_REGISTERED_FOR_ETA",
          message: `Device ${deviceId} is missing ETA POS serial or presharedKeyRef in eta/settings.`,
          target: "eta/settings.posSerials",
        };
        await singleTargetDoc.ref.set(
          {
            status: "invalid",
            errors: [errItem],
            submittingAtMs: null,
            updatedAt: FieldValue.serverTimestamp(),
          },
          { merge: true }
        );
        await writeEtaAuditLog(db, {
          companyId,
          branchId: asNonEmptyString(dData.branchId) || null,
          action: "eta.validation_failed",
          targetId: singleTargetDoc.id,
          actorMemberId: "system_eta_worker",
          details: { errors: [errItem] },
        });
        invalid++;
      }
      continue;
    }

    // Acquire transactional per-device lease so overlapping scheduler/retry runs
    // never race on the same device's `previousUUID` chain.
    const lease = await acquireDeviceLease(
      db,
      companyId,
      deviceId,
      nowMs,
      leaseOwner
    );
    if (!lease.acquired || !lease.posCfg) {
      skippedLockedDevices++;
      continue;
    }

    try {
      const posCfg = lease.posCfg;
      let runningPreviousUuid = posCfg.lastSubmittedUuid;
      let runningLastSeq = posCfg.lastSubmittedSeq;
      let accessToken: string | null = null;
      let blockedByInFlight = false;

      // Step 2a: Recover any orphaned `submitting` documents for this device
      // before advancing queued receipts so the `previousUUID` chain never forks.
      const submittingSnap = await db
        .collection(`companies/${companyId}/etaDocuments`)
        .where("status", "==", "submitting")
        .where("deviceId", "==", deviceId)
        .orderBy("deviceSeq", "asc")
        .limit(20)
        .get();

      for (const subDoc of submittingSnap.docs) {
        const sData = subDoc.data();
        const subAtMs =
          timestampToMs(sData.submittingAtMs) ??
          timestampToMs(sData.updatedAt) ??
          0;
        if (nowMs - subAtMs < staleSubmittingMs) {
          blockedByInFlight = true;
          break;
        }
        const orphanUuid = asNonEmptyString(sData.etaUuid);
        if (orphanUuid.length !== 64) {
          await subDoc.ref.set(
            {
              status: "queued",
              nextRetryAt: null,
              submittingAtMs: null,
              updatedAt: FieldValue.serverTimestamp(),
            },
            { merge: true }
          );
          recovered++;
          continue;
        }

        try {
          if (!accessToken) {
            accessToken = await authClient.getPosAccessToken({
              companyId,
              deviceId,
              environment: settings.environment,
              clientId: settings.clientId,
              clientSecretRef: settings.clientSecretRef,
              posSerial: posCfg.serialNo,
              posOsVersion: posCfg.osVersion,
              posModelFramework: posCfg.modelFramework,
              presharedKeyRef: posCfg.presharedKeyRef,
            });
          }
          const lookup = await apiClient.getReceiptDetails({
            environment: settings.environment,
            accessToken,
            uuid: orphanUuid,
          });
          if (!lookup.found) {
            // ETA never received it -> re-queue cleanly so this seq runs first.
            await subDoc.ref.set(
              {
                status: "queued",
                nextRetryAt: null,
                submittingAtMs: null,
                updatedAt: FieldValue.serverTimestamp(),
              },
              { merge: true }
            );
            recovered++;
          } else {
            const lower = (lookup.status ?? "").toLowerCase();
            if (lower === "invalid") {
              await subDoc.ref.set(
                {
                  status: "invalid",
                  lastRejectedUuid: orphanUuid,
                  errors: lookup.errors,
                  submittingAtMs: null,
                  updatedAt: FieldValue.serverTimestamp(),
                },
                { merge: true }
              );
              invalid++;
              recovered++;
            } else {
              const docSeq = asInt(sData.deviceSeq, 0);
              runningPreviousUuid = orphanUuid;
              if (docSeq > runningLastSeq) {
                runningLastSeq = docSeq;
              }
              const batch = db.batch();
              batch.set(
                subDoc.ref,
                {
                  status: lower === "valid" ? "valid" : "submitted",
                  etaLongId: lookup.longId ?? null,
                  errors: [],
                  nextRetryAt: null,
                  submittingAtMs: null,
                  forceTokenRefresh: false,
                  bypassDeadlineCheck: false,
                  updatedAt: FieldValue.serverTimestamp(),
                },
                { merge: true }
              );
              batch.set(
                db.doc(`companies/${companyId}/eta/settings`),
                {
                  posSerials: {
                    [deviceId]: {
                      lastSubmittedUuid: runningPreviousUuid,
                      lastSubmittedSeq: runningLastSeq,
                    },
                  },
                  updatedAt: FieldValue.serverTimestamp(),
                },
                { merge: true }
              );
              await batch.commit();
              recovered++;
              if (lower === "valid") validated++;
            }
          }
        } catch (err) {
          if (err instanceof EtaApiError && err.statusCode === 401) {
            authClient.clearCache(companyId, deviceId);
            accessToken = null;
          }
          // Transient lookup failure -> do not advance this device's chain yet.
          blockedByInFlight = true;
          break;
        }
      }

      if (blockedByInFlight) {
        continue;
      }

      // Step 2b: Query queued docs strictly for this device ordered by
      // `deviceSeq ASC` so offline backlogs > 100 never skip earlier seqs.
      let docs: FirebaseFirestore.DocumentSnapshot[];
      if (singleTargetDoc) {
        docs = [singleTargetDoc];
      } else {
        const snap = await db
          .collection(`companies/${companyId}/etaDocuments`)
          .where("status", "==", "queued")
          .where("deviceId", "==", deviceId)
          .orderBy("deviceSeq", "asc")
          .limit(100)
          .get();
        docs = snap.docs;
      }

      for (const docSnap of docs) {
        const dData = docSnap.data()!;

        // Head-of-line backoff check: if the earliest queued doc for this
        // device is still in backoff (`nextRetryAt > now`), stop this device's
        // run immediately so later seqs NEVER jump ahead in `previousUUID`.
        const nextRetryMs = timestampToMs(dData.nextRetryAt);
        if (!options?.onlyInternalId && nextRetryMs !== null && nextRetryMs > nowMs) {
          break;
        }

        const branchId = asNonEmptyString(dData.branchId);
        const issuedAtMs = asInt(dData.issuedAtMs, nowMs);
        const dateTimeIssuedUtc =
          asNonEmptyString(dData.dateTimeIssuedUtc) ||
          formatEtaUtcDateTime(issuedAtMs);

        const docBypassDeadline =
          options?.bypassDeadlineCheck === true ||
          dData.bypassDeadlineCheck === true;
        const docForceTokenRefresh =
          options?.forceTokenRefresh === true ||
          dData.forceTokenRefresh === true;

        // Deadline check: stop auto-retry once ETA submission window elapsed.
        if (!docBypassDeadline && nowMs - issuedAtMs >= deadlineMs) {
          const errItem: EtaValidationErrorItem = {
            code: "SUBMISSION_DEADLINE_EXCEEDED",
            message: `Receipt exceeded ETA ${settings.submissionDeadlineHours}h submission window. File a Late Submission Request on ETA portal and retry with token refresh.`,
            target: "header.dateTimeIssued",
          };
          await docSnap.ref.set(
            {
              status: "invalid",
              errors: [errItem],
              nextRetryAt: null,
              submittingAtMs: null,
              updatedAt: FieldValue.serverTimestamp(),
            },
            { merge: true }
          );
          await writeEtaAuditLog(db, {
            companyId,
            branchId: branchId || null,
            action: "eta.submission_deadline_exceeded",
            targetId: docSnap.id,
            actorMemberId: "system_eta_worker",
            details: {
              deviceId,
              dateTimeIssuedUtc,
              submissionDeadlineHours: settings.submissionDeadlineHours,
            },
          });
          expired++;
          continue;
        }

        const sourceCollection =
          dData.sourceCollection === "saleReturns" ? "saleReturns" : "sales";
        const sourceDocId = asNonEmptyString(dData.sourceDocId);
        const srcSnap = await db
          .doc(`companies/${companyId}/${sourceCollection}/${sourceDocId}`)
          .get();
        if (!srcSnap.exists) {
          const errItem: EtaValidationErrorItem = {
            code: "SOURCE_DOCUMENT_MISSING",
            message: `Source document ${sourceCollection}/${sourceDocId} not found.`,
            target: "sourceDocId",
          };
          await docSnap.ref.set(
            {
              status: "invalid",
              errors: [errItem],
              submittingAtMs: null,
              updatedAt: FieldValue.serverTimestamp(),
            },
            { merge: true }
          );
          invalid++;
          continue;
        }

        const srcData = srcSnap.data() as Record<string, unknown>;
        const branchData = await loadBranch(branchId);
        const rawAddr =
          branchData &&
          typeof branchData.address === "object" &&
          branchData.address !== null
            ? (branchData.address as EtaBranchAddressInput)
            : {};
        const branchCode =
          asNonEmptyString(branchData?.etaBranchId) ||
          asNonEmptyString(branchData?.code) ||
          "0";

        // Resolve return receipt referenceUUID dynamically if original sale was
        // submitted earlier in this same run.
        let receiptType: EtaReceiptTypeCode =
          dData.etaReceiptType === "r"
            ? "r"
            : dData.etaReceiptType === "RWR"
              ? "RWR"
              : "s";
        let originalEtaUuid = asNonEmptyString(dData.originalEtaUuid) || null;
        if (sourceCollection === "saleReturns" && !originalEtaUuid) {
          const origInvNo = asNonEmptyString(srcData.invoiceNo);
          const origSaleId = asNonEmptyString(srcData.saleId);
          if (origInvNo) {
            const origKey = sanitizeEtaInternalId(origInvNo, origSaleId);
            const origSnap = await db
              .doc(`companies/${companyId}/etaDocuments/${origKey}`)
              .get();
            const origUuid = origSnap.exists
              ? asNonEmptyString(origSnap.data()?.etaUuid)
              : "";
            if (origUuid.length === 64) {
              receiptType = "r";
              originalEtaUuid = origUuid;
            } else {
              receiptType = "RWR";
            }
          }
        }

        const rawTenders =
          sourceCollection === "sales" ? srcData.payments : srcData.refunds;
        const paymentMethod = mapPaymentMethodToEta(
          Array.isArray(rawTenders)
            ? (rawTenders as ReadonlyArray<{ method?: unknown; amount?: unknown }>)
            : undefined
        );

        const lineItems = parseSaleLineSnapshots(srcData.items ?? srcData.lines);
        const receiptNumber = asNonEmptyString(dData.receiptNumber) || docSnap.id;
        const prevRejectedUuid = asNonEmptyString(dData.lastRejectedUuid) || null;

        const built = buildEtaReceiptV12({
          environment: settings.environment,
          receiptType,
          receiptNumber,
          dateTimeIssuedUtc,
          previousUuid: runningPreviousUuid,
          referenceUuid: receiptType === "r" ? originalEtaUuid : null,
          referenceOldUuid: prevRejectedUuid,
          sellerRin: settings.taxpayerRin,
          companyTradeName,
          branchCode,
          branchAddress: rawAddr,
          deviceSerialNumber: posCfg.serialNo,
          activityCode: settings.activityCode,
          buyerType: "P",
          buyerName: asNonEmptyString(srcData.customerName) || null,
          items: lineItems,
          invoiceDiscountPiastres: asInt(srcData.discount, 0),
          totalPiastres: asInt(srcData.total, 0),
          paymentMethod,
          defaultItemType: settings.defaultItemType,
          defaultTaxType: settings.defaultTaxType,
          defaultTaxSubtype: settings.defaultTaxSubtype,
          defaultUnitCode: settings.defaultUnitCode,
        });

        if (!built.ok) {
          await docSnap.ref.set(
            {
              status: "invalid",
              errors: built.errors,
              submittingAtMs: null,
              updatedAt: FieldValue.serverTimestamp(),
            },
            { merge: true }
          );
          await writeEtaAuditLog(db, {
            companyId,
            branchId: branchId || null,
            action: "eta.validation_failed",
            targetId: docSnap.id,
            actorMemberId: "system_eta_worker",
            details: { errors: built.errors },
          });
          invalid++;
          continue;
        }

        // Authenticate single POS device once per batch (with forceRefresh if requested).
        const nextAttempts = asInt(dData.attempts, 0) + 1;
        try {
          if (!accessToken || docForceTokenRefresh) {
            accessToken = await authClient.getPosAccessToken({
              companyId,
              deviceId,
              environment: settings.environment,
              clientId: settings.clientId,
              clientSecretRef: settings.clientSecretRef,
              posSerial: posCfg.serialNo,
              posOsVersion: posCfg.osVersion,
              posModelFramework: posCfg.modelFramework,
              presharedKeyRef: posCfg.presharedKeyRef,
              forceRefresh: docForceTokenRefresh,
            });
          }

          await docSnap.ref.set(
            {
              status: "submitting",
              submittingAtMs: nowMs,
              etaReceiptType: receiptType,
              originalEtaUuid,
              previousUuid: runningPreviousUuid,
              etaUuid: built.uuid,
              qrUrl: built.qrUrl,
              attempts: nextAttempts,
              updatedAt: FieldValue.serverTimestamp(),
            },
            { merge: true }
          );

          const res = await apiClient.submitPosBatch({
            environment: settings.environment,
            accessToken,
            receipts: [
              {
                receiptNumber,
                uuid: built.uuid,
                receiptJson: built.receiptJson,
              },
            ],
          });

          const accepted = res.acceptedDocuments.find(
            (a) => a.uuid === built.uuid || a.receiptNumber === receiptNumber
          );
          const rejected = res.rejectedDocuments.find(
            (r) => r.uuid === built.uuid || r.receiptNumber === receiptNumber
          );

          if (accepted) {
            const docSeq = asInt(dData.deviceSeq, 0);
            runningPreviousUuid = built.uuid;
            if (docSeq > runningLastSeq) {
              runningLastSeq = docSeq;
            }

            const batch = db.batch();
            batch.set(
              docSnap.ref,
              {
                status: accepted.longId ? "valid" : "submitted",
                submissionId: res.submissionId || null,
                etaLongId: accepted.longId ?? null,
                errors: [],
                nextRetryAt: null,
                submittingAtMs: null,
                forceTokenRefresh: false,
                bypassDeadlineCheck: false,
                submittedAt: FieldValue.serverTimestamp(),
                updatedAt: FieldValue.serverTimestamp(),
              },
              { merge: true }
            );
            batch.set(
              db.doc(`companies/${companyId}/eta/settings`),
              {
                posSerials: {
                  [deviceId]: {
                    lastSubmittedUuid: runningPreviousUuid,
                    lastSubmittedSeq: runningLastSeq,
                  },
                },
                updatedAt: FieldValue.serverTimestamp(),
              },
              { merge: true }
            );
            await batch.commit();
            submitted++;
            if (accepted.longId) validated++;
          } else {
            const errList: EtaValidationErrorItem[] =
              rejected?.error?.details && rejected.error.details.length > 0
                ? rejected.error.details.map((d) => ({
                    code: d.code ?? "ETA_REJECTED",
                    message: d.message ?? "ETA rejected receipt",
                    target: d.target ?? "",
                  }))
                : [
                    {
                      code: rejected?.error?.code ?? "ETA_REJECTED",
                      message:
                        rejected?.error?.message ?? "Receipt was rejected by ETA.",
                      target: "",
                    },
                  ];
            await docSnap.ref.set(
              {
                status: "invalid",
                submissionId: res.submissionId || null,
                lastRejectedUuid: built.uuid,
                errors: errList,
                nextRetryAt: null,
                submittingAtMs: null,
                forceTokenRefresh: false,
                bypassDeadlineCheck: false,
                updatedAt: FieldValue.serverTimestamp(),
              },
              { merge: true }
            );
            await writeEtaAuditLog(db, {
              companyId,
              branchId: branchId || null,
              action: "eta.receipt_rejected",
              targetId: docSnap.id,
              actorMemberId: "system_eta_worker",
              details: { submissionId: res.submissionId, errors: errList },
            });
            invalid++;
          }
        } catch (err) {
          const retryable =
            err instanceof EtaApiError
              ? err.retryable
              : err instanceof EtaAuthError
                ? err.retryable
                : true;

          if (err instanceof EtaApiError && err.statusCode === 401) {
            authClient.clearCache(companyId, deviceId);
            accessToken = null;
          }

          const errMessage = err instanceof Error ? err.message : String(err);
          const errItem: EtaValidationErrorItem = {
            code: retryable ? "ETA_TRANSIENT_ERROR" : "ETA_PERMANENT_ERROR",
            message: errMessage,
            target: "etaApi",
          };

          const nextRetryAtMs = nowMs + nextBackoffMs(nextAttempts);
          const withinDeadline =
            docBypassDeadline || nextRetryAtMs - issuedAtMs < deadlineMs;

          if (retryable && withinDeadline) {
            await docSnap.ref.set(
              {
                status: "queued",
                errors: [errItem],
                attempts: nextAttempts,
                nextRetryAt: Timestamp.fromMillis(nextRetryAtMs),
                submittingAtMs: null,
                updatedAt: FieldValue.serverTimestamp(),
              },
              { merge: true }
            );
            retriedLater++;
            // Stop advancing this device's chain until this seq succeeds so
            // subsequent receipts keep the exact previousUUID sequence.
            break;
          } else {
            await docSnap.ref.set(
              {
                status: "invalid",
                errors: [errItem],
                attempts: nextAttempts,
                nextRetryAt: null,
                submittingAtMs: null,
                updatedAt: FieldValue.serverTimestamp(),
              },
              { merge: true }
            );
            invalid++;
            break;
          }
        }
      }
    } finally {
      await releaseDeviceLease(db, companyId, deviceId, leaseOwner);
    }
  }

  // Step 2c: Mark any queued receipts from unregistered POS devices invalid
  // (never silently stuck in `queued`).
  if (!options?.onlyInternalId) {
    const unregisteredSnap = await db
      .collection(`companies/${companyId}/etaDocuments`)
      .where("status", "==", "queued")
      .orderBy("deviceSeq", "asc")
      .limit(100)
      .get();
    for (const docSnap of unregisteredSnap.docs) {
      const dData = docSnap.data();
      const devId = asNonEmptyString(dData.deviceId);
      const cfg = settings.posSerials[devId];
      if (cfg && cfg.serialNo && cfg.presharedKeyRef) {
        continue;
      }
      const errItem: EtaValidationErrorItem = {
        code: "POS_NOT_REGISTERED_FOR_ETA",
        message: `Device ${devId} is missing ETA POS serial or presharedKeyRef in eta/settings.`,
        target: "eta/settings.posSerials",
      };
      await docSnap.ref.set(
        {
          status: "invalid",
          errors: [errItem],
          submittingAtMs: null,
          updatedAt: FieldValue.serverTimestamp(),
        },
        { merge: true }
      );
      await writeEtaAuditLog(db, {
        companyId,
        branchId: asNonEmptyString(dData.branchId) || null,
        action: "eta.validation_failed",
        targetId: docSnap.id,
        actorMemberId: "system_eta_worker",
        details: { errors: [errItem] },
      });
      invalid++;
    }
  }

  return {
    companyId,
    submitted,
    validated,
    invalid,
    expired,
    retriedLater,
    recovered,
    skippedLockedDevices,
  };
}

/**
 * Scheduled sweeper scanning all active companies with `eta/settings.enabled`.
 */
export async function processEtaQueueCore(
  db: Firestore,
  deps?: EtaWorkerDeps
): Promise<readonly ProcessEtaCompanySummary[]> {
  const companiesSnap = await db
    .collection("companies")
    .where("status", "==", "active")
    .get();
  const summaries: ProcessEtaCompanySummary[] = [];
  for (const co of companiesSnap.docs) {
    const settingsSnap = await db.doc(`companies/${co.id}/eta/settings`).get();
    if (!settingsSnap.exists || settingsSnap.data()?.enabled !== true) {
      continue;
    }
    const res = await processEtaQueueForCompany(db, co.id, { deps });
    summaries.push(res);
  }
  return summaries;
}

async function authorizeEtaCaller(
  db: Firestore,
  auth: EtaAuthContext | undefined,
  permission: "admin.settings" | "eta.submit",
  requestedCompanyId?: string
): Promise<{ companyId: string; actorMemberId: string; uid: string }> {
  if (!auth) {
    throw new HttpsError("unauthenticated", "Authentication is required.");
  }
  const isSuperAdmin = auth.token.sa === true;
  const targetCompanyId =
    requestedCompanyId ??
    (typeof auth.token.cid === "string" ? auth.token.cid : "");
  if (!targetCompanyId || !isValidUlid(targetCompanyId)) {
    throw new HttpsError(
      "permission-denied",
      "Caller has no valid target company."
    );
  }
  if (isSuperAdmin && auth.token.cid !== targetCompanyId) {
    const coSnap = await db.doc(`companies/${targetCompanyId}`).get();
    if (!coSnap.exists) {
      throw new HttpsError("not-found", "Company not found.");
    }
    if (coSnap.data()?.status !== "active") {
      throw new HttpsError("failed-precondition", "Company is not active.");
    }
    return {
      companyId: targetCompanyId,
      actorMemberId: `sa_${auth.uid}`,
      uid: auth.uid,
    };
  }
  const caller = await requireCallerPermission({
    db,
    authContext: auth,
    permission,
    targetCompanyId,
  });
  return {
    companyId: caller.companyId,
    actorMemberId: caller.memberId,
    uid: caller.uid,
  };
}

/**
 * Authorized callable logic for saving `companies/{cid}/eta/settings`.
 * Enforces Secret Manager resource-name references ONLY (never raw secrets).
 */
export async function upsertEtaSettingsCore(
  db: Firestore,
  auth: EtaAuthContext | undefined,
  rawData: unknown
): Promise<{ companyId: string; revision: number; enabled: boolean }> {
  const parsed = UpsertEtaSettingsSchema.safeParse(rawData);
  if (!parsed.success) {
    throw new HttpsError(
      "invalid-argument",
      "Invalid upsertEtaSettings payload.",
      parsed.error.flatten()
    );
  }

  const actor = await authorizeEtaCaller(
    db,
    auth,
    "admin.settings",
    parsed.data.companyId
  );

  const settingsRef = db.doc(`companies/${actor.companyId}/eta/settings`);
  return db.runTransaction(async (tx) => {
    const existingSnap = await tx.get(settingsRef);
    const existing = parseEtaSettingsDoc(
      existingSnap.exists
        ? (existingSnap.data() as Record<string, unknown>)
        : undefined
    );
    const nextRevision = (existing?.revision ?? 0) + 1;

    // Preserve `lastSubmittedUuid` / `lastSubmittedSeq` chain cursors per device
    // when updating ETA configuration.
    const mergedPosSerials: Record<string, EtaPosSerialSettings> = {};
    for (const [devId, cfg] of Object.entries(parsed.data.posSerials)) {
      const prev = existing?.posSerials[devId];
      mergedPosSerials[devId] = {
        serialNo: cfg.serialNo,
        osVersion: cfg.osVersion,
        modelFramework: cfg.modelFramework,
        presharedKeyRef: cfg.presharedKeyRef,
        lastSubmittedUuid: prev?.lastSubmittedUuid ?? "",
        lastSubmittedSeq: prev?.lastSubmittedSeq ?? 0,
        leaseUntilMs: prev?.leaseUntilMs ?? 0,
        leaseOwner: prev?.leaseOwner ?? "",
      };
    }

    const nowTs = FieldValue.serverTimestamp();
    tx.set(settingsRef, {
      companyId: actor.companyId,
      enabled: parsed.data.enabled,
      environment: parsed.data.environment,
      taxpayerRin: parsed.data.taxpayerRin,
      activityCode: parsed.data.activityCode,
      clientId: parsed.data.clientId,
      clientSecretRef: parsed.data.clientSecretRef,
      defaultItemType: parsed.data.defaultItemType,
      defaultTaxType: parsed.data.defaultTaxType,
      defaultTaxSubtype: parsed.data.defaultTaxSubtype,
      defaultUnitCode: parsed.data.defaultUnitCode,
      submissionDeadlineHours: parsed.data.submissionDeadlineHours,
      offlineWarningHours: parsed.data.offlineWarningHours,
      posSerials: mergedPosSerials,
      revision: nextRevision,
      updatedBy: actor.actorMemberId,
      updatedAt: nowTs,
    });

    const auditId = nextUlid();
    tx.create(db.doc(`companies/${actor.companyId}/auditLogs/${auditId}`), {
      id: auditId,
      companyId: actor.companyId,
      branchId: null,
      action: "eta.settings_updated",
      targetType: "eta",
      targetId: "settings",
      actorMemberId: actor.actorMemberId,
      details: {
        enabled: parsed.data.enabled,
        environment: parsed.data.environment,
        taxpayerRin: parsed.data.taxpayerRin,
        posDeviceCount: Object.keys(mergedPosSerials).length,
      },
      createdAt: nowTs,
    });

    return {
      companyId: actor.companyId,
      revision: nextRevision,
      enabled: parsed.data.enabled,
    };
  });
}

/**
 * Authorized callable logic for retrying an `invalid` or `queued` ETA receipt
 * (with optional `forceTokenRefresh: true` after an ETA Late Submission Request).
 */
export async function retryEtaDocumentCore(
  db: Firestore,
  auth: EtaAuthContext | undefined,
  rawData: unknown,
  deps?: EtaWorkerDeps
): Promise<{
  companyId: string;
  internalId: string;
  status: string;
  etaUuid: string | null;
  qrUrl: string | null;
}> {
  const parsed = RetryEtaDocumentSchema.safeParse(rawData);
  if (!parsed.success) {
    throw new HttpsError(
      "invalid-argument",
      "Invalid retryEtaDocument payload.",
      parsed.error.flatten()
    );
  }

  const actor = await authorizeEtaCaller(
    db,
    auth,
    "eta.submit",
    parsed.data.companyId
  );

  const docRef = db.doc(
    `companies/${actor.companyId}/etaDocuments/${parsed.data.internalId}`
  );
  const snap = await docRef.get();
  if (!snap.exists) {
    throw new HttpsError("not-found", "ETA document not found.");
  }

  const currentStatus = String(snap.data()?.status ?? "");
  if (currentStatus === "valid") {
    return {
      companyId: actor.companyId,
      internalId: parsed.data.internalId,
      status: "valid",
      etaUuid: asNonEmptyString(snap.data()?.etaUuid) || null,
      qrUrl: asNonEmptyString(snap.data()?.qrUrl) || null,
    };
  }
  if (currentStatus === "submitted" || currentStatus === "submitting") {
    throw new HttpsError(
      "failed-precondition",
      `Cannot retry ETA receipt while status is "${currentStatus}".`
    );
  }
  if (currentStatus === "queued") {
    return {
      companyId: actor.companyId,
      internalId: parsed.data.internalId,
      status: "queued",
      etaUuid: asNonEmptyString(snap.data()?.etaUuid) || null,
      qrUrl: asNonEmptyString(snap.data()?.qrUrl) || null,
    };
  }
  if (currentStatus !== "invalid") {
    throw new HttpsError(
      "failed-precondition",
      `Unsupported ETA status for retry: "${currentStatus}".`
    );
  }

  await docRef.set(
    {
      status: "queued",
      nextRetryAt: null,
      forceTokenRefresh: parsed.data.forceTokenRefresh,
      bypassDeadlineCheck: parsed.data.forceTokenRefresh,
      updatedAt: FieldValue.serverTimestamp(),
    },
    { merge: true }
  );

  await writeEtaAuditLog(db, {
    companyId: actor.companyId,
    branchId: asNonEmptyString(snap.data()?.branchId) || null,
    action: "eta.manual_retry_requested",
    targetId: parsed.data.internalId,
    actorMemberId: actor.actorMemberId,
    details: { forceTokenRefresh: parsed.data.forceTokenRefresh },
  });

  if (deps) {
    await processEtaQueueForCompany(db, actor.companyId, {
      deps,
      onlyInternalId: parsed.data.internalId,
      forceTokenRefresh: parsed.data.forceTokenRefresh,
      bypassDeadlineCheck: parsed.data.forceTokenRefresh,
    });
  }

  const refreshed = await docRef.get();
  const rData = refreshed.data() ?? {};
  return {
    companyId: actor.companyId,
    internalId: parsed.data.internalId,
    status: String(rData.status ?? "queued"),
    etaUuid: asNonEmptyString(rData.etaUuid) || null,
    qrUrl: asNonEmptyString(rData.qrUrl) || null,
  };
}
