---
name: address-review
description: Apply a Grok Bot review verdict (REVIEW: CHANGES) on a Tashil ERP pull request: fix every point on the same branch, reply under each comment, and send the ticket back to review. Use when a ticket moved to In Progress with a REVIEW: CHANGES comment.
---

# Address a review

1. Read the newest `REVIEW: CHANGES` comment on the Linear ticket (and any
   PR review comments since the last push; `gh api
   repos/omar-fathalla/tashil-erp/pulls/<n>/comments`, `/reviews`,
   `/issues/<n>/comments`). Find the PR in `docs/plan/STATUS.md` or the
   ticket.
2. Make a checklist of every numbered point. Ask the owner only if a point
   conflicts with `docs/decisions.md` or `core-schema.md`.
3. Fix each point on the **same branch** with small commits
   (`fix(scope): … (Refs TAS2-NN)`). Add a test for every bug the review
   found.
4. Run the `verify` skill on the Mac until green.
5. Push. Reply under each review comment with what changed (commit hash) or
   why not. Do not resolve threads yourself and do not dismiss the review.
6. Comment `READY FOR REVIEW` on the Linear ticket with the new head SHA, and
   move the ticket back to **Needs Review**. Tell the owner in Egyptian
   Arabic that the fixes are pushed. Never write `REVIEW:` lines yourself,
   never move the ticket to Reviewed, do not merge, do not start the next
   ticket until this one is Reviewed and merged.
