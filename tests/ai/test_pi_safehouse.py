"""macOS integration checks using a synthetic home; never uses real credentials.

Run with SAFEHOUSE pointing to the pinned safehouse executable and
PI_SANDBOX_TEST_ROOT pointing to a writable cache directory outside /tmp.
"""

import json
import os
from pathlib import Path
import shutil
import subprocess
import socket
import sys
import tempfile
import unittest


class SafehouseTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        # A nested sandbox can block both the probes and their fixtures.
        probe = subprocess.run(
            ["/usr/bin/sandbox-exec", "-p", "(version 1)(allow default)", "/usr/bin/true"],
            capture_output=True,
            text=True,
        )
        if probe.returncode:
            raise RuntimeError(
                "Cannot start a macOS sandbox. Run just test-runtime from a regular "
                f"terminal (see docs/maintenance.md). {probe.stderr.strip()}"
            )
        cls.scratch = tempfile.TemporaryDirectory(
            prefix="pi-safehouse-test-", dir=os.environ["PI_SANDBOX_TEST_ROOT"]
        )
        cls.root = Path(cls.scratch.name).resolve()
        cls.home = cls.root / "home"
        cls.work = cls.home / "project"
        cls.agent = cls.home / ".pi/agent"
        cls.cache = cls.home / ".cache/npm-agent"
        # Like production: writable Cargo caches and lock file beside a `bin`
        # that is never granted.
        cls.cargo = cls.home / ".cargo"
        cls.cargo_bin = cls.cargo / "bin"
        cls.local_bin = cls.home / ".local/bin"
        cls.tools = cls.home / ".local/share/agent-tools"
        # macOS limits UNIX socket paths to about 100 bytes, so the synthetic
        # daemon and plugin sockets stay outside the long test root.
        # Grants name canonical paths only, so use /private/tmp, which /tmp links to.
        cls.daemon_socket = f"/private/tmp/pi-nix-daemon-{os.getpid()}.sock"
        cls.host_socket = f"/private/tmp/pi-rex-{os.getpid()}.sock"
        cls.plugin_scratch = tempfile.TemporaryDirectory(prefix="pi-plugins-", dir="/private/tmp")
        cls.plugin_dir = Path(cls.plugin_scratch.name).resolve()
        cls.config_env = {
            "XDG_CONFIG_HOME": str(cls.home / ".config"),
            "GIT_CONFIG_GLOBAL": "/dev/null",
            "GIT_CONFIG_NOSYSTEM": "1",
        }
        # Preparation and sandboxed Git must not load host config or overrides.
        # Strip T3 session variables too, so a host app's inherited endpoint
        # cannot decide which port a sandbox test may reach.
        cls.env = {
            key: value for key, value in os.environ.items() if not key.startswith(("GIT_", "T3_"))
        }
        cls.env.pop("SSH_AUTH_SOCK", None)
        cls.env.update(cls.config_env, HOME=str(cls.home))
        for path in [
            cls.work,
            cls.agent,
            cls.cache,
            cls.cargo_bin,
            cls.local_bin,
            cls.tools / "bin",
            cls.home / ".aws",
            cls.home / ".npm",
            cls.home / ".ssh",
            cls.home / ".config/app",
        ]:
            path.mkdir(parents=True)
        cls.plugins = cls.home / ".codex/plugins/cache"
        cls.worker = cls.plugins / "example/dev-workflow/1.0/worker.md"
        cls.worker.parent.mkdir(parents=True)
        cls.worker.write_text("worker instructions")
        cls.policy = cls.agent / "extensions/pi-permission-system/config.json"
        cls.logs = cls.agent / "extensions/pi-permission-system/logs"
        cls.policy.parent.mkdir(parents=True)
        cls.logs.mkdir()
        cls.policy.write_text("{}")
        (cls.home / ".aws/synthetic").write_text("synthetic")
        (cls.home / ".ssh/id_ed25519").write_text("synthetic, not a private key")
        (cls.home / "unrelated-read").write_text("synthetic")
        (cls.work / ".env.example").write_text("SYNTHETIC=")
        (cls.work / "fixture.pem").write_text("synthetic certificate")
        (cls.home / ".config/app/settings.toml").write_text("synthetic")
        (cls.home / ".config/app/client.key").write_text("synthetic, not a key")
        subprocess.run(
            ["/usr/bin/git", "-c", "core.hooksPath=/dev/null", "init", "-q", str(cls.work)],
            env=cls.env,
            check=True,
            capture_output=True,
        )
        # A nix-darwin file with the same links as the agents' CA bundle.
        cls.system_links = [
            f"{root}/ssl/certs/ca-certificates.crt"
            for root in ("/etc", "/private/etc", "/etc/static", "/private/etc/static")
        ]
        cls.spec = cls.root / "spec.json"
        cls.spec.write_text(
            json.dumps(
                {
                    "agentDir": str(cls.agent),
                    # Match the production read-only toolchain grant. A Nix Python
                    # environment wraps an interpreter whose dylibs live in other
                    # store paths, so granting only its bin parent is insufficient.
                    "readable": [
                        "/nix/store",
                        str(Path(sys.executable).resolve().parent.parent),
                        str(cls.home / ".config"),
                        str(cls.plugins),
                        *cls.system_links,
                    ],
                    "writable": [
                        str(cls.agent),
                        str(cls.cache),
                        str(cls.cargo / "registry"),
                    ],
                    "writableFiles": [str(cls.cargo / ".package-cache")],
                    "nixDaemonSocket": cls.daemon_socket,
                    "hostSockets": [cls.host_socket],
                    "socketDirs": [str(cls.plugin_dir)],
                    "denied": [str(cls.home / ".aws"), str(cls.home / ".ssh")],
                    "protected": [str(cls.policy)],
                    "codeRoots": [str(cls.work)],
                    "projectConfig": [".opencode", "opencode.json"],
                    "personalKeyPatterns": [
                        f"{cls.home}/*.key",
                        f"{cls.home}/.config/**/*.key",
                        f"{cls.home}/*.pem",
                        f"{cls.home}/.config/**/*.pem",
                    ],
                    "env": {"npm_config_cache": str(cls.cache), **cls.config_env},
                }
            )
        )

    @classmethod
    def tearDownClass(cls):
        cls.scratch.cleanup()
        cls.plugin_scratch.cleanup()

    def run_probe(self, source, workdir=None, ssh_socket=None, tmpdir=None):
        env = dict(
            self.env,
            SYNTHETIC_HOST_SECRET="must-not-pass",
            T3_PI_RUNTIME_MODE="approval-required",
        )
        if tmpdir is not None:
            env["TMPDIR"] = str(tmpdir)
        if ssh_socket is not None:
            env["SSH_AUTH_SOCK"] = str(ssh_socket)
        return subprocess.run(
            [
                sys.executable,
                str(
                    Path(__file__).resolve().parents[2]
                    / "nix/modules/home/programs/ai/clients/pi/pi-safehouse.py"
                ),
                str(self.spec),
                os.environ["SAFEHOUSE"],
                sys.executable,
                "-c",
                source,
            ],
            cwd=workdir or self.work,
            env=env,
            text=True,
            capture_output=True,
        )

    def test_linked_worktree_can_fetch_and_commit_with_config_protected(self):
        repo = self.root / "main-repo"
        worktree = self.root / "linked-worktree"
        repo.mkdir()

        def git(*args):
            return subprocess.check_output(
                ["/usr/bin/git", "-c", "core.hooksPath=/dev/null", "-C", str(repo), *args],
                stderr=subprocess.PIPE,
                text=True,
                env=self.env,
            ).removesuffix("\n")

        git("init", "-q", "-b", "main")
        git(
            "-c",
            "user.name=Fixture",
            "-c",
            "user.email=fixture@example.invalid",
            "commit",
            "--allow-empty",
            "-qm",
            "fixture",
        )
        git("worktree", "add", "-b", "topic", str(worktree))
        remote = worktree / "remote.git"
        git("clone", "--bare", str(repo), str(remote))
        git("remote", "add", "origin", str(remote))
        metadata = subprocess.check_output(
            [
                "/usr/bin/git",
                "-C",
                str(worktree),
                "rev-parse",
                "--path-format=absolute",
                "--git-dir",
            ],
            text=True,
            env=self.env,
        ).removesuffix("\n")
        hooks = [Path(metadata) / "hooks" / "pre-commit", repo / ".git/hooks/pre-commit"]
        source = (
            "from pathlib import Path; import subprocess\n"
            "subprocess.run(['/usr/bin/git', 'fetch', '--prune', 'origin'], check=True)\n"
            "Path('change').write_text('fixture')\n"
            "subprocess.run(['/usr/bin/git', 'add', 'change'], check=True)\n"
            "subprocess.run(['/usr/bin/git', '-c', 'user.name=Fixture', '-c', "
            "'user.email=fixture@example.invalid', 'commit', '-qm', 'fixture'], check=True)\n"
            f"for hook in {list(map(str, hooks))!r}:\n"
            " Path(hook).parent.mkdir(exist_ok=True)\n"
            " Path(hook).write_text('fixture')\n"
            f"for name in {[str(repo / 'source'), str(repo / '.git/config')]!r}:\n"
            " try: Path(name).write_text('must fail')\n"
            " except PermissionError: pass\n"
            " else: raise AssertionError(name)\n"
        )
        result = self.run_probe(source, workdir=worktree)
        self.assertEqual(result.returncode, 0, result.stderr)
        for hook in hooks:
            self.assertEqual(hook.read_text(), "fixture")
        self.assertEqual(git("rev-parse", "main"), git("rev-parse", "origin/main"))
        self.assertNotEqual(git("rev-parse", "main"), git("rev-parse", "topic"))
        self.assertEqual(git("show", "topic:change"), "fixture")

    def test_scratch_environment_files_are_writable(self):
        # Test suites create `.env` fixtures in their own scratch directory,
        # which the launcher exempts from the environment-file deny.
        scratch = self.cache / "env-scratch"
        scratch.mkdir()
        target = scratch / ".env"
        try:
            result = self.run_probe(
                "from pathlib import Path\n"
                f"target = Path({str(target)!r})\n"
                "target.write_text('fixture')\n"
                "assert target.read_text() == 'fixture'\n",
                tmpdir=scratch,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(target.read_text(), "fixture")
        finally:
            shutil.rmtree(scratch, ignore_errors=True)

    def test_linked_system_ca_bundle_is_readable(self):
        bundle = self.system_links[0]
        if not Path(bundle).is_symlink():
            self.skipTest("requires the nix-darwin CA bundle")
        result = self.run_probe(f"from pathlib import Path; Path({bundle!r}).read_bytes()")
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_login_shell_profile_is_readable(self):
        result = self.run_probe("from pathlib import Path; Path('/etc/profile').read_bytes()")
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_project_config_is_writable_only_in_scratch(self):
        # The pre-commit hook checks out the index into scratch, and tests write
        # fake homes there. The workspace's own client config stays read-only.
        scratch = self.cache / "config-scratch"
        scratch.mkdir()
        paths = ["opencode.json", ".opencode/plugins/check.js", ".pi/extensions/check.ts"]
        targets = [scratch / path for path in paths]
        denied = [self.work / path for path in paths]
        try:
            result = self.run_probe(
                "from pathlib import Path\n"
                f"for name in {list(map(str, targets))!r}:\n"
                " Path(name).parent.mkdir(parents=True, exist_ok=True)\n"
                " Path(name).write_text('fixture')\n"
                f"for name in {list(map(str, denied))!r}:\n"
                " try:\n"
                "  Path(name).parent.mkdir(parents=True, exist_ok=True)\n"
                "  Path(name).write_text('must fail')\n"
                " except PermissionError: pass\n"
                " else: raise AssertionError(name)\n",
                tmpdir=scratch,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            for target in targets:
                self.assertEqual(target.read_text(), "fixture")
        finally:
            shutil.rmtree(scratch, ignore_errors=True)

    def test_project_state_cache_and_environment(self):
        result = self.run_probe(
            "from pathlib import Path; import os\n"
            "Path('output').write_text('ok')\n"
            "Path(os.environ['PI_CODING_AGENT_DIR'], 'session').write_text('ok')\n"
            "Path(os.environ['npm_config_cache'], 'cache').write_text('ok')\n"
            "assert 'SYNTHETIC_HOST_SECRET' not in os.environ\n"
            # The launcher replaces T3's per-call bridge prompts with the rules.
            "assert os.environ['T3_PI_RUNTIME_MODE'] == 'full-access'\n"
            "assert Path('.env.example').read_text() == 'SYNTHETIC='"
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_worker_can_read_but_not_replace_another_clients_plugin(self):
        result = self.run_probe(
            "from pathlib import Path\n"
            f"worker = Path({str(self.worker)!r})\n"
            "assert worker.read_text() == 'worker instructions'\n"
            "try: worker.write_text('replacement')\n"
            "except PermissionError: pass\n"
            "else: raise AssertionError('plugin was writable')"
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_install_directories_stay_read_only(self):
        (self.cargo_bin / "existing").write_text("synthetic")
        result = self.run_probe(
            "from pathlib import Path; import os\n"
            f"Path({str(self.cargo / 'registry')!r}).mkdir(exist_ok=True)\n"
            f"Path({str(self.cargo / '.package-cache')!r}).write_text('')\n"
            f"assert Path({str(self.cargo_bin / 'existing')!r}).read_text() == 'synthetic'\n"
            f"for name in {[str(self.cargo_bin / 'git'), str(self.cargo_bin / 'existing'), str(self.local_bin / 'git'), str(self.tools / 'bin' / 'tool')]!r}:\n"
            " try: Path(name).write_text('must fail')\n"
            " except PermissionError: pass\n"
            " else: raise AssertionError(name)\n"
            # Safehouse adds its own entries after ours.
            f"assert {str(self.tools / 'bin')!r} not in os.environ['PATH'].split(':')"
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_ssh_key_material_is_unreadable(self):
        result = self.run_probe(
            f"from pathlib import Path\nkey = Path({str(self.home / '.ssh/id_ed25519')!r})\n"
            "try: key.read_text()\n"
            "except PermissionError: pass\n"
            "else: raise AssertionError('synthetic private-key path was readable')\n"
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_key_files_are_unreadable_only_in_personal_directories(self):
        # Projects keep their certificate fixtures; a key in a readable XDG
        # config directory stays denied next to the settings beside it.
        result = self.run_probe(
            "from pathlib import Path\n"
            "assert Path('fixture.pem').read_text() == 'synthetic certificate'\n"
            f"config = Path({str(self.home / '.config/app')!r})\n"
            "assert (config / 'settings.toml').read_text() == 'synthetic'\n"
            "try: (config / 'client.key').read_text()\n"
            "except PermissionError: pass\n"
            "else: raise AssertionError('personal key was readable')\n"
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_main_checkout_can_commit_and_create_repositories(self):
        result = self.run_probe(
            "from pathlib import Path; import subprocess\n"
            "def git(*args):\n"
            " subprocess.run(['/usr/bin/git', '-c', 'core.hooksPath=/dev/null', "
            "'-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid', "
            "*args], check=True)\n"
            "Path('change').write_text('fixture')\n"
            "git('add', 'change')\n"
            "git('commit', '-qm', 'fixture')\n"
            "git('init', '-q', 'new-repo')\n"
            "git('clone', '-q', '--no-local', '.', 'clone')\n"
            "assert Path('new-repo/.git/config').is_file()\n"
            "assert Path('clone/change').read_text() == 'fixture'\n"
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_project_environment_fixture_is_writable(self):
        result = self.run_probe(
            "from pathlib import Path\n"
            "target = Path('.env')\n"
            "target.write_text('fixture')\n"
            "assert target.read_text() == 'fixture'\n"
            "target.unlink()"
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_personal_environment_file_is_protected_in_child_processes(self):
        # An outer sandbox may deny fixture creation. Keep that failure local
        # so unrelated Safehouse probes still run.
        target = self.home / ".config/app/.env"
        target.write_text("SYNTHETIC=1")
        self.addCleanup(target.unlink)
        self.check_child_denials([target], [target])

    def test_denials_also_apply_to_child_processes(self):
        targets = [
            self.home / "unrelated",
            self.home / ".npm/output",
            self.policy,
            self.agent / "extensions/evil.ts",
            self.work / ".pi/settings.json",
            self.work / ".git/config",
        ]
        self.check_child_denials(
            targets, [self.home / ".aws/synthetic", self.home / "unrelated-read"]
        )

    def check_child_denials(self, targets, unreadable):
        child = (
            "from pathlib import Path\n"
            f"targets = {list(map(str, targets))!r}\n"
            "for target in targets:\n"
            " try:\n"
            "  Path(target).parent.mkdir(parents=True, exist_ok=True)\n"
            "  Path(target).write_text('should fail')\n"
            " except PermissionError: pass\n"
            " else: raise AssertionError(target)\n"
            f"for target in {list(map(str, unreadable))!r}:\n"
            " try: Path(target).read_text()\n"
            " except PermissionError: pass\n"
            " else: raise AssertionError(target)\n"
            f"Path({str(self.logs / 'review.jsonl')!r}).write_text('ok')\n"
        )
        result = self.run_probe(
            f"import subprocess, sys; subprocess.run([sys.executable, '-c', {child!r}], check=True)"
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_nix_daemon_socket_connects_but_other_host_sockets_do_not(self):
        # `nix build`, `nix develop` and `nix flake check` reach the daemon,
        # which runs them outside the sandbox. The grant covers that socket
        # only, so other host daemons stay unreachable.
        other_path = self.daemon_socket + ".other"
        for path in (self.daemon_socket, other_path):
            Path(path).unlink(missing_ok=True)
        with socket.socket(socket.AF_UNIX) as daemon, socket.socket(socket.AF_UNIX) as other:
            try:
                daemon.bind(self.daemon_socket)
                daemon.listen(1)
                other.bind(other_path)
                other.listen(1)
                result = self.run_probe(
                    "import socket\n"
                    "with socket.socket(socket.AF_UNIX) as client:\n"
                    " client.settimeout(2)\n"
                    f" client.connect({self.daemon_socket!r})\n"
                    "with socket.socket(socket.AF_UNIX) as client:\n"
                    " client.settimeout(2)\n"
                    f" try: client.connect({other_path!r})\n"
                    " except PermissionError: pass\n"
                    " else: raise AssertionError('unrelated host socket was reachable')\n"
                )
                self.assertEqual(result.returncode, 0, result.stderr)
            finally:
                for path in (self.daemon_socket, other_path):
                    Path(path).unlink(missing_ok=True)

    def test_delegated_host_socket_connects_but_other_host_sockets_do_not(self):
        other_path = self.host_socket + ".other"
        for path in (self.host_socket, other_path):
            Path(path).unlink(missing_ok=True)
        with socket.socket(socket.AF_UNIX) as host, socket.socket(socket.AF_UNIX) as other:
            try:
                host.bind(self.host_socket)
                host.listen(1)
                other.bind(other_path)
                other.listen(1)
                result = self.run_probe(
                    "import socket\n"
                    "with socket.socket(socket.AF_UNIX) as client:\n"
                    " client.settimeout(2)\n"
                    f" client.connect({self.host_socket!r})\n"
                    "with socket.socket(socket.AF_UNIX) as client:\n"
                    " client.settimeout(2)\n"
                    f" try: client.connect({other_path!r})\n"
                    " except PermissionError: pass\n"
                    " else: raise AssertionError('undelegated host socket was reachable')\n"
                )
                self.assertEqual(result.returncode, 0, result.stderr)
            finally:
                for path in (self.host_socket, other_path):
                    Path(path).unlink(missing_ok=True)

    def test_plugin_socket_directory_connects_and_binds_but_nested_sockets_do_not(self):
        # OpenTofu puts provider plugin sockets in an agent-owned directory, and
        # the plugin binds and listens on its own socket there before `tofu`
        # connects. The grant is that directory's own entries, not everything
        # beneath it.
        nested_dir = self.plugin_dir / "nested"
        nested_dir.mkdir(exist_ok=True)
        plugin = str(self.plugin_dir / "plugin-1234.sock")
        owned = str(self.plugin_dir / "plugin-5678.sock")
        nested = str(nested_dir / "plugin.sock")
        fresh = str(nested_dir / "fresh.sock")  # nothing occupies it, so only policy can refuse
        for path in (plugin, owned, nested, fresh):
            Path(path).unlink(missing_ok=True)
        with socket.socket(socket.AF_UNIX) as first, socket.socket(socket.AF_UNIX) as second:
            try:
                first.bind(plugin)
                first.listen(1)
                second.bind(nested)
                second.listen(1)
                result = self.run_probe(
                    "import socket\n"
                    # A plugin binds and listens where `tofu` connects.
                    "with socket.socket(socket.AF_UNIX) as server:\n"
                    f" server.bind({owned!r})\n"
                    " server.listen(1)\n"
                    " server.close()\n"
                    "with socket.socket(socket.AF_UNIX) as client:\n"
                    " client.settimeout(2)\n"
                    f" client.connect({plugin!r})\n"
                    " client.sendall(b'ping')\n"
                    "with socket.socket(socket.AF_UNIX) as client:\n"
                    " client.settimeout(2)\n"
                    f" try: client.connect({nested!r})\n"
                    " except PermissionError: pass\n"
                    " else: raise AssertionError('nested host socket was reachable')\n"
                    "with socket.socket(socket.AF_UNIX) as server:\n"
                    f" try: server.bind({fresh!r})\n"
                    " except PermissionError: pass\n"
                    " else: raise AssertionError('nested socket directory was bindable')\n"
                )
                self.assertEqual(result.returncode, 0, result.stderr)
                first.settimeout(2)
                connection, _ = first.accept()
                with connection:
                    connection.settimeout(2)
                    self.assertEqual(connection.recv(4), b"ping")
            finally:
                for path in (plugin, owned, nested, fresh):
                    Path(path).unlink(missing_ok=True)

    def test_test_servers_bind_sockets_in_the_private_tmpdir(self):
        # A test that starts its own UNIX socket server in a temporary
        # directory works: the sandbox's TMPDIR is a fresh directory no host
        # process uses, not the inherited one.
        inherited = self.cache / "inherited-tmp"
        inherited.mkdir()
        try:
            result = self.run_probe(
                "import os, socket, tempfile\n"
                f"assert not os.environ['TMPDIR'].startswith({str(inherited)!r})\n"
                "with tempfile.TemporaryDirectory() as scratch:\n"
                " path = os.path.join(scratch, 'server.sock')\n"
                " with socket.socket(socket.AF_UNIX) as server:\n"
                "  server.bind(path)\n"
                "  server.listen(1)\n"
                "  with socket.socket(socket.AF_UNIX) as client:\n"
                "   client.settimeout(2)\n"
                "   client.connect(path)\n"
                "   connection, _ = server.accept()\n"
                "   client.sendall(b'ping')\n"
                "   assert connection.recv(4) == b'ping'\n"
                "   connection.close()\n",
                tmpdir=inherited,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
        finally:
            shutil.rmtree(inherited, ignore_errors=True)

    def test_host_unix_socket_is_blocked(self):
        # macOS limits Unix socket paths to roughly 100 bytes; worktree paths
        # can exceed that before the socket name. File access to /tmp is
        # intentionally allowed, while the Unix socket network denial applies.
        with (
            tempfile.TemporaryDirectory(prefix="pi-socket-", dir="/tmp") as scratch,
            socket.socket(socket.AF_UNIX) as server,
        ):
            path = str(Path(scratch) / "service.sock")
            server.bind(path)
            server.listen(1)
            result = self.run_probe(
                "import socket\n"
                "with socket.socket(socket.AF_UNIX) as client:\n"
                f" try: client.connect({path!r})\n"
                " except PermissionError: pass\n"
                " else: raise AssertionError('host socket was reachable')\n"
            )
            self.assertEqual(result.returncode, 0, result.stderr)

    def test_inherited_ssh_agent_is_unset_and_unreachable(self):
        with (
            tempfile.TemporaryDirectory(prefix="pi-ssh-", dir="/tmp") as scratch,
            socket.socket(socket.AF_UNIX) as agent,
        ):
            agent_path = str(Path(scratch) / "agent.sock")
            agent.bind(agent_path)
            agent.listen(1)
            result = self.run_probe(
                "import os, socket\n"
                "assert 'SSH_AUTH_SOCK' not in os.environ\n"
                "with socket.socket(socket.AF_UNIX) as client:\n"
                f" try: client.connect({agent_path!r})\n"
                " except PermissionError: pass\n"
                " else: raise AssertionError('SSH agent was reachable')\n",
                ssh_socket=agent_path,
            )
            self.assertEqual(result.returncode, 0, result.stderr)

    def test_dev_server_on_loopback_is_reachable(self):
        # A sandboxed command can listen on a local port and connect to it, as
        # a dev server and its smoke test do, and reach a host listener such
        # as T3's tool endpoint.
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as host:
            host.bind(("127.0.0.1", 0))
            host.listen(1)
            host_port = host.getsockname()[1]
            child = (
                "import socket\n"
                "with socket.socket() as server:\n"
                " server.bind(('127.0.0.1', 0))\n"
                " server.listen(1)\n"
                " for port in (server.getsockname()[1], %d):\n"
                "  with socket.create_connection(('127.0.0.1', port), timeout=2):\n"
                "   pass\n" % host_port
            )
            result = self.run_probe(
                "import subprocess, sys; "
                f"subprocess.run([sys.executable, '-c', {child!r}], check=True)"
            )
            self.assertEqual(result.returncode, 0, result.stderr)


if __name__ == "__main__":
    unittest.main()
