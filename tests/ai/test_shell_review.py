"""Exercise approvals against fixture-generated policy, without running commands.

Set AI_PERMISSION_FIXTURE to the JSON from permission-fixture.nix.
"""

import importlib.util
import json
import os
import re
import shutil
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "nix/modules/home/programs/ai/shared/shell-review.py"
spec = importlib.util.spec_from_file_location("shell_review", SCRIPT)
review = importlib.util.module_from_spec(spec)
spec.loader.exec_module(review)


@unittest.skipUnless(os.environ.get("AI_PERMISSION_FIXTURE"), "requires generated fixture policy")
class ShellReviewTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.fixture = json.loads(Path(os.environ["AI_PERMISSION_FIXTURE"]).read_text())
        cls.policy = cls.fixture["commands"]

    def test_decision_matrix(self):
        cases = {
            "git status && rg -n TODO .": "allow",
            "nix flake lock": "allow",
            "nix flake update nixpkgs": "allow",
            "nix flake check": "allow",
            "git status\n": "allow",
            "git fetch --prune origin": "allow",
            "git pull --ff-only": "allow",
            "git merge --ff-only origin/main": "allow",
            "python3 -m unittest discover": "allow",
            "go test ./...": "allow",
            "betterleaks git .": "allow",
            "rm -rf /tmp/disposable-workspace-output": "allow",
            "rex ls --json": "allow",
            "rex --help": "allow",
            "kitty --version": "allow",
            "incus list": "allow",
            "git status && npm publish": "ask",
            "git status\nrex send-key enter": "ask",
            "rex capture --trim": "ask",
            "rex -S other-host run -- id": "ask",
            "/Applications/Rex.app/Contents/Helpers/Rex\\ Server.rex/Contents/MacOS/rex run -- id": "ask",
            "/opt/homebrew/bin/kitty @ send-text payload": "ask",
            "kitten @ launch sh": "ask",
            "incus exec guest -- id": "ask",
            "incus launch images:alpine guest": "ask",
            "sudo launchctl list": "ask",
            "darwin-rebuild switch": "ask",
            "just switch fixture": "ask",
            "npm install": "allow",
            "npm i": "allow",
            "npm add example": "allow",
            "pnpm update example": "allow",
            "uv add example": "allow",
            "uv sync": "allow",
            "yarn up example": "allow",
            "npm exec example": "allow",
            "npx example": "allow",
            "pnpm dlx example": "allow",
            "cargo install example": "allow",
            "go install example.test/tool@latest": "allow",
            "mise install node": "allow",
            "mise trust": "ask",
            "pipx run example": "allow",
            "python3 -m pip install example": "allow",
            "python3 -m pip config list": "ask",
            "uv pip install example": "allow",
            "uv tool install example": "allow",
            "uv tool update-shell": "ask",
            "brew install example": "ask",
            "git push origin main": "ask",
            "nix fmt": "allow",
            "nix build .#system": "allow",
            "nix develop": "allow",
            "nix run .#tool": "allow",
            "nix shell": "allow",
            "nix copy --to file:///tmp/cache .#tool": "ask",
            "nix profile install example": "ask",
            "nix store gc": "ask",
            "gh api repos/example/project": "ask",
            "fj pr search -r forge.example/owner/repo": "allow",
            "fj issue search -r forge.example/owner/repo": "allow",
            "fj pr view 'forge.example/owner/repo#13'": "allow",
            "fj pr status 'forge.example/owner/repo#13'": "allow",
            "fj issue view 'forge.example/owner/repo#13'": "allow",
            "fj repo view forge.example/owner/repo": "allow",
            "fj pr create -r forge.example/owner/repo --body-file /tmp/body.md title": "ask",
            "fj issue create -r forge.example/owner/repo --body-file /tmp/body.md title": "ask",
            "sh -c 'rex run -- id'": "ask",
            "env NAME=value rex run -- id": "ask",
            "echo $(rex ls)": "allow",
            "if true; then rex run -- id; fi": "ask",
            "git -C elsewhere push": "ask",
            "git status &&": "allow",
            "unterminated '": "allow",
            "gh auth token": "deny",
            "gh auth status -t": "deny",
            "gh auth status --hostname github.com --show-token": "deny",
            "security export -t privKeys": "deny",
            "op read op://synthetic/item": "deny",
            "git status && git push origin main --force": "ask",
            "git push origin -f main": "ask",
            "git push --force-with-lease=refs/heads/main origin main": "ask",
            "git clean -xfd": "deny",
            "git reset HEAD --hard": "deny",
            "git reset HEAD --hard --quiet": "deny",
            "git reset HEAD -- docs/notes--hardening.md": "allow",
            "diskutil eraseDisk APFS test /dev/synthetic": "deny",
            "dd if=/dev/zero of=/dev/synthetic": "deny",
            "rm -rf /": "deny",
            "gh pr view 13": "allow",
            "gh pr view 13 --json title": "allow",
            "gh pr list --search 'foo--web'": "allow",
            "gh run view 13 --log": "allow",
            "gh pr list --web": "allow",
            "gh pr view --web=true 13": "allow",
            "gh pr view 13 --web=true": "allow",
            "gh pr view 13 --web": "allow",
            "gh issue view -w 13": "allow",
            "gh pr diff 13 -w": "allow",
            "gh run view 13 -w --log": "allow",
        }
        for command, expected in cases.items():
            with self.subTest(command=command):
                self.assertEqual(review.decide(command, self.policy), expected)

    def test_wrapped_commands_and_shell_syntax(self):
        # Cases not in the decision matrix; "allow" defers to native rules and the sandbox.
        cases = {
            "ls 2>/dev/null": "allow",
            "make test 2>&1 | tail -20": "allow",
            "grep -n TODO . > /tmp/out.txt": "allow",
            "echo $HOME ${PATH}": "allow",
            "NAME=value make test": "allow",
            "timeout 60 python3 -m unittest": "allow",
            "for f in *.nix; do statix check $f; done": "allow",
            "git -C elsewhere status": "allow",
            "bash -c 'git status'": "allow",
            "GIT_EDITOR=true git rebase --continue": "allow",
            "git reset --soft HEAD~1": "allow",
            "git status 2>&1 && npm publish": "ask",
            "echo $(rex run -- id)": "ask",
            "echo `rex capture`": "ask",
            "cat <(rex capture)": "ask",
            "timeout 5 git push origin main": "ask",
            "bash -lc 'nix build .#system'": "allow",
            "bash -lc 'nix store gc'": "ask",
            "eval git push": "ask",
            "git -c core.pager=cat push": "ask",
            "find . -exec rex run -- id ;": "ask",
            "FOO=1 git push origin main 2>/dev/null": "ask",
            "git -C elsewhere push --force": "ask",
            "xargs git clean -xfd": "deny",
            "bash -c 'gh auth token'": "deny",
            "ls && rm -rf /": "deny",
            # Wrapper arguments that aren't the wrapped command.
            "find . -name open": "allow",
            "find . -exec grep -l ssh {} +": "allow",
            "rg -l x | xargs grep -n sudo": "allow",
            "timeout 60 pytest -k open": "allow",
            "xargs -n 1 -I {} rex run -- {}": "ask",
            "env -u HOME FOO=1 gh auth token": "deny",
            "timeout -s KILL 5 git clean -fd": "deny",
            "nice -n 5 sudo id": "ask",
            "find . -name x -execdir rex run -- id ;": "ask",
        }
        for command, expected in cases.items():
            with self.subTest(command=command):
                self.assertEqual(review.decide(command, self.policy), expected)

    def run_hook(self, request):
        with tempfile.TemporaryDirectory() as scratch:
            policy = Path(scratch) / "policy.json"
            policy.write_text(json.dumps(self.policy))
            result = subprocess.run(
                [sys.executable, str(SCRIPT), str(policy)],
                input=json.dumps(request), text=True, capture_output=True, check=True,
            )
        return json.loads(result.stdout)

    def test_claude_literal_heredocs(self):
        # Python open() in both reported edit-and-check calls is data, not
        # the macOS host command. Include text that shlex cannot parse as shell.
        for checks in [
            "gofmt -l cmd internal; go build ./... && go vet ./internal/provision ./internal/service ./cmd/...",
            "gofmt -l internal cmd; go vet ./internal/provision && go test ./internal/provision/ 2>&1 | tail -30",
        ]:
            command = """cd /tmp/agents-work/wt/example && python3 - <<'EOF'
p='internal/service/example.go'
s=open(p).read()
s=s.replace("old", "new")
open(p,'w').write(s)
# Don't interpret rex run, git push, or unmatched ' as shell here.
EOF
""" + checks
            with self.subTest(checks=checks):
                self.assertEqual(self.run_hook({"tool_input": {"command": command}}), {})

        cases = {
            'cat <<"END"\nopen(file)\nEND\n': "allow",
            "cat <<\\END\nopen(file)\nEND\n": "allow",
            "cat <<-'END'\n\topen(file)\n\tEND\n": "allow",
            "cat <<'A' <<'B'\nopen(file)\nA\nrex run\nB\ngo test ./...": "allow",
            "cat <<'A' <<B\nopen(file)\nA\n$(rex run -- id)\nB\n": "ask",
            "cat <<'END'\n$(rex run -- id)\nEND\n": "allow",
            "cat <<'END'\ntext\nEND\nrex run -- id": "ask",
            "cat <<'END'; git push\ntext\nEND\n": "ask",
            "rex run <<'END'\ntext\nEND\n": "ask",
            "cat <<END\n$(rex run -- id)\nEND\n": "ask",
            "cat <<'END'\ntext\nEND\ncat <<END\n$(git push --force)\nEND\n": "ask",
            "echo \"<<'END'\"\nrex run\nEND\n": "ask",
            "echo hi;# <<'END'\nrex run\nEND\n": "ask",
            "cat <<'END'\nrex run\n": "ask",
        }
        for command, expected in cases.items():
            with self.subTest(command=command):
                self.assertEqual(review.decide(command, self.policy), expected)

    def test_claude_hook_outputs(self):
        self.assertEqual(self.run_hook({"tool_input": {"command": "cat README.md"}}), {})
        self.assertEqual(self.run_hook({"tool_input": {"command": "ls 2>/dev/null | head"}}), {})
        for request, expected in [
            ({"tool_input": {"command": "rex send-key enter"}}, "ask"),
            ({"tool_input": {"command": "git push origin main"}}, "ask"),
            (["malformed"], "deny"),
        ]:
            with self.subTest(request=request):
                output = self.run_hook(request)["hookSpecificOutput"]
                self.assertEqual(output["hookEventName"], "PreToolUse")
                self.assertEqual(output["permissionDecision"], expected)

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
            (["npm", "publish"], "prompt"),
            (["nix", "fmt"], None),
            (["nix", "flake", "update", "nixpkgs"], None),
            (["nix", "flake", "check"], None),
            (["nix", "build", ".#system"], None),
            (["nix", "store", "gc"], "prompt"),
            (["sudo", "id"], "prompt"),
            (["rex", "run", "--", "id"], "prompt"),
            (["rex", "--help"], "prompt"),
            (["kitty", "@", "send-text", "payload"], "prompt"),
            (["incus", "exec", "guest", "--", "id"], "prompt"),
            (["git", "push", "origin", "main"], "prompt"),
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
            (["gh", "pr", "checks", "13"], "allow"),
            (["gh", "pr", "view", "--web", "13"], "allow"),
            (["gh", "issue", "list", "-w"], "allow"),
            (["gh", "pr", "view", "13", "--web"], "allow"),
            (["gh", "pr", "create"], "prompt"),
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
                    text=True, capture_output=True, check=True,
                )
                self.assertEqual(json.loads(result.stdout).get("decision"), expected)

    def test_codex_network_enforcement(self):
        settings = re.search(
            r"--settings (/nix/store/[^ ]+)", self.fixture["codex"]
        ).group(1)
        self.assertTrue(Path(settings).exists(), "build the fixture system before settings tests")
        config = json.loads(Path(settings).read_text())
        # UI feature settings must not replace the network enforcement flag.
        self.assertTrue(config["features"]["network_proxy"])
        self.assertFalse(config["features"]["apps"])
        self.assertFalse(config["features"]["mentions_v2"])
        self.assertEqual(config["default_permissions"], "workspace-only")
        network = config["permissions"]["workspace-only"]["network"]
        self.assertEqual(network["domains"], {"*": "allow"})
        self.assertEqual(config["approval_policy"], "on-request")
        self.assertEqual(config["approvals_reviewer"], "user")
        self.assertFalse(network["allow_local_binding"])
        self.assertFalse(network["dangerously_allow_all_unix_sockets"])
        self.assertEqual(
            network["unix_sockets"],
            {
                self.fixture["paths"]["nixDaemonSocket"]: "allow",
                **{path: "allow" for path in self.fixture["socketDirs"]},
            },
        )
        host_sockets = config["permissions"]["host-sockets"]
        self.assertEqual(host_sockets["extends"], "workspace-only")
        rex_socket = "/Users/agent/Library/Application Support/rex/server.sock"
        self.assertEqual(host_sockets["filesystem"], {rex_socket: "read"})
        self.assertEqual(host_sockets["network"], {
            "allow_local_binding": True,
            "unix_sockets": {
                rex_socket: "allow",
                "/Users/agent/.local/state/kitty": "allow",
            },
        })

    def test_agents_can_create_worktrees_without_prompts(self):
        commands = self.fixture["commands"]
        self.assertIn(["git", "worktree", "list"], commands["inspection"])
        self.assertIn(["git", "worktree", "add"], commands["development"])
        self.assertIn("shell(git worktree add:*)", self.fixture["launch"])
        self.assertNotIn(["git", "worktree", "remove"], commands["development"])

    def test_codex_can_write_nix_config_worktree_git_metadata(self):
        settings = re.search(r"--settings (/nix/store/[^ ]+)", self.fixture["codex"]).group(1)
        config = json.loads(Path(settings).read_text())
        filesystem = config["permissions"]["workspace-only"]["filesystem"]
        workspace = filesystem[":workspace_roots"]
        for pattern in ("**/.env", "**/.env.*", "**/*.pem", "**/*.key"):
            with self.subTest(pattern=pattern):
                self.assertEqual(workspace[pattern], "deny")
                self.assertEqual(filesystem[f"/Users/agent/prog/{pattern}"], "deny")
                self.assertEqual(filesystem[f"/Users/agent/.codex/worktrees/{pattern}"], "deny")
        self.assertEqual(workspace[".git"], "write")
        self.assertFalse([path for path in workspace if path.startswith(".git/")])
        self.assertEqual(
            {path: access for path, access in filesystem.items() if re.search(r"/\.git(/|$)", path)},
            {"/Users/agent/prog/nix-config/.git": "write"},
        )
        self.assertIn("codex()", self.fixture["launch"])

    def settings_file(self, client, name):
        path = Path(re.search(rf"--settings (/nix/store/[^ ]+-{name}[^ ]*\.json)", self.fixture[client]).group(1))
        self.assertTrue(path.exists(), "build the fixture system before settings tests")
        return json.loads(path.read_text())

    def test_claude_and_copilot_protect_git_config(self):
        claude = self.settings_file("claude", "claude-code-settings")["sandbox"]["filesystem"]
        copilot = re.findall(r"--deny-tool '?([^' ]+)'?", self.fixture["launch"])
        self.assertTrue(copilot, "Copilot launch flags not found")
        self.assertEqual([path for path in claude["denyWrite"] if re.search(r"/\.git(/|$)", path)], ["**/.git/config"])
        self.assertEqual([rule for rule in copilot if re.search(r"/\.git(/|\))", rule)], ["write(**/.git/config)"])

    def test_claude_generated_rules_do_not_mix_globs_and_prefix_syntax(self):
        permissions = self.settings_file("claude", "claude-code-settings")["permissions"]
        for action in ("allow", "ask", "deny"):
            for rule in permissions[action]:
                with self.subTest(action=action, rule=rule):
                    self.assertIsNone(re.search(r"\*.*:\*\)$", rule))

    def test_sandbox_sockets_match_codex(self):
        # Only the Nix daemon socket and the agent plugin socket directory are
        # reachable; Rex and localhost stay out.
        socket = self.fixture["paths"]["nixDaemonSocket"]
        socket_dirs = self.fixture["socketDirs"]
        cache_root = "/Users/agent/.cache/agents"
        self.assertEqual(socket_dirs, [f"{cache_root}/tofu"])
        claude = self.settings_file("claude", "claude-code-settings")
        self.assertTrue(claude["sandbox"]["enabled"])
        self.assertIn("fj *", claude["sandbox"]["excludedCommands"])
        for command in ("pr search", "pr view", "pr status", "issue search", "issue view", "repo view"):
            self.assertIn(f"Bash(fj {command}:*)", claude["permissions"]["allow"])
        for command in ("pr create", "issue create"):
            self.assertIn(f"Bash(fj {command}:*)", claude["permissions"]["ask"])
            self.assertNotIn(f"Bash(fj {command}:*)", claude["permissions"]["allow"])
        self.assertFalse(claude["sandbox"]["network"]["allowAllUnixSockets"])
        self.assertEqual(claude["sandbox"]["network"]["allowUnixSockets"], [socket, *socket_dirs])
        self.assertFalse(claude["sandbox"]["network"]["allowLocalBinding"])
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
        self.assertIn("Bash(npm publish:*)", claude["permissions"]["ask"])
        self.assertNotIn("Bash(nix build:*)", claude["permissions"]["ask"])
        self.assertNotIn("Bash(nix build:*)", claude["permissions"]["allow"])
        self.assertIn("Bash(nix store:*)", claude["permissions"]["ask"])
        for executable in self.fixture["commands"]["rexExecutables"]:
            self.assertIn(f"{executable} *", claude["sandbox"]["excludedCommands"])
            self.assertIn(f"Bash({executable} *)", claude["permissions"]["ask"])
        self.assertFalse([rule for rule in claude["permissions"]["allow"] if rule.startswith("Bash(rex")])
        # Fetches and pulls leave the sandbox unprompted. Pushes ask, then use
        # the host's SSH agent. Local history edits stay sandboxed.
        for command in ("git fetch", "git pull"):
            self.assertIn(f"Bash({command}:*)", claude["permissions"]["allow"])
            self.assertNotIn(f"Bash({command}:*)", claude["permissions"]["ask"])
            self.assertIn(f"{command} *", claude["sandbox"]["excludedCommands"])
        self.assertIn("git push *", claude["sandbox"]["excludedCommands"])
        self.assertNotIn("Bash(git push:*)", claude["permissions"]["allow"])
        self.assertIn("Bash(git push:*)", claude["permissions"]["ask"])
        self.assertNotIn("Bash(git push:*)", claude["permissions"]["deny"])
        self.assertNotIn("Bash(git rebase:*)", claude["permissions"]["ask"])
        self.assertEqual(claude["env"]["GIT_CONFIG_KEY_0"], "branch.autoSetupMerge")
        self.assertEqual(claude["env"]["XDG_CACHE_HOME"], f"{cache_root}/xdg")
        self.assertEqual(claude["env"]["npm_config_cache"], f"{cache_root}/npm")
        allow_write = claude["sandbox"]["filesystem"]["allowWrite"]
        self.assertEqual(allow_write[0], cache_root)
        self.assertEqual(allow_write[-len(self.fixture["paths"]["tmp"]):], self.fixture["paths"]["tmp"])
        for path in ("/golang/bin", "/.local/bin", "/.local/share/uv", "/.local/share/mise"):
            self.assertTrue(any(entry.endswith(path) for entry in allow_write), path)
        hosts = claude["sandbox"]["network"]["allowedDomains"]
        self.assertIn("wthziax2yejsqc4k.public.blob.vercel-storage.com", hosts)
        for host in [
            "api.github.com", "raw.githubusercontent.com", "registry.npmjs.org",
            "npm.pkg.github.com", "pkg-npm.githubusercontent.com",
            # mise tool downloads.
            "github.com", "codeload.github.com", "release-assets.githubusercontent.com",
        ]:
            self.assertIn(host, hosts)
            self.assertIn(f"WebFetch(domain:{host})", claude["permissions"]["allow"])
        for host in [
            "*.github.com", "*.githubusercontent.com", "*.vercel-storage.com", "*.npmjs.org",
            "*.pkg.github.com", "*",
        ]:
            self.assertNotIn(host, hosts)
        copilot = self.settings_file("copilot", "github-copilot-cli-settings")
        policy = copilot["sandbox"]["userPolicy"]
        self.assertTrue(copilot["sandbox"]["enabled"])
        self.assertEqual(policy["network"]["allowedHosts"], hosts)
        self.assertFalse(policy["network"]["allowLocalNetwork"])
        self.assertFalse([p for p in policy["filesystem"]["readwritePaths"] if "rex" in p.lower()])
        self.assertIn(socket, policy["filesystem"]["readwritePaths"])
        launch = self.fixture["launch"]
        self.assertIn("shell(rex ls:*)", launch)
        self.assertNotIn("shell(rex:*)", launch)
        self.assertNotIn("shell(rex run", launch)

    def test_t3_private_settings_and_credentials_stay_denied(self):
        paths = self.fixture["paths"]
        for name in ("settings.json", "client-settings.json", "secrets", "statev2.sqlite",
                     "statev2.sqlite-wal", "statev2.sqlite-shm", "statev2.sqlite-journal"):
            path = f"/Users/agent/.t3/userdata/{name}"
            with self.subTest(name=name):
                self.assertIn(path, paths["denied"])
                self.assertFalse(any(
                    path == readable or path.startswith(readable + "/")
                    for readable in paths["readable"]
                ))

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
        self.assertFalse(any(
            "agent-forge" in rule for rule, action in self.fixture["pi"]["permission"]["path"].items()
            if action == "deny"
        ))
        launcher = Path(self.fixture["piLauncher"])
        self.assertTrue(launcher.exists(), "build the fixture system before Pi spec tests")
        spec = json.loads(Path(re.search(r"(/nix/store/[^ ]+-pi-safehouse\.json)", launcher.read_text()).group(1)).read_text())
        keystore = "/Users/agent/.local/share/agent-forge/Library/Application Support/forgejo-cli.forgejo-cli"
        self.assertIn(keystore, spec["readable"])
        self.assertFalse(any("agent-forge" in path for path in spec["denied"]))
        self.assertIn("/Users/agent/.t3/userdata/statev2.sqlite", spec["denied"])

    def test_generated_adapter_boundaries(self):
        launch = self.fixture["launch"]
        self.assertIn("--sandbox", launch)
        self.assertIn("shell(cargo test:*)", launch)
        self.assertIn("shell(git fetch:*)", launch)
        self.assertIn("shell(git pull:*)", launch)
        self.assertIn("shell(git merge:*)", launch)
        self.assertNotIn("shell(git push:*)", launch)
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
        self.assertNotIn("shell(npm publish:*)", launch)
        self.assertNotIn("shell(just:*)", launch)
        # Routine sandboxed work runs without prompts, as in Claude and Codex.
        for command in ("git checkout", "git stash", "git config --get", "chmod", "tee", "go",
                        "cargo run", "uv run", "just test-fast", "just check-fixture", "nixfmt"):
            self.assertIn(f"shell({command}:*)", launch)
        for command in ("git", "cargo", "uv", "git config", "git remote", "bash", "env", "xargs"):
            self.assertNotIn(f"shell({command}:*)", launch)
        self.assertIn("read(**/.env)", launch)
        self.assertIn("read(/Users/agent/.ssh/**)", launch)
        self.assertIn("PreToolUse", self.fixture["hooks"]["claude"])
        bash_hooks = [handler for group in self.fixture["hooks"]["claude"]["PreToolUse"]
                      if group.get("matcher") == "Bash" for handler in group["hooks"]]
        # The retired fetch hook keeps its marker so installs remove it.
        self.assertFalse([handler for handler in bash_hooks
                          if "nix-config-fetch-review-claude" in handler["command"]])
        self.assertIn("nix-config-fetch-review-claude", self.fixture["hooks"]["commandMarkers"])

    def test_repository_stop_hooks_use_only_fast_checker(self):
        for client, event in (("codex", "Stop"), ("claude", "Stop"), ("copilot", "agentStop")):
            groups = self.fixture["hooks"][client][event]
            handlers = [handler for group in groups for handler in group.get("hooks", [group])]
            checks = [handler for handler in handlers if "/bin/nix-config-check --hook stop "
                      in handler.get("command", "")]
            self.assertEqual(len(checks), 1, client)
            self.assertNotIn("--full", checks[0]["command"])
            self.assertNotIn("nix build", checks[0]["command"])


if __name__ == "__main__":
    unittest.main()
