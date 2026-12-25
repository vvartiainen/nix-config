"""Run the built transcript archive and upload scripts against synthetic data.

The scripts are built from commands.nix with a fake `ssh` that runs the remote
side of rsync locally, so nothing contacts the homelab. The fake runs rsync
into a directory named after the key file, as the homelab names a machine by
its key.
"""

import os
from pathlib import Path
import shutil
import sqlite3
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]

# Nixpkgs comes from the lock file so that the check needs no network beyond
# the store cache. Home paths are baked into the scripts, hence one build
# per scratch home.
EXPR = """
let
  env = builtins.getEnv;
  lock = builtins.fromJSON (builtins.readFile (env "T_ROOT" + "/flake.lock"));
  node = lock.nodes.${lock.nodes.root.inputs.nixpkgs}.locked;
  pkgs = import (builtins.fetchTree node) { system = builtins.currentSystem; };
  home = env "T_HOME";
  commands = import (env "T_ROOT" + "/nix/modules/home/programs/darwin/agent-transcripts/commands.nix") {
    inherit (pkgs) lib;
    inherit pkgs home;
    xdg = { dataHome = home + "/.local/share"; configHome = home + "/.config"; };
    localHostName = "printf mac";
    probeHost = "true";
    sshProgram = env "T_SSH";
  };
in pkgs.linkFarm "agent-transcripts" {
  inherit (commands) archive upload;
  zstd = pkgs.zstd.bin;
}
"""

# Every host is an upload target that records the key it was reached with.
FAKE_SSH = """#!/bin/sh
while [ "$#" -gt 0 ]; do
  case "$1" in
    -o) shift 2 ;;
    -p|-i|-l) [ "$1" = -i ] && key=$2; shift 2 ;;
    -*) shift ;;
    *) break ;;
  esac
done
shift  # the host
# Like ssh, run the joined arguments with the remote user's shell.
echo "$key" >> "$FAKE_UPLOAD_LOG"
mkdir -p "$FAKE_UPLOAD_ROOT/$(basename "$key")"
cd "$FAKE_UPLOAD_ROOT/$(basename "$key")" && exec sh -c "$*"
"""


# What other_agents() leaves archived for Antigravity: no settings or scratch.
ANTIGRAVITY = [
    "antigravity-cli/brain/c1/.system_generated/logs/transcript.jsonl",
    "antigravity-cli/brain/c1/plan.md",
    "antigravity-cli/brain/t3c1/.system_generated/logs/transcript.jsonl",
    "antigravity-cli/brain/t3c1/plan.md",
    "antigravity-cli/conversation_summaries.db",
    "antigravity-cli/conversations/c0.pb",
    "antigravity-cli/conversations/c1.db",
    "antigravity-cli/conversations/t3c1.db",
    "antigravity-cli/conversations/t3c1.pb",
    "antigravity-cli/history.jsonl",
]


# A reverted Codex thread adds the rollout's own ID to the name.
ROLLOUT = "rollout-2026-12-24T00-26-02-01a2a502-efd0-7991-8366-82808c579bfd.jsonl"
REVERTED = ROLLOUT.replace(".jsonl", "_01a2a502-efd0-7991-8366-82808c579bfe.jsonl")


@unittest.skipUnless(shutil.which("nix"), "requires nix to build the scripts")
class AgentTranscriptsTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        scratch = tempfile.TemporaryDirectory()
        cls.addClassCleanup(scratch.cleanup)
        root = Path(scratch.name).resolve()
        cls.home = root / "home"
        cls.uploads = root / "uploads"
        cls.log = root / "upload.log"
        fake = root / "ssh"
        fake.write_text(FAKE_SSH)
        fake.chmod(0o755)
        cls.env = {
            **os.environ,
            "HOME": str(cls.home),
            "T_ROOT": str(ROOT),
            "T_HOME": str(cls.home),
            "T_SSH": str(fake),
            "FAKE_UPLOAD_ROOT": str(cls.uploads),
            "FAKE_UPLOAD_LOG": str(cls.log),
            "XDG_CONFIG_HOME": str(cls.home / ".config"),
        }
        built = subprocess.run(
            ["nix", "build", "--impure", "--no-link", "--print-out-paths", "-f", "-"],
            input=EXPR,
            env=cls.env,
            capture_output=True,
            text=True,
            check=False,
        )
        if built.returncode:
            raise RuntimeError(built.stderr)
        out = Path(built.stdout.strip())
        cls.archive = out / "archive/bin/agent-transcripts-archive"
        cls.zstd = out / "zstd/bin/zstd"
        cls.upload = out / "upload/bin/agent-transcripts-upload"

    def setUp(self):
        for path in (self.home, self.uploads):
            shutil.rmtree(path, ignore_errors=True)
        self.log.unlink(missing_ok=True)
        (self.home / ".ssh").mkdir(parents=True)
        (self.home / ".config/agent-transcripts").mkdir(parents=True)
        (self.home / ".config/agent-transcripts/upload-host").write_text("history.example\n")
        # sqlite3 settings that change its output must not break snapshots.
        # sqlite3 finds ~ through the password database, so use its XDG path.
        self.write(self.home / ".config/sqlite3/sqliterc", ".headers on\n.mode column\n")
        self.write(self.home / ".claude/projects/p/mac.jsonl", "mac")
        self.write(self.home / ".claude/projects/p/ignored.txt", "no")

    def compress(self, path):
        """Replace a rollout with its compressed form and time, as Codex does."""
        packed = path.with_name(path.name + ".zst")
        subprocess.run([self.zstd, "-q", path, "-o", packed], check=True)
        stat = path.stat()
        os.utime(packed, ns=(stat.st_atime_ns, stat.st_mtime_ns))
        path.unlink()
        return packed

    def codex_copy(self, name):
        year, month, day = name[8:18].split("-")
        base = self.home / ".local/share/agent-transcripts/mac/codex"
        return base / year / month / day / name

    def write(self, path, text):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)

    def live_db(self, path, title):
        """A live store: WAL mode, with the WAL not checkpointed."""
        path.parent.mkdir(parents=True, exist_ok=True)
        db = sqlite3.connect(path)
        db.execute("PRAGMA journal_mode=WAL")
        db.execute("PRAGMA wal_autocheckpoint=0")
        db.execute("CREATE TABLE IF NOT EXISTS session (title TEXT)")
        db.execute("INSERT INTO session VALUES (?)", (title,))
        db.commit()
        self.addCleanup(db.close)
        return db

    def other_agents(self):
        self.write(self.home / ".copilot/session-state/s1/events.jsonl", "copilot")
        self.write(self.home / ".copilot/session-state/s1/workspace.yaml", "no")
        opencode = self.home / ".local/share/opencode"
        db = self.live_db(opencode / "opencode.db", "mac")
        # What OpenCode keeps besides sessions must stay on the machine.
        db.execute("CREATE TABLE credential (secret TEXT)")
        db.execute("INSERT INTO credential VALUES ('opencode-secret')")
        db.execute("CREATE TABLE kv (key TEXT, value TEXT)")
        db.executemany(
            "INSERT INTO kv VALUES (?, ?)",
            [("migration.v1-v2", "{}"), ("token", "opencode-secret")],
        )
        db.commit()
        self.write(opencode / "auth.json", "no")
        agy = self.home / ".gemini/antigravity-cli"
        self.live_db(agy / "conversations/c1.db", "mac")
        self.live_db(agy / "conversation_summaries.db", "mac")
        for name in (
            "history.jsonl",
            "conversations/c0.pb",
            "brain/c1/plan.md",
            "brain/c1/.system_generated/logs/transcript.jsonl",
            "brain/c1/scratch/notes.md",
            "settings.json",
        ):
            self.write(agy / name, "mac")
        # T3 Code's Antigravity ACP profile: session files merge in, but
        # profile settings, tokens and index files stay out.
        t3_acp = self.home / ".t3/userdata/providers/antigravity/profile1/antigravity-acp"
        self.live_db(t3_acp / "conversations/t3c1.db", "t3")
        self.live_db(t3_acp / "conversation_summaries.db", "t3")
        for name in (
            "history.jsonl",
            "conversations/t3c1.pb",
            "brain/t3c1/plan.md",
            "brain/t3c1/.system_generated/logs/transcript.jsonl",
            "brain/t3c1/scratch/notes.md",
            "settings.json",
        ):
            self.write(t3_acp / name, "t3")
        self.write(t3_acp.parent / "oauth_creds.json", "secret")

    def uploaded(self):
        return sorted(
            str(p.relative_to(self.uploads)) for p in self.uploads.rglob("*") if p.is_file()
        )

    def run_script(self, script, **extra):
        env = {**self.env, **extra}
        return subprocess.run([script], env=env, capture_output=True, text=True, check=False)

    def archived(self, machine):
        base = self.home / ".local/share/agent-transcripts" / machine
        return sorted(str(p.relative_to(base)) for p in base.rglob("*") if p.is_file())

    def test_archive_copies_jsonl_into_the_machine_directory(self):
        result = self.run_script(self.archive)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.archived("mac"), ["claude/p/mac.jsonl"])

    def test_archive_keeps_files_deleted_at_the_source(self):
        self.run_script(self.archive)
        (self.home / ".claude/projects/p/mac.jsonl").unlink()
        result = self.run_script(self.archive)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("claude/p/mac.jsonl", self.archived("mac"))

    def test_archive_keeps_each_agent_in_the_layout_agentsview_reads(self):
        self.other_agents()
        result = self.run_script(self.archive)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            self.archived("mac"),
            [
                *ANTIGRAVITY,
                "claude/p/mac.jsonl",
                "copilot/session-state/s1/events.jsonl",
                "opencode/opencode.db",
            ],
        )
        history = self.home / ".local/share/agent-transcripts/mac/antigravity-cli/history.jsonl"
        self.assertEqual(history.read_text(), "mac")

    def test_archived_codex_sessions_are_filed_by_date(self):
        archived = self.home / ".codex/archived_sessions"
        other_day = ROLLOUT.replace("2026-12-24", "2025-01-02")
        for name in (ROLLOUT, REVERTED, other_day):
            self.write(archived / name, name)
        result = self.run_script(self.archive)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            self.archived("mac"),
            sorted(
                [
                    "claude/p/mac.jsonl",
                    f"codex/2025/01/02/{other_day}",
                    f"codex/2026/12/24/{ROLLOUT}",
                    f"codex/2026/12/24/{REVERTED}",
                ]
            ),
        )

    def test_codex_session_keeps_one_full_copy_when_it_moves(self):
        live = self.home / ".codex/sessions/2026/12/24" / ROLLOUT
        moved = self.home / ".codex/archived_sessions" / ROLLOUT
        copy = self.codex_copy(ROLLOUT)

        def check(expected):
            result = self.run_script(self.archive)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(copy.read_text(), expected)
            self.assertEqual(list(copy.parents[3].rglob("*.jsonl")), [copy])

        self.write(live, "1\n")
        check("1\n")
        # Grown, then archived before the next run.
        self.write(live, "1\n2\n")
        moved.parent.mkdir()
        live.rename(moved)
        check("1\n2\n")
        # Restored and continued.
        moved.rename(live)
        self.write(live, "1\n2\n3\n")
        check("1\n2\n3\n")
        # A shorter file in either directory does not cut the copy.
        self.write(live, "1\n")
        check("1\n2\n3\n")
        live.rename(moved)
        check("1\n2\n3\n")

    def test_unexpected_codex_archive_names_are_reported(self):
        archived = self.home / ".codex/archived_sessions"
        for name in (ROLLOUT, "notes.jsonl", "notes.jsonl.zst", "rollout-compress-locked-x.tmp"):
            self.write(archived / name, "x")
        self.write(self.home / ".pi/agent/sessions/s.jsonl", "pi")
        result = self.run_script(self.archive)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(f"{archived}/notes.jsonl", result.stderr)
        self.assertIn(f"{archived}/notes.jsonl.zst", result.stderr)
        self.assertNotIn(".tmp", result.stderr)
        # The valid session and the providers after Codex still arrive.
        self.assertEqual(
            self.archived("mac"),
            ["claude/p/mac.jsonl", f"codex/2026/12/24/{ROLLOUT}", "pi/s.jsonl"],
        )

    def test_unreadable_codex_archive_does_not_stop_other_agents(self):
        archived = self.home / ".codex/archived_sessions"
        self.write(archived / ROLLOUT, "x")
        archived.chmod(0)
        self.addCleanup(archived.chmod, 0o700)
        self.write(self.home / ".pi/agent/sessions/s.jsonl", "pi")
        result = self.run_script(self.archive)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(str(archived), result.stderr)
        self.assertIn("pi/s.jsonl", self.archived("mac"))

    def test_compressed_codex_sessions_are_archived_plain(self):
        live = self.home / ".codex/sessions/2026/12/24" / ROLLOUT
        moved = self.home / ".codex/archived_sessions" / REVERTED
        for path in (live, moved):
            self.write(path, path.name)
            self.compress(path)
        result = self.run_script(self.archive)
        self.assertEqual((result.returncode, result.stderr), (0, ""))
        self.assertEqual(
            self.archived("mac"),
            sorted(["claude/p/mac.jsonl", *(f"codex/2026/12/24/{p.name}" for p in (live, moved))]),
        )
        for path in (live, moved):
            self.assertEqual(self.codex_copy(path.name).read_text(), path.name)

    def test_compressed_codex_session_only_extends_its_copy(self):
        for directory in ("sessions/2026/12/24", "archived_sessions"):
            for before, source, expected in (
                ("1\n", "1\n2\n", "1\n2\n"),
                ("1\n2\n3\n", "1\n2\n", "1\n2\n3\n"),
            ):
                with self.subTest(directory=directory, before=before):
                    copy = self.codex_copy(ROLLOUT)
                    self.write(copy, before)
                    os.utime(copy, (1, 1))
                    path = self.home / ".codex" / directory / ROLLOUT
                    self.write(path, source)
                    packed = self.compress(path)
                    result = self.run_script(self.archive)
                    self.assertEqual(result.returncode, 0, result.stderr)
                    self.assertEqual(copy.read_text(), expected)
                    packed.unlink()

    def test_unchanged_compressed_codex_sessions_are_not_read_again(self):
        # One copied before Codex compressed it, one first seen compressed and
        # one shorter than its copy.
        names = [ROLLOUT, REVERTED, ROLLOUT.replace("2026-12-24", "2025-01-02")]
        paths = [self.home / ".codex/archived_sessions" / name for name in names]
        self.write(paths[0], "plain")
        self.run_script(self.archive)
        self.write(paths[1], "packed")
        self.write(paths[2], "short")
        self.write(self.codex_copy(names[2]), "longer copy")
        packed = [self.compress(path) for path in paths]
        # The first needs no reading even now, so it can already be unreadable.
        packed[0].chmod(0)
        self.assertEqual(self.run_script(self.archive).returncode, 0)
        before = [self.codex_copy(name).stat() for name in names]
        for path in packed:
            path.chmod(0)
        result = self.run_script(self.archive)
        self.assertEqual((result.returncode, result.stderr), (0, ""))
        for name, old in zip(names, before, strict=True):
            new = self.codex_copy(name).stat()
            self.assertEqual((old.st_ino, old.st_mtime_ns), (new.st_ino, new.st_mtime_ns))

    def test_corrupt_compressed_codex_session_is_reported(self):
        archived = self.home / ".codex/archived_sessions"
        names = [ROLLOUT.replace("T00-26-02", f"T00-26-0{n}") for n in range(4)]
        for name in names:
            self.write(archived / name, name * 100)
            self.compress(archived / name)
        cut, empty = (archived / f"{name}.zst" for name in names[:2])
        cut.write_bytes(cut.read_bytes()[:-20])
        empty.write_bytes(b"")
        self.write(self.codex_copy(names[0]), "1\n")
        self.write(self.home / ".pi/agent/sessions/s.jsonl", "pi")
        result = self.run_script(self.archive)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(f"Cannot decompress {cut}", result.stderr)
        self.assertIn(f"Cannot decompress {empty}", result.stderr)
        # The earlier copy stays, no partial file does and the rest arrives.
        self.assertEqual(self.codex_copy(names[0]).read_text(), "1\n")
        self.assertEqual(
            self.archived("mac"),
            sorted(
                [
                    "claude/p/mac.jsonl",
                    "pi/s.jsonl",
                    *(f"codex/2026/12/24/{name}" for name in (names[0], *names[2:])),
                ]
            ),
        )

    def test_sqlite_snapshots_open_read_only_without_their_wal(self):
        self.other_agents()
        self.run_script(self.archive)
        base = self.home / ".local/share/agent-transcripts/mac"
        for path, expected in (
            ("opencode/opencode.db", "mac"),
            ("antigravity-cli/conversations/c1.db", "mac"),
            ("antigravity-cli/conversations/t3c1.db", "t3"),
            ("antigravity-cli/conversation_summaries.db", "mac"),
        ):
            store = base / path
            # AgentsView reads uploads from a directory it cannot write.
            store.parent.chmod(0o500)
            self.addCleanup(store.parent.chmod, 0o700)
            db = sqlite3.connect(f"file:{store}?mode=ro", uri=True)
            self.addCleanup(db.close)
            self.assertEqual(db.execute("SELECT title FROM session").fetchall(), [(expected,)])
            self.assertEqual(db.execute("PRAGMA journal_mode").fetchone(), ("delete",))

    def test_opencode_snapshot_keeps_only_what_agentsview_reads(self):
        self.other_agents()
        result = self.run_script(self.archive)
        self.assertEqual(result.returncode, 0, result.stderr)
        store = self.home / ".local/share/agent-transcripts/mac/opencode/opencode.db"
        db = sqlite3.connect(f"file:{store}?mode=ro", uri=True)
        self.addCleanup(db.close)
        tables = db.execute("SELECT name FROM sqlite_master WHERE type = 'table'")
        self.assertEqual(sorted(t for (t,) in tables), ["kv", "session"])
        self.assertEqual(db.execute("SELECT key FROM kv").fetchall(), [("migration.v1-v2",)])
        # Not even in free pages.
        self.assertNotIn(b"opencode-secret", store.read_bytes())

    def test_unchanged_opencode_store_keeps_its_snapshot(self):
        self.other_agents()
        self.run_script(self.archive)
        snapshot = self.home / ".local/share/agent-transcripts/mac/opencode/opencode.db"
        before = snapshot.stat()
        result = self.run_script(self.archive)
        self.assertEqual(result.returncode, 0, result.stderr)
        after = snapshot.stat()
        self.assertEqual((before.st_ino, before.st_mtime_ns), (after.st_ino, after.st_mtime_ns))
        self.assertEqual(list(snapshot.parent.iterdir()), [snapshot])

    def test_upload_sends_every_agent_in_its_layout(self):
        (self.home / ".ssh/agent-transcripts").write_text("key")
        self.other_agents()
        self.write(self.home / ".codex/archived_sessions" / ROLLOUT, "codex")
        self.compress(self.home / ".codex/archived_sessions" / ROLLOUT)
        # Left by a run that was killed while decompressing: never sent.
        self.write(self.home / ".local/share/agent-transcripts/mac/.codex.abc123", "partial")
        # Archived before Copilot moved under session-state/: never sent.
        self.write(self.home / ".local/share/agent-transcripts/mac/copilot/s0/events.jsonl", "old")
        result = self.run_script(self.upload)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            self.uploaded(),
            sorted(
                [
                    *(f"agent-transcripts/{p}" for p in ANTIGRAVITY),
                    "agent-transcripts/claude/p/mac.jsonl",
                    f"agent-transcripts/codex/2026/12/24/{ROLLOUT}",
                    "agent-transcripts/copilot/session-state/s1/events.jsonl",
                    "agent-transcripts/opencode/opencode.db",
                ]
            ),
        )

    def test_dry_run_uploads_nothing(self):
        (self.home / ".ssh/agent-transcripts").write_text("key")
        result = subprocess.run(
            [self.upload, "--dry-run"], env=self.env, capture_output=True, text=True, check=False
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(list(self.uploads.rglob("*.jsonl")), [])
        self.assertIn("mac.jsonl", result.stdout)


if __name__ == "__main__":
    unittest.main()
