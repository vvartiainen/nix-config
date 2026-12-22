"""Check that every client gets the hooks that .claude/settings.json declares."""

import json
from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[2]
EVENTS = {"SessionStart": "agent-start", "PostToolUse": "agent-edit", "Stop": "agent-stop"}


def commands(hooks):
    """Map each event to its commands, whether or not they are in matcher groups."""
    return {
        event: [handler["command"] for group in groups for handler in group.get("hooks", [group])]
        for event, groups in hooks.items()
    }


class ProjectHookTest(unittest.TestCase):
    def setUp(self):
        settings = json.loads((ROOT / ".claude/settings.json").read_text())
        self.declared = commands(settings["hooks"])

    def test_claude_declares_each_hook_once(self):
        self.assertEqual(set(self.declared), set(EVENTS))
        for event, recipe in EVENTS.items():
            [command] = self.declared[event]
            self.assertIn(f"just {recipe}", command)
            # Rulesync escapes it for OpenCode, whose hook then fails silently.
            self.assertNotIn("${", command)

    def test_generated_files_run_the_declared_commands(self):
        regenerate = "run convert-claude-hooks"
        codex = json.loads((ROOT / ".codex/hooks.json").read_text())["hooks"]
        self.assertEqual(commands(codex), self.declared, regenerate)
        antigravity = json.loads((ROOT / ".agents/hooks.json").read_text())["rulesync"]
        self.assertEqual(commands(antigravity), self.declared, regenerate)
        for path in (".pi/extensions/rulesync-hooks.ts", ".opencode/plugins/rulesync-hooks.js"):
            source = (ROOT / path).read_text()
            for [command] in self.declared.values():
                self.assertIn(json.dumps(command), source, f"{path}: {regenerate}")

    def test_copilot_has_no_second_copy(self):
        # Copilot runs .claude/settings.json itself, so a file of its own would
        # run every hook twice.
        self.assertEqual(list((ROOT / ".github").glob("hooks/*.json")), [])


if __name__ == "__main__":
    unittest.main()
