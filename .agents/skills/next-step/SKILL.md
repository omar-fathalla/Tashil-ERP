---
name: next-step
description: Pick the next unblocked Tashil ERP roadmap step from docs/plan (or a TASK FOR ANTIGRAVITY: comment), implement it on a branch, verify it and open a PR that references its Linear issue. Use when asked to "continue", "do the next step", or to run a specific step number.
---

# Run the next roadmap step

Protocol: `docs/plan/review-protocol.md`. Use the Linear MCP server, team
**Tashil ERP (TAS2)** only.

1. `git checkout main && git pull`. Read `docs/plan/README.md` and
   `docs/plan/STATUS.md`.
2. In Linear, find the work: a `TASK FOR ANTIGRAVITY:` comment that woke you
   (do what it says, in the order it lists), otherwise the step the user
   named, otherwise the first `Roadmap` ticket whose blockers are all Done
   and that is not Done itself. If a ticket of yours is still in
   **Needs Review**, do not start new work on it; if it is **In Progress**
   after `REVIEW: CHANGES`, use the `address-review` skill first.
3. Read the step file `docs/plan/steps/<NN>-*.md` completely, every source
   doc it lists, and the Linear ticket with its sub-issues and comments. If
   they disagree, ask the owner.
4. Move the ticket to **In Progress**. There is no plan-approval gate: build
   directly. Ask the owner (Egyptian Arabic) only when a needed decision is
   not written anywhere.
5. `git checkout -b step/<NN>-<slug>`. Implement in small commits
   (`type(scope): summary (Refs TAS2-NN)`). Write tests with the code.
6. Run the `verify` skill on the Mac (emulator and tools there, not on the
   Zeiad laptop). Fix until green. Never weaken a test.
7. Complete every box in the step's **Acceptance criteria**. For criteria
   that need the real SUNMI device or the owner, write exact manual test
   steps in the PR body under "Manual checks for the owner".
8. Update `docs/plan/STATUS.md` (state `in-review`, branch, PR link).
9. Push and open a PR: title `<type>: <summary> (TAS2-NN)`, body with
    `Refs TAS2-NN` (never Fixes/Closes). Do not merge yet.
10. Comment `READY FOR REVIEW` on the ticket (PR link, head SHA, checks run on
    the Mac) and move the ticket to **Needs Review**. Write a short
    walkthrough for the owner in Egyptian Arabic (what was built, how to try
    it, what needs their decision). **Stop** and wait to be woken: Grok Bot
    reviews (Review gate in AGENTS.md).
11. On `REVIEW: APPROVED` (ticket **Reviewed**, approved SHA is still the PR
    head, CI green): merge your PR, then move the ticket to **Done** with a
    comment linking the merge commit.
