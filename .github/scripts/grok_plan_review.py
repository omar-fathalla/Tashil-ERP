"""Grok reviews implementation plans posted on TAS2 Linear tickets.

Finds TAS2 tickets labelled `Plan review`, takes the newest comment that
starts with `PLAN v<n>`, and if Grok has not yet answered that version,
asks Grok and posts a signed comment whose first line is
`GROK: PLAN APPROVED`, `GROK: PLAN CHANGES` or `GROK: ERROR`.
Env: XAI_API_KEY, LINEAR_API_KEY, GROK_MODEL.
"""
import json
import os
import re
import subprocess
import sys
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import linear_api  # noqa: E402

PLAN_RE = re.compile(r"^\s*PLAN v(\d+) for (TAS2-\d+)", re.I)
MODEL = os.environ.get("GROK_MODEL") or "grok-4.7"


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


def ask_grok(system: str, user: str) -> str:
    req = urllib.request.Request(
        "https://api.x.ai/v1/chat/completions",
        data=json.dumps({"model": MODEL, "messages": [
            {"role": "system", "content": system},
            {"role": "user", "content": user},
        ]}).encode(),
        headers={"Authorization": f"Bearer {os.environ['XAI_API_KEY']}",
                 "Content-Type": "application/json"},
    )
    with urllib.request.urlopen(req, timeout=600) as resp:
        return json.load(resp)["choices"][0]["message"]["content"].strip()


def main() -> int:
    system = (
        "You are Grok, second reviewer of implementation plans for Tashil ERP "
        "(offline-first Flutter + Drift + Firebase POS). Check the plan against the "
        "project rules and the step file: scope matches the step and its acceptance "
        "criteria, data kinds and money/quantity rules, sync and Security Rules safety, "
        "tests listed, risks named. Reply in English Markdown. The FIRST line must be "
        "exactly 'GROK: PLAN APPROVED' or 'GROK: PLAN CHANGES', then numbered points."
    )
    rules = "\n\n".join(f"### {p}\n{read(p)}" for p in ("AGENTS.md", "docs/plan/review-protocol.md"))
    for issue in linear_api.issues_with_label("Plan review"):
        comments = sorted(issue["comments"]["nodes"], key=lambda c: c["createdAt"])
        plan, version, plan_at = None, None, None
        for c in comments:
            m = PLAN_RE.match(c["body"])
            if m and m.group(2).upper() == issue["identifier"]:
                plan, version, plan_at = c["body"], m.group(1), c["createdAt"]
        if not plan:
            continue
        answered = any(
            c["createdAt"] > plan_at and c["body"].lstrip().startswith("GROK: ")
            for c in comments
        )
        if answered:
            continue
        user = (
            f"Ticket {issue['identifier']}: {issue['title']}\n\n{issue.get('description') or ''}\n\n"
            f"{step_file(issue['identifier'])}\n\n{rules}\n\n### Plan v{version}\n{plan}"
        )
        try:
            text = ask_grok(system, user)
        except Exception as exc:
            text = f"GROK: ERROR\nGrok API call failed: {type(exc).__name__}: {exc}"
        first, _, rest = text.partition("\n")
        first = first.strip().strip("*# ").strip()
        if first not in ("GROK: PLAN APPROVED", "GROK: PLAN CHANGES", "GROK: ERROR"):
            rest, first = "Reply had no valid verdict line; not approved.\n\n" + text, "GROK: ERROR"
        body = (
            f"{first}\nTicket: {issue['identifier']} · Plan: v{version}\n\n{rest.strip()}\n\n"
            f"— SIGNED Grok (second reviewer) · model {MODEL}"
        )
        linear_api.comment(issue["id"], body)
        print(issue["identifier"], first)
    return 0


if __name__ == "__main__":
    sys.exit(main())
