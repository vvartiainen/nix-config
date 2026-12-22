"""Check the repository's project hook files for each client."""

import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]
# Each client starts the hook from the checkout's root, so `just` finds this
# worktree's justfile and scripts.
CLAUDE = 'cd "$CLAUDE_PROJECT_DIR" && just '
GIT_ROOT = 'cd "$(git rev-parse --show-toplevel)" && just '


def handlers(path):
    hooks = json.loads((ROOT / path).read_text())["hooks"]
    return {
        event: [handler for group in groups for handler in group.get("hooks", [group])]
        for event, groups in hooks.items()
    }


class ProjectHookTest(unittest.TestCase):
    def assert_hooks(self, path, expected):
        found = handlers(path)
        self.assertEqual(
            {event: [h["command"] for h in hs] for event, hs in found.items()},
            {event: [command] for event, command in expected.items()},
        )

    def test_claude(self):
        self.assert_hooks(
            ".claude/settings.json",
            {
                "SessionStart": CLAUDE + "agent-start",
                "PostToolUse": CLAUDE + "agent-edit",
                "Stop": CLAUDE + "agent-stop",
            },
        )

    def test_codex(self):
        self.assert_hooks(
            ".codex/hooks.json",
            {"SessionStart": GIT_ROOT + "agent-start", "Stop": GIT_ROOT + "agent-stop"},
        )

    def test_copilot(self):
        self.assert_hooks(
            ".github/hooks/nix-config.json",
            {"sessionStart": GIT_ROOT + "agent-start", "agentStop": GIT_ROOT + "agent-stop"},
        )

    def test_antigravity_starts_in_the_checkout_its_payload_names(self):
        hooks = json.loads((ROOT / ".agents/hooks.json").read_text())["nix-config"]
        [handler] = hooks["SessionStart"]
        with tempfile.TemporaryDirectory() as scratch:
            root = Path(scratch).resolve()
            nested = root / "repo/some dir"
            nested.mkdir(parents=True)
            subprocess.run(["git", "init", "-q", root / "repo"], check=True)
            just = root / "bin/just"
            just.parent.mkdir()
            just.write_text('#!/bin/sh\necho "$PWD: $*"\n')
            just.chmod(0o755)
            result = subprocess.run(
                ["sh", "-c", handler["command"]],
                cwd=root,
                env={**os.environ, "PATH": f"{just.parent}{os.pathsep}{os.environ['PATH']}"},
                input=json.dumps({"hookEventName": "SessionStart", "cwd": str(nested)}),
                text=True,
                capture_output=True,
                check=True,
            )
        self.assertEqual(result.stdout, f"{root / 'repo'}: agent-start antigravity\n")


if __name__ == "__main__":
    unittest.main()
