"""Exercise the private host known-host writer against temporary host directories."""

import contextlib
import importlib.util
import io
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from unittest.mock import patch


SCRIPT = Path(__file__).resolve().parents[2] / "nix/scripts/known-host.py"
spec = importlib.util.spec_from_file_location("known_host", SCRIPT)
known_host = importlib.util.module_from_spec(spec)
spec.loader.exec_module(known_host)

KEY = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOaVuB4y8Shjne3rkzVACiLwFQ6MUvqFUnfoYmKN8gVR"
OTHER = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINwd4hX29SwWUkLuM/m/XWzda5vFVjEAV2w/qr2bvwex"
RSA = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABgQDExampleRsaKeyMaterialForTests0000"


class ParseTests(unittest.TestCase):
    def test_keyscan_response(self):
        self.assertEqual(known_host.parse_keys(f"git.example.test {KEY}"), [KEY])

    def test_known_hosts_marker(self):
        for marker in ("@revoked", "@cert-authority"):
            with self.subTest(marker=marker), self.assertRaisesRegex(SystemExit, marker):
                known_host.parse_keys(f"{marker} git.example.test {KEY}")

    def test_ssh_keygen_found_header(self):
        self.assertEqual(known_host.parse_keys("# Host git.example.test found: line 3"), [])

    def test_prefers_ed25519(self):
        found = known_host.parse_keys(f"host {RSA}\nhost {KEY}")
        self.assertEqual(known_host.choose(found), KEY)

    def test_ignores_unknown_types(self):
        self.assertEqual(known_host.parse_keys("host ssh-unknown AAAA"), [])


class FingerprintTests(unittest.TestCase):
    def test_matches_openssh(self):
        with tempfile.TemporaryDirectory() as directory:
            public = Path(directory) / "host.pub"
            public.write_text(KEY + "\n")
            result = subprocess.run(
                ["ssh-keygen", "-lf", str(public)], capture_output=True, text=True, check=True
            )
        self.assertEqual(known_host.fingerprint(KEY), result.stdout.split()[1])


class HostDirTestCase(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.host_dir = self.root / "host"
        self.host_dir.mkdir()
        self.default = self.host_dir / "default.nix"
        self.default.write_text(
            "{\n"
            '  userName = "fixture";\n'
            "  darwinModules = [ ];\n"
            "  homeModules = [ ];\n"
            "}\n"
        )
        self.home = self.root / "home"
        (self.home / ".ssh").mkdir(parents=True)
        home_patch = patch.object(Path, "home", return_value=self.home)
        home_patch.start()
        self.addCleanup(home_patch.stop)

    def run_cli(self, *args):
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            return known_host.main(["--host-dir", str(self.host_dir), *args])

    def state(self):
        return json.loads((self.host_dir / known_host.STATE).read_text())


class ApplyTests(HostDirTestCase):
    def test_writes_only_json_configuration(self):
        original = self.default.read_bytes()
        self.assertEqual(self.run_cli("forge.example.test", "--key", KEY), 0)
        self.assertEqual(self.state()["hosts"]["forge-example-test"], {
            "hostNames": ["forge.example.test"],
            "publicKey": KEY,
        })
        self.assertEqual(original, self.default.read_bytes())
        self.assertFalse((self.host_dir / "ssh-known-hosts.nix").exists())

    def test_second_run_changes_nothing(self):
        self.run_cli("forge.example.test", "--key", KEY)
        names = ("ssh-known-hosts.json", "default.nix")
        before = {name: (self.host_dir / name).read_text() for name in names}
        self.assertEqual(self.run_cli("forge.example.test", "--key", KEY), 0)
        after = {name: (self.host_dir / name).read_text() for name in names}
        self.assertEqual(before, after)

    def test_rejects_nonliteral_hosts_before_writing(self):
        for host in ("example.test\n", "*.example.test", "a,b"):
            with self.subTest(host=host), contextlib.redirect_stderr(io.StringIO()):
                with self.assertRaises(SystemExit):
                    self.run_cli(host, "--key", KEY)
                self.assertFalse((self.host_dir / known_host.STATE).exists())

    def test_non_default_port_uses_bracketed_name(self):
        self.run_cli("forge.example.test", "--port", "2222", "--key", KEY)
        self.assertEqual(self.state()["hosts"]["forge-example-test-2222"]["hostNames"],
                         ["[forge.example.test]:2222"])

    def test_rejects_changed_key_without_force(self):
        self.run_cli("forge.example.test", "--key", KEY)
        with self.assertRaises(SystemExit):
            self.run_cli("forge.example.test", "--key", OTHER)
        self.assertEqual(self.state()["hosts"]["forge-example-test"]["publicKey"], KEY)
        self.assertEqual(self.run_cli("forge.example.test", "--key", OTHER, "--force"), 0)
        self.assertEqual(self.state()["hosts"]["forge-example-test"]["publicKey"], OTHER)

    def test_rejects_wrong_fingerprint(self):
        with self.assertRaises(SystemExit):
            self.run_cli("forge.example.test", "--key", KEY, "--fingerprint", "SHA256:wrong")

    def test_accepts_matching_fingerprint(self):
        expected = known_host.fingerprint(KEY)
        self.assertEqual(
            self.run_cli("forge.example.test", "--key", KEY, "--fingerprint", expected), 0
        )

    def test_key_file_source(self):
        public = self.root / "forge.pub"
        public.write_text(f"forge.example.test {KEY}\n")
        self.assertEqual(self.run_cli("forge.example.test", "--key-file", str(public)), 0)
        self.assertEqual(self.state()["hosts"]["forge-example-test"]["publicKey"], KEY)

    def test_old_generated_module_requires_migration_before_write(self):
        old = self.host_dir / "ssh-known-hosts.nix"
        old.write_text("# Generated by `just known-host` from ssh-known-hosts.json.\n")
        with self.assertRaisesRegex(SystemExit, "old generated"):
            self.run_cli("forge.example.test", "--key", KEY, "--force")
        self.assertFalse((self.host_dir / known_host.STATE).exists())

    def test_second_host_is_added(self):
        self.run_cli("forge.example.test", "--key", KEY)
        self.run_cli("other.example.test", "--port", "2222", "--key", OTHER)
        hosts = self.state()["hosts"]
        self.assertEqual(
            {name: entry["hostNames"] for name, entry in hosts.items()},
            {
                "forge-example-test": ["forge.example.test"],
                "other-example-test-2222": ["[other.example.test]:2222"],
            },
        )

    def test_missing_host_dir_fails(self):
        with self.assertRaises(SystemExit):
            known_host.main(["--host-dir", str(self.root / "absent"), "forge.example.test",
                             "--key", KEY])


@unittest.skipUnless(shutil.which("ssh-keygen"), "requires ssh-keygen")
class LocalTrustTests(HostDirTestCase):
    def setUp(self):
        super().setUp()
        self.known_hosts = self.home / ".ssh/known_hosts"
        self.known_hosts.write_text(f"forge.example.test {KEY}\n")

    def test_refuses_marked_local_record_even_with_explicit_key(self):
        for marker in ("@revoked", "@cert-authority"):
            with self.subTest(marker=marker):
                self.known_hosts.write_text(f"{marker} forge.example.test {KEY}\n")
                with self.assertRaisesRegex(SystemExit, marker):
                    self.run_cli("forge.example.test", "--key", KEY, "--force")
                self.assertFalse((self.host_dir / known_host.STATE).exists())

    def test_uses_locally_trusted_key(self):
        self.assertEqual(self.run_cli("forge.example.test"), 0)
        self.assertEqual(self.state()["hosts"]["forge-example-test"]["publicKey"], KEY)

    def test_rejects_different_explicit_key(self):
        with self.assertRaises(SystemExit):
            self.run_cli("forge.example.test", "--key", OTHER)
        self.assertFalse((self.host_dir / known_host.STATE).exists())
        self.assertEqual(self.run_cli("forge.example.test", "--key", OTHER, "--force"), 0)
        self.assertEqual(self.state()["hosts"]["forge-example-test"]["publicKey"], OTHER)


if __name__ == "__main__":
    unittest.main()
