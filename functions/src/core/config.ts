/**
 * Canonical Firebase region locked in docs/decisions.md (Step 02 / TAS2-75).
 * Matches the Firestore Native database region in both dev and prod projects.
 */
export const REGION = "europe-west1" as const;

/**
 * Global concurrency cap per function to prevent runaway scaling costs.
 */
export const DEFAULT_MAX_INSTANCES = 10 as const;

/**
 * Enforces Firebase App Check on deployed Cloud Functions while allowing the
 * local Firebase Emulator Suite (`FUNCTIONS_EMULATOR=true`) to run hermetic tests
 * without Play Integrity tokens.
 */
export function shouldEnforceAppCheck(
  env: NodeJS.ProcessEnv = process.env
): boolean {
  return env.FUNCTIONS_EMULATOR !== "true";
}
