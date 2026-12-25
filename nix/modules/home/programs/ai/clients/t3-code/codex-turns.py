import json
from pathlib import Path
import sys


def worktree_git_dir(cwd):
    """The agent can rewrite a worktree's `.git` file, so follow it only where
    Git's own link points back.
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
    del params["sandboxPolicy"]
    params["permissions"] = profile
    cwd = params.get("cwd")
    if isinstance(cwd, str) and Path(cwd).is_absolute():
        # Codex keeps the roots for later turns, so always name them.
        git_dir = worktree_git_dir(cwd)
        params["runtimeWorkspaceRoots"] = [cwd, git_dir] if git_dir else [cwd]
    return json.dumps(message, separators=(",", ":")).encode() + b"\n"


if __name__ == "__main__":
    for line in sys.stdin.buffer:
        sys.stdout.buffer.write(translate(line, sys.argv[1]))
        sys.stdout.buffer.flush()
