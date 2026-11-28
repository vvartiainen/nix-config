import os
from pathlib import Path
import runpy
import shutil
import subprocess
import tempfile
import unittest
from unittest.mock import patch


ROOT = Path(__file__).resolve().parents[2]
MODULE = runpy.run_path(
    str(ROOT / "nix/modules/home/programs/ai/agent-tools/review-worktree/review-worktree.py")
)


class WorktreeReviewTests(unittest.TestCase):
    def test_launch_uses_a_new_os_window_and_passes_the_exact_checkout(self):
        worktree = Path("/tmp/work tree [test]; example")
        launch = MODULE["launch"]
        with (
            patch.dict(launch.__globals__, {"kitty_target": lambda: "unix:/tmp/test-kitty"}),
            patch("os.access", return_value=True),
            patch("subprocess.run") as run,
        ):
            run.return_value.returncode = 0
            self.assertEqual(
                launch(worktree, "base", "/git", "/lazygit", "/config", "/renderer", "/delta"), 0
            )

        args = run.call_args.args[0]
        self.assertIn("--type=os-window", args)
        self.assertIn("--cwd=/", args)
        self.assertEqual(args[-5:], ["/renderer", "/delta", "--view", str(worktree), "--base=base"])
        self.assertEqual(run.call_args.kwargs, {"cwd": "/", "check": False})

    def test_clean_detached_checkout_starts_on_commits_and_dirty_checkout_on_files(self):
        git_env = {**os.environ, "GIT_CONFIG_GLOBAL": os.devnull, "GIT_CONFIG_NOSYSTEM": "1"}
        real_run = subprocess.run

        def git(worktree, *args):
            result = real_run(
                ["git", "-C", worktree, *args],
                env=git_env,
                check=True,
                capture_output=True,
                text=True,
            )
            return result.stdout.strip()

        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp).resolve()
            worktree = root / "agent checkout"
            git(root, "init")
            git(
                root,
                "-c",
                "user.email=test@example.invalid",
                "-c",
                "user.name=Test",
                "commit",
                "--allow-empty",
                "-m",
                "base",
            )
            base = git(root, "rev-parse", "HEAD")
            git(root, "worktree", "add", "--detach", worktree)
            git(
                worktree,
                "-c",
                "user.email=test@example.invalid",
                "-c",
                "user.name=Test",
                "commit",
                "--allow-empty",
                "-m",
                "agent change",
            )
            marker = root / "fsmonitor-ran"
            monitor = root / "monitor"
            monitor.write_text(f'#!/bin/sh\ntouch "{marker}"\n')
            monitor.chmod(0o700)
            git(root, "config", "core.fsmonitor", str(monitor))
            binary = Path(shutil.which("git")).resolve()
            lazygit = root / "test-lazygit"
            views = []

            def capture_view(command, **kwargs):
                if command[0] == lazygit:
                    # Exercise LazyGit's repo discovery, including the Git child
                    # process spawned by --show-superproject-working-tree.
                    probe = real_run(
                        [
                            binary,
                            "rev-parse",
                            "--path-format=absolute",
                            "--show-toplevel",
                            "--absolute-git-dir",
                            "--git-common-dir",
                            "--show-superproject-working-tree",
                        ],
                        cwd=kwargs["cwd"],
                        env={**kwargs["env"], "GIT_TRACE": "1"},
                        capture_output=True,
                        text=True,
                        check=True,
                    )
                    self.assertEqual(probe.stdout.splitlines()[0], str(worktree))
                    self.assertIn(f"{binary} --literal-pathspecs", probe.stderr)
                    views.append((command[1:], kwargs["cwd"]))
                    return subprocess.CompletedProcess(command, 0)
                return real_run(command, **kwargs)

            review = MODULE["review"]
            cwd = Path.cwd()
            try:
                with (
                    patch.dict(review.__globals__, {"sandbox_command": lambda *_: []}),
                    patch("subprocess.run", side_effect=capture_view),
                ):
                    review(
                        worktree,
                        base,
                        binary,
                        lazygit,
                        root / "config",
                        root / "renderer",
                        root / "delta",
                    )
                    (worktree / "untracked").touch()
                    review(
                        worktree,
                        base,
                        binary,
                        lazygit,
                        root / "config",
                        root / "renderer",
                        root / "delta",
                    )
            finally:
                os.chdir(cwd)

            self.assertFalse(marker.exists())
            config_args = ["--use-config-file", root / "config"]
            self.assertEqual(views, [([*config_args, "log"], worktree), (config_args, worktree)])


if __name__ == "__main__":
    unittest.main()
