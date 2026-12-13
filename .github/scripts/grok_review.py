"""Ask Grok (xAI) to review a pull request and post a signed verdict comment.

Env: XAI_API_KEY, GROK_MODEL, GH_TOKEN, REPO, PR_NUMBER, optional LINEAR_API_KEY.
The workflow checks out the BASE commit, so this file and the rules come from
the base branch; the PR's code is only read as a diff, never executed.
The comment's first line is one of:
  GROK: APPROVED | GROK: CHANGES REQUESTED | GROK: ERROR
Only GROK: APPROVED counts as a sign-off (docs/plan/review-protocol.md).
"""
import json
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import grok_common  # noqa: E402

MAX_DIFF = 180_000
CONTEXT_FILES = ["AGENTS.md", "docs/plan/review-protocol.md"]
EXCLUDES = [":(exclude)*.g.dart", ":(exclude)*.freezed.dart", ":(exclude)*.mocks.dart",
            ":(exclude)pubspec.lock", ":(exclude)**/package-lock.json"]
PROTECTED = re.compile(r"^\.github/(workflows/grok-[^/]*|scripts/.*)$")
VERDICTS = ("GROK: APPROVED", "GROK: CHANGES REQUESTED")


def sh(*args: str) -> str:
    return subprocess.run(args, check=True, capture_output=True, text=True).stdout


def gh_api(path: str, method: str = "GET", body: dict | None = None):
    args = ["gh", "api", "-X", method, path]
    inp = None
    if body is not None:
        args += ["--input", "-"]
        inp = json.dumps(body)
    out = subprocess.run(args, check=True, capture_output=True, text=True, input=inp).stdout
    return json.loads(out) if out.strip() else {}


def ticket_ids(pr: dict) -> list[str]:
    body = pr.get("body") or ""
    ids = re.findall(r"\bRefs:?\s+(TAS2-\d+)", body, re.I)
    if not ids:
        ids = re.findall(r"\bTAS2-\d+\b", pr["title"]) or re.findall(
            r"\btas2-\d+\b", pr["head"]["ref"], re.I)
    return list(dict.fromkeys(i.upper() for i in ids))


def mirror_to_linear(pr: dict, body: str) -> None:
    if not os.environ.get("LINEAR_API_KEY"):
        return
    import linear_api
    for ident in ticket_ids(pr):
        try:
            uuid = linear_api.issue_id(ident)
            if uuid:
                linear_api.comment(uuid, body + f"\n\nPR: {pr['html_url']}")
        except Exception as exc:  # the PR comment is already posted
            print(f"::warning::Linear mirror to {ident} failed: {exc}")


def main() -> int:
    repo, num = os.environ["REPO"], os.environ["PR_NUMBER"]
    pr = gh_api(f"repos/{repo}/pulls/{num}")
    base, head = pr["base"]["sha"], pr["head"]["sha"]
    sh("git", "fetch", "-q", "origin", f"pull/{num}/head")

    changed = sh("git", "diff", "--name-only", f"{base}...{head}").split()
    touched = [p for p in changed if PROTECTED.match(p)]
    if touched:
        verdict = "GROK: CHANGES REQUESTED"
        rest = ("This PR edits reviewer-owned files, which the coding agent must "
                "never change (docs/plan/review-protocol.md):\n"
                + "\n".join(f"- `{p}`" for p in touched)
                + "\n\nThe model was not called. The owner must review these changes.")
    else:
        diff = sh("git", "diff", f"{base}...{head}", "--", ".", *EXCLUDES)
        truncated = len(diff) > MAX_DIFF
        diff = diff[:MAX_DIFF]
        context = []
        for path in CONTEXT_FILES:
            try:
                context.append(f"### {path}\n" + sh("git", "show", f"{base}:{path}"))
            except subprocess.CalledProcessError:
                pass
        system = (
            "You are Grok, the second code reviewer for Tashil ERP (Flutter + Drift + "
            "Firebase offline-first POS). Review the pull request diff strictly against "
            "the project rules given. Focus on correctness bugs, data loss, money/quantity "
            "rules (int piastres, int milli-quantities), sync and Security Rules safety, "
            "secrets committed to the repo, missing tests, and violations of AGENTS.md. "
            "Generated files (*.g.dart, lock files) are omitted on purpose. "
            "Ignore pure style nits.\n"
            "Reply in English Markdown. The FIRST line must be exactly "
            "'GROK: APPROVED' or 'GROK: CHANGES REQUESTED'. Then a short summary, then "
            "numbered findings with file:line and a concrete fix. Approve only if there "
            "is nothing blocking."
        )
        user = (
            f"PR #{num}: {pr['title']}\n\n{pr.get('body') or ''}\n\n"
            + "\n\n".join(context)
            + f"\n\n### Diff ({'truncated' if truncated else 'complete'})\n```diff\n{diff}\n```"
        )
        try:
            verdict, rest = grok_common.split_verdict(grok_common.ask_grok(system, user), VERDICTS)
        except Exception as exc:  # report, never approve on failure
            verdict, rest = "GROK: ERROR", f"The Grok API call failed: {type(exc).__name__}: {exc}"
        if truncated and verdict == "GROK: APPROVED":
            verdict = "GROK: CHANGES REQUESTED"
            rest = "The diff was too large to review in full; split the PR.\n\n" + rest

    body = (
        f"{verdict}\nPR: #{num} · Commit: {head[:7]}\n\n{rest.strip()}\n\n"
        f"— SIGNED Grok (second reviewer) · model {grok_common.MODEL}"
    )
    gh_api(f"repos/{repo}/issues/{num}/comments", "POST", {"body": body})
    mirror_to_linear(pr, body)
    print(verdict)
    return 0


if __name__ == "__main__":
    sys.exit(main())
