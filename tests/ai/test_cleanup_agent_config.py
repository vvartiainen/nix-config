"""Run with the cleanup package's Python interpreter."""

import contextlib
import importlib.util
import io
import json
import os
from pathlib import Path
import tempfile
import unittest
import sys

import tomlkit

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location(
    "cleanup",
    os.environ.get("CLEANUP_AGENT_CONFIG")
    or Path(__file__).resolve().parents[2]
    / "nix/modules/home/programs/ai/shared/cleanup-agent-config.py",
)
cleanup = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cleanup)


class CleanupTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.home = self.root / "user"
        self.state = self.root / "state"

    def write(self, path, text):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
        return path

    def run_cleanup(self, dry_run=False, activation=False):
        job = cleanup.Cleanup(self.home, self.state, dry_run, activation)
        with contextlib.redirect_stdout(io.StringIO()):
            job.run()
        return job

    def test_global_tools_and_unrelated_state(self):
        codex = self.write(
            self.home / ".codex/config.toml",
            """# keep comment
model = "test"
[projects."/project"]
trust_level = "trusted"
[[skills.config]]
path = "/user/.codex/skills/.system/skill-creator/SKILL.md"
enabled = true
[[skills.config]]
path = "/project/.agents/skills/project/SKILL.md"
enabled = true
[mcp_servers.global]
command = "test"
[plugins."extra@market"]
enabled = true
[profiles.work]
model = "keep"
[profiles.work.mcp_servers.other]
command = "other"
""",
        )
        claude = self.write(
            self.home / ".claude/settings.json",
            json.dumps(
                {
                    "enabledPlugins": {"extra@market": True},
                    "model": "keep",
                }
            ),
        )
        copilot = self.write(
            self.home / ".copilot/config.json",
            json.dumps(
                {
                    "installedPlugins": [{"name": "extra", "enabled": True}],
                    "loggedInUsers": ["keep"],
                    "trustedFolders": ["keep"],
                }
            ),
        )
        mcp_files = [
            self.home / ".claude.json",
            self.home / ".pi/agent/mcp.json",
            self.home / ".claude/.claude.json",
            self.home / ".copilot/mcp-config.json",
        ]
        for path in mcp_files:
            self.write(path, '{"mcpServers":{"global":{}},"keep":true}')
        project = self.write(self.home / "repo/.codex/config.toml", "keep")
        auth = self.write(self.home / ".codex/auth.json", "keep")
        history = self.write(self.home / ".codex/history.jsonl", "keep")
        skill = self.write(self.home / ".agents/skills/tool/SKILL.md", "keep")
        system = self.write(self.home / ".codex/skills/.system/tool/SKILL.md", "keep")
        extension = self.write(self.home / ".pi/agent/extensions/custom.ts", "keep")
        original = codex.read_text()
        self.run_cleanup(dry_run=True)
        self.assertEqual(codex.read_text(), original)
        self.assertTrue(skill.exists())
        self.assertFalse(self.state.exists())

        job = self.run_cleanup()
        data = tomlkit.parse(codex.read_text())
        self.assertNotIn("mcp_servers", data)
        self.assertEqual(len(data["skills"]["config"]), 2)
        self.assertTrue(data["skills"]["config"][0]["enabled"])
        self.assertTrue(data["skills"]["config"][1]["enabled"])
        self.assertNotIn("mcp_servers", data["profiles"]["work"])
        self.assertTrue(data["plugins"]["extra@market"]["enabled"])
        self.assertEqual(data["projects"]["/project"]["trust_level"], "trusted")
        self.assertIn("# keep comment", codex.read_text())
        self.assertTrue(json.loads(claude.read_text())["enabledPlugins"]["extra@market"])
        data = json.loads(copilot.read_text())
        self.assertEqual(data["installedPlugins"], [{"name": "extra", "enabled": True}])
        self.assertEqual(data["loggedInUsers"], ["keep"])
        self.assertEqual(data["trustedFolders"], ["keep"])
        for path in mcp_files:
            self.assertEqual(json.loads(path.read_text()), {"keep": True})
        for path in [project, auth, history, system, extension]:
            self.assertEqual(path.read_text(), "keep")
        self.assertTrue(skill.exists())
        backup = job.backup / str(codex).lstrip("/")
        self.assertEqual(backup.read_text(), original)
        self.assertEqual(backup.stat().st_mode & 0o777, 0o600)
        self.assertIsNone(self.run_cleanup().backup)
        self.assertTrue(backup.exists())

        self.write(self.home / ".claude.json", '{"mcpServers":{"new":{}}}')
        self.assertEqual(self.run_cleanup().backup, job.backup)
        self.assertFalse(backup.exists())

    def test_activation_preserves_managed_servers_and_previous_backup(self):
        server = {"url": "https://mcp.githits.com"}
        cases = [
            (".codex/config.toml", "codex-config", "mcp_servers"),
            (".claude/.claude.json", "claude-code-mcp", "mcpServers"),
            (".pi/agent/mcp.json", "pi-mcp", "mcpServers"),
            (".copilot/mcp-config.json", "github-copilot-cli-mcp", "mcpServers"),
            (".gemini/config/mcp_config.json", "antigravity-mcp", "mcpServers"),
        ]
        configs = []
        for path, state_name, key in cases:
            dumps = tomlkit.dumps if path.endswith(".toml") else json.dumps
            managed = {key: {"githits": server}}
            self.write(
                self.state / "nix-config/merged" / f"{state_name}.json",
                json.dumps(managed),
            )
            previous = dumps({key: {"githits": server, "old": {"command": "old"}}})
            config = self.write(self.home / path, previous)
            configs.append((config, managed, previous))

        first = self.run_cleanup(activation=True)
        self.assertIsNone(self.run_cleanup(activation=True).backup)
        for config, current, previous in configs:
            loads = tomlkit.parse if config.suffix == ".toml" else json.loads
            self.assertEqual(loads(config.read_text()), current)
            backup = first.backup / str(config).lstrip("/")
            self.assertEqual(backup.read_text(), previous)

        self.run_cleanup()
        for config, _, _ in configs:
            self.assertNotIn("githits", config.read_text())

    def test_invalid_config_stops_before_writes(self):
        first = self.write(self.home / ".codex/config.toml", "mcp_servers={}")
        self.write(self.home / ".claude.json", "broken {")
        with self.assertRaises(ValueError):
            self.run_cleanup()
        self.assertEqual(first.read_text(), "mcp_servers={}")
        self.assertFalse(self.state.exists())

    def test_opencode_mcp_servers_go_and_user_settings_and_plugins_stay(self):
        # Home Manager's layer declares the managed servers, so registrations
        # in the user's file go, in both the current and the legacy form.
        current = self.write(
            self.home / ".config/opencode/opencode.jsonc",
            """{
// a comment
"mcp": {"servers": {"global": {"type": "local", "command": ["x"]}},
        "timeout": {"startup": 5000}},
"plugins": ["./herdr-opencode"], "model": "test/keep",
}""",
        )
        legacy = self.write(
            self.home / ".config/opencode/opencode.json",
            json.dumps({"mcp": {"old": {"type": "local", "command": ["x"]}}, "share": "disabled"}),
        )
        plugins = [
            self.write(self.home / ".config/opencode/plugins/herdr-agent-state.js", "keep"),
            self.write(self.home / ".config/opencode/herdr-opencode/index.js", "keep"),
        ]
        job = self.run_cleanup(activation=True)
        self.assertEqual(
            json.loads(current.read_text()),
            {
                "mcp": {"timeout": {"startup": 5000}},
                "plugins": ["./herdr-opencode"],
                "model": "test/keep",
            },
        )
        self.assertEqual(json.loads(legacy.read_text()), {"share": "disabled"})
        for plugin in plugins:
            self.assertEqual(plugin.read_text(), "keep")
        backup = job.backup / str(current).lstrip("/")
        self.assertIn("// a comment", backup.read_text())
        self.assertIsNone(self.run_cleanup(activation=True).backup)

    def test_symlinks_preserve_targets(self):
        target = self.write(self.root / "source/config.toml", "mcp_servers={}")
        link = self.home / ".codex/config.toml"
        link.parent.mkdir(parents=True)
        link.symlink_to(target)
        skill = self.write(self.root / "source/skills/tool/SKILL.md", "keep")
        skill_link = self.home / ".agents/skills"
        skill_link.parent.mkdir(parents=True)
        skill_link.symlink_to(skill.parent.parent)
        job = self.run_cleanup()
        self.assertFalse(link.is_symlink())
        self.assertEqual(target.read_text(), "mcp_servers={}")
        self.assertEqual(skill.read_text(), "keep")
        self.assertTrue(skill_link.is_symlink())
        self.assertFalse((job.backup / str(skill_link).lstrip("/")).exists())


if __name__ == "__main__":
    unittest.main()
