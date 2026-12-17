# Docs index — where to read design and logic

Start here if you are an agent (Antigravity) or a new contributor.
`AGENTS.md` at the repo root has the binding rules; this page is the map.

## 1. Rules and plan (binding)
| What | Where |
|---|---|
| Agent rules, review gate, checks | `AGENTS.md`, `.agents/rules/*.md`, `.agents/skills/*/SKILL.md` |
| Roadmap and step files | `docs/plan/README.md`, `docs/plan/STATUS.md`, `docs/plan/steps/*.md` |
| Plan/code review handshake (Linear) | `docs/plan/review-protocol.md` |

## 2. Logic: data, sync, tenancy
All canonical logic docs are on `main`:
| What | Where |
|---|---|
| Locked decisions | `docs/decisions.md` |
| Core shared schema (wins for shared tables) | `docs/database/core-schema.md` |
| Core schema, printable | `docs/reference/Tashil-Core-Schema.pdf` (snapshot of 2026-11-29) |
| Sync protocol | `docs/database/sync-strategy.md` |
| Firestore multi-tenant layout, claims, rules | `docs/database/multi-tenant-plan.md`, `docs/database/tashil-erp.dbml` |
| Firebase environments, flavors, and local Emulator Suite runbook | `docs/setup/firebase.md` |
| ETA e-Receipt requirements, v1.2 spec, and architecture | `docs/eta.md` |

## 3. Design: Material Design 3
All design docs, tokens, widgets, playground, and tests are live on `main`:
| What | Where |
|---|---|
| Design rules (tokens, RTL, digits, money, components) | `docs/design-system.md` |
| Component catalog with fixed IDs (F/C/P) and review steps | `docs/m3-catalog.md` |
| Long-form guide (Arabic) | `docs/tashil-design-system-guide.md` |
| Visual catalog (open in a browser) | `docs/catalog/tashil-m3-catalog.html` |
| Flutter code: tokens, theme, widgets | `lib/core/design/` |
| Playground app | `lib/features/playground/`, `lib/main_playground.dart` |
| Design tests | `test/design/` |
| Font (Cairo, OFL) | `assets/fonts/cairo/` |
| Playground screenshots | `docs/design/playground-preview.jpg`, `docs/reference/playground-preview.jpg` |

## 4. Background (historical, not binding)
Exported from the owner's Google Drive folder "Tashil ERP". Older than the
core schema; read for intent only.
| What | Where |
|---|---|
| Original project plan and architecture (Arabic) | `docs/reference/drive/project-plan-ar.md` |
| First Drift schema draft (superseded by core-schema.md) | `docs/reference/drive/database-schema-v0.md` |
| MC-POS market comparison (Arabic) | `docs/reference/drive/mc-pos-comparison-ar.md` |

## If sources disagree
Order of precedence: `docs/decisions.md` → `docs/database/core-schema.md` →
other `docs/database/*` → design-system docs → step files → anything in
`docs/reference/`. If two binding sources disagree, stop and ask the owner.
