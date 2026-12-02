"""Check which sibling checkouts the Claude launcher hands to a T3 session."""

import os
from pathlib import Path
import subprocess
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[2] / "nix/modules/home/programs/ai/clients/claude/t3-sibling-checkouts.sh"


class ClaudeT3CheckoutsTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name).resolve()
        self.env = dict(
            os.environ,
            GIT_CONFIG_GLOBAL=os.devnull,
            GIT_CONFIG_NOSYSTEM="1",
        )

    def git(self, cwd, *args):
        subprocess.run(
            ["git", *args],
            cwd=cwd,
            env=self.env,
            check=True,
            capture_output=True,
            text=True,
        )

    def worktree(self, name, checkout):
        """Create a repository with one linked worktree at checkout."""
        repo = self.root / "repos" / name
        repo.mkdir(parents=True)
        self.git(repo, "init", "-q")
        self.git(
            repo,
            "-c",
            "user.name=Fixture",
            "-c",
            "user.email=fixture@example.invalid",
            "commit",
            "--allow-empty",
            "-qm",
            "fixture",
        )
        self.git(repo, "worktree", "add", "--detach", str(checkout))
        return checkout

    def checkouts(self, workspace):
        result = subprocess.run(
            ["bash", str(SCRIPT), str(workspace)],
            env=self.env,
            check=True,
            capture_output=True,
            text=True,
        )
        return sorted(result.stdout.split())

    def test_only_linked_worktrees_of_other_repositories_are_printed(self):
        thread = self.root / "worktrees/prog/t3-thread"
        alpha = self.worktree("alpha", thread / "alpha")
        self.git(alpha, "worktree", "add", "--detach", str(thread / "alpha-copy"))
        beta = self.worktree("beta", thread / "beta")
        (thread / "docs").mkdir()

        self.assertEqual(self.checkouts(alpha), sorted([str(beta)]))
        self.assertEqual(
            self.checkouts(beta),
            sorted([str(alpha), str(thread / "alpha-copy")]),
        )

    def test_a_workspace_outside_a_thread_root_gets_nothing(self):
        repo = self.root / "repos" / "alpha"
        repo.mkdir(parents=True)
        self.git(repo, "init", "-q")
        self.worktree("beta", self.root / "elsewhere/beta")

        self.assertEqual(self.checkouts(repo), [])

    def test_a_workspace_that_is_not_a_worktree_still_sees_the_others(self):
        thread = self.root / "worktrees/nix-config/t3-thread"
        beta = self.worktree("beta", thread / "beta")
        workspace = thread / "workspace"
        workspace.mkdir(parents=True)

        self.assertEqual(self.checkouts(workspace), sorted([str(beta)]))


if __name__ == "__main__":
    unittest.main()
