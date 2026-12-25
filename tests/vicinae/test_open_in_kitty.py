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
                result.stdout.splitlines(),
                ["-na", "kitty", "--args", "--session=none", "--directory", str(folder)],
            )

    def test_rejects_non_directories(self):
        for path in ("", ".", str(SCRIPT), str(self.home / "missing")):
            self.assertEqual(self.launch(path).returncode, 1)
