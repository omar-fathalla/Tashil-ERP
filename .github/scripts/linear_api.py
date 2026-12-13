"""Tiny Linear GraphQL client used by the Grok review scripts (env LINEAR_API_KEY)."""
import json
import os
import re
import urllib.request

TEAM_KEY = "TAS2"  # Tashil ERP team only; never another team.
ISSUE_RE = re.compile(r"\bTAS2-\d+\b")


def gql(query: str, variables: dict | None = None) -> dict:
    req = urllib.request.Request(
        "https://api.linear.app/graphql",
        data=json.dumps({"query": query, "variables": variables or {}}).encode(),
        headers={
            "Authorization": os.environ["LINEAR_API_KEY"],
            "Content-Type": "application/json",
        },
    )
    with urllib.request.urlopen(req, timeout=60) as resp:
        out = json.load(resp)
    if out.get("errors"):
        raise RuntimeError(out["errors"])
    return out["data"]


def issue_id(identifier: str) -> str | None:
    if not identifier.startswith(f"{TEAM_KEY}-"):
        return None
    data = gql("query($id:String!){issue(id:$id){id team{key}}}", {"id": identifier})
    issue = data.get("issue")
    if not issue or issue["team"]["key"] != TEAM_KEY:
        return None
    return issue["id"]


def comment(issue_uuid: str, body: str) -> None:
    gql(
        "mutation($i:CommentCreateInput!){commentCreate(input:$i){success}}",
        {"i": {"issueId": issue_uuid, "body": body}},
    )


def issues_with_label(label: str) -> list[dict]:
    data = gql(
        """query($team:String!,$label:String!){
          issues(first:50, filter:{team:{key:{eq:$team}}, labels:{name:{eq:$label}}}){
            nodes{ id identifier title description
              comments(first:100){ nodes{ body createdAt } } } } }""",
        {"team": TEAM_KEY, "label": label},
    )
    return data["issues"]["nodes"]
