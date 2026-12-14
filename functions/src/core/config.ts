/**
 * Canonical Firebase region locked in docs/decisions.md (Step 02 / TAS2-75).
 * Matches the Firestore Native database region in both dev and prod projects.
 */
export const REGION = "europe-west1" as const;
