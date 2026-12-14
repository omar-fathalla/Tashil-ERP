# Review protocol (Linear handshake)

**Antigravity** builds and merges. **Grok Bot** reviews. The owner (Mohamed)
only decides. Everything happens on the **Tashil ERP (TAS2)** Linear ticket
and the GitHub PR. Nothing is ever created or changed in another Linear
team.

Nobody polls. Linear events reach the right agent by push:

```
Antigravity: PR + "READY FOR REVIEW" + ticket -> Needs Review
        |  Linear webhook
        v
Cloudflare relay Worker (HMAC check, team TAS2 only)
        |  signed webhook
        v
Grok Bot review routine -> reads the PR -> comments REVIEW: APPROVED / CHANGES
        |  ticket -> Reviewed (approved) or In Progress (changes)
        v
Cloudflare relay (Durable Object queue) -> Mac script -> wakes Antigravity
        |
        v
Antigravity: fixes (CHANGES) or merges when CI is green (APPROVED)
```

## The loop for one ticket

| # | Who | Action | Linear state |
|---|---|---|---|
| 1 | Antigravity | Takes the next unblocked ticket, or a `TASK FOR ANTIGRAVITY:` comment (below). Reads the ticket, sub-issues, comments, step file and source docs. | Todo -> **In Progress** |
| 2 | Antigravity | Branch from latest `main`, implement with tests, run the checks in `AGENTS.md` on the Mac, open the PR (`Refs TAS2-NN`). | In Progress |
| 3 | Antigravity | Comments `READY FOR REVIEW` (PR link, head SHA, what was run) and moves the ticket. **Stops.** | **Needs Review** |
| 4 | Grok Bot | Triggered by the relay. Reviews the head commit and comments `REVIEW: APPROVED` or `REVIEW: CHANGES` (format below). | Needs Review |
| 4a | Grok Bot | On `REVIEW: CHANGES`: moves the ticket to **In Progress**. The relay wakes Antigravity with the findings. | **In Progress** |
| 4b | Antigravity | Fixes every point on the same branch, pushes, comments `READY FOR REVIEW` with the new head SHA, moves the ticket to **Needs Review**. Back to 4. | Needs Review |
| 5 | Grok Bot | On `REVIEW: APPROVED`: moves the ticket to **Reviewed**. The relay wakes Antigravity. | **Reviewed** |
| 6 | Antigravity | Checks that the approved SHA is still the PR head and CI is green (`ci-ok` once it exists; until then every check), then merges its own PR. | Reviewed |
| 7 | Antigravity | Moves the ticket to **Done** with a comment linking the merge commit. May then start the next ticket. | **Done** |

GitHub's Linear integration may also set **In Review** when a PR opens; that
is harmless.

## Hard rules for Antigravity
1. **Never write a comment that starts with `REVIEW:`** (or the retired
   `PLAN:` / `GROK:` prefixes), in Linear or on GitHub. All comments in
   Linear show the same owner account, so the prefix is what keeps verdicts
   real. Never edit or delete a reviewer comment.
2. **Never merge before the ticket is Reviewed** with a `REVIEW: APPROVED`
   that names the current head SHA, and CI is green. A push after approval
   voids it: comment `READY FOR REVIEW` again and wait.
3. In Linear you may only: read, comment, and move a ticket to **In
   Progress**, **Needs Review** and **Done** as in the table. Never move it to
   Reviewed or Canceled, never change assignee, priority, project or
   relations, never touch another team.
4. PRs and commits use **`Refs TAS2-NN`** only. Never `Fixes`, `Closes`,
   `Resolves` (they move tickets on their own).
5. Never approve your own PR. Never delete, skip or weaken a test to go
   green.
6. Do not poll Linear, GitHub or any inbox file for work or verdicts; you are
   woken by push. If a ticket sits in **Needs Review** for more than 60
   minutes with no `REVIEW:` comment, tell the owner in Egyptian Arabic.
7. Run every test on the owner's **Mac** (Android emulator and Mac tools),
   not on the Zeiad Windows laptop. No Firebase Test Lab. GitHub Actions is
   the PR gate and runs the same commands on Linux.

## `TASK FOR ANTIGRAVITY:` comments
A Linear comment on a TAS2 ticket whose text **starts with the exact prefix**
`TASK FOR ANTIGRAVITY:` is relayed to Antigravity as a task (the text after
the prefix, up to 4000 characters). Use it to assign work that is not simply
"the next roadmap ticket", for example a batch of tickets in a given order.

- Only the owner and Grok Bot write these comments; Antigravity does not.
- The prefix must be the first characters of the comment. A comment that
  only mentions the prefix does nothing.
- When a task lists several tickets, do them in the listed order, following
  the normal loop for each ticket. You do not need to wait for the review
  result of one ticket before starting the next (note in the PR when a PR
  builds on an unmerged one), but fix any `REVIEW: CHANGES` before starting
  new work.
- A duplicate delivery is ignored by the relay, so one comment wakes
  Antigravity once.

## Format: `READY FOR REVIEW` (Antigravity)
```
READY FOR REVIEW
PR: <url> · Head: <short sha>

- What changed (1-3 lines)
- Checks run on the Mac: <commands, emulator/device used>
- Left for later / risks: …
```

## Format: review (Grok Bot, on the Linear ticket)
The first line is the verdict and nothing else. The comment names the head SHA,
is in English, and ends with the signature.
```
REVIEW: APPROVED            (or: REVIEW: CHANGES)
Ticket: TAS2-NN · PR: #<n> · Head: <short sha>

<findings; numbered, with file paths, for CHANGES>
<optional "Minor notes" that do not block approval>

— Grok Bot (Tashil ERP Review)
```
A verdict covers only the commit it names. If the same findings arrive twice
(for example a duplicate trigger), the review is relayed only once.

## What the reviewer checks
- The PR does what the ticket's acceptance criteria and step file say; each
  criterion is covered one by one in the review comment.
- Every changed file in `lib/` has a changed or added test in the matching
  path under `test/`. No test was deleted, skipped or weakened without a
  written reason in the PR.
- A golden updated with `--update-goldens` has before/after images in the PR.
- Changes to money, sync or Security Rules add a vector or a matrix case, not
  only code.
- `CI` is green on the head commit and coverage did not drop by more than
  0.5%.
- `very_good_analysis` is clean on the whole project, once TAS2-90 is merged.
- No secrets, `google-services.json` or keystores in the diff (the repo is
  public).
- The hard rules in `AGENTS.md` (integer money, ULIDs, documents immutable,
  clients never write Firestore, M3 and RTL) hold.

## Legacy automation
The GitHub Actions `Grok plan review` and `Grok review`
(`.github/workflows/grok-*.yml`, `.github/scripts/`), the `Plan review` and
`Code review` labels, the `PLAN:` / `GROK:` comments and the plan-approval
gate of the old protocol are retired. They are not part of the loop and
their output is never a verdict. Do not edit those files unless a ticket
explicitly asks; removing them is a separate decision for the owner.

## Done rule
A ticket is Done only when its PR is merged by Antigravity after
`REVIEW: APPROVED` for the head commit, the ticket was **Reviewed**, and CI
was green.
