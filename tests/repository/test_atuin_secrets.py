"""Exercise the atuin-secrets history rewrite with synthetic data."""

import json
import os
from pathlib import Path
import shutil
import stat
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "nix/modules/home/programs/atuin/atuin-secrets.sh"

SECRET = "synthetic-token-2f7c"
OTHER_SECRET = "synthetic-password-9ab1"

# Stand-in for atuin: list the recorded commands, answer a search with the
# recorded lines that contain the term, and accept deletions.
ATUIN = """#!/bin/sh
case "$1" in
  history) cat "$ATUIN_COMMANDS" ;;
  search)
    for arg in "$@"; do term=$arg; done
    case " $* " in
      *" --delete "*) ;;
      *) while IFS= read -r line; do
           case "$line" in *"$term"*) printf '%s\\0' "$line" ;; esac
         done <"$ATUIN_COMMANDS" ;;
    esac
    ;;
esac
"""

# Stand-in for gitleaks: hand over the report the test prepared.
GITLEAKS = """#!/bin/sh
while [ "$#" -gt 0 ]; do
  if [ "$1" = --report-path ]; then
    cp "$GITLEAKS_REPORT" "$2"
    shift
  fi
  shift
done
exit 0
"""

# Real grep, except that the inverse filter fails the way a read error would.
FAILING_FILTER = """#!/bin/sh
case " $* " in
  *" -v "*) printf 'partial output\\n'; exit 2 ;;
esac
exec "$REAL_GREP" "$@"
"""

# grep that cannot read the history at all.
FAILING_GREP = """#!/bin/sh
echo 'grep: simulated read error' >&2
exit 2
"""


def finding(secret, match):
    return {
        "File": "zsh",
        "StartLine": 2,
        "RuleID": "synthetic-rule",
        "Match": match,
        "Secret": secret,
    }


HISTORY = (
    f": 1700000000:0;ls -la\n: 1700000001:0;export API_TOKEN={SECRET}\n: 1700000002:0;git status\n"
)
COMMANDS = f"ls -la\nexport API_TOKEN={SECRET}\ngit status\n"
REDACTED = ": 1700000000:0;ls -la\n: 1700000002:0;git status\n"


class SecretsScriptTest(unittest.TestCase):
    def setUp(self):
        self.temp = Path(tempfile.mkdtemp(prefix="atuin-secrets-test-"))
        self.addCleanup(shutil.rmtree, self.temp, ignore_errors=True)
        self.home = self.temp / "home"
        self.home.mkdir()
        self.stubs = self.temp / "stubs"
        self.stubs.mkdir()
        (self.temp / "tmp").mkdir()
        self.commands = self.temp / "commands"
        self.commands.write_text(COMMANDS)
        self.report = self.temp / "report.json"

    def stub(self, name, source, directory=None):
        path = (directory or self.stubs) / name
        path.write_text(source)
        path.chmod(0o755)
        return path

    def write_history(self, text=HISTORY, mode=0o600, name=".zsh_history"):
        path = self.home / name
        path.write_text(text)
        path.chmod(mode)
        return path

    def write_report(self, findings):
        self.report.write_text(json.dumps(findings))

    def run_script(self, answer="y\n", extra_path=()):
        """Run the script against the stubs with a throwaway home directory."""
        self.stub("atuin", ATUIN)
        self.stub("gitleaks", GITLEAKS)
        search = [str(p) for p in extra_path] + [str(self.stubs)]
        env = dict(
            os.environ,
            HOME=str(self.home),
            TMPDIR=str(self.temp / "tmp"),
            PATH=os.pathsep.join([*search, os.environ.get("PATH", "")]),
            ATUIN_COMMANDS=str(self.commands),
            GITLEAKS_REPORT=str(self.report),
            REAL_GREP=shutil.which("grep"),
        )
        return subprocess.run(
            ["bash", "-euo", "pipefail", str(SCRIPT), "--delete"],
            input=answer,
            capture_output=True,
            text=True,
            env=env,
            check=False,
        )

    def history(self, path=None):
        return (path or self.home / ".zsh_history").read_text()

    def mode(self, path=None):
        return stat.S_IMODE((path or self.home / ".zsh_history").stat().st_mode)

    def test_rewrite_drops_secret_lines_and_keeps_mode(self):
        self.write_history(mode=0o640)
        self.write_report([finding(SECRET, f"export API_TOKEN={SECRET}")])

        result = self.run_script()

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.history(), REDACTED)
        self.assertEqual(self.mode(), 0o640)
        # The replacement is renamed into place, so no staging file is left.
        self.assertEqual(sorted(p.name for p in self.home.glob(".zsh_history.*")), [])

    def test_every_line_matches(self):
        self.write_history(f"{SECRET}\n")
        self.write_report([finding(SECRET, SECRET)])
        result = self.run_script()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.history(), "")

    def test_filter_error_leaves_history_untouched(self):
        self.write_history()
        self.write_report([finding(SECRET, f"export API_TOKEN={SECRET}")])
        failing = self.temp / "failing"
        failing.mkdir()
        self.stub("grep", FAILING_FILTER, failing)

        result = self.run_script(extra_path=[failing])

        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("Could not filter", result.stderr)
        self.assertEqual(self.history(), HISTORY)
        self.assertEqual(self.mode(), 0o600)
        self.assertEqual(sorted(p.name for p in self.home.glob(".zsh_history.*")), [])

    def test_unreadable_history_aborts_before_prompt(self):
        self.write_history()
        self.write_report([finding(SECRET, f"export API_TOKEN={SECRET}")])
        failing = self.temp / "failing"
        failing.mkdir()
        self.stub("grep", FAILING_GREP, failing)

        result = self.run_script(extra_path=[failing])

        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("Could not read", result.stderr)
        self.assertNotIn("Continue?", result.stdout)
        self.assertEqual(self.history(), HISTORY)

    def test_declined_confirmation_changes_nothing(self):
        self.write_history()
        self.write_report([finding(SECRET, f"export API_TOKEN={SECRET}")])

        result = self.run_script(answer="n\n")

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Nothing deleted.", result.stdout)
        self.assertEqual(self.history(), HISTORY)

    def test_empty_secret_never_removes_every_line(self):
        history = f": 1700000000:0;ls -la\n: 1700000001:0;export PW={OTHER_SECRET}\n"
        self.write_history(history)
        self.write_report(
            [finding("", "empty"), finding(OTHER_SECRET, f"export PW={OTHER_SECRET}")]
        )

        result = self.run_script()

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.history(), ": 1700000000:0;ls -la\n")

    def test_symlinked_history_rewrites_its_target(self):
        target = self.write_history(mode=0o600, name="dotfiles-zsh_history")
        (self.home / ".zsh_history").symlink_to(target.name)
        self.write_report([finding(SECRET, f"export API_TOKEN={SECRET}")])

        result = self.run_script()

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue((self.home / ".zsh_history").is_symlink())
        self.assertEqual(self.history(target), REDACTED)
        self.assertEqual(self.mode(target), 0o600)

    def test_report_mode_still_only_lists_findings(self):
        self.write_history()
        self.write_report([finding(SECRET, f"export API_TOKEN={SECRET}")])
        self.stub("atuin", ATUIN)
        self.stub("gitleaks", GITLEAKS)
        env = dict(
            os.environ,
            HOME=str(self.home),
            TMPDIR=str(self.temp / "tmp"),
            PATH=os.pathsep.join([str(self.stubs), os.environ.get("PATH", "")]),
            ATUIN_COMMANDS=str(self.commands),
            GITLEAKS_REPORT=str(self.report),
        )

        result = subprocess.run(
            ["bash", "-euo", "pipefail", str(SCRIPT)],
            input="",
            capture_output=True,
            text=True,
            env=env,
            check=False,
        )

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("1 finding(s).", result.stdout)
        self.assertNotIn(SECRET, result.stdout + result.stderr)
        self.assertEqual(self.history(), HISTORY)


if __name__ == "__main__":
    unittest.main()
