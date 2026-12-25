"""Exercise the Vicinae provider router without logins or network calls."""

import os
from pathlib import Path
import subprocess
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[2] / "dotfiles/vicinae/ai.sh"


class AskAITests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.home = Path(scratch.name)
        commands = self.home / ".local/bin"
        commands.mkdir(parents=True)
        for name in ("pi", "claude", "codex"):
            command = commands / name
            command.write_text(
                '#!/bin/sh\npwd > "$HOME/workdir"\n'
                'printf "%s\\n" "${0##*/}" "$@" > "$HOME/args"\n'
                'echo diagnostics >&2\ncat\nexit "$STATUS"\n'
            )
            command.chmod(0o755)

    def ask(self, question="", provider="", status=0):
        argv = ["/bin/sh", SCRIPT]
        if provider is not None:
            argv.append(provider)
        return subprocess.run(
            argv,
            input=question,
            env={
                **os.environ,
                "HOME": str(self.home),
                "STATUS": str(status),
                "PATH": f"{self.home}/.local/bin:/usr/bin:/bin",
            },
            capture_output=True,
            text=True,
            check=False,
        )

    def test_routes_literal_stdin_and_cleans_up(self):
        question = "--help @file $(echo hello)\n'quoted'"
        for provider in ("", None, "DeepSeek", "Claude", "codex"):
            with self.subTest(provider=provider):
                result = self.ask(question, provider)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(result.stdout, question + "\n")
                args = (self.home / "args").read_text().splitlines()
                self.assertIn(args[0], ("pi", "claude", "codex"))
                self.assertNotIn("--model", args)
                self.assertNotIn(question, args)
                self.assertFalse(Path((self.home / "workdir").read_text().strip()).exists())

    def test_provider_flags(self):
        for provider, command, required, forbidden in (
            (
                "",
                "pi",
                (
                    "--mode",
                    "json",
                    "--no-session",
                    "--no-tools",
                    "--no-extensions",
                    "--no-mcp",
                    "--no-context-files",
                ),
                ("--print",),
            ),
            (
                "Claude",
                "claude",
                (
                    "--print",
                    "--no-session-persistence",
                    "--tools",
                    "--strict-mcp-config",
                    "--output-format",
                    "stream-json",
                    "--verbose",
                    "--include-partial-messages",
                ),
                (),
            ),
            (
                "codex",
                "codex",
                ("exec", "--ephemeral", "--skip-git-repo-check", "--sandbox", "read-only"),
                ("--output-format", "stream-json"),
            ),
        ):
            with self.subTest(provider=provider):
                result = self.ask("hello", provider)
                self.assertEqual(result.returncode, 0, result.stderr)
                args = (self.home / "args").read_text().splitlines()
                self.assertEqual(args[0], command)
                for flag in required:
                    self.assertIn(flag, args)
                for flag in forbidden:
                    self.assertNotIn(flag, args)
                if command == "pi":
                    self.assertEqual(args[args.index("--mode") + 1], "json")
                if command == "claude":
                    self.assertEqual(args[args.index("--output-format") + 1], "stream-json")
                    self.assertEqual(args[args.index("--tools") + 1], "")

    def test_rejects_empty_input_before_contacting_provider(self):
        for provider in ("", "claude", "codex"):
            for question in ("", " \n\t"):
                with self.subTest(provider=provider, question=question):
                    result = self.ask(question, provider)
                    self.assertEqual(result.returncode, 2)
                    self.assertIn("Enter a question.", result.stderr)
                    self.assertFalse((self.home / "args").exists())

    def test_rejects_unknown_provider_before_contacting_provider(self):
        for provider in ("unknown", "unknown/model"):
            with self.subTest(provider=provider):
                result = self.ask("question", provider)
                self.assertEqual(result.returncode, 2)
                self.assertIn("Choose deepseek, claude or codex.", result.stderr)
                self.assertFalse((self.home / "args").exists())

    def test_codex_failure_is_visible(self):
        result = self.ask("question", "codex", status=7)
        self.assertEqual(result.returncode, 7)
        self.assertIn("diagnostics", result.stderr)

    def test_explicit_models(self):
        for selection, expected in (
            ("deepseek/deepseek-flash", "deepseek/deepseek-flash"),
            ("claude/claude-sonnet-5-5", "claude-sonnet-5-5"),
            ("codex/gpt-6.3-astra", "gpt-6.3-astra"),
        ):
            with self.subTest(selection=selection):
                result = self.ask("hello", selection)
                self.assertEqual(result.returncode, 0, result.stderr)
                args = (self.home / "args").read_text().splitlines()
                self.assertEqual(args[args.index("--model") + 1], expected)
