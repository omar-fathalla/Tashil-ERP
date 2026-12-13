---
name: address-review
description: Apply Claude's review on a Tashil ERP pull request ("REVIEW: CHANGES REQUESTED"): fix every point on the same branch, reply under each comment, and ask for a re-review. Use when the owner says the review is in or pastes review comments.
---

# Address a review

1. Find the PR for the current step (`docs/plan/STATUS.md`) and read every
   review comment and inline comment since the last push
   (`gh api repos/omar-fathalla/tashil-erp/pulls/<n>/comments` and `/reviews`,
   `/issues/<n>/comments`).
2. Make a checklist of every point. Ask the owner only if a point conflicts
   with `docs/decisions.md` or `core-schema.md`.
3. Fix each point on the **same branch** with small commits
   (`fix(scope): … (Refs TAS2-NN)`). Add a test for every bug the review found.
4. Run the `verify` skill until green.
5. Push. Reply under each review comment with what changed (commit hash) or
   why not. Do not resolve threads yourself and do not dismiss the review.
6. Tell the owner in Egyptian Arabic: "خلصت التعديلات، ابعت لـ Claude: راجع PR #<n> تاني".
   Do not touch Linear, do not merge, do not start the next step.
