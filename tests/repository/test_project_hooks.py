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
        opencode = (ROOT / ".opencode/plugins/rulesync-hooks.js").read_text()
        for [command] in self.declared.values():
            self.assertIn(json.dumps(command), opencode, regenerate)

    def test_no_client_runs_the_hooks_twice(self):
        # Copilot runs .claude/settings.json itself, and Pi has repo-checks.ts.
        self.assertEqual(list((ROOT / ".github").glob("hooks/*.json")), [])
        extensions = [path.name for path in (ROOT / ".pi/extensions").iterdir()]
        self.assertEqual(extensions, ["repo-checks.ts"])


if __name__ == "__main__":
    unittest.main()
