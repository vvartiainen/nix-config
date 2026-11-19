"""Check suite selection and failure propagation without launching applications."""

import fnmatch
import importlib.util
import os
from pathlib import Path
import subprocess
import unittest
from unittest.mock import patch


ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "nix/validation/test-repository.py"
spec = importlib.util.spec_from_file_location("behavior_runner", SCRIPT)
runner = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runner)


class BehaviorRunnerTests(unittest.TestCase):
    def test_fast_mode_does_not_run_runtime_or_schema_suites(self):
        with (
            patch.object(runner.sys, "argv", [str(SCRIPT)]),
            patch.object(runner.subprocess, "run", return_value=subprocess.CompletedProcess([], 0)) as run,
        ):
            self.assertEqual(runner.main(), 0)
        commands = [call.args[0] for call in run.call_args_list]
        self.assertEqual(len(commands), 12)
        self.assertEqual(sum("unittest" in command for command in commands), 11)
        self.assertIn(["node", "tests/desktop/test_mission_control_space.mjs"], commands)
        self.assertFalse(any("test_pi_safehouse.py" in command for command in commands))

    def test_fast_mode_ignores_inherited_runtime_probes(self):
        with (
            patch.object(runner.sys, "argv", [str(SCRIPT)]),
            patch.dict(os.environ, {"AGENT_GIT_RUNTIME": "1"}),
            patch.object(runner.subprocess, "run", return_value=subprocess.CompletedProcess([], 0)) as run,
        ):
            self.assertEqual(runner.main(), 0)
        self.assertFalse(any("AGENT_GIT_RUNTIME" in call.kwargs["env"] for call in run.call_args_list))

    def test_every_test_file_belongs_to_a_suite(self):
        commands = []
        for argv, environ in [
            ([], {}),
            (["--full"], {"AI_PERMISSION_FIXTURE": "fixture.json"}),
            (["--integration"], {name: "/" for name in ("SAFEHOUSE", "PI_SANDBOX_TEST_ROOT", "NVIM_TEST_PLUGINS")}),
        ]:
            with (
                patch.object(runner.sys, "argv", [str(SCRIPT), *argv]),
                patch.object(runner.sys, "platform", "darwin"),
                patch.object(runner.shutil, "which", return_value="/bin/kitty"),
                patch.dict(os.environ, environ),
                patch.object(runner.subprocess, "run", return_value=subprocess.CompletedProcess([], 0)) as run,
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
            # Source files only; generated caches are not tests.
            if path.suffix not in {".py", ".mjs", ".lua"} or path in fixture_only:
                continue
            with self.subTest(path=path.relative_to(ROOT)):
                # unittest discovery skips modules that are not identifiers.
                self.assertTrue(path.suffix != ".py" or path.stem.isidentifier())
                self.assertTrue(covered(path))

    def test_failure_is_nonzero_and_remaining_suites_still_run(self):
        with (
            patch.object(runner.sys, "argv", [str(SCRIPT)]),
            patch.object(runner.subprocess, "run", side_effect=[
                subprocess.CompletedProcess([], 1),
                *[subprocess.CompletedProcess([], 0) for _ in range(11)],
            ]) as run,
        ):
            self.assertEqual(runner.main(), 1)
            self.assertEqual(run.call_count, 12)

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
