"""Check when dev-shell.sh evaluates the flake, with a stub Nix."""

import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[2] / "scripts/dev-shell.sh"
# Logs each call. Recording a shell links the profile, as Nix does.
NIX = """#!/bin/sh
echo "$*" >>"$NIX_LOG"
if [ "$1" = print-dev-env ]; then ln -s "$NIX_STORE_PATH" "$6"; exit; fi
while [ "$1" != --command ]; do shift; done
shift
exec "$@"
"""


class DevShellTest(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name).resolve()
        self.log = self.root / "log"
        self.store = self.root / "store-path"
        self.store.touch()
        nix = self.root / "bin/nix"
        nix.parent.mkdir()
        nix.write_text(NIX)
        nix.chmod(0o755)
        self.cache = self.root / "cache"

    def checkout(self, name, lock="{}"):
        root = self.root / name
        for path, text in (
            ("flake.nix", "{ }"),
            ("flake.lock", lock),
            ("nix/dev-shell.nix", "{ }"),
            ("nix/validation/python.nix", "{ }"),
        ):
            (root / path).parent.mkdir(parents=True, exist_ok=True)
            (root / path).write_text(text)
        (root / "scripts").mkdir()
        shutil.copy(SCRIPT, root / "scripts")
        return root

    def nix_calls(self, checkout, **env):
        """Run a command through the script and return the Nix calls it made."""
        self.log.write_text("")
        result = subprocess.run(
            [checkout / "scripts/dev-shell.sh", "sh", "-c", 'echo "$1"', "sh", "two words"],
            env={
                **{k: v for k, v in os.environ.items() if k != "NIX_CONFIG_DEV_ROOT"},
                "PATH": f"{self.root / 'bin'}{os.pathsep}{os.environ['PATH']}",
                "XDG_CACHE_HOME": str(self.cache),
                "NIX_LOG": str(self.log),
                "NIX_STORE_PATH": str(self.store),
                **env,
            },
            text=True,
            capture_output=True,
            check=True,
        )
        self.assertEqual(result.stdout, "two words\n")
        return [line.split()[0] for line in self.log.read_text().splitlines()]

    def test_checkouts_share_a_shell_until_its_files_change(self):
        first = self.checkout("first")
        self.assertEqual(self.nix_calls(first), ["print-dev-env", "develop"])
        self.assertEqual(self.nix_calls(first), ["develop"])
        (first / "README.md").write_text("unrelated edit")
        self.assertEqual(self.nix_calls(first), ["develop"])
        self.assertEqual(self.nix_calls(self.checkout("second")), ["develop"])

        updated = self.checkout("updated", lock='{"version": 7}')
        self.assertEqual(self.nix_calls(updated), ["print-dev-env", "develop"])
        (first / "nix/validation/python.nix").write_text("{ changed = true; }")
        self.assertEqual(self.nix_calls(first), ["print-dev-env", "develop"])

    def test_an_active_shell_runs_the_command_directly(self):
        checkout = self.checkout("active")
        self.assertEqual(self.nix_calls(checkout, NIX_CONFIG_DEV_ROOT=str(checkout)), [])
        other = str(self.root / "other")
        self.assertIn("develop", self.nix_calls(checkout, NIX_CONFIG_DEV_ROOT=other))

    def test_an_unwritable_cache_evaluates_the_flake(self):
        self.cache.write_text("not a directory")
        self.assertEqual(self.nix_calls(self.checkout("unwritable")), ["develop"])


if __name__ == "__main__":
    unittest.main()
