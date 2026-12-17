import { applicationDefault } from "firebase-admin/app";
import { ETA_ENDPOINTS, type EtaEnvironment } from "./etaCanonical";

export const SECRET_MANAGER_REF_REGEX =
  /^projects\/[A-Za-z0-9_-]+\/secrets\/[A-Za-z0-9_-]+\/versions\/[A-Za-z0-9_-]+$/;

export interface EtaHttpResponse {
  readonly status: number;
  readonly body: string;
}

export interface EtaHttpTransport {
  request(params: {
    readonly url: string;
    readonly method: "GET" | "POST";
    readonly headers: Readonly<Record<string, string>>;
    readonly body?: string;
    readonly timeoutMs?: number;
  }): Promise<EtaHttpResponse>;
}

export interface SecretLoader {
  loadSecret(secretVersionRef: string): Promise<string>;
}

export const defaultEtaHttpTransport: EtaHttpTransport = {
  async request(params) {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), params.timeoutMs ?? 25_000);
    try {
      const res = await fetch(params.url, {
        method: params.method,
        headers: params.headers,
        body: params.body,
        signal: controller.signal,
      });
      const body = await res.text();
      return { status: res.status, body };
    } finally {
      clearTimeout(timer);
    }
  },
};

/**
 * Loads a secret version payload from Google Cloud Secret Manager over REST
 * using Application Default Credentials (zero extra dependencies, never logs
 * secret values).
 */
export function createSecretManagerLoader(
  transport: EtaHttpTransport = defaultEtaHttpTransport
): SecretLoader {
  return {
    async loadSecret(secretVersionRef: string): Promise<string> {
      if (!SECRET_MANAGER_REF_REGEX.test(secretVersionRef)) {
        throw new Error("Invalid Secret Manager resource reference format.");
      }
      const tokenObj = await applicationDefault().getAccessToken();
      const url = `https://secretmanager.googleapis.com/v1/${secretVersionRef}:access`;
      const res = await transport.request({
        url,
        method: "GET",
        headers: {
          Authorization: `Bearer ${tokenObj.access_token}`,
          Accept: "application/json",
        },
        timeoutMs: 10_000,
      });
      if (res.status !== 200) {
        throw new Error(
          `Secret Manager access failed with HTTP ${res.status}.`
        );
      }
      const parsed = JSON.parse(res.body) as {
        payload?: { data?: string };
      };
      const b64 = parsed.payload?.data;
      if (typeof b64 !== "string" || b64.length === 0) {
        throw new Error("Secret Manager returned empty secret payload.");
      }
      return Buffer.from(b64, "base64").toString("utf8").trim();
    },
  };
}

export interface PosTokenRequest {
  readonly companyId: string;
  readonly deviceId: string;
  readonly environment: EtaEnvironment;
  readonly clientId: string;
  readonly clientSecretRef: string;
  readonly posSerial: string;
  readonly posOsVersion: string;
  readonly posModelFramework: string;
  readonly presharedKeyRef: string;
  readonly forceRefresh?: boolean;
}

interface CachedToken {
  readonly accessToken: string;
  readonly expiresAtMs: number;
}

export class EtaAuthError extends Error {
  constructor(
    message: string,
    readonly statusCode: number,
    readonly retryable: boolean
  ) {
    super(message);
    this.name = "EtaAuthError";
  }
}

const TOKEN_SAFETY_BUFFER_MS = 5 * 60 * 1000;

/**
 * Manages POS OAuth 2.0 `client_credentials` tokens against ETA Identity
 * Service (`POST /connect/token`) with per-device in-memory caching and
 * explicit `forceRefresh` support for Late Submission Requests (`docs/eta.md` §2.2, §3.5).
 */
export class EtaAuthClient {
  private readonly cache = new Map<string, CachedToken>();

  constructor(
    private readonly secretLoader: SecretLoader,
    private readonly transport: EtaHttpTransport = defaultEtaHttpTransport,
    private readonly now: () => number = Date.now
  ) {}

  clearCache(companyId?: string, deviceId?: string): void {
    if (companyId && deviceId) {
      this.cache.delete(`${companyId}::${deviceId}`);
      return;
    }
    this.cache.clear();
  }

  async getPosAccessToken(req: PosTokenRequest): Promise<string> {
    const cacheKey = `${req.companyId}::${req.deviceId}`;
    const nowMs = this.now();
    if (!req.forceRefresh) {
      const cached = this.cache.get(cacheKey);
      if (cached && cached.expiresAtMs - TOKEN_SAFETY_BUFFER_MS > nowMs) {
        return cached.accessToken;
      }
    }

    const [clientSecret, presharedKey] = await Promise.all([
      this.secretLoader.loadSecret(req.clientSecretRef),
      this.secretLoader.loadSecret(req.presharedKeyRef),
    ]);

    const idBase = ETA_ENDPOINTS[req.environment].idBase;
    const form = new URLSearchParams({
      grant_type: "client_credentials",
      client_id: req.clientId,
      client_secret: clientSecret,
    });

    const res = await this.transport.request({
      url: `${idBase}/connect/token`,
      method: "POST",
      headers: {
        "Content-Type": "application/x-www-form-urlencoded",
        Accept: "application/json",
        posserial: req.posSerial,
        pososversion: req.posOsVersion,
        posmodelframework: req.posModelFramework,
        presharedkey: presharedKey,
      },
      body: form.toString(),
    });

    if (res.status !== 200) {
      const retryable = res.status === 429 || res.status >= 500;
      throw new EtaAuthError(
        `ETA POS authentication failed with HTTP ${res.status}.`,
        res.status,
        retryable
      );
    }

    const parsed = JSON.parse(res.body) as {
      access_token?: string;
      expires_in?: number;
    };
    if (typeof parsed.access_token !== "string" || parsed.access_token.length === 0) {
      throw new EtaAuthError(
        "ETA POS token response missing access_token.",
        502,
        true
      );
    }

    const expiresInSec =
      typeof parsed.expires_in === "number" && parsed.expires_in > 0
        ? parsed.expires_in
        : 3600;
    this.cache.set(cacheKey, {
      accessToken: parsed.access_token,
      expiresAtMs: nowMs + expiresInSec * 1000,
    });

    return parsed.access_token;
  }
}
