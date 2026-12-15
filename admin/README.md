# Tashil ERP Mini Admin (`admin/`)

Angular standalone Material 3 RTL Arabic admin portal for **Tashil ERP** (`TAS2-50` shell + login, with CRUD screens arriving in `TAS2-79`).

## Architecture & Key Decisions

- **Framework & Styling:** Angular standalone components + signals (`ChangeDetectionStrategy.OnPush`), Angular Material 3 palette derived from `lib/core/design/tokens.dart` seed `#0B6E4F`, RTL Arabic (`dir="rtl"`, `ar-EG`), offline bundled `Cairo-Variable.ttf`.
- **Firebase Integration:** `@angular/fire` (`Auth`, `Firestore`, `Functions` in `europe-west1`).
  - `development` configuration replaces `environment.ts` with `environment.development.ts` and connects automatically to the local Firebase Emulator Suite (`firebase.json`: Auth `9099`, Firestore `8080`, Functions `5001`).
  - `production` targets `tashil-erp-prod` and Firebase Hosting (`firebase.json` -> `admin/dist/admin/browser`).
- **Scope (`TAS2-50`):** Email/password staff login, POS device-token rejection, multi-company switcher (`/users/{uid}/companies` + `refreshClaims` callable + forced token refresh), branch selector, and read-only company overview.

## Local Development

```bash
# Terminal 1 (from repo root): start Firebase Emulators
cd functions && npm ci && npm run build && cd ..
firebase emulators:start --project tashil-erp-dev

# Terminal 2: start Admin dev server (connected to emulators)
cd admin
npm install
npm start
```

Open `http://127.0.0.1:4200`.

## Checks (`lint`, `test`, `build`)

```bash
cd admin
npm run lint
npm test -- --watch=false
npm run build
```

## Playwright E2E Smoke (against Firebase Emulators)

```bash
cd functions && npm ci && npm run build && cd ..
firebase emulators:exec --project tashil-erp-dev --only auth,firestore,functions "npm --prefix admin run e2e"
```

## Manual Firebase Hosting Deploy (Owner Only)

1. In Firebase Console (`tashil-erp-prod` / `tashil-erp-dev`), register a **Web App** for the Admin portal and paste the public `apiKey` and `appId` into `admin/src/environments/environment.ts` (if deploying prod).
2. Authenticate locally and build + deploy Hosting only:

```bash
cd admin && npm ci && npm run build && cd ..
firebase deploy --only hosting --project tashil-erp-prod
```
