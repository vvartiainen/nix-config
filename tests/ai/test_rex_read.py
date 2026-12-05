"""Check that rex-read passes read-only Rex commands and refuses the rest."""

import os
from pathlib import Path
import subprocess
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[2] / "nix/modules/home/programs/rex/rex-read.sh"


class RexReadTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        root = Path(scratch.name)
        # The stub prints its argv and the Rex variables it inherited.
        stub = root / "rex"
        stub.write_text(
            '#!/bin/sh\nprintf "%s\\n" "$@"\n'
            'printf "env=%s,%s,%s\\n" "${REX_SERVER-}" "${REX_CLIENT-}" "${REX_BLOCK-}"\n'
        )
        stub.chmod(0o755)
        self.env = dict(
            os.environ,
            PATH=f"{root}{os.pathsep}{os.environ['PATH']}",
            REX_SERVER="ssh://elsewhere",
            REX_CLIENT="app",
            REX_BLOCK="b1",
        )

    def run_read(self, *args):
        # writeShellApplication adds the same strict mode.
        return subprocess.run(
            ["bash", "-euo", "pipefail", str(SCRIPT), *args],
            env=self.env, capture_output=True, text=True,
        )

    def test_read_only_commands_reach_rex_without_autostart(self):
        for args, forwarded in [
            (["ls", "--json"], ["ls", "--autostart=false", "--json"]),
            (["whoami"], ["whoami", "--autostart=false"]),
            (["capture", "-b", "logs", "--trim"], ["capture", "--autostart=false", "-b", "logs", "--trim"]),
            (["wait", "c2a9", "--for", "30s"], ["wait", "--autostart=false", "c2a9", "--for", "30s"]),
            (["client", "ls", "--json"], ["client", "ls", "--autostart=false", "--json"]),
            (["window", "ls", "-A"], ["window", "ls", "--autostart=false", "-A"]),
            (["block", "ls", "-s", "work", "--short=false"],
             ["block", "ls", "--autostart=false", "-s", "work", "--short=false"]),
            (["block", "inspect", "b1", "--json"], ["block", "inspect", "--autostart=false", "b1", "--json"]),
            (["session", "inspect", "--json"], ["session", "inspect", "--autostart=false", "--json"]),
            (["block", "call", "-b", "b1", "process"],
             ["block", "call", "--autostart=false", "-b", "b1", "process"]),
            (["block", "call", "modes", "--block=b1"],
             ["block", "call", "--autostart=false", "modes", "--block=b1"]),
            (["--version"], ["--version"]),
        ]:
            with self.subTest(args=args):
                result = self.run_read(*args)
                self.assertEqual(result.returncode, 0, result.stderr)
                *argv, env = result.stdout.splitlines()
                self.assertEqual(argv, forwarded)
                # Only the default-target variable survives.
                self.assertEqual(env, "env=,,b1")

    def test_commands_that_act_or_redirect_are_refused(self):
        for args in [
            [],
            ["send", "-b", "b1", "id"],
            ["send-key", "-b", "b1", "enter"],
            ["run", "--", "id"],
            ["new", "work"],
            ["split"],
            ["do", "session.select"],
            ["kill", "work"],
            ["session", "kill", "work"],
            ["block", "send", "id"],
            ["block", "close", "b1"],
            ["block", "capture"],
            ["api", "call"],
            ["events"],
            ["server", "stop"],
            ["block", "call", "write", '{"data":"id\\n"}'],
            ["block", "call", "-b", "b1", "write", '{"data":"id\\n"}', "process"],
            ["block", "call", "process", "{}"],
            ["block", "call", "-b", "b1"],
            ["block", "call", "--json", "process"],
            ["ls", "-S", "ssh://host"],
            ["ls", "--server=ssh://host"],
            ["ls", "-qS", "host"],
            ["capture", "-C", "app"],
            ["capture", "--client", "app"],
            ["ls", "--autostart"],
            ["capture", "--", "-b", "b1"],
            ["--help", "send"],
        ]:
            with self.subTest(args=args):
                result = self.run_read(*args)
                self.assertEqual(result.returncode, 2)
                self.assertEqual(result.stdout, "")
                self.assertIn("rex-read:", result.stderr)


if __name__ == "__main__":
    unittest.main()
