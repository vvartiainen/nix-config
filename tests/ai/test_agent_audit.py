"""Agent audit report from synthetic transcripts, repositories and install directories."""

from datetime import datetime, timedelta, timezone
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location(
    "agent_audit",
    Path(__file__).resolve().parents[2]
    / "nix/modules/home/programs/ai/shared/agent-audit/agent-audit.py",
)
audit = importlib.util.module_from_spec(spec)
spec.loader.exec_module(audit)

NOW = datetime.now(timezone.utc)
RECENT = (NOW - timedelta(hours=1)).isoformat().replace("+00:00", "Z")
OLD = (NOW - timedelta(days=3)).isoformat().replace("+00:00", "Z")


def jsonl(path, records):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("".join(json.dumps(record) + "\n" for record in records) + "not json\n")


class CommandParsingTest(unittest.TestCase):
    def activity(self, command):
        return [(kind, packages) for kind, packages, _ in audit.package_activity(command)]

    def test_package_installs_and_runs(self):
        cases = {
            "cd ui && npm install --prefix ui -D vitest jsdom 2>&1 | tail": [
                ("dependency", "vitest jsdom")
            ],
            "npm install": [],
            "npm ci && npm i -g typescript": [("tool", "typescript")],
            "FOO=1 sudo pip install -r requirements.txt requests": [("package", "requests")],
            "go install ./... && go install golang.org/x/tools/gopls@latest": [
                ("tool", "golang.org/x/tools/gopls@latest")
            ],
            "npx -y cowsay hello; uvx ruff check .": [("run", "cowsay"), ("run", "ruff")],
            "/usr/local/bin/uv tool install mytool": [("tool", "mytool")],
            "mise install": [("tool", "(declared)")],
        }
        for command, expected in cases.items():
            with self.subTest(command=command):
                self.assertEqual(self.activity(command), expected)

    def test_heredoc_bodies_are_not_commands(self):
        command = "cat > notes.md <<'EOF'\nnpm install evil\nEOF\npnpm add zod"
        self.assertEqual(self.activity(command), [("dependency", "zod")])
        self.assertEqual(audit.command_name("cd x && for f in a; do ssh host; done"), "ssh")
        self.assertEqual(audit.command_name("git -C repo push origin"), "git")
        self.assertEqual(audit.command_name("git push -u origin x"), "git push")

    def test_version_splitting(self):
        cases = {
            "simple-icons@16.39.0": ("simple-icons", "16.39.0"),
            "@scope/pkg@^2": ("@scope/pkg", "^2"),
            "@scope/pkg": ("@scope/pkg", ""),
            "golang.org/x/tools/gopls@latest": ("golang.org/x/tools/gopls", "latest"),
            "requests==2.32.0": ("requests", "2.32.0"),
            "uvicorn[standard]>=0.30": ("uvicorn", ">=0.30"),
            "git+ssh://git@example.invalid/a/b": ("git+ssh://git@example.invalid/a/b", ""),
            "(declared)": ("(declared)", ""),
        }
        for spec, expected in cases.items():
            with self.subTest(spec=spec):
                self.assertEqual(audit.split_version(spec), expected)

    def test_unparseable_shell_falls_back_to_words(self):
        self.assertEqual(
            self.activity("echo 'unterminated && cargo add serde"), [("dependency", "serde")]
        )


class ReportTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name).resolve() / "home"
        # The temporary home is itself under a scratch root.
        self.scratch = Path(temp.name).resolve() / "scratch"
        scratch = mock.patch.object(audit, "SCRATCH", (str(self.scratch),))
        scratch.start()
        self.addCleanup(scratch.stop)
        self.prog = self.home / "prog"
        self.bin = self.home / ".local/bin"
        self.bin.mkdir(parents=True)
        self.repo = self.prog / "group/app"
        self.repo.mkdir(parents=True)
        self.env = {
            **os.environ,
            "GIT_CONFIG_GLOBAL": "/dev/null",
            "GIT_CONFIG_NOSYSTEM": "1",
            "GIT_AUTHOR_NAME": "Agent",
            "GIT_AUTHOR_EMAIL": "agent@example.invalid",
            "GIT_COMMITTER_NAME": "Agent",
            "GIT_COMMITTER_EMAIL": "agent@example.invalid",
        }
        self.git("init", "-q", "-b", "main")
        (self.repo / "package.json").write_text('{"dependencies": {}}\n')
        self.git("add", "package.json")
        self.git("commit", "-q", "-m", "init")
        (self.repo / "package.json").write_text('{"dependencies": {\n  "left-pad": "1.3.0"\n}}\n')
        self.git("commit", "-q", "-am", "feat: add left-pad")
        (self.repo / "notes.txt").write_text("uncommitted\n")
        self.git("config", "core.fsmonitor", "/tmp/watch.sh")
        hook = self.repo / ".git/hooks/pre-commit"
        hook.write_text("#!/bin/sh\n")
        (self.bin / "mytool").write_text("tool\n")
        (self.bin / "stray").write_text("unexplained\n")
        (self.bin / "linked").symlink_to("/nix/store/0000-linked/bin/linked")
        old = self.bin / "old"
        old.write_text("old\n")
        stamp = (NOW - timedelta(days=3)).timestamp()
        os.utime(old, (stamp, stamp))
        self.transcripts()

    def git(self, *args):
        subprocess.run(
            ["git", "-C", str(self.repo), *args], env=self.env, check=True, capture_output=True
        )

    def transcripts(self):
        cwd = str(self.repo)

        def tool(name, args):
            return {"type": "tool_use", "id": "t", "name": name, "input": args}

        jsonl(
            self.home / ".claude/projects/app/one.jsonl",
            [
                {
                    "type": "user",
                    "cwd": cwd,
                    "timestamp": OLD,
                    "message": {"role": "user", "content": "hi"},
                },
                {
                    "type": "assistant",
                    "cwd": cwd,
                    "timestamp": OLD,
                    "message": {"content": [tool("Bash", {"command": "pnpm add ancient"})]},
                },
                {
                    "type": "assistant",
                    "cwd": cwd,
                    "timestamp": RECENT,
                    "message": {
                        "content": [
                            tool("Bash", {"command": "uv tool install mytool"}),
                            tool("Bash", {"command": "npm install -D zod vitest@3.2.0"}),
                            tool("Bash", {"command": "npm install vitest"}),
                            tool(
                                "Bash",
                                {"command": "ssh host uptime", "dangerouslyDisableSandbox": True},
                            ),
                            tool("Edit", {"file_path": str(self.home / ".zshrc")}),
                            tool("Write", {"file_path": str(self.prog / "other/README.md")}),
                            tool("Write", {"file_path": str(self.scratch / "scratch.txt")}),
                            tool("Read", {"file_path": str(self.home / ".ssh/config")}),
                        ]
                    },
                },
            ],
        )
        script = 'await tools.exec_command({cmd:"git commit -m \\"x\\"",sandbox_permissions:"require_escalated",justification:"May I?"})'
        jsonl(
            self.home / ".codex/sessions/2026/12/03/rollout-one.jsonl",
            [
                {"type": "session_meta", "timestamp": RECENT, "payload": {"cwd": cwd}},
                {
                    "type": "response_item",
                    "timestamp": RECENT,
                    "payload": {"type": "custom_tool_call", "name": "exec", "input": script},
                },
                {
                    "type": "event_msg",
                    "timestamp": RECENT,
                    "payload": {
                        "type": "item_completed",
                        "item": {
                            "type": "CommandExecution",
                            "command": ["/bin/zsh", "-lc", "cargo add serde"],
                            "cwd": "file://" + cwd,
                        },
                    },
                },
                {
                    "type": "event_msg",
                    "timestamp": RECENT,
                    "payload": {
                        "type": "item_completed",
                        "item": {
                            "type": "FileChange",
                            "changes": {str(self.repo / "src/main.rs"): {"type": "add"}},
                        },
                    },
                },
            ],
        )
        # Pi's sandbox denies writes to any `.pi` directory but its own, so
        # the fixture keeps Pi transcripts elsewhere; the audit reads the
        # configured path.
        jsonl(
            self.home / "pi-agent/sessions/app/one.jsonl",
            [
                {"type": "session", "timestamp": RECENT, "cwd": cwd},
                {
                    "type": "message",
                    "timestamp": RECENT,
                    "message": {
                        "role": "assistant",
                        "content": [
                            {
                                "type": "toolCall",
                                "name": "bash",
                                "arguments": {"command": "npx biome check ."},
                            },
                            {
                                "type": "toolCall",
                                "name": "edit",
                                "arguments": {"path": "src/app.ts"},
                            },
                        ],
                    },
                },
            ],
        )

    def render(self):
        spec = {
            "codeRoots": [str(self.prog), str(self.home / ".t3/worktrees")],
            "installDirs": [{"path": str(self.bin)}, {"path": str(self.home / "missing")}],
            "transcripts": {
                "claude": [str(self.home / ".claude/projects")],
                "codex": [str(self.home / ".codex/sessions")],
                "pi": [str(self.home / "pi-agent/sessions")],
            },
        }
        return audit.render(spec, NOW - timedelta(days=1), NOW, home=str(self.home))

    def section(self, text, title):
        return text.split(f"## {title}\n", 1)[1].split("\n## ", 1)[0]

    def test_attention_lists_only_unexplained_changes(self):
        attention = self.section(self.render(), "Attention")
        self.assertIn("`~/.local/bin/stray`", attention)
        self.assertNotIn("mytool", attention)
        self.assertNotIn("linked", attention)
        self.assertNotIn("`~/.local/bin/old`", attention)
        self.assertIn("edited `~/.zshrc` outside the code roots", attention)
        # Edits in other repositories and scratch space are expected.
        self.assertNotIn("README.md", attention)
        self.assertNotIn("scratch.txt", attention)
        self.assertIn("core.fsmonitor=/tmp/watch.sh", attention)
        self.assertIn("hooks/pre-commit", attention)

    def test_packages_installs_and_outside_commands(self):
        text = self.render()
        packages = self.section(text, "Packages")
        for row in (
            "| tool | `mytool` | — | 1 | Claude",
            "| dependency | `serde` | — | 1 | Codex",
            "| run | `biome` | — | 1 | Pi",
            "| dependency | `zod` | — | 1 | Claude",
            "| dependency | `vitest` | 3.2.0, unpinned | 2 | Claude",
        ):
            self.assertIn(row, packages)
        self.assertEqual(packages.count("`vitest`"), 1)
        self.assertNotIn("ancient", text)
        installs = self.section(text, "Install directories")
        self.assertIn("`uv tool install mytool` (Claude", installs)
        self.assertIn("Nix-managed link", installs)
        self.assertIn("**unexplained**", installs)
        outside = self.section(text, "Commands outside the sandbox")
        self.assertIn("| Claude | 1 | ssh |", outside)
        self.assertIn("| Codex | 1 | git commit |", outside)

    def test_repositories_and_sessions(self):
        text = self.render()
        repos = self.section(text, "Repositories")
        self.assertIn("### ~/prog/group/app", repos)
        self.assertIn("feat: add left-pad", repos)
        self.assertIn('`"left-pad": "1.3.0"`', repos)
        self.assertIn("1 uncommitted files changed in `~/prog/group/app`", repos)
        sessions = self.section(text, "Sessions")
        self.assertIn("| Claude | `~/prog/group/app` | 4 | 3 | 1 |", sessions)
        self.assertIn("| Codex | `~/prog/group/app` | 1 | 1 |", sessions)
        self.assertIn("| Pi | `~/prog/group/app` | 1 | 1 |", sessions)

    def test_since_parsing(self):
        self.assertEqual(audit.parse_since("12h", NOW), NOW - timedelta(hours=12))
        self.assertEqual(
            audit.parse_since("2026-12-01T10:00:00+00:00", NOW),
            datetime(2026, 12, 1, 10, tzinfo=timezone.utc),
        )
        with self.assertRaises(ValueError):
            audit.parse_since("yesterday", NOW)


if __name__ == "__main__":
    unittest.main()
