"""Check agent hook installation."""

import importlib.util
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[2] / "nix/modules/home/programs/ai/hooks/agent-hooks.py"
spec = importlib.util.spec_from_file_location("agent_hooks", SCRIPT)
hooks = importlib.util.module_from_spec(spec)
spec.loader.exec_module(hooks)

STATUS = "/bin/nix-config-terminal-status report "
CHECK = "/bin/nix-config-check --hook "


class AgentHooksTests(unittest.TestCase):
    def setUp(self):
        self.scratch = tempfile.TemporaryDirectory()
        self.addCleanup(self.scratch.cleanup)
        self.source = Path(self.scratch.name) / "hooks.json"
        self.target = Path(self.scratch.name) / "settings.json"

    def test_upgrade_both_consumers_preserves_vendor_hooks_and_other_settings(self):
        vendor = {"type": "command", "command": "vendor-hook"}
        prompt = {"type": "prompt", "prompt": "Review the result"}
        old_status = {"type": "command", "command": "/old" + STATUS + "claude done none"}
        old_check = {"type": "command", "command": "/old" + CHECK + "stop"}
        new_status = {"type": "command", "command": "/new" + STATUS + "claude done none"}
        new_check = {"type": "command", "command": "/new" + CHECK + "stop"}
        self.target.write_text(
            json.dumps(
                {
                    "model": "fixture",
                    "hooks": {
                        "Stop": [{"hooks": [vendor, old_status]}, {"hooks": [old_check, prompt]}],
                        "SessionStart": [{"hooks": [vendor]}],
                    },
                }
            )
        )
        self.source.write_text(
            json.dumps(
                {
                    "hooks": {
                        "Stop": [{"hooks": [new_status]}, {"hooks": [new_check]}],
                    }
                }
            )
        )
        hooks.install(self.source, self.target, STATUS, CHECK)
        first = self.target.read_text()
        hooks.install(self.source, self.target, STATUS, CHECK)
        self.assertEqual(self.target.read_text(), first)
        data = json.loads(first)
        self.assertEqual(data["model"], "fixture")
        self.assertEqual(data["hooks"]["SessionStart"], [{"hooks": [vendor]}])
        self.assertEqual(
            data["hooks"]["Stop"],
            [
                {"hooks": [vendor]},
                {"hooks": [prompt]},
                {"hooks": [new_status]},
                {"hooks": [new_check]},
            ],
        )

    def test_removed_event_handlers_are_cleaned_up(self):
        self.target.write_text(
            json.dumps(
                {
                    "hooks": {
                        "Stop": [
                            {
                                "hooks": [
                                    {"type": "command", "command": "/old" + CHECK + "stop"},
                                ]
                            }
                        ],
                        "StopFailure": [],
                    }
                }
            )
        )
        self.source.write_text('{"hooks": {}}')
        hooks.install(self.source, self.target, CHECK)
        self.assertEqual(json.loads(self.target.read_text()), {"hooks": {}})

    def test_install_creates_missing_parent_and_preserves_flat_foreign_handlers(self):
        self.target = self.target.parent / "nested/settings.json"
        self.source.write_text('{"hooks": {"Stop": [{"hooks": []}]}}')
        hooks.install(self.source, self.target, CHECK)
        foreign = {"type": "command", "command": "foreign-flat-handler"}
        self.target.write_text(json.dumps({"hooks": {"Stop": [foreign]}}))
        hooks.install(self.source, self.target, CHECK)
        self.assertEqual(json.loads(self.target.read_text())["hooks"]["Stop"][0], foreign)

    def test_named_table_keeps_other_hook_entries_and_user_handlers(self):
        # Antigravity's hooks.json maps hook names to events.
        user = {"type": "command", "command": "user-lint"}
        rulesync = {"PreToolUse": [{"matcher": "run_command", "hooks": [user]}]}
        old = {"type": "command", "command": "/old" + CHECK + "pre"}
        new = {"type": "command", "command": "/new" + CHECK + "pre"}
        self.target.write_text(
            json.dumps(
                {
                    "rulesync": rulesync,
                    "nix-config": {
                        "PreToolUse": [{"matcher": "run_command", "hooks": [old, user]}],
                        # Flat, and nested as earlier versions wrote it.
                        "Stop": [old, {"hooks": [old]}],
                    },
                }
            )
        )
        self.source.write_text(
            json.dumps({"nix-config": {"PreToolUse": [{"matcher": "run_command", "hooks": [new]}]}})
        )
        hooks.install(self.source, self.target, CHECK, table="nix-config")
        first = self.target.read_text()
        hooks.install(self.source, self.target, CHECK, table="nix-config")
        self.assertEqual(self.target.read_text(), first)
        self.assertEqual(
            json.loads(first),
            {
                "rulesync": rulesync,
                "nix-config": {
                    "PreToolUse": [
                        {"matcher": "run_command", "hooks": [user]},
                        {"matcher": "run_command", "hooks": [new]},
                    ]
                },
            },
        )

    def test_command_line_selects_the_table(self):
        self.source.write_text(json.dumps({"nix-config": {"Stop": [{"command": "/new" + CHECK}]}}))
        subprocess.run(
            [sys.executable, "-I", str(SCRIPT), "--table", "nix-config"]
            + [str(self.source), str(self.target), CHECK],
            check=True,
        )
        self.assertEqual(
            json.loads(self.target.read_text()),
            {"nix-config": {"Stop": [{"command": "/new" + CHECK}]}},
        )

    def test_invalid_source_or_empty_marker_does_not_overwrite_config(self):
        self.target.write_text('{"model": "fixture"}')
        self.source.write_text("invalid JSON")
        for markers, error in (((CHECK,), ValueError), ((), ValueError), (("",), ValueError)):
            with self.assertRaises(error):
                hooks.install(self.source, self.target, *markers)
            self.assertEqual(self.target.read_text(), '{"model": "fixture"}')


if __name__ == "__main__":
    unittest.main()
