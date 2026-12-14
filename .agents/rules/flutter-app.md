---
trigger: glob
globs: lib/**/*.dart, test/**/*.dart, pubspec.yaml
description: Conventions for the Flutter device app (structure, Riverpod, Drift, tests).
---

# Flutter app rules

- Structure: `lib/core/*` shared, `lib/features/<feature>/{data,domain,presentation}`.
  Features never import each other's `data/`; share through `core/` or a domain interface.
- State: Riverpod 3 (`flutter_riverpod`). Providers live next to the feature
  (`presentation/providers.dart`) or in `lib/core/providers.dart` for app-wide ones.
  No global singletons, no `setState` for business state.
- Database: Drift only through DAOs/repositories in `data/`. Widgets never touch `AppDatabase`.
- Any write that creates a document = one `db.transaction(...)` containing:
  the document rows, `local_stock_movements` (if stock), and exactly one
  `sync_outbox` row built by `OutboxWriter` (canonical JSON + SHA-256 + prev hash).
- Ids from `UlidFactory` (`lib/core/ids/`), never `uuid` v4 for new code.
- Money/quantities via `lib/core/money/` helpers (`roundDiv`, `Money.format`).
  No `double` arithmetic on money; parse user input to int piastres immediately.
- Time via an injectable `Clock` (`lib/core/time/clock.dart`) so tests are deterministic.
- After changing tables: run `dart run build_runner build --delete-conflicting-outputs`,
  bump `schemaVersion`, add a migration step and a `SchemaVerifier` test
  (`drift_dev schema dump` into `drift_schemas/`).
- Tests: every service/repository gets unit tests on an in-memory Drift DB
  (`NativeDatabase.memory()`); every screen gets at least one widget test
  (renders RTL, main action works). Test names describe behaviour.
- Hardware (printer, scanner) is behind an interface in `lib/core/` with a fake
  for tests and a SUNMI implementation; never call plugins from widgets.
- Lints: `flutter_lints` + `analysis_options.yaml`. `flutter analyze` must be clean.
