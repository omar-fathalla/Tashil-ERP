---
name: next-step
description: Pick the next unblocked Tashil ERP roadmap step from docs/plan, plan it, implement it on a branch, verify it and open a PR that references its Linear issue. Use when asked to "continue", "do the next step", or to run a specific step number.
---

# Run the next roadmap step

1. `git checkout main && git pull`. Read `docs/plan/README.md` and
   `docs/plan/STATUS.md`.
2. If any step in STATUS.md is `in-review` (PR open, not merged), stop: say
   which PR waits for Claude's review or the owner's merge. Otherwise choose
   the step the user named, or the first step whose dependencies are all
   `merged` and that is not itself `merged`.
3. Read the step file `docs/plan/steps/<NN>-*.md` completely, then every
   source doc it lists. If the Linear MCP is available, read the issue and
   its sub-issues too; if they disagree with the step file, ask.
4. Produce an **Implementation Plan** artifact: files to add/change, table
   or API shapes, test list, risks. If the step says
   `Checkpoint: plan review`, stop and wait for approval.
5. `git checkout -b step/<NN>-<slug>`. Implement in small commits
   (`type(scope): summary (Refs TAS2-NN)`). Write tests with the code, not after.
6. Run the `verify` skill. Fix until green. Never weaken a test.
7. Complete every box in the step's **Acceptance criteria**. For criteria
   that need the real SUNMI device or the owner, write exact manual test
   steps in the PR body under "Manual checks for the owner".
8. Update `docs/plan/STATUS.md` (state `in-review`, branch, PR link).
9. Push and open a PR: title `<type>: <summary> (TAS2-NN)`, body with
   `Refs TAS2-NN` (never Fixes/Closes), summary, tests run, screenshots,
   follow-ups. Do not merge. Do not touch the Linear ticket.
10. Write a short walkthrough for the owner in Egyptian Arabic: what was
    built, how to try it, what needs their decision, and end with:
    "ابعت لـ Claude: راجع PR #<number>". Then stop (Review gate in AGENTS.md).
