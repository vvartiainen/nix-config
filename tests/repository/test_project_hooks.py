"""Check the repository's project hook files for Claude, Codex and Copilot."""

import json
from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[2]
# The installed checker by absolute path: PATH may hold directories that
# agents can write, and these hooks run outside the agent sandbox.
CHECK = "/etc/profiles/per-user/$USER/bin/nix-config-check --hook "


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
            {event: [CHECK + name] for event, name in expected.items()},
        )

    def test_claude(self):
        self.assert_hooks(".claude/settings.json", {"PostToolUse": "edit", "Stop": "stop"})

    def test_codex(self):
        self.assert_hooks(".codex/hooks.json", {"Stop": "stop"})

    def test_copilot(self):
        self.assert_hooks(".github/hooks/nix-config.json", {"agentStop": "stop"})


if __name__ == "__main__":
    unittest.main()
