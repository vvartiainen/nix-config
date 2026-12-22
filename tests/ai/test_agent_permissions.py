"""Exercise approvals against fixture-generated policy, without running commands.

Set AI_PERMISSION_FIXTURE to the JSON from permission-fixture.nix.
"""

from http.server import BaseHTTPRequestHandler, HTTPServer
import json
import os
import re
import shlex
import shutil
import socket
from pathlib import Path
import subprocess
import tempfile
import threading
import tomllib
import unittest


ROOT = Path(__file__).resolve().parents[2]
PLUGIN_DIRS = (
    "/Users/agent/.claude/plugins/cache",
    "/Users/agent/.codex/plugins/cache",
    "/Users/agent/.claude/plugins/marketplaces/ville-skills/plugins",
    "/Users/agent/.codex/.tmp/marketplaces/ville-skills/plugins",
)


def sandbox_path_covers(entries, path):
    """Whether a Claude sandbox allow list covers path, as on macOS.

    Claude drops a trailing `/**` from each entry. What remains covers
    itself and everything beneath it if it is literal. A glob matches
    exactly: `*` within one name, `**/` any directories, `**` across names
    and `[c]` that character, so `dir/*` covers a child of dir but not a
    grandchild.
    """
    wildcards = {"**/": "(.*/)?", "**": ".*", "*": "[^/]*"}
    for entry in entries:
        entry = entry.removesuffix("/**") or "/"
        parts = re.split(r"(\*\*/|\*\*|\*|\[\w\])", entry)
        regex = "".join(
            part if re.fullmatch(r"\[\w\]", part) else wildcards.get(part, re.escape(part))
            for part in parts
        )
        beneath = "" if len(parts) > 1 else "(/.*)?"
        if re.fullmatch(f"{regex}{beneath}", path):
            return True
    return False


@unittest.skipUnless(os.environ.get("AI_PERMISSION_FIXTURE"), "requires generated fixture policy")
class AgentPermissionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.fixture = json.loads(Path(os.environ["AI_PERMISSION_FIXTURE"]).read_text())

    @unittest.skipUnless(shutil.which("codex"), "requires Codex's native rule evaluator")
    def test_codex_native_rules(self):
        # Build the fixture first so writeText outputs referenced by activation
        # exist. No command under test is executed by execpolicy check.
        rules = re.search(r"install -m 0644 (/nix/store/[^ ]+)", self.fixture["codex"]).group(1)
        self.assertTrue(Path(rules).exists(), "build the fixture system before native policy tests")
        for argv, expected in [
            (["nix", "flake", "lock"], None),
            (["git", "status"], None),
            (["git", "rebase", "main"], None),
            (["git", "reset", "--soft", "HEAD~1"], None),
            (["git", "clean", "--dry-run"], None),
            (["npm", "i"], None),
            (["npm", "add", "example"], None),
            (["npm", "exec", "example"], None),
            (["python3", "-m", "pip", "install", "example"], None),
            (["python3", "-m", "pip", "config", "list"], "prompt"),
            (["brew", "install", "example"], "prompt"),
            (["cargo", "publish"], "prompt"),
            (["uv", "publish"], "prompt"),
            (["uv", "sync"], None),
            (["twine", "upload", "dist/example.whl"], "prompt"),
            (["python3", "-m", "twine", "upload"], "prompt"),
            (["docker", "push", "example"], "prompt"),
            (["docker", "image", "push", "example"], "prompt"),
            (["docker", "compose", "push"], "prompt"),
            (["docker", "build", "."], None),
            (["docker", "stack", "deploy", "example"], "prompt"),
            (["podman", "push", "example"], "prompt"),
            (["podman", "build", "."], None),
            (["yarn", "npm", "publish"], "prompt"),
            (["gh", "run", "rerun", "42"], "prompt"),
            (["gh", "run", "view", "42"], "allow"),
            (["npm", "publish"], "prompt"),
            (["nix", "fmt"], None),
            (["nix", "flake", "update", "nixpkgs"], None),
            (["nix", "flake", "check"], None),
            (["nix", "build", ".#system"], None),
            (["nix", "store", "gc"], "prompt"),
            (["sudo", "id"], "prompt"),
            (["rex", "run", "--", "id"], "prompt"),
            (["rex", "--help"], "prompt"),
            (["rex", "ls"], "prompt"),
            (["rex", "send", "-b", "b1", "id"], "prompt"),
            (["kitty", "@", "send-text", "payload"], "prompt"),
            (["incus", "exec", "guest", "--", "id"], "prompt"),
            (["git", "push", "origin", "main"], "prompt"),
            (["git", "lfs", "push", "origin", "main"], "prompt"),
            (["git", "fetch", "origin"], "allow"),
            (["git", "pull", "--ff-only"], "allow"),
            (["git", "merge", "--ff-only", "origin/main"], None),
            (["fj", "pr", "view", "13"], "allow"),
            (["fj", "pr", "search", "-r", "forge.example/owner/repo"], "allow"),
            (["fj", "issue", "search", "-r", "forge.example/owner/repo"], "allow"),
            (["fj", "pr", "view", "forge.example/owner/repo#13"], "allow"),
            (["fj", "pr", "status", "forge.example/owner/repo#13"], "allow"),
            (["fj", "issue", "view", "forge.example/owner/repo#13"], "allow"),
            (["fj", "repo", "view", "forge.example/owner/repo"], "allow"),
            (["fj", "pr", "create", "-r", "forge.example/owner/repo"], "prompt"),
            (["fj", "issue", "create", "-r", "forge.example/owner/repo"], "prompt"),
            (["fj", "issue", "comment", "13"], "prompt"),
            (["fj", "pr", "merge", "13"], "prompt"),
            (["fj", "tag", "create", "v1"], "prompt"),
            (["fj", "release", "create", "v1"], "prompt"),
            (["fj", "release", "list"], None),
            (["gh", "pr", "checks", "13"], "allow"),
            (["gh", "pr", "view", "--web", "13"], "allow"),
            (["gh", "issue", "list", "-w"], "allow"),
            (["gh", "pr", "view", "13", "--web"], "allow"),
            (["gh", "pr", "create"], "prompt"),
            (["gh", "pr", "review", "13", "--approve"], "prompt"),
            (["gh", "issue", "edit", "13"], "prompt"),
            (["gh", "pr", "merge", "13"], "prompt"),
            # Codex cannot match a later method flag, so `gh api` reads ask too.
            (["gh", "api", "-X", "GET", "repos/o/r/pulls"], "prompt"),
            (["gh", "auth", "status", "-t"], "forbidden"),
            (["gh", "auth", "token"], "forbidden"),
            (["gh", "auth", "status", "--show-token"], "forbidden"),
            (["git", "reset", "--hard"], "forbidden"),
            (["git", "push", "--force", "origin", "main"], "prompt"),
            (["git", "push", "origin", "main", "--force"], "prompt"),
            (["rm", "-rf", "/"], "forbidden"),
        ]:
            with self.subTest(argv=argv):
                result = subprocess.run(
                    ["codex", "execpolicy", "check", "--rules", rules, "--", *argv],
                    text=True,
                    capture_output=True,
                    check=True,
                )
                self.assertEqual(json.loads(result.stdout).get("decision"), expected)

    def test_codex_uses_keychain_and_protects_legacy_files(self):
        config = self.settings_file("codex", "codex-config")
        self.assertEqual(config["cli_auth_credentials_store"], "keyring")
        self.assertEqual(config["mcp_oauth_credentials_store"], "keyring")
        for name in ("auth.json", ".credentials.json"):
            self.assertIn(f"/Users/agent/.codex/{name}", self.fixture["paths"]["denied"])

    def test_codex_network_settings(self):
        settings = re.search(r"--settings (/nix/store/[^ ]+)", self.fixture["codex"]).group(1)
        self.assertTrue(Path(settings).exists(), "build the fixture system before settings tests")
        config = json.loads(Path(settings).read_text())
        self.assertTrue(config["features"]["network_proxy"])
        self.assertFalse(config["features"]["apps"])
        self.assertFalse(config["features"]["mentions_v2"])
        self.assertEqual(config["default_permissions"], "workspace-only")
        network = config["permissions"]["workspace-only"]["network"]
        self.assertEqual(network["domains"], {"*": "allow"})
        self.assertEqual(config["approval_policy"], "on-request")
        self.assertEqual(config["approvals_reviewer"], "user")
        self.assertTrue(network["allow_local_binding"])
        self.assertFalse(network["dangerously_allow_all_unix_sockets"])
        self.assertEqual(
            network["unix_sockets"],
            {
                self.fixture["paths"]["nixDaemonSocket"]: "allow",
                **{path: "allow" for path in self.fixture["socketDirs"]},
                "/Users/agent/.cache/agents/playwright": "allow",
            },
        )
        # No profile opens the Rex or Kitty control sockets.
        self.assertNotIn("host-sockets", config["permissions"])
        for profile in config["permissions"].values():
            for path in profile.get("network", {}).get("unix_sockets", {}):
                self.assertNotRegex(path, r"rex|kitty")

    def test_codex_t3_profile_extends_workspace_without_root_deny(self):
        settings = re.search(r"--settings (/nix/store/[^ ]+)", self.fixture["codex"]).group(1)
        config = json.loads(Path(settings).read_text())
        t3 = config["permissions"]["t3-workspace"]
        # A `:root` deny under T3's legacy sandbox overlay aborts every shell.
        self.assertEqual(t3["extends"], ":workspace")
        self.assertNotIn(":root", t3["filesystem"])
        self.assertNotIn(":minimal", t3["filesystem"])
        self.assertEqual(t3["network"], config["permissions"]["workspace-only"]["network"])
        # `:workspace` already reads the whole disk; carry over every write and
        # deny from the terminal profile apart from its runtime baseline.
        terminal = config["permissions"]["workspace-only"]["filesystem"]
        for path, access in terminal.items():
            if access in ("write", "deny") and not path.startswith(":"):
                with self.subTest(path=path):
                    self.assertEqual(t3["filesystem"][path], access)
        self.assertEqual(t3["filesystem"]["/Users/agent/.t3/worktrees"], "write")

    def test_agents_can_create_worktrees_without_prompts(self):
        commands = self.fixture["copilotAllowed"]
        self.assertIn(["git", "worktree", "list"], commands["inspection"])
        self.assertIn(["git", "worktree", "add"], commands["development"])
        self.assertIn("shell(git worktree add:*)", self.fixture["launch"])
        self.assertNotIn(["git", "worktree", "remove"], commands["development"])

    def test_codex_writes_projects_and_worktrees(self):
        settings = re.search(r"--settings (/nix/store/[^ ]+)", self.fixture["codex"]).group(1)
        config = json.loads(Path(settings).read_text())
        filesystem = config["permissions"]["workspace-only"]["filesystem"]
        workspace = filesystem[":workspace_roots"]
        self.assertFalse([path for path in workspace if ".env" in path])
        for root in (
            "/Users/agent/prog",
            "/Users/agent/.codex/worktrees",
            "/Users/agent/.t3/worktrees",
        ):
            with self.subTest(root=root):
                self.assertEqual(filesystem[root], "write")
                self.assertNotIn(f"{root}/**/.env", filesystem)
                self.assertNotIn(f"{root}/**/.env.*", filesystem)
        self.assertEqual(workspace[".git"], "write")
        self.assertFalse([path for path in workspace if path.startswith(".git/")])
        self.assertFalse([path for path in filesystem if re.search(r"/\.git(/|$)", path)])
        self.assertIn("codex()", self.fixture["launch"])

    def test_codex_denies_never_block_directory_renames(self):
        settings = re.search(r"--settings (/nix/store/[^ ]+)", self.fixture["codex"]).group(1)
        config = json.loads(Path(settings).read_text())["permissions"]
        personal = {
            f"/Users/agent/{prefix}{name}"
            for prefix in ("", ".config/**/", ".local/state/**/", ".local/share/**/")
            for name in (".env", ".env.*")
        }
        self.assertEqual(set(self.fixture["paths"]["personalEnvPatterns"]), personal)
        for profile in ("workspace-only", "t3-workspace"):
            filesystem = config[profile]["filesystem"]
            for path in personal:
                self.assertEqual(filesystem[path], "deny")
            for path, access in filesystem.items():
                if access == "deny" and set(path) & set("*?[{"):
                    self.assertIn(
                        path, personal | set(self.fixture["paths"]["personalKeyPatterns"])
                    )
        claude = self.settings_file("claude", "claude-code-settings")
        for operation in ("denyRead", "denyWrite"):
            rules = claude["sandbox"]["filesystem"][operation]
            self.assertEqual(
                {rule for rule in rules if rule.endswith(("/.env", "/.env.*"))}, personal
            )
        self.assertNotIn("Read(**/.env)", claude["permissions"]["deny"])
        self.assertNotIn("Edit(**/.env.*)", claude["permissions"]["deny"])

    def test_certificate_and_key_fixtures_are_accessible_in_projects(self):
        personal_keys = {
            f"{root}/*.{suffix}"
            for root in ("/Users/agent", "/Users/agent/.config/**", "/Users/agent/.local/state/**")
            for suffix in ("key", "pem")
        }
        key_patterns = ("/*.key", "/*.pem")
        settings = re.search(r"--settings (/nix/store/[^ ]+)", self.fixture["codex"]).group(1)
        codex = json.loads(Path(settings).read_text())["permissions"]
        for profile in ("workspace-only", "t3-workspace"):
            filesystem = codex[profile]["filesystem"]
            self.assertEqual(
                {
                    path: access
                    for path, access in filesystem.items()
                    if path.endswith(key_patterns)
                },
                dict.fromkeys(personal_keys, "deny"),
            )
            self.assertFalse(
                any(path.endswith(key_patterns) for path in filesystem[":workspace_roots"])
            )

        claude = self.settings_file("claude", "claude-code-settings")
        claude_read = claude["sandbox"]["filesystem"]["denyRead"]
        self.assertEqual(
            {path for path in claude_read if path.endswith(key_patterns)}, personal_keys
        )
        claude_rules = claude["permissions"]["deny"]
        key_rules = tuple(f"{pattern})" for pattern in key_patterns)
        self.assertEqual(
            {rule for rule in claude_rules if rule.endswith(key_rules)},
            {f"Read(/{path})" for path in personal_keys},
        )

        copilot = self.settings_file("copilot", "github-copilot-cli-settings")
        copilot_denied = copilot["sandbox"]["userPolicy"]["filesystem"]["deniedPaths"]
        # Copilot expands denied globs and refuses large matches, so its
        # sandbox takes none of the personal key patterns.
        self.assertFalse([path for path in copilot_denied if path.endswith(key_patterns)])
        copilot_rules = re.findall(r"--deny-tool '?([^' ]+)'?", self.fixture["launch"])
        self.assertEqual(
            {rule for rule in copilot_rules if rule.endswith(key_rules)},
            {f"{tool}({path})" for tool in ("read", "write") for path in personal_keys},
        )

    def settings_file(self, client, name):
        path = Path(
            re.search(
                rf"--settings (/nix/store/[^ ]+-{name}[^ ]*\.json)", self.fixture[client]
            ).group(1)
        )
        self.assertTrue(path.exists(), "build the fixture system before settings tests")
        return json.loads(path.read_text())

    def apply_config(self, name, tmp):
        command = shlex.split(self.fixture[name].replace("/Users/agent", tmp))
        self.assertEqual(command[0], "run")
        subprocess.run(command[1:], check=True)

    def test_cargo_keychain_has_priority_and_keeps_registry_overrides(self):
        with tempfile.TemporaryDirectory() as tmp:
            config = Path(tmp) / ".cargo/config.toml"
            config.parent.mkdir()
            config.write_text(
                'registry.global-credential-providers = ["cargo:macos-keychain"]\n'
                'registries.example.credential-provider = "custom"\n'
            )
            self.apply_config("cargoConfig", tmp)
            settings = tomllib.loads(config.read_text())
            self.assertEqual(
                settings["registry"]["global-credential-providers"],
                ["cargo:token", "cargo:macos-keychain"],
            )
            self.assertEqual(settings["registries"]["example"]["credential-provider"], "custom")

    def test_docker_keychain_preserves_registry_settings(self):
        self.assertTrue(os.access(self.fixture["dockerHelper"], os.X_OK))
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            config = home / ".docker/config.json"
            config.parent.mkdir()
            existing = {
                "auths": {"old.example": {"auth": "fixture"}},
                "credHelpers": {"other.example": "custom"},
                "currentContext": "colima",
            }
            config.write_text(json.dumps(existing))
            self.apply_config("dockerConfig", tmp)
            self.assertEqual(
                json.loads(config.read_text()), existing | {"credsStore": "osxkeychain"}
            )
            state = home / ".local/state/nix-config/merged/docker.json"
            self.assertEqual(json.loads(state.read_text()), {"credsStore": "osxkeychain"})

    def test_workstation_mcp_servers(self):
        claude = self.settings_file("mcp", "claude-code-mcp")["mcpServers"]
        codex = self.settings_file("codex", "codex-config")["mcp_servers"]
        pi = self.settings_file("mcp", "pi-mcp")["mcpServers"]
        copilot = self.settings_file("copilot", "github-copilot-cli-mcp")["mcpServers"]
        desktop = self.settings_file("desktop", "claude-desktop-config")["mcpServers"]
        antigravity = self.settings_file("antigravity", "antigravity-mcp")["mcpServers"]
        for name in ("playwright", "lsp-nix", "lsp-python", "lsp-typescript", "nixos"):
            for client in (claude, codex, copilot, desktop, antigravity):
                self.assertEqual(client[name]["command"], pi[name]["command"])
            self.assertEqual(copilot[name]["type"], "local")
            self.assertEqual(copilot[name]["tools"], ["*"])
            if name.startswith("lsp-"):
                self.assertEqual(
                    desktop[name]["args"][:2], ["--workspace", "/Users/agent/prog/nix-config"]
                )
                for client in (claude, codex, pi, copilot, antigravity):
                    self.assertEqual(client[name]["args"][:2], ["--workspace", "."])
        for client in (claude, codex, pi, copilot):
            self.assertEqual(client["githits"]["url"], "https://mcp.githits.com")
        self.assertEqual(copilot["githits"]["type"], "http")
        # Antigravity names a Streamable HTTP endpoint `serverUrl`.
        self.assertEqual(antigravity["githits"], {"serverUrl": "https://mcp.githits.com"})
        listener = self.fixture["gateway"]["Sockets"]["listener"]
        self.assertEqual(listener["SockPathMode"], 0o600)
        self.assertFalse(self.fixture["gateway"]["inetdCompatibility"]["Wait"])
        socket = listener["SockPathName"]
        for client in (pi, copilot, desktop, antigravity):
            self.assertEqual(client["agent-hub"]["command"], "/usr/bin/nc")
            self.assertEqual(client["agent-hub"]["args"], ["-U", socket])
        sandbox = self.settings_file("copilot", "github-copilot-cli-settings")["sandbox"]
        self.assertIn(socket, sandbox["userPolicy"]["filesystem"]["readwritePaths"])
        for client, helper in ((claude, "headersHelper"), (codex, "http_headers_helper")):
            gateway = client["agent-hub"]
            self.assertEqual(gateway["url"], "https://mcp.lab.vartiainen.io/mcp")
            self.assertTrue(gateway[helper].endswith("/bin/agent-hub-gateway-headers"))

    def test_gateway_stdio_round_trip(self):
        requests = []

        class Gateway(BaseHTTPRequestHandler):
            def do_POST(self):
                request = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                requests.append((self.path, self.headers["Authorization"], request["method"]))
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.end_headers()
                self.wfile.write(
                    json.dumps({"jsonrpc": "2.0", "id": request["id"], "result": {}}).encode()
                )

        python, isolated, script = self.fixture["gateway"]["ProgramArguments"]
        template = (ROOT / "nix/modules/home/programs/ai/agent-hub/gateway.py").read_text()
        self.assertIn("https://mcp.lab.vartiainen.io/mcp", Path(script).read_text())
        with HTTPServer(("127.0.0.1", 0), Gateway) as server, tempfile.TemporaryDirectory() as tmp:
            threading.Thread(target=server.serve_forever, daemon=True).start()
            self.addCleanup(server.shutdown)
            helper = Path(tmp) / "helper"
            helper.write_text("""#!/bin/sh
echo '{"Authorization":"Bearer fixture"}'
""")
            helper.chmod(0o700)
            bridge = Path(tmp) / "bridge.py"
            url = f"http://127.0.0.1:{server.server_port}/mcp"
            bridge.write_text(template.replace("@helper@", str(helper)).replace("@url@", url))
            client, host = socket.socketpair()
            with (
                client,
                host,
                subprocess.Popen(
                    [python, isolated, bridge], stdin=host, stdout=host, stderr=subprocess.PIPE
                ) as process,
            ):
                host.close()
                client.settimeout(15)
                try:
                    client.sendall(b'{"jsonrpc":"2.0","id":7,"method":"ping"}\n')
                    with client.makefile("rb") as stream:
                        reply = stream.readline()
                    client.shutdown(socket.SHUT_WR)
                    self.assertEqual(process.wait(timeout=10), 0, process.stderr.read())
                finally:
                    if process.poll() is None:
                        process.kill()
                self.assertEqual(json.loads(reply), {"jsonrpc": "2.0", "id": 7, "result": {}})
                self.assertEqual(requests, [("/mcp", "Bearer fixture", "ping")])

    def test_claude_gateway_reads(self):
        permissions = self.settings_file("claude", "claude-code-settings")["permissions"]
        prefix = "mcp__agent-hub__"
        rules = [rule for rule in permissions["allow"] if rule.startswith(prefix)]
        for tool in ("repo_read", "issue_read", "get_file_contents", "list_pull_requests"):
            self.assertIn(f"{prefix}forgejo__{tool}", rules)
        self.assertTrue(
            all(rule.startswith(f"{prefix}forgejo__") and "*" not in rule for rule in rules)
        )
        self.assertNotIn(f"{prefix}forgejo__issue_write", rules)

    def pi_spec(self, launcher=None):
        """Pi's generated Safehouse spec, whose path its launcher embeds."""
        launcher = Path(launcher or self.fixture["piLauncher"])
        self.assertTrue(launcher.exists(), "build the fixture system before Pi spec tests")
        path = re.search(
            r"(/nix/store/[^ ]+-pi(-rex)?-safehouse\.json)", launcher.read_text()
        ).group(1)
        return json.loads(Path(path).read_text())

    def opencode_spec(self):
        """OpenCode's generated Safehouse spec, whose path its launcher embeds."""
        launcher = Path(self.fixture["opencode"]["launcher"])
        self.assertTrue(launcher.exists(), "build the fixture system before OpenCode spec tests")
        path = re.search(r"(/nix/store/[^ ]+-opencode-safehouse\.json)", launcher.read_text())
        self.assertIsNotNone(path, launcher.read_text())
        return json.loads(Path(path.group(1)).read_text())

    def test_agent_browser_endpoint_reaches_claude_and_codex_only(self):
        # Claude's and Codex's sandboxes cannot launch Chromium, so Playwright
        # Test and playwright-cli connect to the browser service. Pi and
        # OpenCode launch Chromium inside Safehouse.
        endpoint = "ws://127.0.0.1:39217/"
        claude = self.settings_file("claude", "claude-code-settings")["env"]
        self.assertEqual(claude["PW_TEST_CONNECT_WS_ENDPOINT"], endpoint)
        codex = json.loads(
            Path(
                re.search(r"--settings (/nix/store/[^ ]+)", self.fixture["codex"]).group(1)
            ).read_text()
        )["shell_environment_policy"]["set"]
        self.assertEqual(codex["PW_TEST_CONNECT_WS_ENDPOINT"], endpoint)
        for env in (claude, codex):
            # playwright-cli attaches to the service and keeps its daemon
            # sockets in the directory both sandboxes allow.
            cli = json.loads(Path(env["PLAYWRIGHT_MCP_CONFIG"]).read_text())
            self.assertEqual(cli, {"browser": {"remoteEndpoint": endpoint + "?browser=chromium"}})
            self.assertEqual(env["PWTEST_SOCKETS_DIR"], "/Users/agent/.cache/agents/playwright")
        for spec in (self.pi_spec(), self.opencode_spec()):
            for name in ("PW_TEST_CONNECT_WS_ENDPOINT", "PLAYWRIGHT_MCP_CONFIG"):
                self.assertNotIn(name, spec["env"])

    def test_agent_browser_launchd_agent_runs_the_sandboxed_broker(self):
        config = self.fixture["agentBrowser"]
        state = "/Users/agent/.local/state/agents/browser"
        arguments = config["ProgramArguments"]
        self.assertEqual(len(arguments), 11)
        self.assertRegex(arguments[0], r"/bin/python3$")
        self.assertEqual(arguments[1], "-I")
        self.assertRegex(arguments[2], r"/[^/]+-agent-browser\.py$")
        self.assertEqual(
            arguments[3:8],
            ["--port", "39217", "--state-dir", state, "--sandboxed-node"],
        )
        self.assertRegex(arguments[8], r"/bin/agent-browser-node$")
        self.assertEqual(arguments[9], "--npm-cli")
        self.assertRegex(arguments[10], r"/lib/node_modules/npm/bin/npm-cli\.js$")
        self.assertEqual(config["WorkingDirectory"], state)
        self.assertTrue(config["RunAtLoad"])
        self.assertTrue(config["KeepAlive"])
        self.assertEqual(config["ProcessType"], "Background")
        self.assertEqual(config["StandardOutPath"], "/Users/agent/Library/Logs/agent-browser.log")
        self.assertEqual(config["StandardErrorPath"], "/Users/agent/Library/Logs/agent-browser.log")

    def test_claude_and_copilot_protect_git_config(self):
        claude = self.settings_file("claude", "claude-code-settings")["sandbox"]["filesystem"]
        copilot = re.findall(r"--deny-tool '?([^' ]+)'?", self.fixture["launch"])
        self.assertTrue(copilot, "Copilot launch flags not found")
        # A leading `**/` only matches under the working directory, so every
        # writable code root is named as well, at any depth.
        self.assertEqual(
            [path for path in claude["denyWrite"] if re.search(r"/\.git(/|$)", path)],
            [
                "**/.git/config",
                "/Users/agent/prog/**/.git/config",
                "/Users/agent/.t3/worktrees/**/.git/config",
                "/Users/agent/.codex/worktrees/**/.git/config",
            ],
        )
        for root in (
            "/Users/agent/prog",
            "/Users/agent/.codex/worktrees",
            "/Users/agent/.t3/worktrees",
        ):
            self.assertIn(root, claude["allowWrite"])
        self.assertEqual(
            [rule for rule in copilot if re.search(r"/\.git(/|\))", rule)],
            ["write(**/.git/config)"],
        )
        # Copilot's OS sandbox cannot protect other repositories' Git config;
        # only the file-tool rule above covers it.
        policy = self.settings_file("copilot", "github-copilot-cli-settings")["sandbox"][
            "userPolicy"
        ]["filesystem"]
        for root in (
            "/Users/agent/prog",
            "/Users/agent/.codex/worktrees",
            "/Users/agent/.t3/worktrees",
        ):
            self.assertIn(root, policy["readwritePaths"])
            self.assertNotIn(root, policy["readonlyPaths"])

    def test_claude_generated_rules_do_not_mix_globs_and_prefix_syntax(self):
        permissions = self.settings_file("claude", "claude-code-settings")["permissions"]
        for action in ("allow", "ask", "deny"):
            for rule in permissions[action]:
                with self.subTest(action=action, rule=rule):
                    self.assertIsNone(re.search(r"\*.*:\*\)$", rule))

    def test_claude_writes_the_per_user_temp_directory(self):
        # Bare `mktemp`, `mktemp -t` and xcrun create files in the macOS
        # per-user temp directory (`getconf DARWIN_USER_TEMP_DIR`) before they
        # read TMPDIR, which Claude points elsewhere. Its caches (C) and
        # system state (0) beside it stay closed.
        allow_write = self.settings_file("claude", "claude-code-settings")["sandbox"]["filesystem"][
            "allowWrite"
        ]
        user = "/var/folders/d8/synthetic0000gn"
        for path, writable in (
            (f"{user}/T/tmp.AbC123", True),
            (f"/private{user}/T/tmp.AbC123/file", True),
            (f"{user}/T/xcrun_db-Q4RQ2XXs", True),
            (f"{user}/T/tmp.AbC123/a/b/deep", True),
            (f"/private{user}/C/com.apple.cache", False),
            (f"/private{user}/0/com.apple.state", False),
            ("/private/var/folders/d8/file", False),
            ("/private/var/db/file", False),
        ):
            with self.subTest(path=path):
                self.assertEqual(sandbox_path_covers(allow_write, path), writable)

    def test_sandbox_sockets_match_codex(self):
        socket = self.fixture["paths"]["nixDaemonSocket"]
        socket_dirs = self.fixture["socketDirs"]
        cache_root = "/Users/agent/.cache/agents"
        self.assertEqual(socket_dirs, [f"{cache_root}/tofu"])
        claude = self.settings_file("claude", "claude-code-settings")
        self.assertTrue(claude["sandbox"]["enabled"])
        # gh and fj run sandboxed with the agent logins, so reads need no
        # allow rule. fj verifies certificates through trustd.
        for excluded in claude["sandbox"]["excludedCommands"]:
            self.assertFalse(excluded.startswith(("gh ", "fj ")), excluded)
        self.assertTrue(claude["sandbox"]["enableWeakerNetworkIsolation"])
        self.assertFalse(
            [
                rule
                for rule in claude["permissions"]["allow"]
                if rule.startswith(("Bash(gh ", "Bash(fj "))
            ]
        )
        self.assertIn("Bash(fj pr merge:*)", claude["permissions"]["ask"])
        # A broad `gh api` ask would also catch the GET reads. Calls that
        # name a write method or send fields or a body ask, in either flag
        # position.
        self.assertNotIn("Bash(gh api:*)", claude["permissions"]["ask"])
        for rule in (
            "Bash(gh api -X GET * -X*)",
            "Bash(gh api --method GET * --method*)",
            "Bash(gh api -X POST*)",
            "Bash(gh api * -X POST*)",
            "Bash(gh api * -XDELETE*)",
            "Bash(gh api --method PATCH*)",
            "Bash(gh api * --method=PUT*)",
            "Bash(gh api * -f*)",
            "Bash(gh api * --field*)",
            "Bash(gh api --input*)",
            "Bash(git -C * push)",
            "Bash(git -C * push *)",
            "Bash(git -c * push *)",
        ):
            self.assertIn(rule, claude["permissions"]["ask"])
        for command in ("pr create", "issue create"):
            self.assertIn(f"Bash(fj {command}:*)", claude["permissions"]["ask"])
            self.assertNotIn(f"Bash(fj {command}:*)", claude["permissions"]["allow"])
        self.assertFalse(claude["sandbox"]["network"]["allowAllUnixSockets"])
        self.assertEqual(
            claude["sandbox"]["network"]["allowUnixSockets"],
            [
                socket,
                *socket_dirs,
                "/private/tmp/claude-501",
                "/Users/agent/.cache/agents/playwright",
            ],
        )
        self.assertTrue(claude["sandbox"]["network"]["allowLocalBinding"])
        self.assertIn("**/.git/config", claude["sandbox"]["filesystem"]["denyWrite"])
        self.assertEqual(claude["env"]["PLUGIN_UNIX_SOCKET_DIR"], socket_dirs[0])
        self.assertEqual(claude["permissions"]["defaultMode"], "acceptEdits")
        self.assertNotIn("Bash(npm add:*)", claude["permissions"]["ask"])
        self.assertNotIn("Bash(npm add:*)", claude["permissions"]["allow"])
        self.assertNotIn("Bash(npm exec:*)", claude["permissions"]["ask"])
        self.assertNotIn("Bash(npm exec:*)", claude["permissions"]["allow"])
        self.assertNotIn("npm *", claude["sandbox"]["excludedCommands"])
        self.assertNotIn("npm exec *", claude["sandbox"]["excludedCommands"])
        self.assertIn("Bash(python3 -m pip config:*)", claude["permissions"]["ask"])
        for command in ("npm publish", "uv publish", "docker push", "podman push", "gh run rerun"):
            self.assertIn(f"Bash({command}:*)", claude["permissions"]["ask"])
        self.assertNotIn("Bash(nix build:*)", claude["permissions"]["ask"])
        self.assertNotIn("Bash(nix build:*)", claude["permissions"]["allow"])
        self.assertIn("Bash(nix store:*)", claude["permissions"]["ask"])
        for executable in self.fixture["commands"]["rexExecutables"]:
            self.assertIn(f"{executable} *", claude["sandbox"]["excludedCommands"])
            self.assertIn(f"Bash({executable} *)", claude["permissions"]["ask"])
            self.assertFalse(
                [
                    rule
                    for rule in claude["permissions"]["allow"]
                    if rule.startswith(f"Bash({executable} ") or rule == f"Bash({executable}:*)"
                ]
            )
        # The control socket stays closed: it also accepts `rex send`.
        self.assertFalse(
            [
                path
                for path in claude["sandbox"]["network"]["allowUnixSockets"]
                if "rex" in path.lower()
            ]
        )
        # Normal Git reads use sandbox auto-approval. Pushes still ask.
        for command in ("git fetch", "git pull", "git ls-remote", "git push"):
            for pattern in (command, f"{command} *"):
                self.assertNotIn(pattern, claude["sandbox"]["excludedCommands"])
            self.assertNotIn(f"Bash({command}:*)", claude["permissions"]["allow"])
            if command != "git push":
                self.assertNotIn(f"Bash({command}:*)", claude["permissions"]["ask"])
        self.assertTrue(claude["sandbox"]["autoAllowBashIfSandboxed"])
        self.assertNotIn("Read(~/.local/share/agent-forge/**)", claude["permissions"]["deny"])
        self.assertIn(
            "/Users/agent/.local/share/agent-forge", claude["sandbox"]["filesystem"]["denyWrite"]
        )
        self.assertNotIn("Bash(git push:*)", claude["permissions"]["allow"])
        self.assertIn("Bash(git push:*)", claude["permissions"]["ask"])
        self.assertNotIn("Bash(git push:*)", claude["permissions"]["deny"])
        # Reviewed host commands ask once, then run on the host. Sandboxed,
        # the approved run would fail and ask again for an escape.
        for command in (
            "ssh",
            "scp",
            "rsync",
            "sudo",
            "doas",
            "brew",
            "op",
            "open",
            "osascript",
            "darwin-rebuild",
            "just bootstrap",
            "just rollback",
            "just rollback-to",
            "just switch",
        ):
            self.assertIn(f"{command} *", claude["sandbox"]["excludedCommands"])
            self.assertIn(f"Bash({command}:*)", claude["permissions"]["ask"])
            self.assertNotIn(f"Bash({command}:*)", claude["permissions"]["allow"])
        self.assertIn("Bash(op read:*)", claude["permissions"]["deny"])
        # Release reads run unprompted; only the release writes ask.
        self.assertNotIn("Bash(gh release:*)", claude["permissions"]["ask"])
        self.assertIn("Bash(gh release create:*)", claude["permissions"]["ask"])
        self.assertNotIn("Bash(git rebase:*)", claude["permissions"]["ask"])
        self.assertEqual(claude["env"]["GIT_CONFIG_KEY_0"], "branch.autoSetupMerge")
        # Agent commits never wait on a 1Password signing prompt.
        overrides = {
            claude["env"][f"GIT_CONFIG_KEY_{i}"]: claude["env"][f"GIT_CONFIG_VALUE_{i}"]
            for i in range(int(claude["env"]["GIT_CONFIG_COUNT"]))
        }
        self.assertEqual(overrides["commit.gpgSign"], "false")
        self.assertEqual(overrides["tag.gpgSign"], "false")
        for variable in (
            "XDG_CACHE_HOME",
            "npm_config_cache",
            "GOMODCACHE",
            "CARGO_HOME",
            "pnpm_config_store_dir",
        ):
            self.assertNotIn(variable, claude["env"])
        allow_write = claude["sandbox"]["filesystem"]["allowWrite"]
        self.assertEqual(
            allow_write[-len(self.fixture["paths"]["tmp"]) :], self.fixture["paths"]["tmp"]
        )
        for path in (
            "/Users/agent/.cache",
            "/Users/agent/Library/Caches",
            "/Users/agent/golang/pkg",
            "/Users/agent/.cargo/registry",
            "/Users/agent/.cargo/git",
            "/Users/agent/.cargo/.package-cache",
            "/Users/agent/.npm",
            "/Users/agent/Library/pnpm/store",
        ):
            self.assertIn(path, allow_write)
            self.assertIn(path, claude["sandbox"]["filesystem"]["allowRead"])
        self.assertEqual(claude["env"]["MISE_STATE_DIR"], "/Users/agent/.cache/agents/mise-state")
        self.assertEqual(claude["sandbox"]["network"]["allowedDomains"], ["*"])
        self.assertFalse(
            [rule for rule in claude["permissions"]["allow"] if rule.startswith("WebFetch(")]
        )
        self.assertIn("WebSearch", claude["permissions"]["allow"])
        self.assertIn("WebFetch", claude["permissions"]["allow"])
        self.assertIn("nix-config-web-approve-claude", self.fixture["hooks"]["commandMarkers"])
        # Copilot also has no host list and opens loopback. Host-control
        # services stay behind UNIX sockets, which only a readwritePaths entry
        # grants.
        copilot = self.settings_file("copilot", "github-copilot-cli-settings")
        policy = copilot["sandbox"]["userPolicy"]
        self.assertTrue(copilot["sandbox"]["enabled"])
        self.assertEqual(policy["network"], {"allowOutbound": True, "allowLocalNetwork": True})
        self.assertFalse([p for p in policy["filesystem"]["readwritePaths"] if "rex" in p.lower()])
        self.assertIn(socket, policy["filesystem"]["readwritePaths"])
        launch = self.fixture["launch"]
        self.assertIn("shell(rex ls:*)", launch)
        self.assertIn("shell(git ls-remote:*)", launch)
        self.assertNotIn("shell(fj", launch)
        self.assertNotIn("shell(rex:*)", launch)
        self.assertNotIn("shell(rex run", launch)

    def test_no_agent_tool_installs(self):
        claude = self.settings_file("claude", "claude-code-settings")
        pi = self.pi_spec()
        settings = re.search(r"--settings (/nix/store/[^ ]+)", self.fixture["codex"]).group(1)
        codex = json.loads(Path(settings).read_text())
        for client in (
            claude,
            pi,
            codex,
            self.fixture["launch"],
            self.fixture["agentCachesActivation"],
        ):
            self.assertNotIn("/.local/share/agent-tools", json.dumps(client))
        for env in (claude["env"], pi["env"], codex["shell_environment_policy"]["set"]):
            for name in (
                "CARGO_INSTALL_ROOT",
                "GOBIN",
                "UV_TOOL_BIN_DIR",
                "PIPX_BIN_DIR",
                "NPM_CONFIG_PREFIX",
                "PNPM_HOME",
            ):
                self.assertNotIn(name, env)

    def test_hosted_hub_needs_no_local_database_grants(self):
        data_dir = "/Users/agent/.local/share/agent-hub"
        claude = self.settings_file("claude", "claude-code-settings")["sandbox"]["filesystem"]
        self.assertNotIn(data_dir, claude["allowWrite"])
        self.assertNotIn(data_dir, claude["allowRead"])
        copilot = self.settings_file("copilot", "github-copilot-cli-settings")
        self.assertNotIn(data_dir, copilot["sandbox"]["userPolicy"]["filesystem"]["readwritePaths"])
        settings = re.search(r"--settings (/nix/store/[^ ]+)", self.fixture["codex"]).group(1)
        config = json.loads(Path(settings).read_text())
        for profile in ("workspace-only", "t3-workspace"):
            with self.subTest(profile=profile):
                self.assertNotIn(data_dir, config["permissions"][profile]["filesystem"])
        self.assertNotIn(data_dir, self.pi_spec()["writable"])
        self.assertNotIn(data_dir, self.fixture["agentCachesActivation"])

    def test_agent_hub_hooks_come_from_the_plugin(self):
        # The agent-hub plugin supplies the Claude and Codex hooks, so the
        # managed config installs none. The old command markers stay so the
        # installer still removes the handlers earlier versions wrote.
        for agent in ("claude", "codex"):
            self.assertNotIn("agentctl", json.dumps(self.fixture["hooks"][agent]))
        for marker in (
            "/bin/agentctl prime --format claude-hook",
            "/bin/agentctl agent end --claude-hook",
            "/bin/agentctl agent activity working --claude-hook",
            "/bin/agentctl agent activity idle --claude-hook",
        ):
            self.assertIn(marker, self.fixture["hooks"]["commandMarkers"])

    def test_claude_reads_linked_package_manager_settings_and_saved_output(self):
        # Claude resolves a literal grant for a link into the projects
        # directory, which leaves the link itself unreadable, so npm missed
        # `ignore-scripts`. Only a glob keeps the link's own path.
        allow_read = self.settings_file("claude", "claude-code-settings")["sandbox"]["filesystem"][
            "allowRead"
        ]
        globs = [entry for entry in allow_read if re.search(r"[*[]", entry)]
        home = "/Users/agent"
        output = f"{home}/.claude/projects/-Users-agent-prog-example/0f10/tool-results"
        for path, readable in (
            (f"{home}/.npmrc", True),
            (f"{home}/.bunfig.toml", True),
            (f"{home}/.yarnrc.yml", True),
            (f"{home}/.npmrc.backup", False),
            (f"{home}/.yarnrc", False),
            (f"{output}/b1.txt", True),
            (f"{output}/nested/b1.txt", True),
            (f"{home}/.claude/projects/-Users-agent-prog-example/0f10.jsonl", False),
            (f"{home}/.claude/projects/-Users-agent-prog-example/memory/notes.md", False),
        ):
            with self.subTest(path=path):
                self.assertEqual(sandbox_path_covers(globs, path), readable)
        for name in (".npmrc", ".bunfig.toml", ".yarnrc.yml"):
            self.assertIn(f"{home}/{name}", self.pi_spec()["readable"])

    def test_pnpm_uses_one_store_with_or_without_xdg(self):
        claude = self.settings_file("claude", "claude-code-settings")["sandbox"]["filesystem"]
        pi = self.pi_spec()
        for name in (".npmrc", *self.fixture["pnpmConfigs"]):
            path = f"/Users/agent/{name}"
            self.assertTrue(sandbox_path_covers(claude["allowRead"], path), path)
            self.assertIn(path, pi["readable"])
        store = "/Users/agent/.local/share/pnpm/store"
        self.assertIn(store, claude["allowWrite"])
        self.assertIn(store, pi["writable"])

        with tempfile.TemporaryDirectory() as directory:
            home = Path(directory).resolve()
            for name, source in self.fixture["pnpmConfigs"].items():
                target = Path(source).resolve().relative_to("/Users/agent/prog/nix-config")
                config = home / name
                config.parent.mkdir(parents=True, exist_ok=True)
                config.symlink_to(ROOT / target)
            env = {"HOME": str(home), "PATH": os.environ["PATH"]}
            for xdg in (
                {},
                {"XDG_CONFIG_HOME": str(home / ".config")},
                {
                    "XDG_CONFIG_HOME": str(home / ".config"),
                    "XDG_DATA_HOME": str(home / ".local/share"),
                },
            ):
                with self.subTest(xdg=xdg):
                    path = subprocess.check_output(
                        ["pnpm", "store", "path"], cwd=home, env=env | xdg, text=True
                    )
                    self.assertEqual(Path(path.strip()).parent, home / ".local/share/pnpm/store")

    def test_delegated_workers_can_read_plugin_files_across_clients(self):
        claude = self.settings_file("claude", "claude-code-settings")["sandbox"]["filesystem"]
        copilot = self.settings_file("copilot", "github-copilot-cli-settings")["sandbox"][
            "userPolicy"
        ]
        antigravity = self.settings_file("antigravity", "antigravity-cli-settings")["permissions"]
        settings = re.search(r"--settings (/nix/store/[^ ]+)", self.fixture["codex"]).group(1)
        codex = json.loads(Path(settings).read_text())["permissions"]["workspace-only"]
        pi = self.pi_spec()
        for path in PLUGIN_DIRS:
            with self.subTest(path=path):
                self.assertIn(path, claude["allowRead"])
                self.assertIn(path, copilot["filesystem"]["readonlyPaths"])
                self.assertIn(f"read_file({path})", antigravity["allow"])
                self.assertNotIn(f"write_file({path})", antigravity["allow"])
                self.assertEqual(codex["filesystem"][path], "read")
                self.assertIn(path, pi["readable"])

    def test_pi_loads_the_agent_hub_extension_from_the_marketplace_checkout(self):
        # Pi has no hook commands; the plugin's extension reports instead. It
        # sits under the checkout that Pi's sandbox may read.
        extensions = self.fixture["piExtensions"]
        plugins = "/Users/agent/.claude/plugins/marketplaces/ville-skills/plugins"
        self.assertEqual(
            extensions,
            [
                f"{plugins}/agent-hub/pi/agent-hub.ts",
                # Repeats dev-workflow's reminder after a compaction.
                f"{plugins}/dev-workflow/pi/compact-reminder.ts",
            ],
        )
        self.assertIn(plugins, self.pi_spec()["readable"])

    def test_agent_sessions_set_the_session_marker(self):
        # Host tools tell agent sessions apart by the marker.
        marker = self.fixture["agentSessionMarker"]
        name, value = marker["name"], marker["value"]
        claude = self.settings_file("claude", "claude-code-settings")
        self.assertEqual(claude["env"][name], value)
        codex = json.loads(
            Path(
                re.search(r"--settings (/nix/store/[^ ]+)", self.fixture["codex"]).group(1)
            ).read_text()
        )
        self.assertEqual(codex["shell_environment_policy"]["set"][name], value)
        self.assertIn(f"{name}={value}", self.fixture["launch"])
        self.assertEqual(self.pi_spec()["env"][name], value)

    def test_agents_cannot_write_user_tool_dirs_or_live_linked_dotfiles(self):
        # Host-run commands resolve through the user's install directories, and
        # Home Manager links dotfiles live from the checkout, so a write to
        # either runs outside the sandbox later. Grant only cache
        # subdirectories and Cargo's lock files, never a parent.
        home = "/Users/agent"
        dotfiles = f"{home}/prog/nix-config/dotfiles"
        caches = [f"{home}/golang/pkg", f"{home}/.cargo/registry", f"{home}/.cargo/git"]
        files = [
            f"{home}/.cargo/{name}"
            for name in (
                ".package-cache",
                ".package-cache-mutate",
                ".global-cache",
                ".global-cache-journal",
            )
        ]
        protected = [
            *PLUGIN_DIRS,
            f"{home}/.local/bin",
            f"{home}/.cargo/bin",
            f"{home}/golang/bin",
            f"{home}/.local/share/mise",
            f"{home}/.local/state/mise",
        ]
        claude = self.settings_file("claude", "claude-code-settings")["sandbox"]["filesystem"]
        copilot = self.settings_file("copilot", "github-copilot-cli-settings")["sandbox"][
            "userPolicy"
        ]["filesystem"]
        codex = json.loads(
            Path(
                re.search(r"--settings (/nix/store/[^ ]+)", self.fixture["codex"]).group(1)
            ).read_text()
        )["permissions"]
        grants = {
            "claude": claude["allowWrite"],
            "copilot": copilot["readwritePaths"],
            **{
                f"codex {profile}": [
                    path
                    for path, access in codex[profile]["filesystem"].items()
                    if access == "write"
                ]
                for profile in ("workspace-only", "t3-workspace")
            },
        }
        spec = self.pi_spec()
        grants["pi"] = spec["writable"] + spec["writableFiles"]
        self.assertEqual(spec["writableFiles"], files)
        self.assertIn(dotfiles, spec["protected"])
        for client, writes in grants.items():
            with self.subTest(client=client):
                self.assertLessEqual(set(caches + files), set(writes))
                overlaps = [
                    (write, path)
                    for write in writes
                    for path in protected
                    if write.startswith("/")
                    and (f"{write}/".startswith(f"{path}/") or f"{path}/".startswith(f"{write}/"))
                ]
                self.assertEqual(overlaps, [])
        self.assertIn(dotfiles, claude["denyWrite"])
        # Claude's Edit and Write tools ignore denyWrite and follow these rules.
        claude_deny = self.settings_file("claude", "claude-code-settings")["permissions"]["deny"]
        self.assertIn(f"Edit(/{dotfiles}/**)", claude_deny)
        self.assertIn("Edit(**/.git/config)", claude_deny)
        self.assertIn(dotfiles, copilot["readonlyPaths"])
        self.assertIn(f"write({dotfiles}/**)", self.fixture["launch"])
        for profile in ("workspace-only", "t3-workspace"):
            self.assertEqual(codex[profile]["filesystem"][dotfiles], "read")

    def test_t3_private_settings_and_credentials_stay_denied(self):
        paths = self.fixture["paths"]
        for name in (
            "settings.json",
            "client-settings.json",
            "secrets",
            "statev2.sqlite",
            "statev2.sqlite-wal",
            "statev2.sqlite-shm",
            "statev2.sqlite-journal",
        ):
            path = f"/Users/agent/.t3/userdata/{name}"
            with self.subTest(name=name):
                self.assertIn(path, paths["denied"])
                self.assertFalse(
                    any(
                        path == readable or path.startswith(readable + "/")
                        for readable in paths["readable"]
                    )
                )

    def test_credentials_inside_broad_read_grants_stay_denied(self):
        # These sit under whole-directory grants or the whole-disk reads of
        # the T3 Codex profile, and no key or `.env` pattern matches them.
        denied = self.fixture["paths"]["denied"]
        settings = re.search(r"--settings (/nix/store/[^ ]+)", self.fixture["codex"]).group(1)
        self.assertTrue(Path(settings).exists(), "build the fixture system before settings tests")
        t3 = json.loads(Path(settings).read_text())["permissions"]["t3-workspace"]["filesystem"]
        for path in (
            ".pi/agent/auth.json",
            ".pi/agent/mcp-auth.json",
            ".local/share/uv/credentials",
            ".config/agent-server/client-token",
            ".config/agent-server/tokens.json",
            ".config/colima/_lima/_config",
            ".config/gh-copilot",
            ".config/incus/oidctokens",
            "Library/Application Support/forgejo-cli.forgejo-cli",
            "Library/Application Support/zen",
            "Library/Caches/com.apple.Safari",
        ):
            with self.subTest(path=path):
                self.assertIn(f"/Users/agent/{path}", denied)
                self.assertEqual(t3[f"/Users/agent/{path}"], "deny")
        # The T3 profile reads the whole disk, so it also names personal data
        # that the allowlist profiles never grant.
        for path in ("Documents", "Library/Group Containers", "Library/Messages"):
            self.assertEqual(t3[f"/Users/agent/{path}"], "deny")

    def test_documented_pi_models_are_configured(self):
        # The model table reaches every client's instructions, and workers
        # pass its IDs to Pi verbatim.
        settings = self.fixture["piSettings"]
        known = {f"{settings['defaultProvider']}/{settings['defaultModel']}", *settings["models"]}
        root = Path(__file__).resolve().parents[2]
        tables = {
            "host fixture": self.fixture["agentModelsMarkdown"],
            "config.md": (root / "docs/agents/config.md").read_text(),
            "host-data.md": (root / "docs/design/host-data.md").read_text(),
        }
        for name, text in tables.items():
            models = re.findall(r"^\s*\|[^|]+\| Pi \| `([^`]+)` \|", text, re.MULTILINE)
            with self.subTest(table=name):
                self.assertTrue(models)
                self.assertLessEqual(set(models), known)

    def test_clients_protect_both_cargo_credential_files(self):
        # Every sandbox can read ~/.cargo for its caches, and Cargo still
        # reads plaintext tokens from either file name.
        spec = self.pi_spec()
        claude = self.settings_file("claude", "claude-code-settings")
        copilot = self.settings_file("copilot", "github-copilot-cli-settings")
        codex = json.loads(
            Path(
                re.search(r"--settings (/nix/store/[^ ]+)", self.fixture["codex"]).group(1)
            ).read_text()
        )
        self.assertIn("/Users/agent/.cargo", spec["readable"])
        for name in ("credentials", "credentials.toml"):
            path = f"/Users/agent/.cargo/{name}"
            with self.subTest(name=name):
                # Claude Code adds its Read deny rules to the sandbox.
                self.assertIn(f"Read(~/.cargo/{name})", claude["permissions"]["deny"])
                self.assertIn(path, copilot["sandbox"]["userPolicy"]["filesystem"]["deniedPaths"])
                self.assertIn(path, spec["denied"])
                for profile in ("workspace-only", "t3-workspace"):
                    self.assertEqual(codex["permissions"][profile]["filesystem"][path], "deny")

    def test_clients_protect_uv_and_pi_credentials_without_blocking_pi_login(self):
        spec = self.pi_spec()
        claude = self.settings_file("claude", "claude-code-settings")
        copilot = self.settings_file("copilot", "github-copilot-cli-settings")
        blocked = copilot["sandbox"]["userPolicy"]["filesystem"]["deniedPaths"]
        self.assertIn("Read(~/.local/share/uv/credentials/**)", claude["permissions"]["deny"])
        self.assertIn("/Users/agent/.local/share/uv/credentials", blocked)
        self.assertIn("/Users/agent/.local/share/uv/credentials", spec["denied"])
        for name in ("auth.json", "mcp-auth.json"):
            auth = f"/Users/agent/.pi/agent/{name}"
            with self.subTest(name=name):
                self.assertIn(f"Read(~/.pi/agent/{name})", claude["permissions"]["deny"])
                self.assertIn(auth, blocked)
                # Pi reads and refreshes both while it runs; its file tools
                # still deny them through the permission extension.
                self.assertNotIn(auth, spec["denied"])
                self.assertEqual(self.fixture["pi"]["permission"]["path"][auth], "deny")

    def test_denied_paths_are_plain_paths(self):
        # Sandboxes that take `denied` match it literally, not as a glob.
        for path in self.fixture["paths"]["denied"]:
            with self.subTest(path=path):
                self.assertNotIn("*", path)

    def test_agent_forge_token_and_config_backups_stay_denied(self):
        denied = self.fixture["paths"]["denied"]
        self.assertIn("/Users/agent/.local/share/agent-forge", denied)
        self.assertIn("/Users/agent/.local/state/nix-config/agent-config-backup", denied)
        # Pi reads the agent token inside Safehouse; its permission layer
        # mirrors the OS deny list, so neither may deny the forge home.
        self.assertFalse(
            any(
                "agent-forge" in rule
                for rule, action in self.fixture["pi"]["permission"]["path"].items()
                if action == "deny"
            )
        )
        spec = self.pi_spec()
        keystore = "/Users/agent/.local/share/agent-forge/Library/Application Support/forgejo-cli.forgejo-cli"
        self.assertIn(keystore, spec["readable"])
        self.assertFalse(any("agent-forge" in path for path in spec["denied"]))
        self.assertIn("/Users/agent/.t3/userdata/statev2.sqlite", spec["denied"])
        # Codex escalations stay sandboxed, so it uses the same token and Git
        # config instead of the SSH agent.
        codex = json.loads(
            Path(
                re.search(r"--settings (/nix/store/[^ ]+)", self.fixture["codex"]).group(1)
            ).read_text()
        )
        for profile in ("workspace-only", "t3-workspace"):
            with self.subTest(profile=profile):
                filesystem = codex["permissions"][profile]["filesystem"]
                self.assertNotIn("/Users/agent/.local/share/agent-forge", filesystem)
                self.assertIn("/Users/agent/.ssh", filesystem)
        self.assertEqual(codex["permissions"]["workspace-only"]["filesystem"][keystore], "read")
        git_config = codex["shell_environment_policy"]["set"]["GIT_CONFIG_GLOBAL"]
        self.assertEqual(git_config, spec["env"]["GIT_CONFIG_GLOBAL"])

    def test_forge_logins_and_remote_urls(self):
        claude = self.settings_file("claude", "claude-code-settings")["env"]
        codex = self.settings_file("codex", "codex")["shell_environment_policy"]["set"]
        pi = self.pi_spec()
        host = "git.lab.vartiainen.io"
        ssh = f"ssh://git@{host}:2222/owner/repo.git"
        https = f"https://{host}/owner/repo.git"
        github = "git@github.com:owner/repo.git"
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            for root, account in (
                (home, "personal.example"),
                (home / ".local/share/agent-forge", "agent.example"),
            ):
                keys = root / "Library/Application Support/forgejo-cli.forgejo-cli/keys.json"
                keys.parent.mkdir(parents=True)
                keys.write_text(
                    json.dumps({"hosts": {account: {"type": "Application", "token": "synthetic"}}})
                )
            base = {"HOME": tmp, "PATH": os.environ["PATH"], "GIT_CONFIG_NOSYSTEM": "1"}

            def run(env, *args):
                return subprocess.check_output(args, cwd=tmp, env=base | env, text=True).strip()

            run({}, "git", "init", "-q")
            run({}, "git", "remote", "add", "origin", ssh)
            run({}, "git", "remote", "add", "github", github)
            run({}, "git", "config", "credential.helper", "!echo password=personal")
            fj = self.fixture["fj"]
            self.assertEqual(run({}, fj, "auth", "list"), "personal.example")
            self.assertEqual(run({}, "git", "remote", "get-url", "origin"), ssh)
            for client, env in (("claude", claude), ("codex", codex), ("pi", pi["env"])):
                with self.subTest(client=client):
                    self.assertEqual(env["FJ_FALLBACK_HOST"], f"https://{host}")
                    launcher = Path(pi["pathPrepend"][0]) / "fj" if client == "pi" else fj
                    self.assertEqual(run(env, launcher, "auth", "list"), "agent.example")
                    self.assertEqual(run(env, "git", "remote", "get-url", "origin"), https)
                    self.assertEqual(
                        run(env, "git", "remote", "get-url", "--push", "origin"),
                        https,
                    )
                    self.assertEqual(
                        run(env, "git", "remote", "get-url", "github"),
                        "https://github.com/owner/repo.git",
                    )
                    self.assertEqual(run(env, "git", "config", "protocol.ssh.allow"), "never")
                    gh = self.fixture["gh"]
                    config = home / ".local/share/agent-forge/gh"
                    config.mkdir(exist_ok=True)
                    stored = config / "hosts.yml"
                    stored.unlink(missing_ok=True)
                    inherited = env | {"GH_TOKEN": "personal", "GITHUB_TOKEN": "personal"}
                    missing = subprocess.run(
                        [gh, "auth", "token"], cwd=tmp, env=base | inherited, capture_output=True
                    )
                    self.assertNotEqual(missing.returncode, 0)
                    self.assertEqual(missing.stdout, b"")
                    no_login = subprocess.run(
                        ["git", "credential", "fill"],
                        cwd=tmp,
                        env=base | inherited,
                        input="protocol=https\nhost=github.com\nusername=agent\n\n",
                        text=True,
                        capture_output=True,
                    )
                    self.assertNotEqual(no_login.returncode, 0)
                    self.assertEqual(no_login.stdout, "")
                    stored.write_text(
                        json.dumps(
                            {"github.com": {"oauth_token": "github_pat_fixture", "user": "agent"}}
                        )
                    )
                    self.assertEqual(run(inherited, gh, "auth", "token"), "github_pat_fixture")
                    credential = subprocess.run(
                        ["git", "credential", "fill"],
                        cwd=tmp,
                        env=base | inherited,
                        input="protocol=https\nhost=github.com\n\n",
                        text=True,
                        capture_output=True,
                        check=True,
                    )
                    self.assertIn("password=github_pat_fixture", credential.stdout.splitlines())
                    helper = run(env, "git", "config", "--get", f"credential.https://{host}.helper")
                    self.assertTrue(helper.endswith("/bin/git-credential-forgejo"))

    def test_agent_ca_bundle_lists_each_tls_root_once(self):
        # macOS's curl rejects the system bundle, which repeats every root as
        # a TRUSTED CERTIFICATE.
        plain = re.compile(r"-----BEGIN CERTIFICATE-----.+?-----END CERTIFICATE-----", re.S)
        system = Path(self.fixture["caBundles"]["system"]).read_text()
        agent = Path(self.fixture["caBundles"]["agent"]).read_text()
        roots = plain.findall(agent)
        self.assertEqual(roots, plain.findall(system))
        self.assertGreater(len(roots), 50)
        self.assertEqual(len(roots), len(set(roots)))
        self.assertNotIn("TRUSTED CERTIFICATE", agent)
        bundle = self.fixture["paths"]["caBundle"]
        claude = self.settings_file("claude", "claude-code-settings")["env"]
        codex = self.settings_file("codex", "codex")["shell_environment_policy"]["set"]
        for env in (claude, codex, self.pi_spec()["env"], self.opencode_spec()["env"]):
            self.assertEqual(env["SSL_CERT_FILE"], bundle)
        for path in (bundle, f"/private{bundle}"):
            self.assertIn(path, self.pi_spec()["readable"])
            self.assertIn(path, self.opencode_spec()["readable"])

    def test_system_known_hosts_are_readable_where_reads_are_denied(self):
        # Host verification uses the public system file the private darwin
        # module writes. Terminal Codex denies `:root`, so it needs the grant;
        # Pi takes the same list for its launcher. Claude reads outside its home
        # deny already, and Copilot sends SSH remotes over HTTPS.
        known = self.fixture["paths"]["knownHosts"]
        self.assertEqual(
            known,
            [
                "/etc/ssh/ssh_known_hosts",
                "/private/etc/ssh/ssh_known_hosts",
                "/etc/static/ssh/ssh_known_hosts",
                "/private/etc/static/ssh/ssh_known_hosts",
            ],
        )
        settings = re.search(r"--settings (/nix/store/[^ ]+)", self.fixture["codex"]).group(1)
        config = json.loads(Path(settings).read_text())
        filesystem = config["permissions"]["workspace-only"]["filesystem"]
        for path in known:
            with self.subTest(path=path):
                self.assertEqual(filesystem[path], "read")
        # Verification is not key access: the private subtree stays denied and
        # no spelling of the grant points into a home directory.
        self.assertIn("/Users/agent/.ssh", self.fixture["paths"]["denied"])
        self.assertFalse([path for path in known if path.startswith("/Users/") or ".ssh/" in path])
        self.assertEqual(self.pi_spec()["knownHosts"], known)

    def test_pi_spec_grants_the_nix_daemon_and_code_roots(self):
        # Evaluation and builds run in the daemon outside Safehouse, and the
        # projects and worktrees are writable, like Claude and Codex. The
        # launcher protects Git config in every code root.
        spec = self.pi_spec()
        self.assertEqual(spec["nixDaemonSocket"], self.fixture["paths"]["nixDaemonSocket"])
        self.assertEqual(spec["socketDirs"], self.fixture["socketDirs"])
        roots = ["/Users/agent/prog", "/Users/agent/.t3/worktrees", "/Users/agent/.codex/worktrees"]
        self.assertEqual(spec["codeRoots"], roots)
        for root in roots:
            self.assertIn(root, spec["writable"])

    def test_pi_reaches_no_rex_socket(self):
        # Rex serves reads and terminal input on one socket, so Pi gets only
        # the gateway and its hook socket, and no launcher adds Rex.
        gateway = self.fixture["gateway"]["Sockets"]["listener"]["SockPathName"]
        hook = self.fixture["piHook"]["Sockets"]["listener"]["SockPathName"]
        self.assertEqual(self.pi_spec()["hostSockets"], [gateway, hook])
        self.assertNotIn("piRexLauncher", self.fixture)

    def test_codex_agent_hub_hooks_are_managed_system_hooks(self):
        # Hooks in /etc/codex/config.toml are managed, so Codex runs them
        # without a trust prompt. They run the store agentctl, which agents
        # cannot replace, and record only shell commands.
        path = Path(self.fixture["codexSystemConfig"])
        self.assertTrue(path.exists(), "build the fixture system before settings tests")
        hooks = tomllib.loads(path.read_text())["hooks"]
        self.assertEqual(
            set(hooks),
            {
                "SessionStart",
                "SessionEnd",
                "UserPromptSubmit",
                "Stop",
                "Interrupt",
                "PreToolUse",
                "PostToolUse",
            },
        )
        for event, groups in hooks.items():
            with self.subTest(event=event):
                [group] = groups
                [handler] = group["hooks"]
                self.assertEqual(handler["type"], "command")
                self.assertRegex(
                    handler["command"],
                    r"^/nix/store/[^/ ]+-agent-hub-[^/ ]+/bin/agentctl hook codex$",
                )
                self.assertLessEqual(handler["timeout"], 10)
                if event.endswith("ToolUse"):
                    self.assertEqual(group["matcher"], "^Bash$")
                else:
                    self.assertNotIn("matcher", group)

    def test_pi_hook_socket_reports_only_pi_events(self):
        # The Agent Hub extension runs inside Safehouse, which hides the
        # Keychain that the hub's headers helper reads. The host answers its socket with a fixed
        # `agentctl hook pi`: a sandboxed caller cannot name another agent,
        # run a step or read the dashboard, and never sees the credential.
        hook = self.fixture["piHook"]
        program = hook["ProgramArguments"]
        self.assertRegex(program[0], r"^/nix/store/[^/]+-agent-hub-[^/]+/bin/agentctl$")
        self.assertEqual(program[1:], ["hook", "pi"])
        self.assertEqual(
            hook["EnvironmentVariables"],
            {"AGENT_HUB_CONFIG": "/Users/agent/.config/agent-hub/config.json"},
        )
        self.assertFalse(hook["inetdCompatibility"]["Wait"])
        listener = hook["Sockets"]["listener"]
        self.assertEqual(listener["SockPathMode"], 0o600)
        socket = listener["SockPathName"]
        spec = self.pi_spec()
        self.assertEqual(spec["env"]["AGENT_HUB_HOOK_SOCKET"], socket)
        self.assertIn(socket, spec["hostSockets"])
        # The headers helper reads the token from here.
        self.assertIn("/Users/agent/Library/Keychains", spec["denied"])
        # Clients whose hooks run on the host never get it.
        copilot = self.settings_file("copilot", "github-copilot-cli-settings")["sandbox"]
        self.assertNotIn(socket, copilot["userPolicy"]["filesystem"]["readwritePaths"])

    def test_generated_adapter_boundaries(self):
        launch = self.fixture["launch"]
        self.assertIn("--sandbox", launch)
        self.assertIn("shell(cargo test:*)", launch)
        self.assertIn("shell(git fetch:*)", launch)
        self.assertIn("shell(git pull:*)", launch)
        self.assertIn("shell(git merge:*)", launch)
        self.assertNotIn("shell(git push:*)", launch)
        # The sandbox only proxies HTTP(S), so GitHub SSH remotes switch to
        # HTTPS, where Copilot's proxy supplies the masked token.
        self.assertTrue(
            self.settings_file("copilot", "github-copilot-cli-settings")["sandbox"]["auth"]["git"]
        )
        git_config = Path(
            re.search(r"GIT_CONFIG_GLOBAL='?(/nix/store/[^' ]+-copilot\.gitconfig)", launch).group(
                1
            )
        )
        self.assertTrue(git_config.exists(), "build the fixture system before Git config tests")
        self.assertEqual(
            re.findall(r"insteadOf = (\S+)", git_config.read_text()),
            ["git@github.com:", "ssh://git@github.com/"],
        )
        self.assertIn("shell(npm ci:*)", launch)
        self.assertIn("shell(npm add:*)", launch)
        self.assertIn("shell(uv add:*)", launch)
        self.assertIn("shell(nix flake update:*)", launch)
        self.assertIn("shell(nix flake check:*)", launch)
        self.assertIn("shell(nix build:*)", launch)
        self.assertNotIn("shell(nix store:*)", launch)
        self.assertIn("shell(npm exec:*)", launch)
        self.assertIn("shell(python3 -m pip install:*)", launch)
        self.assertIn("shell(uv tool install:*)", launch)
        self.assertNotIn("shell(python3 -m pip:*)", launch)
        self.assertNotIn("shell(brew:*)", launch)
        for command in ("npm publish", "uv publish", "docker push", "podman push", "gh run rerun"):
            self.assertNotIn(f"shell({command}:*)", launch)
        self.assertNotIn("shell(just:*)", launch)
        for command in (
            "git checkout",
            "git stash",
            "git config --get",
            "chmod",
            "tee",
            "go",
            "cargo run",
            "uv run",
            "just fmt",
            "just lint",
            "just test",
            "just check",
            "just integration",
            "just check-fixture",
            "nixfmt",
        ):
            self.assertIn(f"shell({command}:*)", launch)
        for command in ("git", "cargo", "uv", "git config", "git remote", "bash", "env", "xargs"):
            self.assertNotIn(f"shell({command}:*)", launch)
        self.assertIn("read(**/.env)", launch)
        self.assertIn("read(/Users/agent/.ssh/**)", launch)
        # Pipeline status is the only Bash hook; retired ones keep their
        # markers so installs remove them.
        bash_hooks = [
            hook["command"]
            for group in self.fixture["hooks"]["claude"]["PreToolUse"]
            if group.get("matcher") == "Bash"
            for hook in group["hooks"]
        ]
        self.assertEqual(len(bash_hooks), 1)
        self.assertTrue(bash_hooks[0].endswith("-nix-config-pipeline-status-claude"))
        for marker in ("nix-config-shell-review-claude", "nix-config-fetch-review-claude"):
            self.assertIn(marker, self.fixture["hooks"]["commandMarkers"])

    def test_repository_checks_are_not_global_hooks(self):
        # The repository's project hook files run its checks; the global
        # client config must not run them in every repository.
        hooks = self.fixture["hooks"]
        for client in ("claude", "codex", "copilot", "antigravity"):
            handlers = [
                handler
                for groups in hooks[client].values()
                for group in groups
                for handler in group.get("hooks", [group])
            ]
            self.assertFalse([h for h in handlers if "just agent-" in h.get("command", "")])

    def test_antigravity_translates_the_shared_policy(self):
        settings = self.settings_file("antigravity", "antigravity-cli-settings")
        self.assertTrue(settings["enableTerminalSandbox"])
        self.assertEqual(settings["agentMode"], "accept-edits")
        self.assertEqual(settings["toolPermission"], "proceed-in-sandbox")
        rules = settings["permissions"]
        # Only documented actions, as action(target) with no space before "(".
        grammar = re.compile(r"(command|read_file|write_file|read_url|mcp)\([^\s(].*\)")
        for rule in rules["allow"] + rules["ask"] + rules["deny"]:
            with self.subTest(rule=rule):
                self.assertRegex(rule, grammar)
        for rule in (
            "command(git push)",
            "command(just switch)",
            "command(sudo)",
            "command(gh api)",
        ):
            self.assertIn(rule, rules["ask"])
        for rule in (
            "command(git reset --hard)",
            "command(security find-generic-password)",
            "command(rm -rf ~)",
            "read_file(/Users/agent/.ssh)",
            "write_file(/Users/agent/prog/nix-config/dotfiles)",
            "write_file(.git/config)",
        ):
            self.assertIn(rule, rules["deny"])
        # T3's Antigravity sessions work inside their own profile, which the
        # other clients may not read.
        profile = "/Users/agent/.t3/userdata/providers/antigravity"
        self.assertNotIn(f"read_file({profile})", rules["deny"])
        self.assertIn(profile, self.fixture["paths"]["denied"])
        # Unverified against the binary: shared `*` globs become regexes.
        for rule in (
            "command(regex:git reset .* --hard)",
            "command(regex:git clean .*-f.*)",
            "command(regex:dd .*of=/dev/.*)",
        ):
            self.assertIn(rule, rules["deny"])
        self.assertIn("command(regex:git -C .* push .*)", rules["ask"])
        for rule in (
            "read_url(*)",
            "write_file(/Users/agent/prog)",
            "write_file(/Users/agent/.t3/worktrees)",
            "read_file(/nix/store)",
            "command(gh pr view)",
            "mcp(agent-hub/forgejo__issue_read)",
        ):
            self.assertIn(rule, rules["allow"])
        self.assertNotIn("write_file(/Users/agent/.local/share/agent-hub)", rules["allow"])
        # An allow rule runs a command outside the sandbox without a prompt.
        self.assertNotIn("command(gh api -X GET)", rules["allow"])
        self.assertFalse([rule for rule in rules["allow"] if rule.startswith("command(rex")])

    def t3_settings(self):
        path = re.search(r"--settings (/nix/store/[^ ]+-t3-code\.json)", self.fixture["t3"]).group(
            1
        )
        return json.loads(Path(path).read_text())

    def test_t3_launches_antigravity_with_the_managed_profile(self):
        instance = self.t3_settings()["providerInstances"]["antigravity"]
        self.assertEqual(instance["driver"], "antigravity")
        self.assertTrue(instance["enabled"])
        launcher = Path(instance["config"]["binaryPath"])
        # T3 accepts a custom executable only when it is named agy.
        self.assertEqual(launcher.name, "agy")
        expected = self.settings_file("antigravity", "antigravity-cli-settings")["permissions"]
        with tempfile.TemporaryDirectory() as tmp:
            tmp = Path(tmp)
            real = tmp / "real-agy"
            real.write_text('#!/bin/sh\nprintf "%s\\n" "$@" > "$(dirname "$0")/args"\n')
            real.chmod(0o755)
            script = tmp / "agy"
            script.write_text(
                launcher.read_text()
                .replace("/opt/homebrew/bin/agy", str(real))
                .replace("/Users/agent", str(tmp))
            )
            script.chmod(0o755)
            profile = tmp / "profile"
            settings = profile / "antigravity-acp/settings.json"
            settings.parent.mkdir(parents=True)
            # T3 writes its sign-in method here before each launch.
            settings.write_text('{"auth": {"type": "oauth-personal"}}\n')
            args = ["acp", "--gemini-dir", str(profile), "--app-data-dir", "antigravity-acp"]
            subprocess.run([str(script), *args], check=True)
            self.assertEqual((tmp / "args").read_text().split(), args)
            merged = json.loads(settings.read_text())
            self.assertEqual(merged["auth"], {"type": "oauth-personal"})
            self.assertTrue(merged["enableTerminalSandbox"])
            self.assertEqual(merged["permissions"], expected)
            # T3 sets the mode per session.
            self.assertNotIn("agentMode", merged)
            self.assertEqual(
                (profile / "config/hooks.json").readlink(),
                tmp / ".gemini/config/hooks.json",
            )

    def test_antigravity_runs_the_pipeline_check(self):
        groups = self.fixture["hooks"]["antigravity"]["PreToolUse"]
        pipeline = [
            group
            for group in groups
            if group["hooks"][0]["command"].endswith("-nix-config-pipeline-status-antigravity")
        ]
        self.assertEqual(len(pipeline), 1)
        self.assertEqual(pipeline[0]["matcher"], "run_command")
        self.assertIn(
            "nix-config-pipeline-status-antigravity", self.fixture["hooks"]["commandMarkers"]
        )

    def test_copilot_reports_sessions_and_commands_through_its_own_socket(self):
        # Copilot runs hooks inside its sandbox, which may write this socket
        # to connect. The host answers with a fixed `agentctl hook copilot`.
        hook = self.fixture["copilotHook"]
        self.assertEqual(hook["ProgramArguments"][1:], ["hook", "copilot"])
        listener = hook["Sockets"]["listener"]
        self.assertEqual(listener["SockPathMode"], 0o600)
        socket = listener["SockPathName"]
        filesystem = self.settings_file("copilot", "github-copilot-cli-settings")["sandbox"][
            "userPolicy"
        ]["filesystem"]
        self.assertIn(socket, filesystem["readwritePaths"])
        hooks = self.fixture["hooks"]["copilot"]
        self.assertEqual(
            set(hooks),
            {"SessionStart", "SessionEnd", "UserPromptSubmit", "Stop", "PreToolUse", "PostToolUse"},
        )
        for event, [group] in hooks.items():
            with self.subTest(event=event):
                self.assertEqual(group.get("matcher"), "Bash" if "Tool" in event else None)
                [handler] = group["hooks"]
                # Copilot denies a command whose hook fails.
                self.assertEqual(handler["command"], f"/usr/bin/nc -U '{socket}' || true")

    def test_antigravity_reports_sessions_and_commands_to_agent_hub(self):
        # Antigravity has hook commands but no plugin, and its hooks run on
        # the host, outside its sandbox: the store agentctl reports directly.
        hooks = self.fixture["hooks"]["antigravity"]
        self.assertIn("/bin/agentctl hook antigravity", self.fixture["hooks"]["commandMarkers"])
        for event, matcher in [
            ("SessionStart", None),
            ("PreInvocation", None),
            ("Stop", None),
            ("PreToolUse", "run_command"),
            ("PostToolUse", "run_command"),
        ]:
            with self.subTest(event=event):
                # Only tool events nest their handlers under a matcher.
                handlers = [
                    handler
                    for entry in hooks[event]
                    if entry.get("matcher") == matcher
                    for handler in (entry["hooks"] if matcher else [entry])
                    if handler["command"].endswith("agentctl hook antigravity")
                ]
                self.assertEqual(len(handlers), 1)
                [handler] = handlers
                self.assertEqual(handler["type"], "command")
                self.assertRegex(
                    handler["command"],
                    r"^/nix/store/[^/]+-agent-hub-[^/]+/bin/agentctl hook antigravity$",
                )
                self.assertLessEqual(handler["timeout"], 10)


def opencode_match(value, pattern):
    """OpenCode 2.5.0's Wildcard.match (packages/core/src/util/wildcard.ts).

    `*` and `?` also match `/` and spaces, and a trailing ` *` matches the
    bare command too.
    """
    escaped = re.sub(r"[.+^${}()|\[\]\\]", lambda m: "\\" + m.group(0), pattern.replace("\\", "/"))
    escaped = escaped.replace("*", ".*").replace("?", ".")
    if escaped.endswith(" .*"):
        escaped = escaped[:-3] + "( .*)?"
    return re.fullmatch(escaped, value.replace("\\", "/"), re.S) is not None


def opencode_last(rules, action, resource):
    """The effect of the last matching rule or statement, as OpenCode decides."""
    effects = [
        rule["effect"]
        for rule in rules
        if opencode_match(action, rule["action"]) and opencode_match(resource, rule["resource"])
    ]
    return effects[-1] if effects else None


def opencode_policy(policies, action, resource):
    """ManagedPolicy.toolPolicy for one document: deny, ask or no decision.

    A `tool.use` deny blocks the call; an `experimental.tool.auto` deny asks
    even when the session allows everything (permission.ts evaluateInput).
    """
    target = f"{action}:{resource}"
    statements = lambda kind: [p for p in policies if p["action"] == kind]  # noqa: E731
    if opencode_last(statements("tool.use"), "tool.use", target) == "deny":
        return "deny"
    if (
        opencode_last(statements("experimental.tool.auto"), "experimental.tool.auto", target)
        == "deny"
    ):
        return "ask"
    return None


@unittest.skipUnless(os.environ.get("AI_PERMISSION_FIXTURE"), "requires generated fixture policy")
class OpenCodePermissionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.fixture = json.loads(Path(os.environ["AI_PERMISSION_FIXTURE"]).read_text())
        cls.opencode = cls.fixture["opencode"]

    def spec(self):
        launcher = Path(self.opencode["launcher"])
        self.assertTrue(launcher.exists(), "build the fixture system before OpenCode spec tests")
        path = re.search(r"(/nix/store/[^ ]+-opencode-safehouse\.json)", launcher.read_text())
        return json.loads(Path(path.group(1)).read_text())

    def test_opencode_hook_socket_reports_only_opencode_events(self):
        # The Agent Hub plugin runs inside Safehouse, so it sends its events
        # to the host's socket instead of running agentctl there.
        hook = self.fixture["opencodeHook"]
        program = hook["ProgramArguments"]
        self.assertRegex(program[0], r"^/nix/store/[^/]+-agent-hub-[^/]+/bin/agentctl$")
        self.assertEqual(program[1:], ["hook", "opencode"])
        self.assertEqual(
            hook["EnvironmentVariables"],
            {"AGENT_HUB_CONFIG": "/Users/agent/.config/agent-hub/config.json"},
        )
        self.assertFalse(hook["inetdCompatibility"]["Wait"])
        listener = hook["Sockets"]["listener"]
        self.assertEqual(listener["SockPathMode"], 0o600)
        socket = listener["SockPathName"]
        self.assertEqual(socket, "/Users/agent/.agent-hub-opencode-hook.sock")
        spec = self.spec()
        self.assertEqual(spec["env"]["AGENT_HUB_HOOK_SOCKET"], socket)
        self.assertIn(socket, spec["hostSockets"])
        self.assertIn("/Users/agent/.agent-hub-mcp.sock", spec["hostSockets"])
        # The plugin comes from the marketplace checkout, which the sandbox
        # may read and no client may write.
        plugins = "/Users/agent/.claude/plugins/marketplaces/ville-skills/plugins"
        self.assertEqual(
            os.readlink(self.opencode["plugin"]), f"{plugins}/agent-hub/opencode/agent-hub.js"
        )
        self.assertIn(plugins, spec["readable"])
        # Each socket runs only its own harness, not the other client's.
        self.assertEqual(self.fixture["piHook"]["ProgramArguments"][1:], ["hook", "pi"])

    def test_shell_policies_deny_review_and_allow_like_the_shared_policy(self):
        policies = self.opencode["policies"]
        rex = "/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex"
        for command, expected in [
            ("git status", None),
            ("git push", "ask"),
            ("git push origin main --force", "ask"),
            ("git -C /Users/agent/prog/other push", "ask"),
            ("git -C /Users/agent/prog/other push origin main", "ask"),
            ("git -C /Users/agent/prog/other fetch", None),
            ("fj tag create v1", "ask"),
            ("fj release list", None),
            ("gh pr view 13", None),
            ("gh pr create", "ask"),
            ("gh api repos/o/r/pulls", "ask"),
            ("gh api -X GET repos/o/r/pulls", None),
            ("gh api -X GET repos/o/r/pulls -X POST", "ask"),
            ("gh api --method=GET repos/o/r --method POST", "ask"),
            ("fj issue create --help", None),
            ("fj issue create -r forge.example/o/r", "ask"),
            ("brew install example", "ask"),
            ("sudo id", "ask"),
            ("op whoami", "ask"),
            ("rex ls", None),
            ("rex --help", None),
            ("rex send -b b1 id", "ask"),
            (f'"{rex}" send -b b1 id', "ask"),
            ("kitty @ send-text payload", "ask"),
            ("incus list", None),
            ("incus exec guest -- id", "ask"),
            ("op read op://vault/item", "deny"),
            ("gh auth token", "deny"),
            ("gh auth status -t", "deny"),
            ("gh auth status --hostname h --show-token", "deny"),
            ("git reset --hard", "deny"),
            ("git reset HEAD~1 --hard", "deny"),
            ("git clean -fdx", "deny"),
            ("rm -rf /", "deny"),
            ("rm -rf /tmp/scratch", None),
            ("dd if=/dev/zero of=/dev/disk9", "deny"),
        ]:
            with self.subTest(command=command):
                self.assertEqual(opencode_policy(policies, "shell", command), expected)

    def test_path_policies_keep_tools_off_secrets_and_protected_files(self):
        policies = self.opencode["policies"]
        # Inside the project OpenCode names a path relative to it.
        for action, path, expected in [
            ("read", "/Users/agent/.ssh/id_ed25519", "deny"),
            ("read", "/Users/agent/.codex/auth.json", "deny"),
            # OpenCode's own secrets, which its sandbox lets it read.
            ("read", "/Users/agent/.config/opencode/opencode.json", "deny"),
            ("read", "/Users/agent/.config/opencode/service.json", "deny"),
            ("read", "/Users/agent/.local/share/opencode/opencode.db", "deny"),
            ("edit", "/Users/agent/.local/state/opencode/kv.json", "deny"),
            ("read", ".env", None),
            ("read", "app/.env.local", None),
            ("read", "/Users/agent/prog/other/.env", None),
            ("read", "/Users/agent/.env", "deny"),
            ("edit", "/Users/agent/.config/tool/.env.local", "deny"),
            ("read", "src/main.py", None),
            ("read", "/nix/store/example/README.md", None),
            ("edit", ".git/config", "deny"),
            ("edit", "/Users/agent/prog/other/.git/config", "deny"),
            ("edit", ".git/hooks/pre-commit", None),
            # Project hooks are ordinary files; Git config is not.
            ("edit", ".claude/settings.json", None),
            ("edit", ".github/hooks/hooks.json", None),
            ("edit", ".opencode/plugins/example.js", "deny"),
            ("edit", "opencode.json", "deny"),
            ("edit", "/Users/agent/prog/nix-config/dotfiles/zsh/zshrc", "deny"),
            ("edit", "README.md", None),
        ]:
            with self.subTest(action=action, path=path):
                self.assertEqual(opencode_policy(policies, action, path), expected)

    def test_t3_irreversible_tools_ask_and_mcp_tools_ask_except_forge_reads(self):
        policies = self.opencode["policies"]
        for server in ("t3-code", "t3_code"):
            with self.subTest(server=server):
                self.assertEqual(
                    opencode_policy(policies, f"{server}_pull_request_merge", "*"), "ask"
                )
                self.assertIsNone(opencode_policy(policies, f"{server}_read_issue", "*"))
        # Rules follow OpenCode's agent defaults, which allow every tool.
        rules = [{"action": "*", "resource": "*", "effect": "allow"}, *self.opencode["permissions"]]
        for action, expected in [
            ("nixos_nix", "ask"),
            ("githits_search", "ask"),
            ("agent-hub_forgejo__issue_read", "allow"),
            ("agent-hub_hub__ask_human", "ask"),
            ("shell", "allow"),
            ("edit", "allow"),
        ]:
            with self.subTest(action=action):
                self.assertEqual(opencode_last(rules, action, "*"), expected)

    def test_every_workstation_mcp_server_in_opencode_form(self):
        servers = self.opencode["servers"]
        self.assertEqual(sorted(servers), sorted(self.opencode["mcpServers"]))
        self.assertEqual(
            servers["agent-hub"],
            {"type": "local", "command": ["/usr/bin/nc", "-U", "/Users/agent/.agent-hub-mcp.sock"]},
        )
        self.assertEqual(servers["githits"], {"type": "remote", "url": "https://mcp.githits.com"})
        self.assertEqual(servers["playwright"]["type"], "local")
        self.assertEqual(servers["playwright"]["command"][1:], ["--headless", "--isolated"])

    def test_launcher_spec_grants_own_state_and_loads_the_managed_layer(self):
        spec = self.spec()
        own = [
            "/Users/agent/.config/opencode/opencode.json",
            "/Users/agent/.config/opencode/service.json",
            "/Users/agent/.local/share/opencode",
            "/Users/agent/.local/state/opencode",
        ]
        for path in own:
            with self.subTest(path=path):
                self.assertNotIn(path, spec["denied"])
        for path in [
            "/Users/agent/.ssh",
            "/Users/agent/.pi/agent/auth.json",
            "/Users/agent/.config/opencode/opencode.json.pre-cleanup",
            "/Users/agent/.local/share/atuin",
        ]:
            with self.subTest(path=path):
                self.assertIn(path, spec["denied"])
        self.assertIn("/Users/agent/.local/share/opencode", spec["writable"])
        self.assertNotIn("/Users/agent/.config/opencode", spec["writable"])
        self.assertIn("/Users/agent/.config/opencode", spec["readable"])
        for path in PLUGIN_DIRS:
            self.assertIn(path, spec["readable"])
            self.assertFalse(sandbox_path_covers(spec["writable"], path))
        self.assertEqual(spec["env"]["OPENCODE_CONFIG"], self.opencode["config"])
        self.assertIn("/Users/agent/.agent-hub-mcp.sock", spec["hostSockets"])
        self.assertEqual(spec["projectConfig"], [".opencode", "opencode.json", "opencode.jsonc"])
        self.assertIn("OPENCODE_SERVER_PASSWORD", spec["passEnv"])
        self.assertNotIn("agentDir", spec)

    def test_background_service_is_disabled_for_every_client(self):
        service = self.opencode["service"]
        self.assertIn("/Users/agent/.config/opencode/service.json", service)
        settings = re.search(r"--settings (/nix/store/[^ ]+)", service).group(1)
        self.assertEqual(json.loads(Path(settings).read_text()), {"disabled": True})


if __name__ == "__main__":
    unittest.main()
