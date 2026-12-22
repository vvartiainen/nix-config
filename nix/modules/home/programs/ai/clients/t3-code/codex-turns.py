"""Select the managed Codex profile for T3's default workspace-write turns.

In a linked worktree, also grant the worktree's own Git directory.
"""

import json
from pathlib import Path
import sys


def worktree_git_dir(cwd):
    """The Git directory of the linked worktree that holds cwd, if any.

    Codex makes the target of a worktree's `.git` file read-only unless it is
    a workspace root itself, which blocks `git add` and `git commit`. The
    agent can rewrite that file, so follow it only where Git's own link points
    back: a directory it could not already write has no such link.
    """
    try:
        directory = Path(cwd).resolve(strict=True)
        for root in (directory, *directory.parents):
            pointer = root / ".git"
            if pointer.exists():
                break
        else:
            return None
        if not pointer.is_file():
            return None
        prefix, _, target = pointer.read_text().strip().partition(": ")
        git_dir = (root / target).resolve(strict=True)
        back = (git_dir / (git_dir / "gitdir").read_text().strip()).resolve(strict=True)
        # Submodules also use a pointer file, but live under `modules`.
        linked = prefix == "gitdir" and git_dir.parent.name == "worktrees"
        return str(git_dir) if linked and back == pointer else None
    except (OSError, UnicodeError, ValueError):
        return None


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
    cwd = params.get("cwd")
    if isinstance(cwd, str) and Path(cwd).is_absolute():
        # Codex keeps the roots for later turns, so name them every time in
        # case the thread moved to another checkout.
        git_dir = worktree_git_dir(cwd)
        params["runtimeWorkspaceRoots"] = [cwd, git_dir] if git_dir else [cwd]
    return json.dumps(message, separators=(",", ":")).encode() + b"\n"


if __name__ == "__main__":
    for line in sys.stdin.buffer:
        sys.stdout.buffer.write(translate(line, sys.argv[1]))
        sys.stdout.buffer.flush()
