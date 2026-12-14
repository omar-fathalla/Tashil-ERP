import { HttpsError, onCall } from "firebase-functions/v2/https";
import { z } from "zod";
import { REGION, shouldEnforceAppCheck } from "../core/config";

const HealthInputSchema = z
  .object({
    echo: z.string().max(64).optional(),
  })
  .optional();

export interface HealthResponse {
  ok: true;
  region: typeof REGION;
  projectId: string;
  timestampMs: number;
  echo?: string;
}

/**
 * Infrastructure smoke-test callable (Step 02 / TAS2-75).
 * Verifies Functions v2 deployment and local Emulator Suite connectivity.
 */
export const health = onCall(
  {
    region: REGION,
    enforceAppCheck: shouldEnforceAppCheck(),
  },
  (request): HealthResponse => {
  const rawData =
    request.data === null ||
    request.data === undefined ||
    (typeof request.data === "object" &&
      Object.keys(request.data as Record<string, unknown>).length === 0)
      ? undefined
      : request.data;

  const parsed = HealthInputSchema.safeParse(rawData);
  if (!parsed.success) {
    throw new HttpsError(
      "invalid-argument",
      "Invalid health check payload.",
      parsed.error.flatten()
    );
  }

  const projectId =
    process.env.GCLOUD_PROJECT ??
    process.env.FIREBASE_CONFIG_PROJECT_ID ??
    "unknown";

  const response: HealthResponse = {
    ok: true,
    region: REGION,
    projectId,
    timestampMs: Date.now(),
  };

  if (parsed.data?.echo !== undefined) {
    response.echo = parsed.data.echo;
  }

  return response;
});
