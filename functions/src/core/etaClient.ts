import { ETA_ENDPOINTS, type EtaEnvironment } from "./etaCanonical";
import { defaultEtaHttpTransport, type EtaHttpTransport } from "./etaAuth";

export interface EtaSubmittedReceiptItem {
  readonly receiptNumber: string;
  readonly uuid: string;
  readonly receiptJson: string;
}

export interface EtaSubmissionAcceptedDoc {
  readonly uuid: string;
  readonly receiptNumber: string;
  readonly longId?: string;
}

export interface EtaSubmissionRejectedDoc {
  readonly receiptNumber: string;
  readonly uuid?: string;
  readonly error?: {
    readonly code?: string;
    readonly message?: string;
    readonly details?: ReadonlyArray<{
      readonly code?: string;
      readonly message?: string;
      readonly target?: string;
    }>;
  };
}

export interface EtaSubmitReceiptsResult {
  readonly submissionId: string;
  readonly acceptedDocuments: readonly EtaSubmissionAcceptedDoc[];
  readonly rejectedDocuments: readonly EtaSubmissionRejectedDoc[];
}

export interface EtaSubmissionDetailItem {
  readonly uuid: string;
  readonly receiptNumber: string;
  readonly longId?: string;
  readonly status: "Valid" | "Invalid" | "InProgress" | string;
  readonly errors: ReadonlyArray<{
    readonly code: string;
    readonly message: string;
    readonly target: string;
  }>;
}

export interface EtaSubmissionDetailsResult {
  readonly submissionId: string;
  readonly status: "Valid" | "Invalid" | "InProgress" | "PartiallyValid" | string;
  readonly receipts: readonly EtaSubmissionDetailItem[];
}

export interface EtaReceiptLookupResult {
  readonly found: boolean;
  readonly uuid: string;
  readonly longId?: string;
  readonly status?: "Valid" | "Invalid" | "InProgress" | string;
  readonly errors: ReadonlyArray<{
    readonly code: string;
    readonly message: string;
    readonly target: string;
  }>;
}

export class EtaApiError extends Error {
  constructor(
    message: string,
    readonly statusCode: number,
    readonly retryable: boolean,
    readonly responseBody?: string
  ) {
    super(message);
    this.name = "EtaApiError";
  }
}

/**
 * HTTP client for ETA e-Receipt API v1 (`POST /api/v1/receiptsubmissions` and
 * `GET /api/v1/receiptsubmissions/{id}/details`).
 *
 * Enforces single-POS batches (max 100 receipts per call per ETA FAQ Validator
 * Rule #24) and injects exact pre-serialized receipt JSON so decimal literals
 * match the hashed canonical payload byte-for-byte.
 */
export class EtaReceiptApiClient {
  constructor(
    private readonly transport: EtaHttpTransport = defaultEtaHttpTransport
  ) {}

  async submitPosBatch(params: {
    readonly environment: EtaEnvironment;
    readonly accessToken: string;
    readonly receipts: readonly EtaSubmittedReceiptItem[];
  }): Promise<EtaSubmitReceiptsResult> {
    if (params.receipts.length === 0 || params.receipts.length > 100) {
      throw new Error(
        `ETA receipt submission batch size must be 1..100 (got ${params.receipts.length}).`
      );
    }

    const apiBase = ETA_ENDPOINTS[params.environment].apiBase;
    const rawBody = `{"receipts":[${params.receipts.map((r) => r.receiptJson).join(",")}]}`;

    const res = await this.transport.request({
      url: `${apiBase}/api/v1/receiptsubmissions`,
      method: "POST",
      headers: {
        Authorization: `Bearer ${params.accessToken}`,
        "Content-Type": "application/json",
        Accept: "application/json",
      },
      body: rawBody,
    });

    if (res.status !== 200 && res.status !== 202) {
      const retryable =
        res.status === 401 || res.status === 429 || res.status >= 500;
      throw new EtaApiError(
        `ETA receiptsubmissions failed with HTTP ${res.status}.`,
        res.status,
        retryable,
        res.body.slice(0, 1000)
      );
    }

    const parsed = JSON.parse(res.body) as {
      submissionId?: string;
      acceptedDocuments?: EtaSubmissionAcceptedDoc[];
      rejectedDocuments?: EtaSubmissionRejectedDoc[];
    };

    return {
      submissionId: String(parsed.submissionId ?? ""),
      acceptedDocuments: Array.isArray(parsed.acceptedDocuments)
        ? parsed.acceptedDocuments
        : [],
      rejectedDocuments: Array.isArray(parsed.rejectedDocuments)
        ? parsed.rejectedDocuments
        : [],
    };
  }

  async getSubmissionDetails(params: {
    readonly environment: EtaEnvironment;
    readonly accessToken: string;
    readonly submissionId: string;
  }): Promise<EtaSubmissionDetailsResult> {
    const apiBase = ETA_ENDPOINTS[params.environment].apiBase;
    const res = await this.transport.request({
      url: `${apiBase}/api/v1/receiptsubmissions/${encodeURIComponent(params.submissionId)}/details?pageNo=1&pageSize=100`,
      method: "GET",
      headers: {
        Authorization: `Bearer ${params.accessToken}`,
        Accept: "application/json",
      },
    });

    if (res.status !== 200) {
      const retryable =
        res.status === 401 || res.status === 429 || res.status >= 500;
      throw new EtaApiError(
        `ETA getSubmissionDetails failed with HTTP ${res.status}.`,
        res.status,
        retryable,
        res.body.slice(0, 1000)
      );
    }

    const parsed = JSON.parse(res.body) as {
      submissionId?: string;
      status?: string;
      receipts?: Array<{
        uuid?: string;
        receiptNumber?: string;
        longId?: string;
        status?: string;
        errors?: Array<{
          errorCode?: string;
          code?: string;
          error?: string;
          message?: string;
          propertyPath?: string;
          target?: string;
        }>;
      }>;
    };

    const receipts: EtaSubmissionDetailItem[] = Array.isArray(parsed.receipts)
      ? parsed.receipts.map((r) => ({
          uuid: String(r.uuid ?? ""),
          receiptNumber: String(r.receiptNumber ?? ""),
          longId: typeof r.longId === "string" ? r.longId : undefined,
          status: String(r.status ?? "InProgress"),
          errors: Array.isArray(r.errors)
            ? r.errors.map((e) => ({
                code: String(e.code ?? e.errorCode ?? "ETA_ERROR"),
                message: String(e.message ?? e.error ?? "ETA validation error"),
                target: String(e.target ?? e.propertyPath ?? ""),
              }))
            : [],
        }))
      : [];

    return {
      submissionId: String(parsed.submissionId ?? params.submissionId),
      status: String(parsed.status ?? "InProgress"),
      receipts,
    };
  }

  /**
   * Queries a single receipt by UUID (`GET /api/v1/receipts/{uuid}/details`) to
   * recover orphaned `submitting` documents after a crash or timeout without
   * risking duplicate submission or breaking the `previousUUID` chain.
   */
  async getReceiptDetails(params: {
    readonly environment: EtaEnvironment;
    readonly accessToken: string;
    readonly uuid: string;
  }): Promise<EtaReceiptLookupResult> {
    const apiBase = ETA_ENDPOINTS[params.environment].apiBase;
    const res = await this.transport.request({
      url: `${apiBase}/api/v1/receipts/${encodeURIComponent(params.uuid)}/details`,
      method: "GET",
      headers: {
        Authorization: `Bearer ${params.accessToken}`,
        Accept: "application/json",
      },
    });

    if (res.status === 404) {
      return { found: false, uuid: params.uuid, errors: [] };
    }

    if (res.status !== 200) {
      const retryable =
        res.status === 401 || res.status === 429 || res.status >= 500;
      throw new EtaApiError(
        `ETA getReceiptDetails failed with HTTP ${res.status}.`,
        res.status,
        retryable,
        res.body.slice(0, 1000)
      );
    }

    const parsed = JSON.parse(res.body) as {
      receipt?: {
        uuid?: string;
        longId?: string;
        status?: string;
        errors?: Array<{
          errorCode?: string;
          code?: string;
          error?: string;
          message?: string;
          propertyPath?: string;
          target?: string;
        }>;
      };
      uuid?: string;
      longId?: string;
      status?: string;
      errors?: Array<{
        errorCode?: string;
        code?: string;
        error?: string;
        message?: string;
        propertyPath?: string;
        target?: string;
      }>;
    };
    const r = parsed.receipt ?? parsed;
    const errors = Array.isArray(r.errors)
      ? r.errors.map((e) => ({
          code: String(e.code ?? e.errorCode ?? "ETA_ERROR"),
          message: String(e.message ?? e.error ?? "ETA validation error"),
          target: String(e.target ?? e.propertyPath ?? ""),
        }))
      : [];

    return {
      found: true,
      uuid: String(r.uuid ?? params.uuid),
      longId: typeof r.longId === "string" ? r.longId : undefined,
      status: String(r.status ?? "InProgress"),
      errors,
    };
  }
}
