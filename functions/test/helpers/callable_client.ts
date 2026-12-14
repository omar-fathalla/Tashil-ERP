import { getAuth } from "firebase-admin/auth";
import { REGION } from "../../src/core/config";

export const PROJECT_ID = process.env.GCLOUD_PROJECT ?? "tashil-erp-dev";
export const FUNCTIONS_HOST =
  process.env.FUNCTIONS_EMULATOR_HOST ?? "127.0.0.1:5001";
export const AUTH_HOST =
  process.env.FIREBASE_AUTH_EMULATOR_HOST ?? "127.0.0.1:9099";

export interface CallableResponse<T> {
  status: number;
  result?: T;
  error?: { status?: string; message?: string; details?: unknown };
}

export async function callFunction<T = unknown>(
  name: string,
  data: Record<string, unknown>,
  idToken?: string
): Promise<CallableResponse<T>> {
  const headers: Record<string, string> = {
    "Content-Type": "application/json",
  };
  if (idToken) {
    headers.Authorization = `Bearer ${idToken}`;
  }
  const res = await fetch(
    `http://${FUNCTIONS_HOST}/${PROJECT_ID}/${REGION}/${name}`,
    {
      method: "POST",
      headers,
      body: JSON.stringify({ data }),
    }
  );
  const json = (await res.json()) as {
    result?: T;
    error?: { status?: string; message?: string; details?: unknown };
  };
  return { status: res.status, ...json };
}

export async function signInWithCustomTokenRaw(customToken: string): Promise<{
  status: number;
  idToken?: string;
  error?: { message?: string };
}> {
  const res = await fetch(
    `http://${AUTH_HOST}/identitytoolkit.googleapis.com/v1/accounts:signInWithCustomToken?key=fake-api-key`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ token: customToken, returnSecureToken: true }),
    }
  );
  const json = (await res.json()) as {
    idToken?: string;
    error?: { message?: string };
  };
  return { status: res.status, ...json };
}

export async function signInWithCustomToken(
  customToken: string
): Promise<string> {
  const res = await signInWithCustomTokenRaw(customToken);
  if (res.status !== 200 || !res.idToken) {
    throw new Error(
      `signInWithCustomToken failed (${res.status}): ${JSON.stringify(res.error)}`
    );
  }
  return res.idToken;
}

export async function freshIdTokenForUid(uid: string): Promise<string> {
  const auth = getAuth();
  const user = await auth.getUser(uid);
  const customToken = await auth.createCustomToken(uid, user.customClaims);
  return signInWithCustomToken(customToken);
}

/** Decodes the payload segment of a JWT (without verifying signature). */
export function decodeJwtPayload(jwt: string): Record<string, unknown> {
  const parts = jwt.split(".");
  if (parts.length < 2 || !parts[1]) {
    throw new Error("Invalid JWT format");
  }
  const normalized = parts[1].replace(/-/g, "+").replace(/_/g, "/");
  const padded = normalized.padEnd(
    normalized.length + ((4 - (normalized.length % 4)) % 4),
    "="
  );
  return JSON.parse(Buffer.from(padded, "base64").toString("utf8")) as Record<
    string,
    unknown
  >;
}
