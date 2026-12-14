import * as crypto from "node:crypto";
import { canonicalJson, HASH_VERSION } from "./canonicalJson";

export { HASH_VERSION };

export function sha256Hex(text: string): string {
  return crypto.createHash("sha256").update(text, "utf8").digest("hex");
}

export function computePayloadHash(payload: unknown): string {
  return sha256Hex(canonicalJson(payload));
}
