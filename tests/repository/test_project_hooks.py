"""Check the repository's project hook files for Claude, Codex and Copilot."""

import json
from pathlib import Path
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


if __name__ == "__main__":
    unittest.main()
