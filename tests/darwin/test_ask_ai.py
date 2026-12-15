"""Exercise the Vicinae command without provider logins or network calls."""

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
        paste = commands / "pbpaste"
        paste.write_text('#!/bin/sh\ncat "$HOME/clipboard"\n')
        paste.chmod(0o755)
        for name in ("pi", "claude", "codex"):
            command = commands / name
            command.write_text(
                '#!/bin/sh\npwd > "$HOME/workdir"\n'
                'printf "%s\\n" "${0##*/}" "$@" > "$HOME/args"\n'
                'echo diagnostics >&2\ncat\nexit "$STATUS"\n'
            )
            command.chmod(0o755)

    def ask(self, question="", provider="", status=0, mode="ask"):
        return subprocess.run(
            ["/bin/sh", SCRIPT, mode, provider],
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

    def test_routes_literal_questions_and_cleans_up(self):
        question = "--help @file $(echo hello)\n'quoted'"
        for provider, command, flag in (
            ("", "pi", "--no-tools"),
            ("DeepSeek", "pi", "--no-session"),
            ("Claude", "claude", "--no-session-persistence"),
            ("codex", "codex", "--ephemeral"),
        ):
            with self.subTest(provider=provider):
                result = self.ask(question, provider)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(result.stdout, question + "\n")
                args = (self.home / "args").read_text().splitlines()
                self.assertEqual(args[0], command)
                self.assertIn(flag, args)
                self.assertNotIn("--model", args)
                self.assertNotIn(question, args)
                self.assertFalse(Path((self.home / "workdir").read_text().strip()).exists())

    def test_rejects_invalid_input_before_contacting_provider(self):
        for args in ((), ("  ",), ("question", "unknown")):
            self.assertEqual(self.ask(*args).returncode, 2)
        self.assertFalse((self.home / "args").exists())

    def test_codex_failure_is_visible(self):
        result = self.ask("question", "codex", status=7)
        self.assertEqual(result.returncode, 7)
        self.assertIn("diagnostics", result.stderr)

    def test_summarize_clipboard(self):
        clipboard = self.home / "clipboard"
        clipboard.write_text(" \n\t")
        self.assertEqual(self.ask(mode="summarize").returncode, 2)
        self.assertFalse((self.home / "args").exists())

        text = "Päätös: $(echo hello)\n@file --help\n" + "long paragraph " * 10000
        clipboard.write_text(text)
        for provider, command in (("", "pi"), ("Claude", "claude"), ("codex", "codex")):
            result = self.ask(provider=provider, mode="summarize")
            self.assertEqual(result.returncode, 0, result.stderr)
            prompt, source = result.stdout.split("\n\n", 1)
            self.assertIn("Summarize", prompt)
            self.assertEqual(source, text + "\n")
            self.assertEqual((self.home / "args").read_text().splitlines()[0], command)
            self.assertEqual(clipboard.read_text(), text)

    def test_explicit_models(self):
        for selection, expected in (
            ("deepseek/deepseek-flash", "deepseek/deepseek-flash"),
            ("claude/claude-sonnet-5-5", "claude-sonnet-5-5"),
            ("codex/gpt-6.3-astra", "gpt-6.3-astra"),
        ):
            result = self.ask("hello", selection)
            self.assertEqual(result.returncode, 0, result.stderr)
            args = (self.home / "args").read_text().splitlines()
            self.assertEqual(args[args.index("--model") + 1], expected)
