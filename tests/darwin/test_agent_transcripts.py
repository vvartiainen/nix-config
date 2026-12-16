"""Run the built transcript archive and upload scripts against synthetic data.

The scripts are built from commands.nix with a fake `ssh` that runs the remote
side of rsync locally, so nothing contacts a VM or the homelab. For uploads the
fake runs rsync into a directory named after the key file, as the homelab
names a machine by its key.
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
  commands = import (env "T_ROOT" + "/nix/modules/home/programs/agent-transcripts/commands.nix") {
    inherit (pkgs) lib;
    inherit pkgs home;
    xdg = { dataHome = home + "/.local/share"; configHome = home + "/.config"; };
    localHostName = "printf mac";
    probeHost = "true";
    sshProgram = env "T_SSH";
    agentVm = true;
  };
in pkgs.linkFarm "agent-transcripts" { inherit (commands) archive upload sqliteSnapshot; }
"""

# The VM answers as FAKE_VM_HOME unless FAKE_VM_DOWN is set; any other host is
# an upload target that records the key it was reached with.
FAKE_SSH = """#!/bin/sh
opts=
while [ "$#" -gt 0 ]; do
  case "$1" in
    -o) opts="$opts $2"; shift 2 ;;
    -p|-i|-l) [ "$1" = -i ] && key=$2; shift 2 ;;
    -*) shift ;;
    *) break ;;
  esac
done
host=$1; shift
# Like ssh, run the joined arguments with the remote user's shell.
if [ "$host" = agent-vm ]; then
  echo "$opts" >> "$FAKE_VM_LOG"
  [ -z "$FAKE_VM_DOWN" ] || exit 255
  cd "$FAKE_VM_HOME" && exec sh -c "$*"
fi
echo "$key" >> "$FAKE_UPLOAD_LOG"
mkdir -p "$FAKE_UPLOAD_ROOT/$(basename "$key")"
cd "$FAKE_UPLOAD_ROOT/$(basename "$key")" && exec sh -c "$*"
"""


# What other_agents() leaves archived for Antigravity: no settings or scratch.
ANTIGRAVITY = [
    "antigravity-cli/brain/c1/.system_generated/logs/transcript.jsonl",
    "antigravity-cli/brain/c1/plan.md",
    "antigravity-cli/conversation_summaries.db",
    "antigravity-cli/conversations/c0.pb",
    "antigravity-cli/conversations/c1.db",
    "antigravity-cli/history.jsonl",
]


@unittest.skipUnless(shutil.which("nix"), "requires nix to build the scripts")
class AgentTranscriptsTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        scratch = tempfile.TemporaryDirectory()
        cls.addClassCleanup(scratch.cleanup)
        root = Path(scratch.name).resolve()
        cls.home = root / "home"
        cls.vm_home = root / "vm"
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
            "FAKE_VM_HOME": str(cls.vm_home),
            "FAKE_UPLOAD_ROOT": str(cls.uploads),
            "FAKE_UPLOAD_LOG": str(cls.log),
            "FAKE_VM_LOG": str(root / "vm.log"),
            "XDG_CONFIG_HOME": str(cls.home / ".config"),
        }
        cls.env.pop("FAKE_VM_DOWN", None)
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
        cls.upload = out / "upload/bin/agent-transcripts-upload"
        cls.snapshot = out / "sqliteSnapshot/bin/agent-transcripts-sqlite-snapshot"

    def setUp(self):
        for path in (self.home, self.vm_home, self.uploads):
            shutil.rmtree(path, ignore_errors=True)
        self.log.unlink(missing_ok=True)
        Path(self.env["FAKE_VM_LOG"]).unlink(missing_ok=True)
        (self.home / ".ssh").mkdir(parents=True)
        (self.home / ".config/agent-transcripts").mkdir(parents=True)
        (self.home / ".config/agent-transcripts/upload-host").write_text("history.example\n")
        # sqlite3 settings that change its output must not break snapshots.
        # sqlite3 finds ~ through the password database, so use its XDG path.
        self.write(self.home / ".config/sqlite3/sqliterc", ".headers on\n.mode column\n")
        self.write(self.home / ".claude/projects/p/mac.jsonl", "mac")
        self.write(self.vm_home / ".claude/projects/p/vm.jsonl", "vm")
        self.write(self.vm_home / ".codex/sessions/2026/vm.jsonl", "vm-codex")
        self.write(self.vm_home / ".claude/projects/p/ignored.txt", "no")
        # As the guest's home configuration links it.
        guest_snapshot = self.vm_home / ".local/bin/agent-transcripts-sqlite-snapshot"
        guest_snapshot.parent.mkdir(parents=True)
        guest_snapshot.symlink_to(self.snapshot)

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
        for root, title in ((self.home, "mac"), (self.vm_home, "vm")):
            opencode = root / ".local/share/opencode"
            db = self.live_db(opencode / "opencode.db", title)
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
            agy = root / ".gemini/antigravity-cli"
            self.live_db(agy / "conversations/c1.db", title)
            self.live_db(agy / "conversation_summaries.db", title)
            for name in (
                "history.jsonl",
                "conversations/c0.pb",
                "brain/c1/plan.md",
                "brain/c1/.system_generated/logs/transcript.jsonl",
                "brain/c1/scratch/notes.md",
                "settings.json",
            ):
                self.write(agy / name, title)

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

    def test_archive_pulls_the_vm_into_its_own_machine_directory(self):
        result = self.run_script(self.archive)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.archived("mac"), ["claude/p/mac.jsonl"])
        self.assertEqual(self.archived("agent-vm"), ["claude/p/vm.jsonl", "codex/2026/vm.jsonl"])

    def test_every_vm_connection_skips_the_ssh_agent(self):
        # A locked 1Password agent refuses to sign; the key file needs none.
        self.other_agents()
        result = self.run_script(self.archive)
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = Path(self.env["FAKE_VM_LOG"]).read_text().splitlines()
        self.assertGreater(len(calls), 1)
        for options in calls:
            self.assertIn("IdentityAgent=none", options.split())

    def test_archive_keeps_vm_files_deleted_in_the_guest(self):
        self.run_script(self.archive)
        (self.vm_home / ".claude/projects/p/vm.jsonl").unlink()
        result = self.run_script(self.archive)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("claude/p/vm.jsonl", self.archived("agent-vm"))

    def test_stopped_vm_is_skipped_quietly(self):
        result = self.run_script(self.archive, FAKE_VM_DOWN="1")
        self.assertEqual((result.returncode, result.stdout, result.stderr), (0, "", ""))
        self.assertEqual(self.archived("mac"), ["claude/p/mac.jsonl"])
        self.assertFalse((self.home / ".local/share/agent-transcripts/agent-vm").exists())

    def test_archive_copies_no_links_from_the_guest(self):
        secret = self.home / "secret.jsonl"
        secret.write_text("host secret")
        (self.vm_home / ".claude/projects/p/link.jsonl").symlink_to(secret)
        result = self.run_script(self.archive)
        self.assertEqual(result.returncode, 0, result.stderr)
        base = self.home / ".local/share/agent-transcripts/agent-vm"
        self.assertEqual([p for p in base.rglob("*") if p.is_symlink()], [])
        self.assertEqual(self.archived("agent-vm"), ["claude/p/vm.jsonl", "codex/2026/vm.jsonl"])

    def test_failed_vm_pull_still_uploads_everything_else(self):
        for name in ("agent-transcripts", "agent-transcripts-agent-vm"):
            (self.home / ".ssh" / name).write_text("key")
        self.write(self.vm_home / ".pi/agent/sessions/vm.jsonl", "vm-pi")
        unreadable = self.vm_home / ".codex/sessions/2026"
        unreadable.chmod(0)
        self.addCleanup(unreadable.chmod, 0o700)
        result = self.run_script(self.upload)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(
            sorted(str(p.relative_to(self.uploads)) for p in self.uploads.rglob("*.jsonl")),
            [
                "agent-transcripts-agent-vm/claude/p/vm.jsonl",
                "agent-transcripts-agent-vm/pi/vm.jsonl",
                "agent-transcripts/claude/p/mac.jsonl",
            ],
        )

    def test_each_archive_uploads_with_its_own_key(self):
        for name in ("agent-transcripts", "agent-transcripts-agent-vm"):
            (self.home / ".ssh" / name).write_text("key")
        result = self.run_script(self.upload)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            sorted(str(p.relative_to(self.uploads)) for p in self.uploads.rglob("*.jsonl")),
            [
                "agent-transcripts-agent-vm/claude/p/vm.jsonl",
                "agent-transcripts-agent-vm/codex/2026/vm.jsonl",
                "agent-transcripts/claude/p/mac.jsonl",
            ],
        )

    def test_missing_vm_key_skips_only_the_vm_upload(self):
        (self.home / ".ssh/agent-transcripts").write_text("key")
        result = self.run_script(self.upload)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            sorted(str(p.relative_to(self.uploads)) for p in self.uploads.rglob("*.jsonl")),
            ["agent-transcripts/claude/p/mac.jsonl"],
        )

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
        self.assertEqual(
            self.archived("agent-vm"),
            [*ANTIGRAVITY, "claude/p/vm.jsonl", "codex/2026/vm.jsonl", "opencode/opencode.db"],
        )

    def test_sqlite_snapshots_open_read_only_without_their_wal(self):
        self.other_agents()
        self.run_script(self.archive)
        for machine, title in (("mac", "mac"), ("agent-vm", "vm")):
            base = self.home / ".local/share/agent-transcripts" / machine
            for path in (
                "opencode/opencode.db",
                "antigravity-cli/conversations/c1.db",
                "antigravity-cli/conversation_summaries.db",
            ):
                store = base / path
                # AgentsView reads uploads from a directory it cannot write.
                store.parent.chmod(0o500)
                self.addCleanup(store.parent.chmod, 0o700)
                db = sqlite3.connect(f"file:{store}?mode=ro", uri=True)
                self.addCleanup(db.close)
                self.assertEqual(db.execute("SELECT title FROM session").fetchall(), [(title,)])
                self.assertEqual(db.execute("PRAGMA journal_mode").fetchone(), ("delete",))

    def test_opencode_snapshot_keeps_only_what_agentsview_reads(self):
        self.other_agents()
        result = self.run_script(self.archive)
        self.assertEqual(result.returncode, 0, result.stderr)
        for machine in ("mac", "agent-vm"):
            store = self.home / ".local/share/agent-transcripts" / machine / "opencode/opencode.db"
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
        for name in ("agent-transcripts", "agent-transcripts-agent-vm"):
            (self.home / ".ssh" / name).write_text("key")
        self.other_agents()
        # Archived before Copilot moved under session-state/: never sent.
        self.write(self.home / ".local/share/agent-transcripts/mac/copilot/s0/events.jsonl", "old")
        result = self.run_script(self.upload)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            self.uploaded(),
            sorted(
                [
                    *(f"agent-transcripts-agent-vm/{p}" for p in ANTIGRAVITY),
                    "agent-transcripts-agent-vm/claude/p/vm.jsonl",
                    "agent-transcripts-agent-vm/codex/2026/vm.jsonl",
                    "agent-transcripts-agent-vm/opencode/opencode.db",
                    *(f"agent-transcripts/{p}" for p in ANTIGRAVITY),
                    "agent-transcripts/claude/p/mac.jsonl",
                    "agent-transcripts/copilot/session-state/s1/events.jsonl",
                    "agent-transcripts/opencode/opencode.db",
                ]
            ),
        )

    def test_dry_run_uploads_nothing(self):
        for name in ("agent-transcripts", "agent-transcripts-agent-vm"):
            (self.home / ".ssh" / name).write_text("key")
        result = subprocess.run(
            [self.upload, "--dry-run"], env=self.env, capture_output=True, text=True, check=False
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(list(self.uploads.rglob("*.jsonl")), [])
        self.assertIn("vm.jsonl", result.stdout)


if __name__ == "__main__":
    unittest.main()
