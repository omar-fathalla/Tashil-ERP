# Review protocol (Linear handshake)

Antigravity implements. Claude and Grok review (both plans and code). The
owner merges. Everything happens in the **Tashil ERP (TAS2)**
Linear team and on GitHub. Nothing is ever created or changed in another
Linear team.

Claude checks TAS2 every hour (and whenever the owner asks) for tickets labelled `Plan review` or
`Code review`, so the agent never needs the owner to relay a message.
Grok runs as two GitHub Actions: `Grok plan review` (every 20 minutes, posts
on TAS2 tickets labelled `Plan review`) and `Grok review` (on every PR push,
posts on the PR and mirrors the verdict to the ticket). Both sign their
comments.

## The loop for one roadmap step

| # | Who | Action | Linear state | Label |
|---|---|---|---|---|
| 1 | Antigravity | Pick the next unblocked `Roadmap` ticket (see `next-step`). Read it, its sub-issues and the step file. | Todo | — |
| 2 | Antigravity | Post the plan as **one comment** on the ticket (format below). Add label `Plan review`. **Stop.** | Todo | `Plan review` |
| 3 | Grok + Claude | Grok posts `GROK: PLAN APPROVED`/`GROK: PLAN CHANGES`. Claude reads Grok's points too, then comments `PLAN: APPROVED` or `PLAN: CHANGES`. Claude approves only when Grok approved the same version (or Grok's points are answered in Claude's comment). On approval: remove `Plan review`, move ticket to **In Progress**. | In Progress | — |
| 3a | Antigravity | On `PLAN: CHANGES`: post a new plan comment `PLAN v<n+1>` that answers every point, keep `Plan review`. Back to 3. | Todo | `Plan review` |
| 4 | Antigravity | Only after step 3 approval: branch `step/<NN>-<slug>`, implement, run `verify`, open the PR with `Refs TAS2-NN`. Comment the PR link on the ticket. Add label `Code review`. **Stop.** | In Progress / In Review | `Code review` |
| 5 | Grok + Claude | Grok posts `GROK: …` on the PR and the ticket. Claude posts `REVIEW: …` on the PR and the ticket. | In Review | `Code review` |
| 5a | Antigravity | On any `CHANGES REQUESTED`: run `address-review` on the same branch, then comment `READY FOR RE-REVIEW` on the ticket. Keep `Code review`. Back to 5. | In Review | `Code review` |
| 6 | Owner | Merges the PR once both verdicts are `APPROVED`. | In Review | `Code review` |
| 7 | Claude | After the merge: remove `Code review`, move the ticket to **Done** with a comment linking the review and merge commit. | Done | — |

Antigravity may start the next step only after step 7.

## Hard rules for Antigravity
1. **No code before `PLAN: APPROVED`.** No branch, no commit, no PR for a
   ticket until a Claude sign-off comment (format below) with
   `PLAN: APPROVED` exists on that ticket **for the latest plan version**.
   If you edit the plan after approval, the approval is void: post
   `PLAN v<n+1>`, add `Plan review` again and wait.
2. **Never write a comment that starts with `PLAN:`, `REVIEW:`, `GROK:` or
   `SIGNED`.** Those lines belong to the reviewers only. Comments in Linear
   all show the same owner account, so this rule is what keeps sign-offs real.
3. In Linear you may only: read; post plan, reply and status comments; add
   the labels `Plan review` and `Code review`. You never change the state,
   assignee, priority, project or relations, never remove a reviewer's
   label, never delete or edit a reviewer's comment, never touch another team.
4. PRs and commits use **`Refs TAS2-NN`** only. Never `Fixes`, `Closes`,
   `Resolves` (they move tickets).
5. Never merge and never approve your own PR.
6. If a ticket has no reviewer reply 60 minutes after you added a label,
   tell the owner in Egyptian Arabic; do not proceed on your own.

## Plan comment format (Antigravity)
```
PLAN v1 for TAS2-NN — <step name>
Branch: step/<NN>-<slug>

## Scope
- in: …
- out: …
## Files
- add/change: path — why
## Data / API shapes
…
## Tests
- …
## Risks and open questions
- …
```

## Sign-off format (reviewers only)
Every reviewer comment starts with the verdict on its own first line and
ends with the signature block. Anything else is not a sign-off.

Plan review (Claude, on the Linear ticket):
```
PLAN: APPROVED            (or: PLAN: CHANGES)
Ticket: TAS2-NN · Plan: v<n>

<notes, numbered points for CHANGES>

— SIGNED Claude (reviewer) · <YYYY-MM-DD HH:MM UTC>
```

Code review (Claude, on the PR and copied to the ticket):
```
REVIEW: APPROVED          (or: REVIEW: CHANGES REQUESTED)
Ticket: TAS2-NN · PR: #<n> · Commit: <short sha>

<findings>

— SIGNED Claude (reviewer) · <YYYY-MM-DD HH:MM UTC>
```

Grok plan review (on the Linear ticket):
```
GROK: PLAN APPROVED       (or: GROK: PLAN CHANGES)
Ticket: TAS2-NN · Plan: v<n>
…
— SIGNED Grok (second reviewer) · model <id>
```

Grok code review (on the PR, mirrored to the ticket):
```
GROK: APPROVED            (or: GROK: CHANGES REQUESTED)
PR: #<n> · Commit: <short sha>
…
— SIGNED Grok (second reviewer) · model <id>
```

`GROK: ERROR` means the call failed; it never counts as approval. Re-run
the action from the Actions tab.

A verdict covers only the commit it names. A push after approval needs a
new verdict.

## Guarding the Grok actions
`Grok review` uses `pull_request_target` and checks out the base commit,
so a PR cannot change the code that holds the secrets; a PR that touches
`.github/workflows/grok-*` or `.github/scripts/` gets
`GROK: CHANGES REQUESTED` without calling the model. Antigravity must never
edit these files, and Claude rejects any PR that touches them unless the
owner asked for it.

Each push gets a new Grok comment on the PR and the ticket on purpose: a
verdict covers only the commit it names.

## Done rule
A ticket moves to Done only when the PR has `REVIEW: APPROVED` from Claude
**and** `GROK: APPROVED` from Grok for the head commit, and the owner has
merged it. Plans likewise need `GROK: PLAN APPROVED` for the same version
before Claude approves (or Claude answers Grok's points explicitly).

`GROK: ERROR` is **never** a sign-off: it means the call failed. The plan
action retries it on its next run; for a PR, re-run the `Grok review`
action. Only when the Grok secrets are not set at all (no Grok comment of
any kind appears) does Claude's verdict stand alone, and Claude says so in
its comment.
