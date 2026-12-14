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
These land on `main` in step 00. Until then read them on their branches.
| What | Where now | Branch / PR |
|---|---|---|
| Locked decisions | `docs/decisions.md` | PR #7 (TAS2-74); older copy on `claude/project-thread-z3n1xb` |
| Core shared schema (wins for shared tables) | `docs/database/core-schema.md` | same as above |
| Core schema, printable | `docs/reference/Tashil-Core-Schema.pdf` | this folder (snapshot of 2026-11-29) |
| Sync protocol | `docs/database/sync-strategy.md` | PR #3 (`claude/project-thread-jps6ax`) |
| Firestore multi-tenant layout, claims, rules | `docs/database/multi-tenant-plan.md`, `docs/database/tashil-erp.dbml` | PR #3 |

Read a file on a branch without switching: `git fetch origin && git show origin/<branch>:<path>`.

## 3. Design: Material Design 3
| What | Where |
|---|---|
| Design rules (tokens, RTL, digits, money, components) | `reference/m3-kit/docs/design-system.md` |
| Component catalog with fixed IDs (F/C/P) and review steps | `reference/m3-kit/docs/m3-catalog.md` |
| Long-form guide (Arabic) | `reference/m3-kit/docs/tashil-design-system-guide.md` |
| Visual catalog (open in a browser) | `reference/m3-kit/docs/catalog/tashil-m3-catalog.html` |
| Flutter code: tokens, theme, widgets | `reference/m3-kit/lib/core/design/` |
| Playground app (8 tabs) | `reference/m3-kit/lib/features/playground/`, `reference/m3-kit/lib/main_playground.dart` |
| 150 design tests | `reference/m3-kit/test/design/` |
| M3 review procedure | `reference/m3-kit/skills/m3-review.md` |
| Font (Cairo, OFL) | `reference/m3-kit/assets/fonts/cairo/` |
| Playground screenshot (2026-11-25) | `docs/reference/playground-preview.jpg` |

`reference/m3-kit/` is a **read-only snapshot** (newest copy, 2026-11-26). It is
not built or analyzed. In step 00 the design system is copied from it into
`lib/core/design/`, `lib/features/playground/`, `test/design/`, `assets/fonts/`
and `docs/`, and then `reference/m3-kit/` is deleted in the same PR. After
that, the files under `lib/` and `docs/` are the source of truth.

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
