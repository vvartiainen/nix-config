"""Check clipboard paths without reading the pasteboard or opening a GUI."""

import os
from pathlib import Path
import subprocess
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[2] / "dotfiles/vicinae/scripts/open-in-kitty.sh"


class OpenInKittyTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.home = Path(scratch.name)
        for name, value in (("pbpaste", '"$CLIPBOARD"'), ("open", '"$@"')):
            command = self.home / name
            command.write_text(f"#!/bin/sh\nprintf '%s\\n' {value}\n")
            command.chmod(0o755)

    def launch(self, path):
        return subprocess.run(
            ["/bin/sh", SCRIPT],
            env={**os.environ, "HOME": str(self.home), "PATH": str(self.home), "CLIPBOARD": path},
            capture_output=True,
            text=True,
            check=False,
        )

    def test_opens_directory_as_one_literal_argument(self):
        folder = self.home / "a worktree ' $(echo hello)"
        folder.mkdir()
        for path in (str(folder), f"~/{folder.name}"):
            result = self.launch(path)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(
                result.stdout.splitlines(), ["-na", "kitty", "--args", "--directory", str(folder)]
            )

    def test_rejects_non_directories(self):
        for path in ("", ".", str(SCRIPT), str(self.home / "missing")):
            self.assertEqual(self.launch(path).returncode, 1)

    def test_t3_picker(self):
        picker = SCRIPT.with_name("open-t3-in-kitty.sh")
        chooser = self.home / "osascript"
        chooser.write_text('#!/bin/sh\nif [ "$CANCEL" = no ]; then echo "$3"; fi\n')
        chooser.chmod(0o755)

        def launch(cancel="no"):
            return subprocess.run(
                ["/bin/bash", picker],
                env={
                    **os.environ,
                    "HOME": str(self.home),
                    "PATH": f"{self.home}:/usr/bin:/bin",
                    "CANCEL": cancel,
                },
                text=True,
                capture_output=True,
                check=False,
            )

        self.assertEqual(launch().returncode, 1)
        root = self.home / ".t3/worktrees"
        (root / "alpha/t3-1").mkdir(parents=True)
        target = root / "beta project/t3-2"
        target.mkdir(parents=True)
        subprocess.run(["git", "init", "-q", "-b", "feature/test", target], check=True)
        result = launch()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            result.stdout.splitlines(), ["-na", "kitty", "--args", "--directory", str(target)]
        )
        cancelled = launch("yes")
        self.assertEqual(cancelled.returncode, 0)
        self.assertEqual(cancelled.stdout, "")
