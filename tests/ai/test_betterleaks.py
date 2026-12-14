"""Test the betterleaks wrapper with a fake betterleaks; no real scan."""

import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "nix/modules/home/programs/ai/shared/betterleaks/betterleaks.sh"

# The wrapper runs under a PATH holding only links to the coreutils it uses
# (mktemp, rm, rmdir), as its runtimeInputs provide, plus touch for the fake
# betterleaks. The rest is a shell builtin or an absolute path.
COREUTILS = ("mktemp", "rm", "rmdir", "touch")


def bash():
    """Return the bash on PATH; the test process must have one."""
    path = shutil.which("bash")
    if path is None:
        raise RuntimeError("bash must be on PATH to run the wrapper")
    return path


def coreutils_path(directory):
    """Link the wrapper's coreutils into DIRECTORY and return it as PATH."""
    directory.mkdir()
    for name in COREUTILS:
        path = shutil.which(name)
        if path is None:
            raise RuntimeError(f"{name} from coreutils must be on PATH to run the wrapper")
        (directory / name).symlink_to(Path(path).resolve())
    return str(directory)


class BetterleaksTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        self.out = self.root / "out"
        self.fake = self.root / "betterleaks"
        self.fake.write_text(
            "#!/bin/sh\n"
            f'printf "%s\\n" "$HOME" "${{XDG_CONFIG_HOME:-unset}}" "$*" > "{self.out}"\n'
            'touch "$HOME/cache"\n'
            "exit 3\n"
        )
        self.fake.chmod(0o755)
        self.user_home = self.root / "user"
        self.caches = self.user_home / "Library/Caches"
        self.caches.mkdir(parents=True)
        self.tmp = self.root / "tmp"
        self.tmp.mkdir()
        self.path = coreutils_path(self.root / "bin")

    def run_wrapper(self, **extra):
        env = {
            "PATH": self.path,
            "HOME": str(self.user_home),
            "TMPDIR": str(self.tmp),
            "BETTERLEAKS": str(self.fake),
            **extra,
        }
        return subprocess.run(
            [bash(), "-euo", "pipefail", str(SCRIPT), "dir", "a b"],
            env=env,
            capture_output=True,
            text=True,
        )

    def block_cache(self):
        # Stands in for a sandbox that denies writes under ~/Library/Caches.
        self.caches.chmod(0o555)
        self.addCleanup(self.caches.chmod, 0o755)

    def test_writable_cache_keeps_the_user_home(self):
        result = self.run_wrapper()
        self.assertEqual(result.returncode, 3, result.stderr)
        home, config, args = self.out.read_text().splitlines()
        self.assertEqual(home, str(self.user_home))
        self.assertEqual(config, "unset")
        self.assertEqual(args, "dir a b")
        self.assertEqual(list(self.caches.iterdir()), [])

    def test_blocked_cache_uses_a_throwaway_home_and_keeps_exit_status(self):
        self.block_cache()
        result = self.run_wrapper()
        self.assertEqual(result.returncode, 3, result.stderr)
        home, config, args = self.out.read_text().splitlines()
        self.assertTrue(home.startswith(f"{self.tmp}/betterleaks."))
        self.assertEqual(config, f"{self.user_home}/.config")
        self.assertEqual(args, "dir a b")
        self.assertFalse(os.path.exists(home))
        self.assertEqual(list(self.tmp.iterdir()), [])

    def test_blocked_cache_keeps_an_existing_config_home(self):
        self.block_cache()
        self.run_wrapper(XDG_CONFIG_HOME="/synthetic/config")
        self.assertEqual(self.out.read_text().splitlines()[1], "/synthetic/config")


if __name__ == "__main__":
    unittest.main()
