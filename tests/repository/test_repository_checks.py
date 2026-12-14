"""Exercise file selection and hook behavior using temporary Git repositories."""

import importlib.util
import io
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from unittest.mock import patch


SCRIPT = Path(__file__).resolve().parents[2] / "nix/validation/check-repository.py"
spec = importlib.util.spec_from_file_location("checks", SCRIPT)
checks = importlib.util.module_from_spec(spec)
spec.loader.exec_module(checks)


class RepositoryChecksTest(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name).resolve() / "repo"
        self.root.mkdir()
        self.git("init", "-q")
        self.git("config", "user.name", "Fixture")
        self.git("config", "user.email", "fixture@example.invalid")
        self.write("tracked.py", "print('before')\n")
        self.write("deleted.sh", "#!/bin/sh\ntrue\n")
        self.write("renamed.py", "print('rename')\n")
        self.write(".gitignore", "ignored.py\n")
        self.commit()

    def git(self, *args):
        return subprocess.check_output(
            ["git", "-c", "core.hooksPath=/dev/null", "-C", str(self.root), *args],
            stderr=subprocess.PIPE,
            text=True,
        ).strip()

    def write(self, name, text):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
        return path

    def commit(self):
        self.git("add", ".")
        self.git("commit", "-qm", "fixture")

    def without_scanner(self):
        """Drop the secret scans; dedicated tests run the real scanner."""
        real = checks.commands
        return patch.object(
            checks,
            "commands",
            lambda *a, **k: (c for c in real(*a, **k) if c[0] != "betterleaks"),
        )

    def hook(self, event, **payload):
        data = {"cwd": str(self.root), **payload}
        with patch.object(checks.sys, "stdin", io.StringIO(json.dumps(data))):
            return checks.hook(event)

    def test_staged_unstaged_untracked_renamed_and_deleted_files(self):
        self.write("tracked.py", "print('after')\n")
        self.write("staged.nix", "{}\n")
        self.git("add", "staged.nix")
        self.write("space and\nnewline.sh", "#!/bin/sh\ntrue\n")
        self.git("mv", "renamed.py", "new-name.py")
        (self.root / "deleted.sh").unlink()
        self.assertEqual(
            checks.selected_files(self.root),
            ["./new-name.py", "./space and\nnewline.sh", "./staged.nix", "./tracked.py"],
        )

    def test_ignored_vendored_secret_and_symlink_files_are_skipped(self):
        for name in (
            "ignored.py",
            "dotfiles/yazi/plugins/vendor.lua",
            "dotfiles/yazi/flavors/vendor.lua",
            ".env",
            ".env.local",
            "private.key",
            "private.pem",
        ):
            self.write(name, "unreadable input\n")
        (self.root / "linked.py").symlink_to(self.root / "tracked.py")
        outside = self.root.parent / "outside"
        outside.mkdir()
        (outside / "external.py").write_text("external\n")
        (self.root / "linked").symlink_to(outside, target_is_directory=True)
        self.assertEqual(checks.selected_files(self.root), [])

    def test_all_includes_unchanged_owned_files(self):
        self.assertIn("./tracked.py", checks.selected_files(self.root, all_files=True))
        self.assertEqual(checks.selected_files(self.root), [])

    def test_staged_change_is_checked_when_worktree_matches_head(self):
        before = (self.root / "tracked.py").read_text()
        self.write("tracked.py", "print('staged') \n")
        self.git("add", "tracked.py")
        self.write("tracked.py", before)
        self.assertEqual(checks.selected_files(self.root), ["./tracked.py"])
        self.assertIn("trailing whitespace", checks.check(self.root))

    def test_whitespace_diagnostics_do_not_echo_source_lines(self):
        token = "ghp_" + "aB3dE5fG7hJ9kL1mN3pQ5rS7tU9vW1xY3zA5"
        self.write("tracked.py", f"token = '{token}' \n")
        self.write("new.txt", f"token = {token} \n")
        with self.without_scanner():
            first = self.hook("stop")
            self.assertEqual(first["decision"], "block")
            response = json.dumps([first, self.hook("stop", stop_hook_active=True)])
        self.assertNotIn(token, response)
        self.assertIn("tracked.py:1: trailing whitespace", response)
        self.assertIn("new.txt:1: trailing whitespace", response)

    def test_unicode_line_separator_cannot_forge_a_diagnostic(self):
        token = "ghp_" + "aB3dE5fG7hJ9kL1mN3pQ5rS7tU9vW1xY3zA5"
        # Plain text, so only Git's whitespace check sees the line.
        self.write("notes.txt", f"x = 1\u2028token:1: {token} \n")
        with self.without_scanner():
            response = json.dumps(self.hook("stop"))
        self.assertNotIn(token, response)
        self.assertIn("notes.txt:1: trailing whitespace", response)

    def test_commands_detect_shebangs_and_keep_formatting_opt_in(self):
        files = ["./tool", "./shell.zsh", "./module.nix", "./helper.py", "./config.lua"]
        self.write("tool", "#!/usr/bin/env bash\ntrue\n")
        self.write("shell.zsh", "#!/bin/zsh\nprint ok\n")
        embedded = self.write("embedded.sh", "# shellcheck shell=bash\nread -r x <<<ok\n")
        self.assertEqual(checks.shell_kind(embedded), "bash")
        for path in files[2:]:
            self.write(path, "\n")
        commands = list(checks.commands(self.root, files))
        self.assertIn(["bash", "-n", "./tool"], commands)
        self.assertIn(["shellcheck", "./tool"], commands)
        self.assertIn(["zsh", "-dfn", "./shell.zsh"], commands)
        self.assertNotIn(["shellcheck", "./shell.zsh"], commands)
        self.assertIn(["statix", "check", "./module.nix"], commands)
        self.assertIn(["deadnix", "--fail", "./module.nix"], commands)
        self.assertFalse(any(c[0] in {"nixfmt", "shfmt", "stylua"} for c in commands))
        formatted = list(checks.commands(self.root, files, formatting=True))
        for tool in ("nixfmt", "shfmt", "stylua"):
            self.assertTrue(any(c[0] == tool for c in formatted))
        self.assertIn(["ruff", "format", "--no-cache", "--check", "./helper.py"], formatted)

    def test_failure_blocks_once_then_reports_without_looping(self):
        with patch.object(checks, "check", return_value="lint failure") as check:
            self.assertEqual(self.hook("stop")["decision"], "block")
            result = self.hook("stop", stop_hook_active=True)
            self.assertEqual(check.call_count, 2)
        self.assertNotIn("decision", result)
        self.assertIn("lint failure", result["systemMessage"])
        self.assertIn("Report the remaining failures", result["systemMessage"])
        with patch.object(checks, "check", return_value="") as check:
            self.assertEqual(self.hook("stop", stop_hook_active=True), {})
            check.assert_called_once()

    def test_git_failure_blocks_once_then_reports_without_looping(self):
        error = subprocess.CalledProcessError(128, "git", stderr=b"broken")
        with patch.object(checks, "check", side_effect=error):
            first = self.hook("stop")
            second = self.hook("stop", stop_hook_active=True)
        self.assertEqual(first["decision"], "block")
        self.assertIn("validation unavailable", first["reason"])
        self.assertNotIn("decision", second)
        self.assertIn("validation unavailable", second["systemMessage"])

    def test_subagents_do_not_run_checks(self):
        with patch.object(checks, "check", return_value="lint failure") as check:
            for payload in ({"agent_id": "child"}, {"agentId": "child"}):
                self.assertEqual(self.hook("stop", **payload), {})
            check.assert_not_called()

    def edit(self, name, **payload):
        file_path = name if name.startswith("/") else str(self.root / name)
        return self.hook(
            "edit", tool_input={"file_path": file_path}, hook_event_name="PostToolUse", **payload
        )

    def test_edit_hook_ignores_files_the_lint_skips(self):
        self.write("ignored.py", "x =1\n")
        self.write("dotfiles/yazi/plugins/vendor.lua", "local x={}\n")
        outside = self.root.parent / "outside.py"
        outside.write_text("x =1\n")
        with patch.object(checks, "run_commands") as run:
            for name in (
                "ignored.py",
                "dotfiles/yazi/plugins/vendor.lua",
                "missing.py",
                str(outside),
            ):
                self.assertEqual(self.edit(name), {}, name)
            self.assertEqual(self.hook("edit", tool_input={}), {})
            run.assert_not_called()

    def test_edit_hook_ignores_paths_through_symlinked_directories(self):
        self.write("real/helper.py", "value= 1\n")
        self.commit()
        (self.root / "link").symlink_to(self.root / "real", target_is_directory=True)
        outside = self.root.parent / "outside" / "subdir"
        outside.mkdir(parents=True)
        (self.root / "away").symlink_to(outside, target_is_directory=True)
        with patch.object(checks, "run_commands") as run:
            self.assertEqual(self.edit("link/helper.py"), {})
            # The real target is outside/tracked.py, not the repository's file.
            self.assertEqual(self.edit("away/../tracked.py"), {})
            run.assert_not_called()
        self.assertEqual((self.root / "real/helper.py").read_text(), "value= 1\n")

    def test_edit_hook_is_scoped_to_the_repository(self):
        other = self.root.parent / "other"
        other.mkdir()
        subprocess.run(["git", "init", "-q", str(other)], check=True)
        (other / "x.py").write_text("x =1\n")
        with patch.object(checks, "run_commands") as run:
            self.assertEqual(self.hook("edit", tool_input={"file_path": str(other / "x.py")}), {})
            run.assert_not_called()
        self.assertEqual((other / "x.py").read_text(), "x =1\n")

    @unittest.skipUnless(shutil.which("ruff"), "ruff must be installed")
    def test_edit_hook_formats_then_lints_and_runs_for_subagents(self):
        self.write("helper.py", "value= 1\n")
        self.assertEqual(self.edit("helper.py", agent_id="child"), {})
        self.assertEqual((self.root / "helper.py").read_text(), "value = 1\n")
        self.write("helper.py", "import os\nvalue = 1\n")
        result = self.hook("edit", tool_input={"path": "helper.py"})
        self.assertEqual(result["decision"], "block")
        self.assertIn("ruff check", result["reason"])
        self.assertIn("helper.py", result["reason"])

    def test_edit_hook_lints_with_the_commands_used_by_check(self):
        self.write("tool", "#!/usr/bin/env bash\ntrue\n")
        seen = []
        with patch.object(
            checks,
            "run_commands",
            side_effect=lambda root, selected, deadline: seen.append(selected) or [],
        ):
            self.assertEqual(self.edit("tool"), {})
        self.assertEqual(seen[0], [["shfmt", "-i", "2", "-w", "./tool"]])
        self.assertEqual(seen[1], list(checks.commands(self.root, ["./tool"])))
        self.assertEqual(checks.format_command(self.root, "./tracked.py")[:2], ["ruff", "format"])
        self.write("notes.md", "text\n")
        self.assertIsNone(checks.format_command(self.root, "./notes.md"))

    def test_changed_markdown_is_link_checked_offline(self):
        self.write("a.md", "a\n")
        self.write("b.md", "b\n")
        commands = list(checks.commands(self.root, ["./a.md", "./b.md", "./tracked.py"]))
        self.assertIn(
            [
                "lychee",
                "--offline",
                "--include-fragments=anchor-only",
                "--no-progress",
                "./a.md",
                "./b.md",
            ],
            commands,
        )
        self.assertFalse(
            any(c[0] == "lychee" for c in checks.commands(self.root, ["./tracked.py"]))
        )

    @unittest.skipUnless(shutil.which("lychee"), "lychee must be installed")
    def test_broken_relative_markdown_link_fails_the_check(self):
        self.write("exists.md", "# Title\n")
        self.write("good.md", "[ok](exists.md#title)\n")
        self.assertEqual(checks.check(self.root), "")
        self.write("bad.md", "[gone](missing.md)\n")
        failure = checks.check(self.root)
        self.assertIn("lychee --offline", failure)
        self.assertIn("missing.md", failure)
        self.git("add", "bad.md")
        self.commit()
        self.write("anchor.md", "[bad](exists.md#nowhere)\n")
        self.assertIn("nowhere", checks.check(self.root))

    def test_secret_scan_covers_the_changed_files(self):
        self.assertIn(
            ["betterleaks", "dir", *checks.SCAN, "./tracked.py"],
            list(checks.commands(self.root, ["./tracked.py"])),
        )
        self.assertEqual([c[:2] for c in checks.commands(self.root, [])], [])

    def test_checkout_modules_do_not_shadow_the_parsers(self):
        # Hooks run outside the agent sandbox; a planted module must not run.
        marker = self.root / "ran"
        for module in ("json", "tomllib"):
            self.write(f"{module}.py", f"open({str(marker)!r}, 'w').close()\n")
        self.write("data.json", "{}\n")
        self.write("data.toml", "a = 1\n")
        checks.run_commands(
            self.root,
            list(checks.lint_commands(self.root, ["./data.json", "./data.toml"])),
            checks.time.monotonic() + 30,
        )
        self.assertFalse(marker.exists())

    @unittest.skipUnless(shutil.which("betterleaks"), "betterleaks must be installed")
    def test_secret_in_a_file_fails_the_check(self):
        token = "ghp_" + "aB3dE5fG7hJ9kL1mN3pQ5rS7tU9vW1xY3zA5"
        self.write("config.txt", f"token = {token}\n")
        failure = checks.check(self.root)
        self.assertIn("betterleaks dir", failure)
        self.assertNotIn(token, failure)

    def test_directory_outside_git_is_ignored(self):
        outside = self.root.parent / "outside"
        outside.mkdir()
        with patch.object(checks, "check") as check:
            self.assertEqual(self.hook("stop", cwd=str(outside)), {})
            check.assert_not_called()

    def test_worktree_uses_same_repository_and_separate_root(self):
        worktree = self.root.parent / "worktree"
        self.git("worktree", "add", "--detach", str(worktree))
        with patch.object(checks, "check", return_value="") as check:
            self.hook("stop", cwd=str(worktree))
            self.assertEqual(check.call_args.args[0], worktree)
        with patch.object(checks.sys, "stdin", io.StringIO(json.dumps({"cwd": str(worktree)}))):
            with patch.object(checks, "check", return_value="failure") as check:
                self.assertEqual(checks.hook("stop", str(self.root))["decision"], "block")

    def test_hook_skips_sessions_in_other_repositories(self):
        other = self.root.parent / "other"
        subprocess.run(["git", "init", "-q", str(other)], check=True)
        for event in ("stop", "edit"):
            data = {"cwd": str(other), "tool_input": {"file_path": str(other / "a.py")}}
            with patch.object(checks.sys, "stdin", io.StringIO(json.dumps(data))):
                with (
                    patch.object(checks, "check", return_value="failure") as check,
                    patch.object(checks, "edit_check", return_value="failure") as edit,
                ):
                    self.assertEqual(checks.hook(event, str(self.root)), {})
                    check.assert_not_called()
                    edit.assert_not_called()

    def test_missing_tools_are_reported_and_other_checks_still_run(self):
        self.write("helper.py", "broken\n")
        success = subprocess.CompletedProcess([], 0, stdout="")
        with (
            patch.object(checks, "selected_files", return_value=["./helper.py"]),
            patch.object(checks.subprocess, "check_output", return_value=b"helper.py\0"),
            patch.object(
                checks.subprocess,
                "run",
                side_effect=[FileNotFoundError("git"), *[success] * 4],
            ) as run,
        ):
            failure = checks.check(self.root)
        self.assertIn("git", failure)
        self.assertEqual(run.call_count, 5)

    def test_untracked_whitespace_errors_are_reported(self):
        self.write("new.md", "trailing space \n")
        with self.without_scanner():
            failure = checks.check(self.root)
        self.assertIn("trailing whitespace", failure)

    def test_clean_untracked_file_passes_whitespace_check(self):
        # Not Markdown, so the result does not depend on lychee being installed.
        self.write("new.txt", "clean\n")
        with self.without_scanner():
            self.assertEqual(checks.check(self.root), "")

    def test_syntax_checks_reject_invalid_data_lua_and_javascript(self):
        for name, source in {
            "broken.json": '{"missing":}',
            "broken.toml": "key = [",
            "broken.lua": "local =",
            "broken.mjs": "const =",
        }.items():
            self.write(name, source)
        failure = checks.check(self.root)
        for name in ("broken.json", "broken.toml", "broken.lua", "broken.mjs"):
            self.assertIn(name, failure)

    def test_behavior_tests_run_for_code_changes_but_not_documentation(self):
        success = subprocess.CompletedProcess([], 0, stdout="")
        for names, expected in [
            (["nix/module.nix"], True),
            (["flake.nix"], True),
            (["justfile"], True),
            (["docs/usage.md"], False),
            (["dotfiles/yazi/plugins/vendor.lua"], False),
        ]:
            with (
                patch.object(checks, "changed_names", return_value=names),
                patch.object(checks, "commands", return_value=iter([])),
                patch.object(checks.subprocess, "run", return_value=success) as run,
            ):
                self.assertEqual(checks.check(self.root, tests=True), "")
                self.assertEqual(run.called, expected)

    def test_deleted_code_still_selects_behavior_tests(self):
        self.write("tests/test_example.py", "pass\n")
        self.commit()
        (self.root / "tests/test_example.py").unlink()
        self.assertEqual(checks.selected_files(self.root), [])
        suite = [checks.sys.executable, "-B", "scripts/behavior-tests.py"]
        real_run = subprocess.run

        def run(command, *args, **kwargs):
            # Git still answers; only the behavior suite is replaced.
            if command == suite:
                return subprocess.CompletedProcess(command, 0, stdout="")
            return real_run(command, *args, **kwargs)

        with (
            self.without_scanner(),
            patch.object(checks.subprocess, "run", side_effect=run) as mock,
        ):
            self.assertEqual(checks.check(self.root, tests=True), "")
        self.assertIn(suite, [call.args[0] for call in mock.call_args_list])

    def test_moving_code_out_of_a_tested_directory_selects_behavior_tests(self):
        self.write("dotfiles/tool.sh", "#!/bin/sh\ntrue\n")
        self.commit()
        before = self.git("rev-parse", "HEAD")
        (self.root / "docs").mkdir()
        self.git("mv", "dotfiles/tool.sh", "docs/tool.sh")
        self.commit()
        self.assertIn("dotfiles/tool.sh", checks.changed_names(self.root, base=before))
        self.assertEqual(checks.selected_files(self.root, base=before), ["./docs/tool.sh"])

    def test_behavior_failure_blocks_stop_and_has_reproducible_command(self):
        with patch.object(checks, "check", return_value="behavior test failed"):
            result = self.hook("stop")
        self.assertEqual(result["decision"], "block")
        self.assertIn("just lint", result["reason"])

    def test_check_is_read_only_and_reports_real_shell_syntax_error(self):
        path = self.write("broken.zsh", "if then\n")
        before = path.read_bytes()
        failure = checks.check(self.root)
        self.assertIn("zsh -dfn", failure)
        self.assertEqual(path.read_bytes(), before)

    @unittest.skipUnless(
        all(shutil.which(tool) for tool in ("nixfmt", "ruff", "shfmt", "stylua", "deadnix")),
        "formatting tools must be installed",
    )
    def test_formatting_checks_use_real_tools_and_never_rewrite_files(self):
        files = {
            "module.nix": "{foo=1;}\n",
            "helper.py": "value= 1\n",
            "config.lua": "local x={}\nreturn x\n",
            "tool.sh": "#!/bin/bash\nif true;then echo ok;fi\n",
        }
        for name, text in files.items():
            self.write(name, text)
        failure = checks.check(self.root, formatting=True)
        for tool in ("nixfmt --check", "ruff format", "shfmt -i", "stylua --check"):
            self.assertIn(tool, failure)
        for name, text in files.items():
            self.assertEqual((self.root / name).read_text(), text)


@unittest.skipUnless(shutil.which("betterleaks"), "betterleaks must be installed")
class PreCommitTest(unittest.TestCase):
    """The Git pre-commit hook runs `check-repository.py --git pre-commit`."""

    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name).resolve()
        subprocess.run(["git", "init", "-q", str(self.root)], check=True)

    def run_hook(self):
        return subprocess.run(
            [checks.sys.executable, "-B", str(SCRIPT), "--git", "pre-commit"],
            cwd=self.root,
            text=True,
            capture_output=True,
            check=False,
        )

    def stage(self, name, text):
        (self.root / name).write_text(text)
        subprocess.run(["git", "-C", str(self.root), "add", name], check=True)

    def test_staged_secret_blocks_and_clean_change_passes(self):
        self.stage("notes.txt", "nothing secret\n")
        self.assertEqual(self.run_hook().returncode, 0)
        token = "ghp_" + "aB3dE5fG7hJ9kL1mN3pQ5rS7tU9vW1xY3zA5"
        self.stage("config.txt", f"token = {token}\n")
        (self.root / "config.txt").write_text("unstaged fix\n")  # the commit still holds it
        result = self.run_hook()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("config.txt", result.stderr)
        self.assertNotIn(token, result.stdout + result.stderr)

    def test_lint_covers_only_staged_files(self):
        (self.root / "unstaged.sh").write_text("#!/bin/sh\nif then\n")
        self.stage("staged.json", '{"ok": true}\n')
        self.assertEqual(self.run_hook().returncode, 0)
        self.stage("broken.json", '{"missing":}')
        result = self.run_hook()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("broken.json", result.stderr)

    def test_lint_reads_the_staged_content_not_the_worktree(self):
        self.stage("broken.json", '{"missing":}')
        (self.root / "broken.json").write_text("{}\n")  # unstaged fix
        self.assertNotEqual(self.run_hook().returncode, 0)
        self.stage("broken.json", "{}\n")
        (self.root / "broken.json").write_text('{"missing":}')  # unstaged breakage
        self.assertEqual(self.run_hook().returncode, 0, self.run_hook().stderr)
        (self.root / "broken.json").unlink()  # unstaged removal
        self.assertEqual(self.run_hook().returncode, 0)


if __name__ == "__main__":
    unittest.main()
