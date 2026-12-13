---
name: next-step
description: Pick the next unblocked Tashil ERP roadmap step from docs/plan, plan it, implement it on a branch, verify it and open a PR that references its Linear issue. Use when asked to "continue", "do the next step", or to run a specific step number.
---

# Run the next roadmap step

Protocol: `docs/plan/review-protocol.md`. Use the Linear MCP server, team
**Tashil ERP (TAS2)** only.

1. `git checkout main && git pull`. Read `docs/plan/README.md` and
   `docs/plan/STATUS.md`.
2. In Linear, list TAS2 tickets with label `Plan review` or `Code review`.
   If any exists, do not start new work: continue that ticket (wait for its
   reviewer, or address `PLAN: CHANGES` / `CHANGES REQUESTED`). Otherwise
   choose the step the user named, or the first `Roadmap` ticket whose
   blockers are all Done and that is not Done itself.
3. Read the step file `docs/plan/steps/<NN>-*.md` completely, every source
   doc it lists, and the Linear ticket with its sub-issues and comments. If
   they disagree, ask the owner.
4. Write the plan and post it as **one Linear comment** on the ticket,
   starting `PLAN v1 for TAS2-NN — <step>` (format in the protocol). Add the
   label `Plan review`. Tell the owner in Egyptian Arabic that the plan is
   waiting for Claude. **Stop.**
5. When resumed, read the ticket comments. Continue only if the newest
   reviewer comment is `PLAN: APPROVED` for your latest plan version and is
   signed `— SIGNED Claude (reviewer)`. On `PLAN: CHANGES`: post
   `PLAN v<n+1>`, keep the label, stop again.
6. `git checkout -b step/<NN>-<slug>`. Implement in small commits
   (`type(scope): summary (Refs TAS2-NN)`). Write tests with the code.
7. Run the `verify` skill. Fix until green. Never weaken a test.
8. Complete every box in the step's **Acceptance criteria**. For criteria
   that need the real SUNMI device or the owner, write exact manual test
   steps in the PR body under "Manual checks for the owner".
9. Update `docs/plan/STATUS.md` (state `in-review`, branch, PR link).
10. Push and open a PR: title `<type>: <summary> (TAS2-NN)`, body with
    `Refs TAS2-NN` (never Fixes/Closes). Do not merge.
11. Comment `PR: <url>` on the ticket and add the label `Code review`.
    Write a short walkthrough for the owner in Egyptian Arabic (what was
    built, how to try it, what needs their decision). **Stop** — Claude and
    Grok review it (Review gate in AGENTS.md).
