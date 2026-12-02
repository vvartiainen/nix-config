"""Check agent hooks and Claude fetch review."""

import importlib.util
import json
from pathlib import Path
import subprocess
import sys
from unittest import mock
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[2] / "nix/modules/home/programs/ai/hooks/agent-hooks.py"
spec = importlib.util.spec_from_file_location("agent_hooks", SCRIPT)
hooks = importlib.util.module_from_spec(spec)
spec.loader.exec_module(hooks)

FETCH_SCRIPT = SCRIPT.parent.parent / "shared/remote-review.py"
fetch_spec = importlib.util.spec_from_file_location("fetch_review", FETCH_SCRIPT)
fetch_review = importlib.util.module_from_spec(fetch_spec)
fetch_spec.loader.exec_module(fetch_review)


class ClaudeFetchTests(unittest.TestCase):
    def setUp(self):
        self.scratch = tempfile.TemporaryDirectory()
        self.addCleanup(self.scratch.cleanup)
        self.cwd = self.scratch.name
        subprocess.run(["git", "init", "-q", self.cwd], check=True)
        for remote in ("origin", "github"):
            subprocess.run(["git", "-C", self.cwd, "remote", "add", remote,
                            "https://example.invalid/synthetic.git"], check=True)

    def test_decisions(self):
        passes = [
            "git fetch", "git fetch origin",
            "git fetch origin feature/x", "git fetch origin feature/profile", "git fetch --prune origin",
            "git fetch --all", "git fetch --multiple origin github",
            "git fetch --prefetch origin github", "git fetch -qvp origin",
            "git fetch --depth 1 origin", "git fetch --depth=1 origin",
            "git fetch 'origin' 'main'", "git fetch -- origin",
            "git fetch origin --prune", "git fetch --prune", "git status",
            "git fetch --recurse-submodules origin",
            "git fetch --no-recurse-submodules origin",
            "git fetch --recurse-submodules=yes origin",
            "git fetch --recurse-submodules=on-demand origin",
            "git fetch --recurse-submodules=no origin",
        ]
        asks = [
            "git fetch origin main:main", "git fetch origin 'main:refs/heads/other'",
            "git fetch --update-head-ok origin", "git fetch --refmap=refs/heads/main:refs/heads/main origin main",
            "git fetch example.invalid:repo.git", "git fetch repos/project.git",
            "git fetch ../x", "git fetch /tmp/x", "git fetch ~/x",
            "git fetch file:/tmp/x", "git fetch file:///x", "git fetch ssh://h/x", "git fetch git@h:x",
            "git fetch --upload-pack=x origin", "git fetch -u x origin",
            "git fetch notaremote", "git fetch --upload-pack x origin",
            "git fetch -ux origin", "git fetch -qvu x origin",
            "git fetch origin --upload-pack=x", "git fetch origin -- --upload-pack=x", "git fetch --multiple origin ../x",
            "git fetch --prefetch origin notaremote", "git fetch --all ../x",
            "git fetch --unknown origin", "git fetch --depth",
            "git fetch --depth= origin", "git fetch origin; git status",
            "git fetch origin | cat", "git fetch $(echo origin)",
            "git fetch $REMOTE", "git fetch origin > /tmp/x",
            "git fetch origin\ngit status", "git fetch 'origin",
            "git -C /tmp fetch origin", "cd /tmp && git fetch origin",
            "GIT_DIR=/tmp git fetch origin", "command git fetch origin",
            "git fetch origin # comment", "git fetch origin feature/*",
        ]
        for expected, commands in ((False, passes), (True, asks)):
            for command in commands:
                with self.subTest(command=command):
                    self.assertEqual(fetch_review.needs_review(command, self.cwd), expected)

    def test_candidate_scope(self):
        passes = [
            "rg fetch README.md",
            "python3 -c 'print(\"fetch\")'",
            "cat /tmp/fetch-result.txt",
            "grep -rn fetch .",
            "git log --grep fetch",
            "grep -r fetch .",
            "cat <<'EOF'\nfetch\nEOF",
        ]
        asks = [
            "git -c x fetch repos/x.git",
            "git -C dir fetch origin",
            "git --git-dir=/tmp/repo fetch origin",
            "env A=1 git fetch repos/x.git",
            "command git fetch origin",
            "exec git fetch origin",
            "cd x && git fetch origin",
            "true; git fetch origin",
            "true | git fetch origin",
            "(git fetch origin)",
            "bash -c 'git fetch x'",
            "git log --grep fetch; git fetch x",
            "git log --grep $(git fetch x)",
            # Deliberately conservative: literal arguments containing both
            # words are ambiguous without a full shell parser.
            "rg 'git fetch' docs/",
        ]
        for expected, commands in ((False, passes), (True, asks)):
            for command in commands:
                with self.subTest(command=command):
                    with mock.patch.object(fetch_review.subprocess, "run") as run:
                        self.assertEqual(fetch_review.needs_review(command, self.cwd), expected)
                    run.assert_not_called()

    def test_tilde_remote_names_ask(self):
        for remote in ("~", "~/x", "~user"):
            subprocess.run(["git", "-C", self.cwd, "config",
                            f"remote.{remote}.url", "https://example.invalid/repo.git"], check=True)
            for prefix in ("git fetch ", "git fetch --\t", "git fetch --multiple origin "):
                with self.subTest(command=prefix + remote):
                    self.assertTrue(fetch_review.needs_review(prefix + remote, self.cwd))

    def test_unusual_whitespace_asks(self):
        for command in ("git\tfetch origin", "git fetch\torigin",
                        "git  fetch origin", "git fetch  origin",
                        "git fetch --\torigin", "git fetch\norigin"):
            with self.subTest(command=command):
                self.assertTrue(fetch_review.needs_review(command, self.cwd))

    def test_pull_decisions(self):
        passes = [
            "git pull", "git pull origin", "git pull origin main",
            "git pull --rebase", "git pull --rebase=merges origin main",
            "git pull --ff-only --prune origin", "git pull -r", "git pull --no-edit origin",
        ]
        asks = [
            "git pull ../x", "git pull notaremote", "git pull origin main:main",
            "git pull --upload-pack=x origin", "git pull -s ours origin",
            "git pull --strategy=ours origin", "git pull -X theirs origin",
            "git pull --rebase=interactive", "git pull --edit origin",
            "git pull origin; git status", "git -C /tmp pull origin",
        ]
        for expected, commands in ((False, passes), (True, asks)):
            for command in commands:
                with self.subTest(command=command):
                    self.assertEqual(fetch_review.needs_review(command, self.cwd), expected)

    def test_repository_code_asks(self):
        hooks_dir = Path(self.cwd) / ".git/hooks"
        hooks_dir.mkdir(exist_ok=True)
        (hooks_dir / "pre-commit.sample").write_text("#!/bin/sh\n")
        self.assertFalse(fetch_review.needs_review("git pull origin", self.cwd))
        hook = hooks_dir / "reference-transaction"
        hook.write_text("#!/bin/sh\n")
        for command in ("git fetch origin", "git pull origin"):
            with self.subTest(command=command):
                self.assertTrue(fetch_review.needs_review(command, self.cwd))
        hook.unlink()
        (Path(self.cwd) / ".git/modules/sub").mkdir(parents=True)
        self.assertTrue(fetch_review.needs_review("git fetch origin", self.cwd))

    def test_configured_hooks_path_asks(self):
        hooks_dir = Path(self.cwd) / "custom-hooks"
        hooks_dir.mkdir()
        (hooks_dir / "post-merge").write_text("#!/bin/sh\n")
        subprocess.run(["git", "-C", self.cwd, "config", "core.hooksPath", str(hooks_dir)], check=True)
        self.assertTrue(fetch_review.needs_review("git pull origin", self.cwd))

    def test_remote_lookup_is_hardened(self):
        hooks_dir = Path(self.cwd) / ".git/hooks"
        outputs = [
            subprocess.CompletedProcess([], 0, "origin\n"),
            subprocess.CompletedProcess([], 0, f"{hooks_dir}\n{Path(self.cwd) / '.git'}\n"),
        ]
        with mock.patch.object(fetch_review.subprocess, "run", side_effect=outputs) as run:
            self.assertFalse(fetch_review.needs_review("git fetch origin", self.cwd, "/pinned/git"))
        self.assertEqual(run.call_args_list[0].args[0],
                         ["/pinned/git", "--no-optional-locks", "-c", "core.fsmonitor=", "remote"])
        for call in run.call_args_list:
            self.assertEqual(call.args[0][:4], ["/pinned/git", "--no-optional-locks", "-c", "core.fsmonitor="])
            self.assertEqual(call.kwargs["env"]["GIT_CONFIG_NOSYSTEM"], "1")
            self.assertFalse(call.kwargs.get("shell", False))

    def test_missing_cwd_and_remote_read_failures_ask(self):
        for cwd in (None, "", self.cwd + "/missing"):
            self.assertTrue(fetch_review.needs_review("git fetch origin", cwd))
        with mock.patch.object(fetch_review.subprocess, "run",
                               side_effect=subprocess.TimeoutExpired("git", 5)):
            self.assertTrue(fetch_review.needs_review("git fetch", self.cwd))
        with tempfile.TemporaryDirectory() as nonrepo:
            self.assertTrue(fetch_review.needs_review("git fetch --all", nonrepo))

    def test_hook_protocol(self):
        for command, expected in (("git fetch origin", None), ("git fetch ../x", "ask")):
            result = subprocess.run([sys.executable, str(FETCH_SCRIPT)],
                                    input=json.dumps({"cwd": self.cwd, "tool_input": {"command": command}}),
                                    text=True, capture_output=True, check=True)
            self.assertEqual(json.loads(result.stdout).get("hookSpecificOutput", {}).get("permissionDecision"), expected)
        result = subprocess.run([sys.executable, str(FETCH_SCRIPT)], input="invalid",
                                text=True, capture_output=True, check=True)
        self.assertEqual(json.loads(result.stdout)["hookSpecificOutput"]["permissionDecision"], "ask")

    def test_codex_deny_mode(self):
        # Codex's prefix rules allow only commands that start with git fetch
        # or git pull; other forms keep Codex's own sandbox and prompts.
        for command, expected in (
            ("git pull origin", None), ("git fetch ../x", "deny"),
            ("git pull origin; rex run -- id", "deny"), ("rg 'git fetch' docs", None),
            ("cd /tmp && git fetch x", "deny"), ("echo $(git fetch x)", "deny"),
            ("git status", None),
        ):
            with self.subTest(command=command):
                result = subprocess.run([sys.executable, str(FETCH_SCRIPT), "git", "deny"],
                                        input=json.dumps({"cwd": self.cwd, "tool_input": {"command": command}}),
                                        text=True, capture_output=True, check=True)
                self.assertEqual(json.loads(result.stdout).get("hookSpecificOutput", {}).get("permissionDecision"), expected)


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
                        ]
                    }
                }
            )
        )
        self.source.write_text('{"hooks": {}}')
        hooks.install(self.source, self.target, CHECK)
        self.assertEqual(json.loads(self.target.read_text()), {"hooks": {"Stop": []}})

    def test_install_creates_missing_parent_and_preserves_flat_foreign_handlers(self):
        self.target = self.target.parent / "nested/settings.json"
        self.source.write_text('{"hooks": {"Stop": [{"hooks": []}]}}')
        hooks.install(self.source, self.target, CHECK)
        foreign = {"type": "command", "command": "foreign-flat-handler"}
        self.target.write_text(json.dumps({"hooks": {"Stop": [foreign]}}))
        hooks.install(self.source, self.target, CHECK)
        self.assertEqual(json.loads(self.target.read_text())["hooks"]["Stop"][0], foreign)

    def test_invalid_source_or_empty_marker_does_not_overwrite_config(self):
        self.target.write_text('{"model": "fixture"}')
        self.source.write_text("invalid JSON")
        for markers, error in (((CHECK,), ValueError), ((), ValueError), (("",), ValueError)):
            with self.assertRaises(error):
                hooks.install(self.source, self.target, *markers)
            self.assertEqual(self.target.read_text(), '{"model": "fixture"}')


if __name__ == "__main__":
    unittest.main()
