---
trigger: glob
globs: functions/**, firestore.rules, firestore.indexes.json, firebase.json
description: Conventions for Cloud Functions, Security Rules and emulator tests.
---

# Firebase rules

- Cloud Functions v2, TypeScript strict, Node 22. Region = the one recorded in
  `docs/decisions.md` (chosen in step 02); same region as the Firestore database.
- Layout: `functions/src/core/` (money, canonical JSON, hash, ulid, claims,
  permissions), `functions/src/callables/`, `functions/src/triggers/`,
  `functions/src/projector/`. One exported function per file.
- Every callable: validate input with `zod`; check auth claims (`cid`, `role`,
  `mods`), `companies/{cid}.status == active`, module enabled, permission,
  plan limits. Throw `HttpsError` with stable codes.
- Use Admin SDK transactions; keep each transaction to the documents it must
  touch. Triggers must be idempotent (retries happen).
- All paths under `companies/{cid}/...`. No collection outside it except
  `/platform`, `/platformAdmins`, `/users`.
- Security Rules: clients read-only, scoped by `cid`, modules and branches.
  Every rule change has tests in `functions/test/rules/` using
  `@firebase/rules-unit-testing` against the emulator, covering allow AND deny.
- Tests run only against the Emulator Suite (`firebase emulators:exec`).
  Never point tests or scripts at a real project.
- Secrets: `defineSecret` / Secret Manager. Never in code or `.env` committed.
- Deploys are done by the owner or by CI after approval, never by the agent.
