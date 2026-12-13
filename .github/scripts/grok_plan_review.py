"""Grok reviews implementation plans posted on TAS2 Linear tickets.

Finds open TAS2 tickets labelled `Plan review`, takes the newest comment that
starts with `PLAN v<n> for TAS2-NN`, and if Grok has not yet given a plan
verdict for that version, asks Grok and posts a signed comment whose first
line is `GROK: PLAN APPROVED`, `GROK: PLAN CHANGES` or `GROK: ERROR`
(errors are retried on the next run).
Env: XAI_API_KEY, LINEAR_API_KEY, GROK_MODEL.
"""
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import grok_common  # noqa: E402
import linear_api  # noqa: E402

PLAN_RE = re.compile(r"^[\s#*>_]*PLAN v(\d+) for (TAS2-\d+)", re.I)
VERDICT_RE = re.compile(r"^[\s#*>_]*GROK: PLAN (APPROVED|CHANGES)\b")
VERDICTS = ("GROK: PLAN APPROVED", "GROK: PLAN CHANGES")
SYSTEM = (
    "You are Grok, second reviewer of implementation plans for Tashil ERP "
    "(offline-first Flutter + Drift + Firebase POS). Check the plan against the "
    "project rules and the step file: scope matches the step and its acceptance "
    "criteria, data kinds and money/quantity rules, sync and Security Rules safety, "
    "tests listed, risks named. Reply in English Markdown. The FIRST line must be "
    "exactly 'GROK: PLAN APPROVED' or 'GROK: PLAN CHANGES', then numbered points."
)


def read(path: str) -> str:
    try:
        return open(path, encoding="utf-8").read()
    except OSError:
        return ""


def step_file(identifier: str) -> str:
    out = subprocess.run(
        ["grep", "-rlw", identifier, "docs/plan/steps"], capture_output=True, text=True
    ).stdout.split()
    return "\n\n".join(f"### {p}\n{read(p)}" for p in out[:2])


def latest_plan(issue: dict, comments: list[dict]):
    plan = None
    for c in comments:
        m = PLAN_RE.match(c["body"])
        if m and m.group(2).upper() == issue["identifier"]:
            plan = (c["body"], m.group(1), c["createdAt"])
    return plan


def already_answered(comments: list[dict], version: str, plan_at: str) -> bool:
    return any(
        c["createdAt"] > plan_at and VERDICT_RE.match(c["body"])
        and f"Plan: v{version}" in c["body"]
        for c in comments
    )


def review(issue: dict, rules: str) -> None:
    comments = linear_api.all_comments(issue["id"])
    found = latest_plan(issue, comments)
    if not found:
        return
    plan, version, plan_at = found
    if already_answered(comments, version, plan_at):
        return
    user = (
        f"Ticket {issue['identifier']}: {issue['title']}\n\n{issue.get('description') or ''}\n\n"
        f"{step_file(issue['identifier'])}\n\n{rules}\n\n### Plan v{version}\n{plan}"
    )
    try:
        verdict, rest = grok_common.split_verdict(grok_common.ask_grok(SYSTEM, user), VERDICTS)
    except Exception as exc:
        verdict, rest = "GROK: ERROR", f"Grok API call failed: {type(exc).__name__}: {exc}"
    body = (
        f"{verdict}\nTicket: {issue['identifier']} · Plan: v{version}\n\n{rest.strip()}\n\n"
        f"— SIGNED Grok (second reviewer) · model {grok_common.MODEL}"
    )
    linear_api.comment(issue["id"], body)
    print(issue["identifier"], verdict)


def main() -> int:
    rules = "\n\n".join(f"### {p}\n{read(p)}" for p in ("AGENTS.md", "docs/plan/review-protocol.md"))
    failed = 0
    for issue in linear_api.issues_with_label("Plan review"):
        try:
            review(issue, rules)
        except Exception as exc:
            failed += 1
            print(f"::error::{issue.get('identifier')}: {type(exc).__name__}: {exc}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
