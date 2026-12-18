"""Exercise the launcher with a real linked worktree and a stub Codex CLI."""

import os
from pathlib import Path
import subprocess
import tempfile
import unittest


LAUNCHER = (
    Path(__file__).resolve().parents[2]
    / "nix/modules/home/programs/ai/clients/codex/codex-worktree.sh"
)
COMMAND = LAUNCHER.with_name("codex-command.zsh")


class CodexWorktreeTests(unittest.TestCase):
    def test_new_and_existing_worktrees_get_exact_writable_roots(self):
        with tempfile.TemporaryDirectory() as scratch:
            root = Path(scratch).resolve()
            repo = root / "main repo"
            repo.mkdir()
            codex = root / "codex"
            codex.write_text('#!/bin/sh\nprintf "%s\\n" "$PWD" "$@"\n')
            codex.chmod(0o755)
            launcher = root / "codex-worktree"
            launcher.write_text('#!/bin/sh\nexec bash "$TEST_WORKTREE_LAUNCHER" "$@"\n')
            launcher.chmod(0o755)
            env = dict(
                os.environ,
                PATH=f"{root}{os.pathsep}{os.environ['PATH']}",
                HOME=str(root / "agent home"),
                XDG_STATE_HOME=str(root / "agent state"),
                GIT_CONFIG_GLOBAL=os.devnull,
                GIT_CONFIG_NOSYSTEM="1",
                TEST_WORKTREE_LAUNCHER=str(LAUNCHER),
            )

            def run(cwd, *args):
                return subprocess.run(
                    args,
                    cwd=cwd,
                    env=env,
                    check=True,
                    capture_output=True,
                    text=True,
                ).stdout.splitlines()

            run(repo, "git", "init", "-q")
            fixtures = [".pi/extensions/check.ts", ".codex/hooks.json", "test.key", "test.pem"]
            for name in fixtures:
                (repo / name).parent.mkdir(exist_ok=True, parents=True)
                (repo / name).write_text("fixture")
            run(repo, "git", "add", *fixtures)
            run(
                repo,
                "git",
                "-c",
                "user.name=Fixture",
                "-c",
                "user.email=fixture@example.invalid",
                "commit",
                "--allow-empty",
                "-qm",
                "fixture",
            )
            args = ["exec", "-p", "host-sockets", "prompt with spaces"]
            checkout, *forwarded = run(repo, "bash", str(LAUNCHER), *args)
            self.assertEqual(Path(checkout).parent, root / "agent home/.codex/worktrees")
            for name in fixtures:
                self.assertEqual((Path(checkout) / name).read_text(), "fixture")
            [git_dir] = run(checkout, "git", "rev-parse", "--absolute-git-dir")
            self.assertEqual(
                forwarded, ["--add-dir", git_dir, "--add-dir", str(repo / ".git"), *args]
            )
            self.assertEqual(
                run(checkout, "bash", str(LAUNCHER), "--existing", *args),
                [checkout, *forwarded],
            )

            def wrapped(cwd, *args):
                return run(
                    cwd,
                    "zsh",
                    "-fc",
                    'source "$1"; shift; codex "$@"',
                    "zsh",
                    str(COMMAND),
                    *args,
                )

            self.assertEqual(
                wrapped(repo, "exec", "--", "--worktree"), [str(repo), "exec", "--", "--worktree"]
            )
            self.assertEqual(
                wrapped(repo, "--worktree", "--help"), [str(repo), "--worktree", "--help"]
            )
            self.assertEqual(
                wrapped(checkout, "--worktree", "--existing", *args), [checkout, *forwarded]
            )

            grants = forwarded[:4]
            self.assertEqual(wrapped(checkout), [checkout, *grants])
            self.assertEqual(wrapped(checkout, *args), [checkout, *forwarded])
            self.assertEqual(
                wrapped(checkout, "--", "--worktree"), [checkout, *grants, "--", "--worktree"]
            )
            self.assertEqual(wrapped(checkout, "--help"), [checkout, "--help"])
            remote = ["--remote", "unix:///tmp/codex-test.sock"]
            self.assertEqual(wrapped(checkout, *remote), [checkout, *remote])
            subdirectory = Path(checkout) / "nested"
            subdirectory.mkdir()
            self.assertEqual(wrapped(subdirectory), [str(subdirectory), *grants])
            for location in (["-C", checkout], [f"--cd={checkout}"], [f"-C{checkout}"]):
                self.assertEqual(wrapped(root, *location), [str(root), *grants, *location])
            self.assertEqual(wrapped(checkout, "-C", str(repo)), [checkout, "-C", str(repo)])
            self.assertEqual(wrapped(repo), [str(repo)])
            self.assertEqual(wrapped(root), [str(root)])

            interactive, *forwarded = wrapped(repo, "--worktree")
            self.assertEqual(Path(interactive).parent, Path(checkout).parent)
            [git_dir] = run(interactive, "git", "rev-parse", "--absolute-git-dir")
            self.assertEqual(forwarded, ["--add-dir", git_dir, "--add-dir", str(repo / ".git")])

            second, *forwarded = wrapped(root, "exec", "--worktree", "-C", str(repo), *args[1:])
            self.assertNotEqual(second, checkout)
            [git_dir] = run(second, "git", "rev-parse", "--absolute-git-dir")
            self.assertEqual(
                forwarded, ["--add-dir", git_dir, "--add-dir", str(repo / ".git"), *args]
            )
