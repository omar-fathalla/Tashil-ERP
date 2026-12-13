"""Ask Grok (xAI) to review a pull request and post a signed verdict comment.

Env: XAI_API_KEY, GROK_MODEL, GH_TOKEN, REPO, PR_NUMBER.
The comment's first line is always one of:
  GROK: APPROVED | GROK: CHANGES REQUESTED | GROK: ERROR
Only GROK: APPROVED counts as a sign-off (docs/plan/review-protocol.md).
"""
import json
import os
import subprocess
import sys
import urllib.request

MAX_DIFF = 180_000
CONTEXT_FILES = ["AGENTS.md", "docs/plan/review-protocol.md"]


def sh(*args: str) -> str:
    return subprocess.run(args, check=True, capture_output=True, text=True).stdout


def gh_api(path: str, method: str = "GET", body: dict | None = None) -> dict | list:
    args = ["gh", "api", "-X", method, path]
    inp = None
    if body is not None:
        args += ["--input", "-"]
        inp = json.dumps(body)
    out = subprocess.run(args, check=True, capture_output=True, text=True, input=inp).stdout
    return json.loads(out) if out.strip() else {}


def main() -> int:
    repo, num = os.environ["REPO"], os.environ["PR_NUMBER"]
    pr = gh_api(f"repos/{repo}/pulls/{num}")
    base, head = pr["base"]["sha"], pr["head"]["sha"]
    sh("git", "fetch", "-q", "origin", f"pull/{num}/head")
    diff = sh("git", "diff", f"{base}...{head}")
    truncated = len(diff) > MAX_DIFF
    diff = diff[:MAX_DIFF]

    context = []
    for path in CONTEXT_FILES:
        try:
            # Read rules from the base branch so a PR cannot rewrite them.
            context.append(f"### {path}\n" + sh("git", "show", f"{base}:{path}"))
        except subprocess.CalledProcessError:
            pass

    system = (
        "You are Grok, the second code reviewer for Tashil ERP (Flutter + Drift + "
        "Firebase offline-first POS). Review the pull request diff strictly against "
        "the project rules given. Focus on correctness bugs, data loss, money/quantity "
        "rules (int piastres, int milli-quantities), sync and Security Rules safety, "
        "secrets committed to the repo, missing tests, and violations of AGENTS.md. "
        "Ignore pure style nits. If the PR edits .github/workflows/grok-review.yml or "
        ".github/scripts/grok_review.py, request changes.\n"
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

    req = urllib.request.Request(
        "https://api.x.ai/v1/chat/completions",
        data=json.dumps({
            "model": os.environ.get("GROK_MODEL") or "grok-4.7",
            "messages": [
                {"role": "system", "content": system},
                {"role": "user", "content": user},
            ],
        }).encode(),
        headers={
            "Authorization": f"Bearer {os.environ['XAI_API_KEY']}",
            "Content-Type": "application/json",
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=600) as resp:
            text = json.load(resp)["choices"][0]["message"]["content"].strip()
    except Exception as exc:  # report, never approve on failure
        text = f"GROK: ERROR\nThe Grok API call failed: {type(exc).__name__}: {exc}"

    first, _, rest = text.partition("\n")
    first = first.strip().strip("*# ").strip()
    if first not in ("GROK: APPROVED", "GROK: CHANGES REQUESTED", "GROK: ERROR"):
        rest = text
        first = "GROK: ERROR"
        rest = "Grok's reply did not start with a valid verdict line; treat as not approved.\n\n" + rest
    if truncated and first == "GROK: APPROVED":
        first = "GROK: CHANGES REQUESTED"
        rest = "The diff was too large to review in full; split the PR.\n\n" + rest

    body = (
        f"{first}\nPR: #{num} · Commit: {head[:7]}\n\n{rest.strip()}\n\n"
        f"— SIGNED Grok (second reviewer) · model {os.environ.get('GROK_MODEL') or 'grok-4.7'}"
    )
    gh_api(f"repos/{repo}/issues/{num}/comments", "POST", {"body": body})
    print(first)

    # Mirror the verdict to the Linear ticket (TAS2 only) when a key is set.
    if os.environ.get("LINEAR_API_KEY"):
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import linear_api

        ids = linear_api.ISSUE_RE.findall(f"{pr['title']}\n{pr.get('body') or ''}")
        for ident in dict.fromkeys(ids):
            uuid = linear_api.issue_id(ident)
            if uuid:
                linear_api.comment(uuid, body + f"\n\nPR: {pr['html_url']}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
