"""Run the built transcript archive and upload scripts against synthetic data.

The scripts are built from commands.nix with a fake `ssh` that runs the remote
side of rsync locally, so nothing contacts a VM or the homelab. For uploads the
fake runs rsync into a directory named after the key file, as the homelab
names a machine by its key.
"""

import os
from pathlib import Path
import shutil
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
in pkgs.linkFarm "agent-transcripts" { inherit (commands) archive upload; }
"""

# The VM answers as FAKE_VM_HOME unless FAKE_VM_DOWN is set; any other host is
# an upload target that records the key it was reached with.
FAKE_SSH = """#!/bin/sh
while [ "$#" -gt 0 ]; do
  case "$1" in
    -o|-p|-i|-l) [ "$1" = -i ] && key=$2; shift 2 ;;
    -*) shift ;;
    *) break ;;
  esac
done
host=$1; shift
if [ "$host" = agent-vm ]; then
  [ -z "$FAKE_VM_DOWN" ] || exit 255
  cd "$FAKE_VM_HOME" && exec "$@"
fi
echo "$key" >> "$FAKE_UPLOAD_LOG"
mkdir -p "$FAKE_UPLOAD_ROOT/$(basename "$key")"
cd "$FAKE_UPLOAD_ROOT/$(basename "$key")" && exec "$@"
"""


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

    def setUp(self):
        for path in (self.home, self.vm_home, self.uploads):
            shutil.rmtree(path, ignore_errors=True)
        self.log.unlink(missing_ok=True)
        (self.home / ".ssh").mkdir(parents=True)
        (self.home / ".config/agent-transcripts").mkdir(parents=True)
        (self.home / ".config/agent-transcripts/upload-host").write_text("history.example\n")
        self.write(self.home / ".claude/projects/p/mac.jsonl", "mac")
        self.write(self.vm_home / ".claude/projects/p/vm.jsonl", "vm")
        self.write(self.vm_home / ".codex/sessions/2026/vm.jsonl", "vm-codex")
        self.write(self.vm_home / ".claude/projects/p/ignored.txt", "no")

    def write(self, path, text):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)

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
