"""Select the managed Codex profile for T3's default workspace-write turns."""

import json
import sys


def translate(line, profile):
    message = json.loads(line)
    if not isinstance(message, dict) or message.get("method") != "turn/start":
        return line

    params = message.get("params")
    if (
        not isinstance(params, dict)
        or params.get("sandboxPolicy") != {"type": "workspaceWrite"}
        or params.get("approvalPolicy") != "on-request"
        or params.get("approvalsReviewer") not in ("auto_review", "user")
        or "permissions" in params
        or "runtimeWorkspaceRoots" in params
    ):
        return line

    # Omitting the policy would inherit the previous turn, possibly Full access.
    # Codex accepts exactly one of sandboxPolicy and permissions.
    del params["sandboxPolicy"]
    params["permissions"] = profile
    return json.dumps(message, separators=(",", ":")).encode() + b"\n"


if __name__ == "__main__":
    for line in sys.stdin.buffer:
        sys.stdout.buffer.write(translate(line, sys.argv[1]))
        sys.stdout.buffer.flush()
