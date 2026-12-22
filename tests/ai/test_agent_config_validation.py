"""Run with the validator/cleanup package's Python interpreter."""

import contextlib
import importlib.util
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

import agent_config_validation as validation
import lz4.block

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location(
    "cleanup",
    os.environ.get("CLEANUP_AGENT_CONFIG")
    or Path(__file__).resolve().parents[2]
    / "nix/modules/home/programs/ai/config/cleanup-agent-config.py",
)
cleanup = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cleanup)
# Resolve repository fallbacks only when unset: build sandboxes copy tests
# outside the checkout and provide explicit source paths instead.
MERGE = Path(
    os.environ.get("MERGE_CONFIG")
    or Path(__file__).resolve().parents[2] / "nix/modules/home/merge-config.py"
)


class ValidationTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.home = self.root / "user"
        self.state = self.root / "state/merged.json"

    def write(self, path, text):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
        return path

    def merge(self, path, settings, fmt="json", schema="claude", *, merge_string_lists=()):
        source = self.write(self.root / "new.json", json.dumps(settings))
        list_options = [
            option
            for keys in merge_string_lists
            for option in ("--merge-string-list", json.dumps(keys))
        ]
        return subprocess.run(
            [
                sys.executable,
                str(MERGE),
                str(path),
                "--format",
                fmt,
                *(["--schema", schema] if schema else []),
                "--settings",
                str(source),
                "--state",
                str(self.state),
                *list_options,
            ],
            capture_output=True,
            text=True,
        )

    def test_real_schemas_reject_wrong_values(self):
        for schema, data in [
            ("codex", {"model": 12}),
            ("claude", {"permissions": {"allow": "wrong"}}),
            ("pi-settings", {"defaultThinkingLevel": "typo"}),
            ("pi-keybindings", {"app.model.select": 12}),
            ("pi-models", {"providers": []}),
            ("pi-theme", {"name": 12}),
            ("opencode", {"policies": [{"action": "tool.use", "resource": "*", "effect": "ask"}]}),
        ]:
            with self.subTest(schema=schema), self.assertRaises(ValueError):
                validation.validate(data, schema)

    def test_codex_status_line_provider(self):
        validation.validate({"tui": {"status_line_provider": "default"}}, "codex")
        with self.assertRaises(ValueError):
            validation.validate({"tui": {"status_line_provider": 12}}, "codex")

    def test_claude_hooks_accept_on_failure(self):
        def settings(hook):
            return {"hooks": {"PreToolUse": [{"matcher": "Bash", "hooks": [hook]}]}}

        for hook in [
            {"type": "command", "command": "true", "onFailure": "block"},
            {"type": "http", "url": "http://localhost", "onFailure": "continue"},
            {"type": "mcp_tool", "server": "example", "tool": "check", "onFailure": "block"},
        ]:
            with self.subTest(hook=hook["type"]):
                validation.validate(settings(hook), "claude")
        for hook in [
            {"type": "command", "command": "true", "onFailure": "stop"},
            {"type": "prompt", "prompt": "check", "onFailure": "block"},
        ]:
            with self.subTest(hook=hook), self.assertRaises(ValueError):
                validation.validate(settings(hook), "claude")

    def test_antigravity_hooks_nest_only_tool_events(self):
        handler = {"type": "command", "command": "true", "timeout": 3}
        nested = [{"matcher": "run_command", "hooks": [handler]}]
        validation.validate(
            {"ours": {"PreToolUse": nested, "Stop": [handler]}, "theirs": {"enabled": False}},
            "antigravity-hooks",
        )
        for hook in [
            {"SessionStart": [{"hooks": [handler]}]},
            {"PreToolUse": [handler]},
            {"SessionEnd": [handler]},
        ]:
            with self.subTest(hook=hook), self.assertRaises(ValueError):
                validation.validate({"ours": hook}, "antigravity-hooks")

    def test_installed_hook_files_are_validated(self):
        nested = [{"hooks": [{"type": "command", "command": "true"}]}]
        self.write(self.home / ".codex/hooks.json", json.dumps({"hooks": {"Stop": nested}}))
        antigravity = self.write(
            self.home / ".gemini/config/hooks.json", json.dumps({"nix-config": {"Stop": nested}})
        )
        with contextlib.redirect_stdout(io.StringIO()):
            failures = validation.check_files(self.home)
        self.assertEqual(len(failures), 1)
        self.assertTrue(failures[0].startswith(f"{antigravity} (antigravity-hooks)"))

        self.write(self.home / ".codex/hooks.json", '{"hooks": {"Stop": "wrong"}}')
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(len(validation.check_files(self.home)), 2)

    def test_claude_model_switch_hooks_use_hook_matchers(self):
        for event in ["PreModelSwitch", "PostModelSwitch"]:
            with self.subTest(event=event):
                validation.validate(
                    {
                        "hooks": {event: [{"hooks": [{"type": "command", "command": "true"}]}]},
                    },
                    "claude",
                )
                with self.assertRaises(ValueError):
                    validation.validate({"hooks": {event: [{"hooks": "wrong"}]}}, "claude")

    def test_claude_attribution_accepts_object_or_false(self):
        for attribution in [False, {"commit": "", "pr": "", "sessionUrl": False}]:
            with self.subTest(attribution=attribution):
                validation.validate({"attribution": attribution}, "claude")
        for attribution in [True, {"commit": False}]:
            with self.subTest(attribution=attribution), self.assertRaises(ValueError):
                validation.validate({"attribution": attribution}, "claude")

    def test_codex_globs_need_deny_access(self):
        def config(filesystem):
            return {"permissions": {"p": {"filesystem": filesystem}}}

        validation.validate(
            config(
                {
                    "/w/**/.env": "deny",
                    "/w/**": "read",
                    "/w": "write",
                    ":workspace_roots": {"**/.env": "deny", ".git/hooks": "read"},
                }
            ),
            "codex",
        )
        for filesystem in [
            {"/w/**/.git/config": "read"},
            {"/w/*": "write"},
            {":workspace_roots": {"**/.git/hooks": "read"}},
        ]:
            with self.subTest(filesystem=filesystem):
                with self.assertRaises(ValueError) as error:
                    validation.validate(config(filesystem), "codex")
                self.assertIn("glob needs deny access", str(error.exception))

    def test_invalid_merged_runtime_value_preserves_config_and_state(self):
        path = self.write(self.home / "settings.json", '{"model": 12}')
        self.write(self.state, '{"effortLevel": "low"}')
        result = self.merge(path, {"effortLevel": "medium"})
        self.assertNotEqual(result.returncode, 0, result.stderr)
        self.assertIn("['model']", result.stderr)
        self.assertEqual(path.read_text(), '{"model": 12}')
        self.assertEqual(self.state.read_text(), '{"effortLevel": "low"}')

    def test_merge_validates_after_pruning_and_applying_settings(self):
        path = self.write(self.home / "config.toml", "model = 12\nweb_search = 12\n")
        self.write(self.state, '{"web_search": 12}')
        result = self.merge(path, {"model": "test"}, "toml", "codex")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(validation.load(path), {"model": "test"})
        self.assertEqual(json.loads(self.state.read_text()), {"model": "test"})

    def test_jsonc_merges_keep_unmanaged_values(self):
        path = self.write(self.home / "settings.json", '{/*comment*/"model":"keep",}')
        result = self.merge(path, {"effortLevel": "medium"}, "jsonc")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            json.loads(path.read_text()),
            {
                "model": "keep",
                "effortLevel": "medium",
            },
        )

    def test_string_list_merge_preserves_user_entries_and_tracks_insertions(self):
        path = self.home / "settings_store.json"
        original_words = ["Personal term", "gItHuB", "Git"]
        original = {"settings": {"custom_words": original_words, "selected_model": "local"}}
        self.write(path, json.dumps(original))

        def apply_words(words):
            result = self.merge(
                path,
                {"settings": {"custom_words": words}},
                schema=None,
                merge_string_lists=(("settings", "custom_words"),),
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            return json.loads(path.read_text())

        declaration = ["GitHub", "Git", "Nix", "nix", "Forgejo"]
        for _ in range(2):
            merged = apply_words(declaration)
            self.assertEqual(
                merged,
                {
                    "settings": {
                        "custom_words": [*original_words, "Nix", "Forgejo"],
                        "selected_model": "local",
                    },
                },
            )

        merged["settings"]["custom_words"] += ["Local addition", "FORGEJO"]
        path.write_text(json.dumps(merged))
        for _ in range(2):
            merged = apply_words(["Nix", "TypeScript"])
            self.assertEqual(
                merged,
                {
                    "settings": {
                        "custom_words": [
                            *original_words,
                            "Nix",
                            "Local addition",
                            "FORGEJO",
                            "TypeScript",
                        ],
                        "selected_model": "local",
                    },
                },
            )

    def test_string_lists_are_replaced_without_opt_in(self):
        path = self.write(self.home / "settings.json", '{"words": ["Personal term"]}')
        result = self.merge(path, {"words": ["Nix"]}, schema=None)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(path.read_text()), {"words": ["Nix"]})

    def test_jsonlz4_merge_preserves_existing_routes(self):
        path = self.home / "zen-space-routing.jsonlz4"
        path.parent.mkdir()
        magic = b"mozLz40\0"
        routes = [{"reference": "example.org", "openIn": "example-space"}]
        original = {"routes": routes, "defaultRouteExternal": "little-window"}
        path.write_bytes(magic + lz4.block.compress(json.dumps(original).encode()))

        settings = {"defaultRouteExternal": "most-recent-space"}
        for _ in range(2):
            result = self.merge(path, settings, fmt="jsonlz4", schema=None)
            self.assertEqual(result.returncode, 0, result.stderr)
            data = path.read_bytes()
            self.assertTrue(data.startswith(magic))
            self.assertEqual(
                json.loads(lz4.block.decompress(data[len(magic) :])),
                {
                    "routes": routes,
                    **settings,
                },
            )

    def test_copilot_generated_config_comments_are_valid_and_preserved(self):
        original = """// User settings belong in settings.json.
// This file is managed automatically.
{
  "firstLaunchAt": "2026-03-11T00:00:00.000Z"
}
"""
        path = self.write(self.home / ".copilot/config.json", original)
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            failures = validation.check_files(self.home)
        self.assertEqual(failures, [])
        self.assertIn(f"ok (parse only; no schema): {path}", output.getvalue())
        self.assertEqual(path.read_text(), original)

        path.write_text(original + "broken {")
        with contextlib.redirect_stdout(io.StringIO()):
            failures = validation.check_files(self.home)
        self.assertEqual(failures, [f"{path}: invalid jsonc syntax"])
        self.assertEqual(path.read_text(), original + "broken {")

    def test_profile_symlink_migrates_and_keeps_project_trust(self):
        settings = {"default_permissions": "workspace-only"}
        original = 'default_permissions = "workspace-only"\n'
        old_profile = self.write(self.root / "store/profile.toml", original)
        old_profile.chmod(0o444)
        profile = self.home / ".codex/example.config.toml"
        profile.parent.mkdir(parents=True)
        profile.symlink_to(old_profile)

        result = self.merge(profile, settings, "toml", "codex")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(profile.is_symlink())
        self.assertEqual(profile.stat().st_mode & 0o777, 0o600)
        self.assertEqual(old_profile.read_text(), original)

        with profile.open("a") as config_file:
            config_file.write('\n[projects."/example/repo"]\ntrust_level = "trusted"\n')
        result = self.merge(profile, settings, "toml", "codex")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            validation.load(profile),
            {
                **settings,
                "projects": {"/example/repo": {"trust_level": "trusted"}},
            },
        )

    def test_invalid_candidate_does_not_replace_symlink(self):
        target = self.write(self.root / "target.json", '{"model":"keep"}')
        link = self.home / "settings.json"
        link.parent.mkdir(parents=True)
        link.symlink_to(target)
        result = self.merge(link, {"model": 12})
        self.assertNotEqual(result.returncode, 0)
        self.assertTrue(link.is_symlink())
        self.assertEqual(target.read_text(), '{"model":"keep"}')
        self.assertFalse(self.state.exists())

    def test_relocated_claude_state_is_validated(self):
        path = self.write(self.home / ".claude/.claude.json", "broken {")
        with contextlib.redirect_stdout(io.StringIO()):
            failures = validation.check_files(self.home)
        self.assertEqual(failures, [f"{path}: invalid json syntax"])

    def test_cleanup_rejects_invalid_config_without_writing(self):
        original = "model=12\nmcp_servers={}"
        path = self.write(self.home / ".codex/config.toml", original)
        for dry_run in [False, True]:
            with self.subTest(dry_run=dry_run), self.assertRaises(ValueError):
                cleanup.Cleanup(self.home, self.state, dry_run).run()
        self.assertEqual(path.read_text(), original)
        self.assertFalse(self.state.exists())

    def test_scan_reports_coverage_missing_and_multiple_failures(self):
        self.write(self.home / ".codex/config.toml", "model = 12")
        self.write(self.home / ".copilot/config.json", "{}")
        self.write(self.home / ".claude/settings.json", '{"model":12}')
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            failures = validation.check_files(self.home)
        self.assertEqual(len(failures), 2)
        self.assertIn("parse only; no schema", output.getvalue())
        self.assertIn("missing:", output.getvalue())
        self.assertFalse(self.state.exists())

    def test_opencode_user_file_and_layer_are_validated_without_writing(self):
        # OpenCode loads the user's own file and then Home Manager's layer; a
        # broken user file fails activation and is left for the user to fix.
        broken = self.write(self.home / ".config/opencode/opencode.jsonc", "broken {")
        layer = self.write(
            self.home / ".config/opencode/home-manager.json", '{"policies": "wrong"}'
        )
        valid = self.write(
            self.home / ".config/opencode/opencode.json",
            # A key from an older release, which the current schema rejects.
            '// a comment\n{"plugins": ["./herdr-opencode"], "plugin": ["old"], "bogus": 1}',
        )
        with contextlib.redirect_stdout(io.StringIO()):
            failures = validation.check_files(self.home)
        self.assertEqual(len(failures), 2)
        self.assertIn(f"{broken}: invalid jsonc syntax", failures)
        self.assertTrue(any(failure.startswith(f"{layer} (opencode)") for failure in failures))
        self.assertFalse(any(failure.startswith(f"{valid}:") for failure in failures))
        self.assertFalse(any(failure.startswith(f"{valid} (") for failure in failures))
        self.assertEqual(broken.read_text(), "broken {")

    def test_schema_uri_cannot_trigger_network_and_errors_hide_values(self):
        validation.validate({"$schema": "https://invalid.example/schema"}, "claude")
        with self.assertRaises(ValueError) as error:
            validation.validate({"model": ["secret-token"]}, "claude")
        self.assertNotIn("secret-token", str(error.exception))
        path = self.write(self.root / "broken.jsonc", '{"secret-token" broken}')
        with self.assertRaises(ValueError) as error:
            validation.load(path, "jsonc")
        self.assertNotIn("secret-token", str(error.exception))

    def test_cli_is_read_only_and_exits_nonzero_for_invalid_settings(self):
        path = self.write(self.home / ".claude/settings.json", '{"model":12}')
        args = [
            sys.executable,
            "-c",
            "from agent_config_validation import main; main()",
            "--home",
            str(self.home),
        ]
        result = subprocess.run(args, capture_output=True, text=True)
        self.assertEqual(result.returncode, 1)
        self.assertIn("expected type string", result.stderr)
        self.assertEqual(path.read_text(), '{"model":12}')
        self.assertFalse(self.state.exists())
        path.write_text('{"model":"keep"}')
        result = subprocess.run(args, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("ok (claude)", result.stdout)


if __name__ == "__main__":
    unittest.main()
