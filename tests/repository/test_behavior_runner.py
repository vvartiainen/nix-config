"""Check suite selection and failure propagation without launching applications."""

from contextlib import redirect_stdout
import fnmatch
import importlib.util
import io
import os
from pathlib import Path
import subprocess
import unittest
from unittest.mock import patch


ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts/behavior-tests.py"
spec = importlib.util.spec_from_file_location("behavior_runner", SCRIPT)
runner = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runner)


class BehaviorRunnerTests(unittest.TestCase):
    def test_fast_mode_does_not_run_runtime_or_schema_suites(self):
        with (
            patch.object(runner.sys, "argv", [str(SCRIPT)]),
            patch.object(
                runner.subprocess, "run", return_value=subprocess.CompletedProcess([], 0)
            ) as run,
        ):
            self.assertEqual(runner.main(), 0)
        commands = [call.args[0] for call in run.call_args_list]
        # One unittest command per fast pattern, plus the Node checks.
        patterns = sum(len(names) for names in runner.FAST.values())
        self.assertEqual(sum("unittest" in command for command in commands), patterns)
        self.assertEqual(len(commands), patterns + 5)
        self.assertIn(["node", "tests/darwin/test_t3_picker.mjs"], commands)
        self.assertIn(["node", "tests/darwin/test_ai_chat.mjs"], commands)
        self.assertTrue(any("test_codex_worktree.py" in command for command in commands))
        self.assertIn(["node", "tests/yabai/test_mission_control_space.mjs"], commands)
        self.assertIn(["node", "tests/zen/test_zen_tab_shortcuts.mjs"], commands)
        self.assertIn(["node", "tests/repository/test_agent_extensions.mjs"], commands)
        self.assertFalse(any("test_pi_safehouse.py" in command for command in commands))

    def test_every_test_file_belongs_to_a_suite(self):
        commands = []
        for argv, environ in [
            ([], {}),
            (["--full"], {"AI_PERMISSION_FIXTURE": "fixture.json"}),
            (
                ["--integration"],
                {name: "/" for name in ("SAFEHOUSE", "PI_SANDBOX_TEST_ROOT", "NVIM_TEST_PLUGINS")},
            ),
        ]:
            with (
                patch.object(runner.sys, "argv", [str(SCRIPT), *argv]),
                patch.object(runner.sys, "platform", "darwin"),
                patch.object(runner.shutil, "which", return_value="/bin/kitty"),
                patch.dict(os.environ, environ),
                patch.object(
                    runner.subprocess, "run", return_value=subprocess.CompletedProcess([], 0)
                ) as run,
            ):
                self.assertEqual(runner.main(), 0)
            commands += [call.args[0] for call in run.call_args_list]

        def covered(path):
            relative = path.relative_to(ROOT).as_posix()
            for command in commands:
                if any(relative in arg for arg in command):
                    return True
                if "discover" in command:
                    directory = command[command.index("-s") + 1]
                    pattern = command[command.index("-p") + 1]
                    if path.parent == ROOT / directory and fnmatch.fnmatch(path.name, pattern):
                        return True
            return False

        # The Pi extension check runs inside the permission fixture build.
        fixture_only = {ROOT / "tests/ai/test_pi_permissions.mjs"}
        for path in sorted((ROOT / "tests").rglob("test*")):
            if path.suffix not in {".py", ".mjs", ".lua"} or path in fixture_only:
                continue
            with self.subTest(path=path.relative_to(ROOT)):
                # unittest discovery skips modules that are not identifiers.
                self.assertTrue(path.suffix != ".py" or path.stem.isidentifier())
                self.assertTrue(covered(path))

    def test_failure_is_nonzero_and_remaining_suites_still_run(self):
        def run(command, **kwargs):
            return subprocess.CompletedProcess(command, int("tests/repository" in command))

        with (
            patch.object(runner.sys, "argv", [str(SCRIPT)]),
            patch.object(
                runner.subprocess, "run", return_value=subprocess.CompletedProcess([], 0)
            ) as passing,
        ):
            self.assertEqual(runner.main(), 0)
        with (
            patch.object(runner.sys, "argv", [str(SCRIPT)]),
            patch.object(runner.subprocess, "run", side_effect=run) as failing,
        ):
            self.assertEqual(runner.main(), 1)
        self.assertEqual(failing.call_count, passing.call_count)

    def test_skips_are_summarized_without_failing(self):
        skips = (
            "test_a (ai.test_x.Class.test_a) ... skipped 'macOS: Seatbelt profile'\n"
            "test_b (ai.test_x.Class.test_b) ... skipped 'macOS: native service'\n"
            "test_c (darwin.test_y.Class.test_c) ... skipped 'macOS: native service'\n"
            "test_d (darwin.test_y.Class.test_d) ... ok\n"
            # repr() switches quotes for a reason holding a single quote.
            'test_e (ai.test_x.Class.test_e) [case] ... skipped "macOS: the app\'s \\\\ spool"\n'
        )

        def run(command, **kwargs):
            output = skips if "test_agent_audit.py" in command else ""
            return subprocess.CompletedProcess(command, 0, stdout=output)

        with_skips = io.StringIO()
        with (
            patch.object(runner.sys, "argv", [str(SCRIPT)]),
            patch.object(runner.subprocess, "run", side_effect=run),
            redirect_stdout(with_skips),
        ):
            self.assertEqual(runner.main(), 0)
        lines = with_skips.getvalue().splitlines()
        summary = lines[lines.index(f"Skipped 4 tests on {runner.sys.platform}:") + 1 :]
        self.assertEqual(
            summary,
            [
                "  1x macOS: Seatbelt profile",
                "  2x macOS: native service",
                "  1x macOS: the app's \\ spool",
            ],
        )

        without_skips = io.StringIO()
        with (
            patch.object(runner.sys, "argv", [str(SCRIPT)]),
            patch.object(
                runner.subprocess,
                "run",
                return_value=subprocess.CompletedProcess(
                    [], 0, stdout="test_a (m.C.test_a) ... ok\n"
                ),
            ),
            redirect_stdout(without_skips),
        ):
            self.assertEqual(runner.main(), 0)
        self.assertNotIn("Skipped", without_skips.getvalue())

    def test_full_mode_without_fixture_fails_instead_of_skipping_policy(self):
        with (
            patch.object(runner.sys, "argv", [str(SCRIPT), "--full"]),
            patch.dict(os.environ, {}, clear=True),
            patch.object(runner.subprocess, "run") as run,
            self.assertRaises(SystemExit) as error,
        ):
            runner.main()
        self.assertEqual(error.exception.code, 2)
        run.assert_not_called()


if __name__ == "__main__":
    unittest.main()
