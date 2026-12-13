"""Shared helpers for the Grok review scripts: xAI call and verdict parsing."""
import json
import os
import re
import urllib.request

MODEL = os.environ.get("GROK_MODEL") or "grok-4.7"
TIMEOUT = 840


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
    with urllib.request.urlopen(req, timeout=TIMEOUT) as resp:
        return json.load(resp)["choices"][0]["message"]["content"].strip()


def split_verdict(text: str, allowed: tuple[str, ...]) -> tuple[str, str]:
    """Return (verdict, rest). Uses the first non-empty line, ignoring Markdown
    decoration and a trailing period. Anything unexpected becomes GROK: ERROR."""
    lines = text.strip().splitlines()
    while lines and not lines[0].strip():
        lines.pop(0)
    if not lines:
        return "GROK: ERROR", "Empty reply from Grok; not approved."
    first = re.sub(r"^[\s#*>_`]+|[\s*_`]+$", "", lines[0]).rstrip(".").strip()
    rest = "\n".join(lines[1:]).strip()
    if first in allowed:
        return first, rest
    return "GROK: ERROR", "Reply had no valid verdict line; not approved.\n\n" + text
