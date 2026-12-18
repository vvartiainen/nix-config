"""Check launch-path validation without credentials or a nested OS sandbox."""

import importlib.util
import io
import json
import os
from pathlib import Path
import re
import shutil
import sys
import tempfile
import unittest
from unittest.mock import patch


module_spec = importlib.util.spec_from_file_location(
    "pi_safehouse",
    Path(__file__).resolve().parents[2] / "nix/modules/home/programs/ai/clients/pi/pi-safehouse.py",
)
launcher = importlib.util.module_from_spec(module_spec)
module_spec.loader.exec_module(launcher)


def option(command, name):
    """Return the value of Safehouse's --name=value option."""
    return next(arg.split("=", 1)[1] for arg in command if arg.startswith(f"--{name}="))


def granted(command):
    """Return every directory granted with --add-dirs or --add-dirs-ro."""
    grants = []
    for arg in command:
        if arg.startswith(("--add-dirs=", "--add-dirs-ro=")):
            grants.extend(arg.split("=", 1)[1].split(":"))
    return grants


def rule_matching(profile, fragment):
    """Return the one-line profile rule that contains fragment."""
    return next(line for line in profile.splitlines() if fragment in line)


def exemptions(rule):
    """Return the directories a rule exempts with (require-not (subpath ...))."""
    return re.findall(r'\(require-not \(subpath "([^"]+)"\)\)', rule)


def read_denied(rule, path):
    """Evaluate a one-line regex deny rule, with its exemptions, for path.

    Covers the forms the launcher writes: `(regex #"...")` conditions,
    `(require-not (regex #"..."))` and `(require-not (subpath "..."))`.
    Seatbelt regexes are POSIX extended; the launcher's use Python's syntax too.
    """
    negated = re.findall(r'\(require-not \(regex #"([^"]+)"\)\)', rule)
    required = re.findall(r'(?<!require-not )\(regex #"([^"]+)"\)', rule)
    return (
        all(re.search(regex, path) for regex in required)
        and not any(re.search(regex, path) for regex in negated)
        and not any(contains(root, path) for root in exemptions(rule))
    )


def contains(root, path):
    return path == root or path.startswith(root.rstrip("/") + "/")


@unittest.skipUnless(sys.platform == "darwin", "macOS: Seatbelt sandbox profile under /private/tmp")
class StartupTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name).resolve()
        self.agent = self.root / "state"
        self.cache = self.root / "cache"
        # The macOS per-user temp directory, as confstr reports it: outside
        # the workspace, like the real one under /var/folders.
        self.user_tmp = self.root / "folders" / "T"

    def launch(self, *, cwd=None, env=(), args=("pi",), user_tmp=None, **spec):
        """Run the launcher with a synthetic spec and return what reached Safehouse."""
        path = self.root / "spec.json"
        spec = {
            "agentDir": str(self.agent),
            "readable": [],
            "writable": [str(self.agent), str(self.cache)],
            "denied": [],
            "protected": [],
            "env": {},
            **spec,
        }
        # None drops a default key, as for a client without Pi's agent dir.
        path.write_text(
            json.dumps({key: value for key, value in spec.items() if value is not None})
        )
        captured = {}

        def call(command, env):
            # The profile overlay is temporary, so read it during the call.
            profile = Path(option(command, "append-profile")).read_text()
            tmpdir_existed = Path(env.get("TMPDIR", "")).is_dir()
            captured.update(
                command=command, env=env, profile=profile, tmpdir_existed=tmpdir_existed
            )
            return 0

        # Start from an empty environment: a test run inside a Pi or T3 session
        # would otherwise hand its own agent variables to the launcher. Keep
        # PATH so the launcher still finds git.
        host = {"PATH": os.environ.get("PATH", ""), "HOME": str(self.root / "home")}
        with (
            patch.object(launcher.sys, "argv", ["launcher", str(path), "safehouse", *args]),
            patch.object(launcher.Path, "cwd", return_value=cwd or self.root),
            patch.dict(os.environ, {**host, "TMPDIR": str(self.root), **dict(env)}, clear=True),
            patch.object(launcher.subprocess, "call", side_effect=call) as run,
            patch.object(launcher.os, "confstr", return_value=f"{user_tmp or self.user_tmp}/"),
        ):
            self.assertEqual(launcher.main(), 0)
        run.assert_called_once()
        return captured

    def test_generated_policy_expressions_are_balanced(self):
        spec = {"agentDir": "/tmp/agent", "writable": [], "denied": [], "protected": []}
        profile = launcher.make_profile(spec, "/tmp/project", ["/tmp"])
        # Ignore quoted strings (including regexes): paths may
        # contain parentheses and escaped quotes.
        depth = 0
        for token in re.findall(r'"(?:\\.|[^"\\])*"|[()]', profile):
            if token == "(":
                depth += 1
            elif token == ")":
                depth -= 1
                self.assertGreaterEqual(depth, 0, profile)
        self.assertEqual(depth, 0, profile)

    def test_optional_paths_and_first_launch_directories(self):
        existing = self.root / "existing"
        existing.mkdir()
        missing = self.root / ".gitconfig"
        broken = self.root / "broken-profile"
        broken.symlink_to(self.root / "absent-target")
        for include_existing in (True, False):
            with self.subTest(include_existing=include_existing):
                for directory in (self.agent, self.cache):
                    shutil.rmtree(directory, ignore_errors=True)
                readable = [str(missing), str(broken)]
                if include_existing:
                    readable.append(str(existing))
                command = self.launch(readable=readable, args=("pi", "--version"))["command"]
                self.assertIn("--enable=clipboard", command)
                self.assertTrue(all(path and Path(path).exists() for path in granted(command)))
                readonly = [
                    path
                    for arg in command
                    if arg.startswith("--add-dirs-ro=")
                    for path in arg.split("=", 1)[1].split(":")
                ]
                self.assertEqual(readonly, [str(existing)] if include_existing else [])
                self.assertTrue(self.agent.is_dir())
                self.assertTrue(self.cache.is_dir())
                self.assertFalse(missing.exists())
                self.assertEqual(command[-2:], ["pi", "--version"])

    def test_home_and_root_do_not_grant_the_working_directory(self):
        # Host apps probe the CLI from $HOME; that must start, but must not make
        # the home directory (or /) the writable workspace.
        home = self.root / "home"
        home.mkdir()
        for cwd in (home, Path("/")):
            with self.subTest(cwd=cwd):
                command = self.launch(cwd=cwd, args=("pi", "--version"))["command"]
                grants = granted(command)
                self.assertNotIn(str(home), grants)
                self.assertNotIn("/", grants)
                workdir = option(command, "workdir")
                self.assertNotIn(str(home), workdir)
                self.assertNotEqual(workdir, "/")

    def test_t3_session_variables_reach_the_sandboxed_process(self):
        # T3 Code hands its MCP endpoint, runtime mode and injected extension to
        # Pi through T3_* variables; unrelated host variables stay withheld.
        command = self.launch(
            env={
                "T3_PI_RUNTIME_MODE": "approval-required",
                "T3_MCP_URL": "http://127.0.0.1:3773/mcp",
                "SYNTHETIC_HOST_SECRET": "must-not-pass",
            }
        )["command"]
        passed = option(command, "env-pass").split(",")
        self.assertIn("T3_PI_RUNTIME_MODE", passed)
        self.assertIn("T3_MCP_URL", passed)
        self.assertNotIn("SYNTHETIC_HOST_SECRET", passed)

    def test_other_clients_get_their_own_config_rules_and_variables(self):
        # OpenCode shares the launcher. It names no agent dir, so none of Pi's
        # rules or variables apply; its project config is read-only in every
        # directory, and only the host variables its spec lists pass.
        host = {
            "OPENCODE_CONFIG_CONTENT": "{}",
            "DEEPSEEK_API_KEY": "unset",
            "SYNTHETIC_HOST_SECRET": "must-not-pass",
        }
        launched = self.launch(
            agentDir=None,
            name="opencode",
            projectConfig=[".opencode", "opencode.json"],
            passEnv=["OPENCODE_CONFIG_CONTENT"],
            env=host,
            args=("opencode", "serve", "--port=4096"),
        )
        profile, command = launched["profile"], launched["command"]
        for regex in (r"/\.opencode(/|$)", r"/opencode\.json(/|$)"):
            self.assertTrue(rule_matching(profile, regex).startswith("(deny file-write* "))
        self.assertNotIn(r"\.pi(/|$)", profile)
        self.assertNotIn("/extensions", profile)
        passed = option(command, "env-pass").split(",")
        self.assertIn("OPENCODE_CONFIG_CONTENT", passed)
        for withheld in ("DEEPSEEK_API_KEY", "SYNTHETIC_HOST_SECRET", "PI_CODING_AGENT_DIR"):
            self.assertNotIn(withheld, passed)
        self.assertNotIn("PI_CODING_AGENT_DIR", launched["env"])
        self.assertEqual(command[-3:], ["opencode", "serve", "--port=4096"])
        # Pi keeps its own rules and variables.
        pi = self.launch(passEnv=["DEEPSEEK_API_KEY"], env=host)
        self.assertIn(r"\.pi(/|$)", pi["profile"])
        self.assertEqual(pi["env"]["PI_CODING_AGENT_DIR"], str(self.agent))
        pi_passed = option(pi["command"], "env-pass").split(",")
        self.assertIn("DEEPSEEK_API_KEY", pi_passed)
        self.assertNotIn("OPENCODE_CONFIG_CONTENT", pi_passed)

    def test_t3_bridge_prompts_give_way_to_the_sandbox_rules(self):
        # T3 maps Auto to approval-required, where its bridge asks before every
        # tool call; Safehouse and the permission extension decide instead.
        for mode, expected in (
            ("approval-required", "full-access"),
            ("auto-accept-edits", "full-access"),
            ("full-access", "full-access"),
        ):
            with self.subTest(mode=mode):
                env = self.launch(env={"T3_PI_RUNTIME_MODE": mode})["env"]
                self.assertEqual(env["T3_PI_RUNTIME_MODE"], expected)
        self.assertNotIn("T3_PI_RUNTIME_MODE", self.launch()["env"])

    def test_key_files_are_denied_only_in_personal_directories(self):
        # The shared policy protects `.pem` and `.key` files directly in the
        # home directory and anywhere under XDG config and state. Projects,
        # worktrees, scratch and the Nix store hold certificate and key
        # fixtures that evaluation and tests read, such as nixpkgs' ACME test
        # certificates.
        home = self.root / "home"
        config, state = home / ".config", home / ".local/state"
        patterns = [
            f"{home}/*.key",
            f"{config}/**/*.key",
            f"{state}/**/*.key",
            f"{home}/*.pem",
            f"{config}/**/*.pem",
            f"{state}/**/*.pem",
        ]
        work = self.root / "work"
        work.mkdir()
        profile = self.launch(cwd=work, personalKeyPatterns=patterns)["profile"]
        rules = [
            line
            for line in profile.splitlines()
            if line.startswith("(deny file-read* file-write* ") and "regex" in line
        ]

        def is_denied(path):
            return any(read_denied(rule, str(path)) for rule in rules)

        for path in (
            home / "personal.key",
            home / "server.pem",
            config / "service.key",
            config / "app/nested/client.pem",
            state / "tool/token.key",
        ):
            with self.subTest(path=path):
                self.assertTrue(is_denied(path))
        for path in (
            work / "tests/fixtures/server.pem",
            work / "root.key",
            Path("/nix/store/abc-source/nixos/tests/common/acme/server/acme.test.cert.pem"),
            Path("/nix/store/abc-source/pkgs/by-name/dn/dns-root-data/root.key"),
            self.root / "scratch/fixture.key",
            home / "project/fixture.pem",
            home / ".config.key.bak",
        ):
            with self.subTest(path=path):
                self.assertFalse(is_denied(path))

    def test_system_known_hosts_are_granted_by_literal(self):
        # The system file the private darwin module writes is a symlink into the
        # store, and Safehouse resolves what it grants, so a run that named it
        # only through `readable` would grant the store file and leave the links
        # unread. Grant each spelling by literal instead.
        paths = [
            "/etc/ssh/ssh_known_hosts",
            "/private/etc/ssh/ssh_known_hosts",
            "/etc/static/ssh/ssh_known_hosts",
            "/private/etc/static/ssh/ssh_known_hosts",
        ]
        profile = self.launch(knownHosts=paths)["profile"]
        for path in paths:
            with self.subTest(path=path):
                self.assertIn(f'(allow file-read* (literal "{path}"))', profile)
        # Host verification is not key access: this grants no ~/.ssh path, and
        # the nix-darwin symlink target keeps its traversal through /etc/static.
        self.assertIn('(allow file-read-metadata (literal "/private/etc/static"))', profile)

    def test_symlinked_readable_files_are_granted_by_literal(self):
        # Home Manager links files such as the Agent Hub config into the store.
        # Safehouse resolves what it grants, so the link itself needs a literal.
        target = self.root / "store-config.json"
        target.write_text("{}")
        link = self.root / "home/.config/agent-hub/config.json"
        link.parent.mkdir(parents=True)
        link.symlink_to(target)
        plain = self.root / "home/.config/plain.json"
        plain.write_text("{}")
        profile = self.launch(readable=[str(link), str(plain)])["profile"]
        self.assertIn(f'(allow file-read* (literal "{link}"))', profile)
        self.assertNotIn(f'(literal "{plain}")', profile)

    def test_no_known_hosts_paths_grants_nothing_extra(self):
        # A host without the private module has no system file to verify against.
        self.assertNotIn("ssh_known_hosts", self.launch()["profile"])

    def test_path_entries_resolve_away_from_profile_symlinks(self):
        # Safehouse grants the store, not the profile symlinks PATH names, so a
        # lookup of `mcp-nixos` under ~/.nix-profile/bin fails with EPERM.
        store_bin = self.root / "store" / "profile" / "bin"
        store_bin.mkdir(parents=True)
        profile = self.root / ".nix-profile"
        profile.symlink_to(self.root / "store" / "profile")
        plain = self.root / "bin"
        plain.mkdir()
        env = self.launch(
            env={
                "PATH": f"{profile / 'bin'}:{plain}:{self.root / 'absent'}:{plain}",
            }
        )["env"]
        self.assertEqual(env["PATH"], f"{store_bin}:{plain}")

    def test_project_hook_files_are_read_only_in_every_repository_but_scratch(self):
        # Other clients run these hooks outside their sandbox, so the workspace
        # and the code roots keep them read-only. Scratch copies are the
        # agent's own: the pre-commit hook checks out the index there, and
        # tests write fake homes with hook settings.
        work = self.root / "work"
        work.mkdir()
        scratch = self.root / "scratch"
        scratch.mkdir()
        worktrees = self.root / "worktrees"
        profile = self.launch(
            cwd=work,
            env={"TMPDIR": str(scratch)},
            codeRoots=[str(worktrees)],
            projectHooks=[".claude/settings.json", ".github/hooks"],
        )["profile"]
        for regex in (r"/\.claude/settings\.json(/|$)", r"/\.github/hooks(/|$)"):
            with self.subTest(regex=regex):
                rule = rule_matching(profile, regex)
                self.assertTrue(rule.startswith("(deny file-write* "), rule)
                # Worktree roots stay denied: `git worktree add` there writes
                # the checkout's hook files too.
                self.assertCountEqual(
                    exemptions(rule), [str(scratch), str(self.user_tmp), "/tmp", "/private/tmp"]
                )

        pi_rule = rule_matching(profile, r"/\.pi(/|$)")
        self.assertCountEqual(
            exemptions(pi_rule),
            [str(self.agent), str(scratch), str(self.user_tmp), "/tmp", "/private/tmp"],
        )

    def test_host_loopback_stays_open_for_dev_servers(self):
        # Agents start and probe their own dev servers, and T3's injected tools
        # use a loopback port, so the profile adds no localhost deny.
        spec = {
            "agentDir": "/state",
            "readable": [],
            "writable": [],
            "denied": [],
            "protected": [],
            "env": {},
        }
        profile = launcher.make_profile(spec, "/work", ["/tmp"])
        self.assertNotIn('(remote ip "localhost', profile)
        # UNIX sockets stay closed apart from the delegated ones.
        self.assertIn("(remote unix-socket)", profile)

    def test_existing_git_metadata_stays_read_only_but_new_repositories_work(self):
        # `git init` and `git clone` are ordinary sandboxed work, so the blanket
        # `.git/config` and `.git/hooks` deny is gone. The git directories of
        # repositories that already exist keep their config protected, a linked
        # worktree's pointer file cannot be repointed, and hooks stay writable.
        repo = self.root / "repo"
        repo.mkdir()
        pointer = repo / ".git"
        pointer.write_text("gitdir: /elsewhere/worktrees/topic\n")
        git_dir = self.root / "elsewhere" / "worktrees" / "topic"
        (git_dir / "hooks").mkdir(parents=True)
        (git_dir / "config").write_text("[core]\n")
        with patch.object(launcher, "worktree_git_dirs", return_value=[str(git_dir)]):
            profile = self.launch(cwd=repo)["profile"]
        for protected in (git_dir / "config", pointer):
            self.assertIn(f'(deny file-write* (subpath "{protected}"))', profile)
        self.assertNotIn(f'(subpath "{git_dir / "hooks"}")', profile)
        self.assertNotIn(r'(regex #"/\.git/(config$|hooks(/|$))")', profile)

    def test_existing_project_git_configs_stay_read_only(self):
        # The code roots are writable, so protect each existing repository's
        # config there, including grouped ones; a new clone still writes its own.
        projects = self.root / "prog"
        worktrees = self.root / "worktrees"
        configs = [
            projects / "other/.git/config",
            projects / "group/nested/.git/config",
            worktrees / "standalone/.git/config",
        ]
        for config in configs:
            config.parent.mkdir(parents=True)
            config.write_text("[core]\n")
        work = self.root / "work"
        work.mkdir()
        profile = self.launch(cwd=work, codeRoots=[str(projects), str(worktrees)])["profile"]
        for config in configs:
            self.assertIn(f'(deny file-write* (subpath "{config}"))', profile)
        self.assertNotIn(r"\.git/config", profile)

    def test_playwright_chromium_gets_narrow_mach_and_singleton_grants(self):
        # Playwright's Chromium checks a pid-named Mach service into the
        # bootstrap namespace so its children can find it, and the full Chrome
        # build binds a ProcessSingleton socket in the per-user temp directory.
        profile = self.launch()["profile"]
        for operation in ("mach-register", "mach-lookup"):
            regexes = re.findall(
                rf'\(allow {operation} \(global-name-regex #"([^"]+)"\)\)', profile
            )
            self.assertTrue(regexes, profile)
            for name in (
                "org.chromium.Chromium.MachPortRendezvousServer.123",
                "com.google.chrome.for.testing.MachPortRendezvousServer.123",
            ):
                with self.subTest(operation=operation, name=name):
                    self.assertTrue(any(re.search(regex, name) for regex in regexes))
            for name in (
                "org.chromium.Chromium.MachPortRendezvousServer.123.evil",
                "com.brave.Browser.MachPortRendezvousServer.1",
                "com.apple.coreservices.appleevents",
            ):
                with self.subTest(operation=operation, name=name):
                    self.assertFalse(any(re.search(regex, name) for regex in regexes))
        allowed_socket = f"{self.user_tmp}/com.google.chrome.for.testing.AbC123/SingletonSocket"
        refused_sockets = (
            f"{self.user_tmp}/other/SingletonSocket",
            "/private/tmp/tmux-501/default",
            f"{self.user_tmp}/com.google.chrome.for.testing.x/other.sock",
        )
        for operation, role in (
            ("network-outbound", "remote"),
            ("network-bind", "local"),
            ("network-inbound", "local"),
        ):
            regexes = re.findall(
                rf'\(allow {operation} \({role} unix-socket \(path-regex #"([^"]+)"\)\)\)',
                profile,
            )
            self.assertTrue(regexes, profile)
            with self.subTest(operation=operation, path=allowed_socket):
                self.assertTrue(any(re.search(regex, allowed_socket) for regex in regexes))
            for path in refused_sockets:
                with self.subTest(operation=operation, path=path):
                    self.assertFalse(any(re.search(regex, path) for regex in regexes))

    def test_nix_daemon_socket_is_reachable_without_opening_other_daemons(self):
        # Nix builds run in the daemon outside the sandbox, so the daemon socket
        # is the one extra host socket. OpenTofu plugin
        # sockets stay inside an agent-owned directory, which needs an allow
        # after the blanket deny to take effect.
        socket_path = "/nix/var/nix/daemon-socket/socket"
        plugins = self.root / "plugins"
        profile = self.launch(nixDaemonSocket=socket_path, socketDirs=[str(plugins)])["profile"]
        self.assertIn(f'(allow file-read* (literal "{socket_path}"))', profile)
        self.assertIn(
            f'(allow network-outbound (remote unix-socket (path-literal "{socket_path}")))',
            profile,
        )
        self.assertIn(f'(require-not (literal "{socket_path}"))', profile)
        # Traversal reaches the socket without reading its directory.
        self.assertIn('(literal "/nix/var/nix/daemon-socket")', profile)
        self.assertIn("(remote unix-socket)", profile)
        plugin_allow = (
            '(allow network-outbound (remote unix-socket (path-regex #"^'
            f'{launcher.regex_path(plugins)}/[^/]+$")))'
        )
        self.assertIn(plugin_allow, profile)
        self.assertLess(
            profile.index("(deny network-outbound (require-all (remote unix-socket)"),
            profile.index(plugin_allow),
        )

    def test_plugin_socket_directory_grants_bind_and_accept_only_there(self):
        # A provider plugin binds and listens on its own socket in the cache
        # directory, and Safehouse allows bind only on local IP ports, so the
        # directory needs network-bind and network-inbound as well as the
        # connect grant. Each covers that directory's own entries only.
        plugins = self.root / "plugins"
        profile = self.launch(socketDirs=[str(plugins)])["profile"]
        entries = f'path-regex #"^{launcher.regex_path(plugins)}/[^/]+$"'
        deny = profile.index("(deny network-outbound (require-all (remote unix-socket)")
        for operation, role in (
            ("network-outbound", "remote"),
            ("network-bind", "local"),
            ("network-inbound", "local"),
        ):
            with self.subTest(operation=operation):
                grant = f"(allow {operation} ({role} unix-socket ({entries})))"
                self.assertIn(grant, profile)
                self.assertLess(deny, profile.index(grant))
        for value in ('/tmp/would"end', "/tmp/new\nline", ""):
            with self.subTest(value=value):
                self.assertEqual(launcher.socket_dir_grants([value]), [])
        self.assertEqual(launcher.socket_dir_grants([]), [])

    def test_socket_grants_fail_closed_on_symlinks(self):
        # Seatbelt checks the resolved path, and the plugin socket directory is
        # agent-writable, so a link must never be followed into a grant.
        with tempfile.TemporaryDirectory() as raw:
            real = Path(raw).resolve()
            outside = real / "host-sockets"
            outside.mkdir()
            link = real / "link"
            link.symlink_to(outside)
            socket_path = str(link / "server.sock")
            for call, value in (
                (launcher.socket_grants, socket_path),
                (launcher.socket_dir_grants, str(link)),
            ):
                with (
                    self.subTest(call=call.__name__),
                    patch.object(launcher.sys, "stderr", new_callable=io.StringIO) as err,
                ):
                    self.assertEqual(call([value]), [])
                    self.assertIn(value, err.getvalue())
            # The deny's exemptions skip the same path, so nothing stays reachable.
            profile = self.launch(nixDaemonSocket=socket_path, socketDirs=[str(link)])["profile"]
            self.assertNotIn(str(outside), profile)
            self.assertNotIn(socket_path, profile)
            with patch.object(launcher.sys, "stderr", new_callable=io.StringIO) as err:
                grants = "\n".join(launcher.socket_grants([str(outside / "ok.sock")]))
            self.assertIn(launcher.sb_string(outside / "ok.sock"), grants)
            self.assertEqual(err.getvalue(), "")
        for value in ("", "relative.sock"):
            with (
                self.subTest(value=value),
                patch.object(launcher.sys, "stderr", new_callable=io.StringIO) as err,
            ):
                self.assertEqual(launcher.socket_grants([value]), [])
                self.assertEqual(launcher.socket_dir_grants([value]), [])
                self.assertIn("not an absolute path", err.getvalue())

    def test_sessions_get_a_private_tmpdir_for_their_own_sockets(self):
        # Test servers bind UNIX sockets in a temporary directory under
        # $TMPDIR. Host daemons keep theirs in /tmp and the inherited TMPDIR,
        # so the sandbox gets a fresh directory that no host process uses, and
        # socket access beneath it only.
        inherited = self.root / "inherited"
        inherited.mkdir()
        launched = self.launch(env={"TMPDIR": str(inherited)})
        session = launched["env"]["TMPDIR"]
        self.assertTrue(launched["tmpdir_existed"])
        self.assertFalse(Path(session).exists(), "removed when the session ends")
        self.assertFalse(launcher.contains(str(inherited), session))
        self.assertNotIn(session, ("/tmp", "/private/tmp"))
        # macOS limits a socket path to 104 bytes; leave room for a
        # tempfile directory and a descriptive socket name.
        own = f"{session}/tmpabcdefgh/opencode-agent-hub-12345.sock"
        self.assertLess(len(own.encode()), 104)
        # playwright-cli's sockets stay in the session directory even when a
        # Nix shell later points TMPDIR back at /tmp.
        sockets_dir = launched["env"]["PWTEST_SOCKETS_DIR"]
        self.assertTrue(launcher.contains(session, sockets_dir))
        self.assertIn("PWTEST_SOCKETS_DIR", option(launched["command"], "env-pass").split(","))
        self.assertLess(len(f"{sockets_dir}/cli/0123456789abcdef-session-name.sock".encode()), 104)
        profile = launched["profile"]
        after_deny = profile[
            profile.index("(deny network-outbound (require-all (remote unix-socket)") :
        ]
        host_sockets = [
            f"{inherited}/server.sock",
            "/private/tmp/tmux-501/default",
            "/private/tmp/com.apple.launchd.abc/Listeners",
        ]
        for operation, role in (
            ("network-outbound", "remote"),
            ("network-bind", "local"),
            ("network-inbound", "local"),
        ):
            with self.subTest(operation=operation):
                allowed = re.findall(
                    rf'\(allow {operation} \({role} unix-socket \(path-regex #"([^"]+)"\)\)\)',
                    after_deny,
                )
                self.assertTrue(any(re.search(regex, own) for regex in allowed), allowed)
                for path in host_sockets:
                    self.assertFalse(any(re.search(regex, path) for regex in allowed), path)

    def test_unusable_tmpdir_does_not_widen_the_sandbox(self):
        work = self.root / "work"
        work.mkdir()
        scratch = ["/tmp", "/private/tmp", str(self.user_tmp)]
        writable = [str(work), *scratch, "/dev", str(self.agent), str(self.cache)]
        exception = r'\(require-not \(subpath "([^"]+)"\)\)'
        for value in (
            "",
            "/",
            "..",
            "../scratch",
            "relative/scratch",
            str(self.root),
            str(work / "scratch"),
        ):
            with self.subTest(tmpdir=value):
                profile = self.launch(
                    cwd=work, env={"TMPDIR": value}, projectHooks=[".github/hooks"]
                )["profile"]
                self.assertCountEqual(
                    re.findall(r"^  " + exception, profile, re.MULTILINE), writable
                )
                for pattern in (r"/\.env(", r"/\.github/hooks("):
                    rule = next(line for line in profile.splitlines() if pattern in line)
                    self.assertCountEqual(re.findall(exception, rule), scratch)

    def test_bare_mktemp_directory_is_writable_scratch(self):
        # BSD mktemp without a template or with -t, and xcrun, create files
        # in the per-user temp directory before they read TMPDIR, which the
        # session replaces. macOS reports it through the /var -> /private/var
        # link, and Seatbelt matches the resolved path.
        real = self.root / "private" / "folders" / "T"
        real.mkdir(parents=True)
        (self.root / "var").symlink_to(self.root / "private")
        inherited = self.root / "inherited"
        inherited.mkdir()
        work = self.root / "work"
        work.mkdir()
        profile = self.launch(
            cwd=work,
            env={"TMPDIR": str(inherited)},
            user_tmp=self.root / "var" / "folders" / "T",
            projectHooks=[".github/hooks"],
        )["profile"]
        exception = r'\(require-not \(subpath "([^"]+)"\)\)'
        self.assertIn(str(real), re.findall(r"^  " + exception, profile, re.MULTILINE))
        self.assertNotIn(str(self.root / "var"), profile)
        # The same scratch exceptions as the inherited TMPDIR.
        for pattern in (r"/\.env(", r"/\.github/hooks("):
            self.assertIn(str(real), exemptions(rule_matching(profile, pattern)))
        # A per-user temp directory that holds the workspace adds nothing.
        profile = self.launch(cwd=work, user_tmp=self.root)["profile"]
        self.assertNotIn(str(self.root), re.findall(r"^  " + exception, profile, re.MULTILINE))

    def test_environment_fixtures_are_limited_to_code_roots_and_scratch(self):
        # Arbitrary launch directories do not count as code roots.
        work = self.root / "work"
        work.mkdir()
        scratch = self.root / "scratch"
        scratch.mkdir()
        roots = [str(self.root / "prog"), str(self.root / ".codex/worktrees")]
        profile = self.launch(cwd=work, env={"TMPDIR": str(scratch)}, codeRoots=roots)["profile"]
        rule = next(line for line in profile.splitlines() if "/\\.env(" in line)
        self.assertCountEqual(
            exemptions(rule), [*roots, str(scratch), str(self.user_tmp), "/tmp", "/private/tmp"]
        )
        for path in (scratch, "/tmp", "/private/tmp"):
            self.assertIn(f'(require-not (subpath "{path}"))', rule)
        self.assertNotIn(f'(require-not (subpath "{work}"))', rule)
        self.assertIn('(require-not (regex #"/\\.env\\.example$"))', rule)

    def test_ssh_agent_is_never_granted_or_passed(self):
        # Pi holds no SSH key: an inherited agent socket gets no grant, is not
        # passed through, and the ssh integration stays off so `~/.ssh` stays
        # denied.
        socket_path = self.root / "agent" / "Listeners"
        socket_path.parent.mkdir()
        socket_path.write_text("")
        launched = self.launch(
            nixDaemonSocket="/nix/var/nix/daemon-socket/socket",
            env={"SSH_AUTH_SOCK": str(socket_path)},
        )
        self.assertNotIn(str(socket_path), launched["profile"])
        self.assertNotIn("SSH_AUTH_SOCK", option(launched["command"], "env-pass").split(","))
        self.assertNotIn("SSH_AUTH_SOCK", launched["env"])
        self.assertNotIn("--enable=ssh", launched["command"])

    def test_sandbox_only_commands_go_first_on_path(self):
        # A host app can prepend commands that must not exist outside the
        # sandbox, such as a wrapper pointing a CLI at the sandbox's own
        # credential store.
        wrapper = self.root / "wrapper" / "bin"
        wrapper.mkdir(parents=True)
        host_bin = self.root / "host-bin"
        host_bin.mkdir()
        env = self.launch(pathPrepend=[str(wrapper)], env={"PATH": f"{host_bin}:{wrapper}"})["env"]
        self.assertEqual(env["PATH"], f"{wrapper}:{host_bin}")

    def test_unmodified_path_without_wrappers(self):
        host_bin = self.root / "host-bin"
        host_bin.mkdir()
        env = self.launch(env={"PATH": str(host_bin)})["env"]
        self.assertEqual(env["PATH"], str(host_bin))

    def test_single_file_grants_need_no_existing_file(self):
        # Cargo's lock files sit beside its read-only `bin`, and Safehouse's
        # own grants require existing paths.
        lock = str(self.root / "cargo/.package-cache")
        launched = self.launch(writableFiles=[lock])
        profile = launched["profile"]
        self.assertIn(f'(allow file-write* (literal "{lock}"))', profile)
        self.assertIn(f'(require-not (literal "{lock}"))', profile)
        self.assertNotIn(lock, granted(launched["command"]))
        self.assertFalse(Path(lock).exists())


# Escaping is portable, so it runs on every platform.
class RegexPathTests(unittest.TestCase):
    def test_regex_path_matches_literally(self):
        self.assertEqual(launcher.regex_path("/a.b+c(d)[e]"), r"/a\.b\+c\(d\)\[e\]")
        self.assertEqual(launcher.regex_path("/plain/path"), "/plain/path")

    def test_unquotable_key_pattern_fails_closed(self):
        # Dropping the pattern would leave those keys readable.
        with self.assertRaises(ValueError):
            launcher.glob_regex('/Users/a"b/*.key')


if __name__ == "__main__":
    unittest.main()
