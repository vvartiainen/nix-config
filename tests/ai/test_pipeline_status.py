"""Check the hook that denies pipelines hiding a check's exit status."""

import importlib.util
import json
from pathlib import Path
import subprocess
import sys
import unittest


SCRIPT = (
    Path(__file__).resolve().parents[2] / "nix/modules/home/programs/ai/hooks/pipeline-status.py"
)
spec = importlib.util.spec_from_file_location("pipeline_status", SCRIPT)
status = importlib.util.module_from_spec(spec)
spec.loader.exec_module(status)


class HiddenCheckTests(unittest.TestCase):
    def test_denies_checks_whose_status_a_pipeline_hides(self):
        cases = {
            "python3 -m unittest discover -s tests 2>&1 | tail -5": "python3 unittest",
            "pytest -q | tail -3 && git commit -m x": "pytest",
            "(cd app && npm test) |& grep -v warn": "npm test",
            "FOO=1 timeout 60s cargo test --all | head": "cargo test",
            "git add -A\nnix flake check 2>&1 | tail -20": "nix check",
            "go vet ./... | tee vet.log": "go vet",
            "pytest | tail -5; echo ${PIPESTATUS[0]}": "pytest",
            "git commit -m 'use pipefail' && pytest | tail": "pytest",
            "uv run pytest -q | tail": "uv pytest",
            "nix build .#fixture 2>&1 | tail -20": "nix build",
        }
        for command, check in cases.items():
            with self.subTest(command=command):
                self.assertEqual(status.hidden_check(command), check)

    def test_allows_commands_that_keep_or_do_not_hide_the_status(self):
        commands = [
            "set -o pipefail; pytest | tail -5",
            "cd app && set -euo pipefail && npm test | tail",
            "pytest -q > out.txt; tail out.txt",
            "pytest -q",
            "git log --oneline | head",
            "ls tests | head",
            "grep -r pytest . | head",
            "cat log | pytest-report",
            "pytest; ls | head",
            "echo 'pytest | tail'",
            "python3 -m shop invoice order.json | head",
            "python3 -m shop statement ./test --month 2026-03 | head",
            "echo 'unbalanced",
        ]
        for command in commands:
            with self.subTest(command=command):
                self.assertIsNone(status.hidden_check(command))


class HookProtocolTests(unittest.TestCase):
    def run_hook(self, command):
        event = {"tool_name": "Bash", "tool_input": {"command": command}}
        return subprocess.run(
            [sys.executable, "-I", str(SCRIPT)],
            input=json.dumps(event),
            capture_output=True,
            text=True,
            check=True,
        ).stdout

    def test_denies_with_a_reason(self):
        output = json.loads(self.run_hook("pytest | tail"))["hookSpecificOutput"]
        self.assertEqual(output["hookEventName"], "PreToolUse")
        self.assertEqual(output["permissionDecision"], "deny")
        self.assertIn("pipefail", output["permissionDecisionReason"])

    def test_stays_silent_otherwise(self):
        self.assertEqual(self.run_hook("pytest -q"), "")


class AntigravityProtocolTests(unittest.TestCase):
    # https://antigravity.google/docs/hooks: camelCase input; a PreToolUse
    # hook blocks with exit 0 and {"decision": "deny"}.
    def run_hook(self, command):
        event = {
            "hookEventName": "PreToolUse",
            "toolCall": {"id": "1", "name": "run_command", "args": {"CommandLine": command}},
        }
        return subprocess.run(
            [sys.executable, "-I", str(SCRIPT), "--antigravity"],
            input=json.dumps(event),
            capture_output=True,
            text=True,
            check=True,
        ).stdout

    def test_denies_with_a_reason(self):
        output = json.loads(self.run_hook("pytest | tail"))
        self.assertEqual(output["decision"], "deny")
        self.assertIn("pipefail", output["reason"])

    def test_allows_with_an_empty_decision(self):
        # Empty output counts as a hook failure; {} allows the call.
        self.assertEqual(json.loads(self.run_hook("set -o pipefail; pytest | tail")), {})


if __name__ == "__main__":
    unittest.main()
