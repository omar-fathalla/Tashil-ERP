/**
 * Error classification for the Firestore document projector (`sync-strategy §12.3`,
 * `§12.4`, `TAS2-109`).
 *
 * - **Permanent errors** (invalid schema, non-integer money/quantity, missing
 *   required device metadata) are written immediately to `projectionFailures`
 *   and return success so Cloud Functions `retry: true` does not spin for 24h.
 * - **Transient errors** (Firestore contention `ABORTED`, `UNAVAILABLE`,
 *   `DEADLINE_EXCEEDED`, network faults) are rethrown up to `maxRetries` times
 *   (or until `maxEventAgeMs`), then recorded in `projectionFailures` for the
 *   scheduled sweeper so no sale is ever silently dropped.
 */

/** Default max transient retry attempts before moving to `projectionFailures`. */
export const DEFAULT_MAX_PROJECTION_RETRIES = 5 as const;

/** Default max event age (10 minutes) before handing off to the sweeper. */
export const DEFAULT_MAX_EVENT_AGE_MS = 10 * 60 * 1000;

/**
 * Thrown by projector validation/mapping when a document cannot be projected
 * cleanly even on retry (bad field types, non-integer money/qty, invalid ULID).
 */
export class PermanentProjectionError extends Error {
  readonly code: string;

  constructor(message: string, code = "permanent_projection_error") {
    super(message);
    this.name = "PermanentProjectionError";
    this.code = code;
  }
}

const PERMANENT_GRPC_CODES = new Set<number>([
  3, // INVALID_ARGUMENT
  5, // NOT_FOUND
  7, // PERMISSION_DENIED
  9, // FAILED_PRECONDITION
  11, // OUT_OF_RANGE
  12, // UNIMPLEMENTED
]);

const PERMANENT_STRING_CODES = new Set<string>([
  "invalid-argument",
  "permission-denied",
  "failed-precondition",
  "out-of-range",
  "unimplemented",
]);

/**
 * Returns `true` when [err] is permanent and should be written straight to
 * `projectionFailures` instead of triggering platform retries.
 */
export function isPermanentProjectionError(err: unknown): boolean {
  if (err instanceof PermanentProjectionError) {
    return true;
  }
  if (
    err instanceof TypeError ||
    err instanceof RangeError ||
    err instanceof SyntaxError
  ) {
    return true;
  }
  if (typeof err === "object" && err !== null && "code" in err) {
    const code = (err as { code?: unknown }).code;
    if (typeof code === "number" && PERMANENT_GRPC_CODES.has(code)) {
      return true;
    }
    if (typeof code === "string") {
      const normalized = code.toLowerCase().replace(/^functions\//, "");
      if (PERMANENT_STRING_CODES.has(normalized)) {
        return true;
      }
    }
  }
  return false;
}

/**
 * Extracts a bounded, log-safe message from an unknown error.
 */
export function formatProjectionError(err: unknown): string {
  if (err instanceof Error) {
    return err.message.slice(0, 500);
  }
  return String(err).slice(0, 500);
}
