---
trigger: glob
globs: admin/**
description: Conventions for the Angular admin panel (Angular Material M3, Firebase).
---

# Admin panel rules

- Latest stable Angular, standalone components, signals, strict TypeScript.
- UI: Angular Material with an M3 theme generated from the same seed color as
  the Flutter app (`docs/design-system.md`). RTL (`dir="rtl"`) and Arabic first,
  Cairo font, Western digits.
- Firebase via `@angular/fire`: Auth for login; Firestore **reads only**; every
  write calls a callable (`upsertMaster`, `createCompany`, `inviteMember`, …).
- Money shown by dividing piastres by 100 at render time only; forms convert
  to int piastres before calling functions.
- Feature folders under `admin/src/app/features/<name>/`. Shared UI in
  `admin/src/app/shared/`.
- Tests: component tests for each screen; services tested with the emulator
  or mocks. `npm run lint`, `npm test`, `npm run build` must pass.
- Environment config (`environment.ts`) holds only public Firebase web config;
  emulator by default in development.
