# Step 03 · Core: company, roles, claims, Security Rules, device activation

- **Linear:** TAS2-57 (step), TAS2-77 (createCompany function + claims).
- **Depends on:** 02.
- **Sources:** core-schema §1.1, §1.8, §2 (all); multi-tenant-plan §3, §4, §6; sync-strategy §6.
- **Checkpoint: plan review** (claims shape and Rules are security-critical).

## Goal
A company can be created, members invited with roles, a SUNMI device activated
on a branch, and every client is limited by claims + read-only Rules.

## Shared code (both languages, one source of truth each)
- `functions/src/core/`: `ulid.ts`, `money.ts` (roundDiv etc.),
  `canonicalJson.ts`, `hash.ts`, `permissions.ts`, `modules.ts` (deps graph §2.1), `claims.ts`.
- `lib/core/`: `ids/ulid_factory.dart` (monotonic, persisted last ms),
  `money/` (roundDiv, line math §1.4, Money.format), `auth/permissions.dart`.
- `shared/test-vectors/money.json`, `canonical-json.json`, `ulid.json` used by
  both Dart and TS tests.

## Callables (functions/src/callables/)
| Name | Who | Does |
|---|---|---|
| `createCompany` | signed-in user / super admin | creates `companies/{cid}` (ULID, `code`), default roles (owner, manager, cashier, storekeeper, accountant), first `branches` doc, owner `members/{mid}`, `/users/{uid}/companies/{cid}`, sets claims |
| `inviteMember` / `upsertMember` | `admin.members` | creates/updates member, optional `uid`, PIN hashed server-side (pbkdf2 format in §2.5) |
| `setCompanyModules` | super admin | validates module deps, updates `modules`, refreshes claims (`pv` bump) |
| `activateDevice` | owner/manager | creates `devices/{did}`, reserves `invoicePrefix` from `counters`, creates device auth user `device_<did>`, returns custom token |
| `revokeDevice` | owner/manager | sets `revokedAt` per sync-strategy §3.2 |
| `refreshClaims` | self | recomputes claims when `pv` changed |

## Security Rules
Implement multi-tenant-plan §4.4: everything under `companies/{cid}` readable
only if `request.auth.token.cid == cid`, module in `mods`, branch in `bids`
(or member doc fallback), and **no client writes anywhere**.

## Device app
- Activation screen (scan QR / enter code from the manager) → stores device
  id, branch, prefix in secure storage + `sync_state` (table arrives in 04;
  until then keep in secure storage behind an interface).
- PIN login screen (choose member + PIN, offline, lockout 5 tries / 5 min) —
  persists local members and per-member lockout counters in Drift (`local_members`,
  `pin_lockouts`). First-run local manager creation is a temporary offline-only
  bootstrap shown **only** on unactivated devices with zero local members and is
  hidden once the device is activated (`deviceActivationProvider.identity != null`),
  until Step 05 pull syncs `companies/{cid}/members` from Firestore.

## Acceptance criteria
- [ ] Emulator test: create company → owner claims contain `cid, mid, role=owner, mods, pv`.
- [ ] Rules tests: user of company A cannot read company B; cashier cannot read a disabled module; any client write is denied; device reads only its branch data.
- [ ] Module dependency validation rejects `pos` without `products, inventory, cash_shifts`.
- [ ] Device activation returns a token; device claims `role=device, did, bid`.
- [ ] Money and canonical JSON vectors pass in Dart and TS.
- [ ] PIN login works offline with lockout (widget test).

## Tests
`functions/test/callables/*.test.ts`, `functions/test/rules/*.test.ts`,
`test/core/money_test.dart`, `test/core/ulid_test.dart`, `test/core/canonical_json_test.dart`,
`test/features/auth/pin_login_test.dart`.
