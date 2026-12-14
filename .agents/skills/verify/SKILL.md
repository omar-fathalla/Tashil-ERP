---
name: verify
description: Run every check CI runs for the parts of the Tashil ERP repo that changed (Flutter, Cloud Functions + rules on the emulator, Angular admin) and report failures. Use before every push.
---

# Verify

Run only the sections whose folders changed (`git diff --name-only main...`),
plus Flutter always if `lib/`, `test/`, `pubspec.*` or `shared/` changed.

## Flutter (repo root)
```
flutter pub get
dart run build_runner build --delete-conflicting-outputs
git diff --exit-code -- '*.g.dart'   # generated code committed and current
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
```

## Functions and Security Rules (`functions/`)
```
npm ci
npm run lint
npm run build
firebase emulators:exec --only auth,firestore,functions "npm test"
```

## Admin (`admin/`)
```
npm ci
npm run lint
npm test -- --watch=false --browsers=ChromeHeadless
npm run build
```

## Secrets check
`git status --porcelain` and `git diff --cached --name-only` must not list
`google-services.json`, `GoogleService-Info.plist`, `*.jks`, `*.keystore`,
`key.properties`, `.env*`, `*serviceAccount*.json`. If any appears, unstage it
and add it to `.gitignore`.

Report: each command, pass/fail, and the first error of each failure.
After a failure, re-run only the failing command/test file while fixing.
