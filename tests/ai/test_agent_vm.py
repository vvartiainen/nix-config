"""Apply the agent VM's generated configuration to a scratch home.

Set AI_PERMISSION_FIXTURE to the JSON from repository-tests.nix; its
`agentVm` key holds the guest's configuration, evaluated for the Mac.
"""

import fnmatch
from graphlib import TopologicalSorter
import json
import os
from pathlib import Path
import re
import shlex
import subprocess
import tempfile
import tomllib
import unittest


@unittest.skipUnless(os.environ.get("AI_PERMISSION_FIXTURE"), "requires generated fixture policy")
class AgentVmTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.fixture = json.loads(Path(os.environ["AI_PERMISSION_FIXTURE"]).read_text())
        cls.vm = cls.fixture["agentVm"]

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)

    def apply(self, name):
        """Run one activation step with the guest's home moved to scratch."""
        script = self.vm["activation"][name].replace(self.vm["homeDirectory"], str(self.home))
        for line in filter(str.strip, script.splitlines()):
            command = shlex.split(line)
            self.assertEqual(command[0], "run")
            subprocess.run(command[1:], check=True, capture_output=True)

    def read_json(self, path):
        return json.loads((self.home / path).read_text())

    def write_json(self, path, value):
        (self.home / path).parent.mkdir(parents=True, exist_ok=True)
        (self.home / path).write_text(json.dumps(value))

    def mac_settings(self, client, name):
        path = re.search(rf"--settings (/nix/store/[^ ]+-{name}[^ ]*\.json)", self.fixture[client])
        return json.loads(Path(path.group(1)).read_text())

    def activation_settings(self, name):
        """Read the settings a merge activation writes."""
        paths = re.findall(r"--settings (/nix/store/[^ ]+\.json)", self.vm["activation"][name])
        self.assertEqual(len(paths), 1, name)
        return json.loads(Path(paths[0]).read_text())

    def test_proxy_tunnel_uses_the_key_file_without_an_ssh_agent(self):
        # A locked 1Password agent would refuse to sign for the background job.
        program = self.fixture["agentVmTunnel"]["ProgramArguments"]
        self.assertIn("IdentityAgent=none", program)
        self.assertEqual(program[program.index("IdentityAgent=none") - 1], "-o")

    def test_forge_token_is_not_sent_to_the_package_registry(self):
        # The registry allows anonymous reads, but Forgejo answers 401 to a
        # token that lacks `read:package`.
        forgejo = self.vm["proxy"]["services"]["forgejo"]

        def injected(path):
            return [
                rule["action"]
                for rule in forgejo["inject"]
                if any(fnmatch.fnmatchcase(path, glob) for glob in rule["paths"])
            ]

        self.assertEqual(injected("/api/packages/platform/npm/@platform%2Fui"), [])
        self.assertEqual(injected("/api/v1/repos/ville/nix-config/issues"), ["header"])
        self.assertEqual(injected("/ville/nix-config.git/info/refs"), ["basic"])
        self.assertEqual(injected("/ville/nix-config.git/git-upload-pack"), ["basic"])
        self.assertEqual(forgejo["hosts"], ["git.lab.vartiainen.io"])

    def test_agent_hub_proxy_injects_the_token_only_on_mcp_paths(self):
        service = self.vm["proxy"]["services"]["agent-hub"]
        self.assertEqual(service["hosts"], ["mcp.lab.vartiainen.io"])
        self.assertIn("mcp.lab.vartiainen.io", self.vm["proxy"]["proxy"]["allow_private"])
        [rule] = service["inject"]
        self.assertEqual(rule["action"], "header")
        self.assertEqual(rule["header"], "Authorization")
        self.assertEqual(rule["format"], "Bearer %s")
        self.assertEqual(sorted(rule["paths"]), ["/mcp", "/mcp/*"])

        def injected(path):
            return any(fnmatch.fnmatchcase(path, glob) for glob in rule["paths"])

        for path in ("/mcp", "/mcp/machine"):
            self.assertTrue(injected(path), path)
        for path in ("/admin", "/api/v1", "/metrics", "/healthz", "/mcp-admin"):
            self.assertFalse(injected(path), path)

    def test_agent_hub_reaches_every_client_with_a_placeholder_token(self):
        expected = {
            "url": "https://mcp.lab.vartiainen.io/mcp",
            "headers": {"Authorization": "Bearer proxy-managed"},
        }
        self.assertEqual(
            self.activation_settings("claudeCodeState")["mcpServers"]["agent-hub"],
            {"type": "http", **expected},
        )
        self.assertEqual(
            self.activation_settings("piMcp")["mcpServers"]["agent-hub"],
            {"type": "http", **expected},
        )
        self.apply("antigravityConfig")
        servers = self.read_json(".gemini/config/mcp_config.json")["mcpServers"]
        self.assertEqual(
            servers["agent-hub"],
            {"serverUrl": expected["url"], "headers": expected["headers"]},
        )
        files = self.vm["opencode"]["files"]
        config = json.loads(Path(files["opencode/home-manager.json"]).read_text())
        self.assertEqual(config["mcp"]["servers"]["agent-hub"], {"type": "remote", **expected})
        self.apply("codexConfig")
        settings = tomllib.loads((self.home / ".codex/config.toml").read_text())
        self.assertEqual(
            settings["mcp_servers"]["agent-hub"],
            {"url": expected["url"], "http_headers": expected["headers"]},
        )

    def test_agent_hub_agentctl_uses_hosted_mode_with_a_placeholder_token(self):
        self.assertIn("agent-hub", self.vm["packages"])
        config = json.loads(Path(self.vm["agentHub"]["config"]).read_text())
        self.assertEqual(
            config,
            {
                "url": "https://mcp.lab.vartiainen.io/mcp/machine",
                "token_file": "/home/agent/.config/agent-hub/token",
            },
        )
        token = Path(self.vm["agentHub"]["token"]).read_text()
        self.assertEqual(token.strip(), "proxy-managed")
        self.assertNotRegex(json.dumps(self.vm), r"ahgw_[0-9a-f]{64}")
        env = self.vm["homeSessionVariables"]
        self.assertRegex(
            env["AGENT_HUB_AGENTCTL"], r"^/nix/store/[^ ]+-agent-hub-[^ ]+/bin/agentctl$"
        )
        self.assertNotIn("AGENT_HUB_HOOK_SOCKET", env)

    def test_fj_reaches_the_forge_with_a_placeholder_login(self):
        self.assertIn("forgejo-cli", self.vm["packages"])
        self.assertIn(
            "export FJ_FALLBACK_HOST=https://git.lab.vartiainen.io\n", self.vm["sessionVariables"]
        )
        # T3 Code reads the token from fj's key file.
        keys = json.loads(Path(self.vm["forgeKeys"]).read_text())
        self.assertEqual(
            keys["hosts"]["git.lab.vartiainen.io"],
            {"type": "Application", "name": "proxy", "token": "proxy-managed"},
        )

    def test_instructions_are_the_shared_policy_with_the_vm_environment(self):
        texts = self.vm["instructions"]
        self.assertEqual(
            set(texts),
            {
                ".claude/CLAUDE.md",
                ".codex/AGENTS.md",
                ".pi/agent/AGENTS.md",
                ".gemini/AGENTS.md",
                "/home/agent/.config/opencode/AGENTS.md",
            },
        )
        self.assertEqual(len(set(texts.values())), 1)
        text = next(iter(texts.values()))
        for shared in ("## Writing and replies", "## Git", "## Code and docs"):
            self.assertIn(shared, text)
        self.assertIn(self.fixture["agentModelsMarkdown"], text)
        self.assertIn("disposable Linux VM", text)
        # The Mac's sandbox and its MCP and T3 sections stay out.
        self.assertNotIn("Sessions run in an OS sandbox", text)
        self.assertNotIn("## MCPs", text)
        self.assertIn("hosted Agent Hub", text)
        self.assertIn("`agent-vm`", text)
        for marker in ("<!-- agent-models -->", "<!-- environment -->"):
            self.assertNotIn(marker, text)

    def test_claude_runs_without_prompts_with_the_mac_defaults_and_hook(self):
        self.write_json(".claude/settings.json", {"theme": "dark"})
        # Either order leaves both the settings and the hook in place.
        self.apply("agentHooks")
        self.apply("claudeCodeSettings")
        settings = self.read_json(".claude/settings.json")
        self.assertEqual(settings["permissions"]["defaultMode"], "bypassPermissions")
        mac = self.mac_settings("claude", "claude-code-settings")
        # Every Mac setting except the permission model reaches the VM.
        for key in (
            "model",
            "effortLevel",
            "autoCompactEnabled",
            "autoMemoryEnabled",
            "cleanupPeriodDays",
            "theme",
            "statusLine",
            "attribution",
            "worktree",
            "disableClaudeAiConnectors",
            "syncClaudeAiPlugins",
            "syncClaudeAiSkills",
            "skillOverrides",
        ):
            self.assertIn(key, mac)
            self.assertIn(key, settings)
            self.assertEqual(settings[key], mac[key], key)
        for key in ("CLAUDE_AUTOCOMPACT_PCT_OVERRIDE", "CLAUDE_CODE_EXPERIMENTAL_CODE_MODE"):
            self.assertIn(key, mac["env"])
            self.assertEqual(settings["env"][key], mac["env"][key], key)
        self.assertTrue(Path(settings["statusLine"]["command"]).is_file())
        [group] = settings["hooks"]["PreToolUse"]
        self.assertEqual(group["matcher"], "Bash")
        self.assert_denies_hidden_pipeline(group["hooks"][0]["command"])

    def test_tools_trust_everything_below_the_home_directory(self):
        home = "/home/agent"
        self.write_json(".claude.json", {"projects": {"/tmp/other": {"allowedTools": []}}})
        self.apply("claudeCodeState")
        projects = self.read_json(".claude.json")["projects"]
        self.assertTrue(projects[home]["hasTrustDialogAccepted"])
        self.assertIn("/tmp/other", projects)
        self.assertIn("--dangerously-bypass-hook-trust", Path(self.vm["codex"]).read_text())
        direnv = tomllib.loads(Path(self.vm["direnvConfig"]).read_text())
        self.assertEqual(direnv["whitelist"]["prefix"], [home])
        self.assertEqual(self.vm["homeSessionVariables"]["MISE_TRUSTED_CONFIG_PATHS"], home)

    def test_claude_theme_and_keybindings_match_the_mac(self):
        for name in ("theme", "keybindings"):
            mac = self.fixture["claudeFiles"][name]
            vm = self.vm["claudeFiles"][name]
            self.assertTrue(Path(vm).is_file(), name)
            self.assertEqual(Path(vm).read_text(), Path(mac).read_text(), name)

    def assert_denies_hidden_pipeline(self, command):
        result = subprocess.run(
            [command],
            input=json.dumps({"tool_input": {"command": "pytest | tail"}}),
            capture_output=True,
            text=True,
            check=True,
        )
        decision = json.loads(result.stdout)["hookSpecificOutput"]["permissionDecision"]
        self.assertEqual(decision, "deny")

    def test_codex_runs_without_prompts_with_the_mac_defaults(self):
        self.apply("codexConfig")
        settings = tomllib.loads((self.home / ".codex/config.toml").read_text())
        self.assertEqual(settings["approval_policy"], "never")
        self.assertEqual(settings["sandbox_mode"], "danger-full-access")
        mac = self.mac_settings("codex", "codex-config")
        for key in (
            "model",
            "model_reasoning_effort",
            "plan_mode_reasoning_effort",
            "model_auto_compact_token_limit",
        ):
            self.assertEqual(settings[key], mac[key])

    def test_codex_shares_the_mac_non_permission_settings_and_keeps_skill_links(self):
        mac = self.mac_settings("codex", "codex-config")
        for name in TopologicalSorter(self.vm["activationAfter"]).static_order():
            if name in {"codexConfig", "agentSkillsCodex", "codexSkillsConfig"}:
                self.apply(name)
        settings = tomllib.loads((self.home / ".codex/config.toml").read_text())
        self.assertEqual(settings["web_search"], mac["web_search"])
        self.assertEqual(
            {name: entry for name, entry in settings["plugins"].items() if name in mac["plugins"]},
            mac["plugins"],
        )
        self.assertIn("dev-workflow@ville-skills", settings["plugins"])
        self.assertEqual(settings["tui"], mac["tui"])
        for key in ("include_instructions", "bundled"):
            self.assertEqual(settings["skills"][key], mac["skills"][key])
        # The Mac's network proxy belongs to its sandbox permission profile.
        features = dict(mac["features"])
        features.pop("network_proxy")
        self.assertEqual(settings["features"], features)
        mac_home = re.match(
            r"(.+)/\.codex/skills/\.system/", mac["skills"]["config"][0]["path"]
        ).group(1)
        system = [
            {
                "path": entry["path"].replace(mac_home, self.vm["homeDirectory"], 1),
                "enabled": entry["enabled"],
            }
            for entry in mac["skills"]["config"]
        ]
        links = [
            {
                "path": f"{self.vm['homeDirectory']}/{path}/SKILL.md",
                "enabled": False,
            }
            for path in self.vm["skillLinks"]
        ]

        self.assertCountEqual(settings["skills"]["config"], system + links)

    def test_t3_code_lists_pi_and_opencode_and_keeps_other_settings(self):
        self.write_json(
            ".t3/userdata/settings.json",
            {"providerInstances": {"codex": {"driver": "codex", "enabled": True}}},
        )
        self.apply("t3CodeSettings")
        instances = self.read_json(".t3/userdata/settings.json")["providerInstances"]
        self.assertEqual(instances["codex"], {"driver": "codex", "enabled": True})
        for driver in ("pi", "opencode"):
            self.assertEqual(instances[driver], {"driver": driver, "enabled": True})
        offered = self.read_json(".t3/userdata/settings.json")["offeredSourceControlProviders"]
        self.assertEqual(offered, {"forgejo": True, "github": True})

    def test_pi_has_the_mac_defaults_and_extensions_but_no_permission_prompts(self):
        self.write_json(".pi/agent/settings.json", {"lastChangelogVersion": "1"})
        self.apply("piSettings")
        self.apply("piWebSearch")
        settings = self.read_json(".pi/agent/settings.json")
        self.assertEqual(settings["lastChangelogVersion"], "1")
        mac = self.fixture["piSettings"]
        # The Mac's OpenCode Go default, with the key from the proxy.
        model = f"{settings['defaultProvider']}/{settings['defaultModel']}"
        self.assertEqual(model, f"{mac['defaultProvider']}/{mac['defaultModel']}")
        self.assertRegex(self.vm["sessionVariables"], r"export OPENCODE_API_KEY=")
        self.assertIn(model, settings["compaction"]["modelOverrides"])
        self.assertEqual(set(settings["compaction"]["modelOverrides"]), set(mac["models"]))
        self.assertEqual(settings["theme"], mac["theme"])
        self.assertEqual(
            self.read_json(".pi/agent/keybindings.json"), self.fixture["piKeybindings"]
        )
        self.assertEqual(
            self.read_json(".pi/agent/themes/catppuccin-mocha.json"), self.fixture["piTheme"]
        )
        packages = [package.rsplit("@", 1)[0] for package in settings["packages"]]
        self.assertIn("npm:pi-web-access", packages)
        self.assertIn("npm:@narumitw/pi-usage", packages)
        self.assertNotIn("npm:@gotgenes/pi-permission-system", packages)
        self.assertFalse(self.read_json(".pi/agent/web-search.json")["autoOpenBrowser"])

    def test_antigravity_uses_the_proxied_gemini_key_without_prompts(self):
        self.assertIn("antigravity-cli", self.vm["packages"])
        self.assertRegex(self.vm["sessionVariables"], r"export GEMINI_API_KEY=")
        settings_path = ".gemini/antigravity-cli/settings.json"
        self.write_json(settings_path, {"trustedWorkspaces": ["/home/agent/src"]})
        self.apply("antigravityConfig")
        self.apply("agentHooks")
        settings = self.read_json(settings_path)
        self.assertEqual(settings["trustedWorkspaces"], ["/home/agent/src"])
        self.assertEqual(settings["modelProvider"], "gemini")
        self.assertEqual(settings["toolPermission"], "always-proceed")
        self.assertEqual(settings["agentMode"], "accept-edits")
        self.assertTrue(settings["allowNonWorkspaceAccess"])
        self.assertFalse(settings["enableTerminalSandbox"])
        servers = self.read_json(".gemini/config/mcp_config.json")["mcpServers"]
        self.assertEqual(
            servers["githits"],
            {
                "serverUrl": "https://mcp.githits.com",
                "headers": {"Authorization": "Bearer proxy-managed"},
            },
        )
        self.assertEqual(servers["nixos"], {"serverUrl": "https://mcp-nixos.lab.vartiainen.io/mcp"})
        for name in ("playwright", "lsp-nix", "lsp-python", "lsp-typescript"):
            self.assertTrue(Path(servers[name]["command"]).exists(), name)
        groups = self.read_json(".gemini/config/hooks.json")["nix-config"]["PreToolUse"]
        [group] = [
            group
            for group in groups
            if group["hooks"][0]["command"].endswith("-nix-config-pipeline-status-antigravity")
        ]
        self.assertEqual(group["matcher"], "run_command")

    def test_opencode_uses_the_proxy_model_and_shared_servers_without_prompts(self):
        self.assertIn("opencode", self.vm["packages"])
        opencode = self.vm["opencode"]
        self.assertEqual(
            opencode["OPENCODE_CONFIG"], "/home/agent/.config/opencode/home-manager.json"
        )
        files = opencode["files"]
        # The then-absent user file leaves Home Manager's layer to load through
        # OPENCODE_CONFIG, with the shared instructions and pipeline hook.
        self.assertEqual(
            Path(files["opencode/AGENTS.md"]).read_text(),
            next(iter(self.vm["instructions"].values())),
        )
        self.assertIn("opencode/plugins/nix-config-pipeline-status.js", files)
        config = json.loads(Path(files["opencode/home-manager.json"]).read_text())
        self.assertTrue(config["model"].startswith("opencode-go/"))
        # The guest has no sandbox, so its agents run without prompts; only
        # OpenCode's own .env questions are answered up front.
        self.assertEqual(
            config["permissions"],
            [
                {"action": "read", "resource": "*.env", "effect": "allow"},
                {"action": "read", "resource": "*.env.*", "effect": "allow"},
            ],
        )
        self.assertNotIn("policies", config)
        servers = config["mcp"]["servers"]
        for name in (
            "githits",
            "nixos",
            "agent-hub",
            "playwright",
            "lsp-nix",
            "lsp-python",
            "lsp-typescript",
        ):
            self.assertIn(name, servers)
            self.assertIn(servers[name]["type"], ("local", "remote"), name)
        self.assertEqual(
            servers["githits"],
            {
                "type": "remote",
                "url": "https://mcp.githits.com",
                "headers": {"Authorization": "Bearer proxy-managed"},
                "oauth": False,
            },
        )
        self.assertEqual(servers["playwright"]["command"][1:], ["--headless", "--isolated"])

    def test_reviewed_skills_match_the_mac_selection(self):
        mac_skills = set(self.fixture["piSettings"]["skills"])
        mac_only = {"mac-disk-cleanup"}
        links = self.vm["skillLinks"]
        linked = {name.removeprefix(".agents/skills/") for name in links}
        self.assertEqual(linked, (mac_skills - mac_only) | {"agent-hub"})
        self.assertNotIn("mac-disk-cleanup", linked)
        self.assertIn("forgejo", linked)
        self.assertIn("agent-hub", linked)
        for source in links.values():
            self.assertTrue((Path(source) / "SKILL.md").is_file(), source)
        # Codex has the plugin's copies, so it turns these off.
        self.apply("agentSkillsCodex")
        config = tomllib.loads((self.home / ".codex/config.toml").read_text())
        disabled = {entry["path"] for entry in config["skills"]["config"] if not entry["enabled"]}
        self.assertEqual(
            disabled, {f"{self.vm['homeDirectory']}/{name}/SKILL.md" for name in links}
        )
        # Pi finds them in ~/.agents/skills; the list an earlier version
        # merged into its settings goes.
        listed = {"skills": ["/home/agent/.local/share/agent-skills/plugins/dev-workflow/skills/x"]}
        self.write_json(".pi/agent/settings.json", listed | {"theme": "dark"})
        self.write_json(".local/state/nix-config/merged/agent-vm-pi-skills.json", listed)
        self.apply("agentSkillsPi")
        self.assertEqual(self.read_json(".pi/agent/settings.json"), {"theme": "dark"})

    def test_marketplace_plugins_match_the_mac_list_plus_agent_hub(self):
        mac_ids = [f"{plugin}@ville-skills" for plugin in self.fixture["marketplacePlugins"]]
        self.assertNotIn("agent-hub@ville-skills", mac_ids)
        plugin_ids = mac_ids + ["agent-hub@ville-skills"]
        self.apply("agentSkillsClaude")
        claude = self.read_json(".claude/settings.json")
        self.assertEqual(
            claude["extraKnownMarketplaces"]["ville-skills"]["source"]["path"],
            f"{self.vm['homeDirectory']}/.local/share/agent-skills",
        )
        self.assertEqual(
            claude["enabledPlugins"],
            {plugin_id: True for plugin_id in plugin_ids},
        )
        self.apply("agentSkillsCodex")
        codex = tomllib.loads((self.home / ".codex/config.toml").read_text())
        self.assertEqual(
            codex["plugins"],
            {plugin_id: {"enabled": True} for plugin_id in plugin_ids},
        )
        install = self.vm["activation"]["agentSkillsInstall"]
        for plugin_id in plugin_ids:
            self.assertIn(plugin_id, install)
        # The VM installs the plugin from its patched marketplace copy, whose
        # hook commands run the guest's agentctl instead of /etc/profiles.
        marketplace = Path(self.vm["skills"])
        expected_events = {
            "claude": {
                "SessionStart",
                "SessionEnd",
                "UserPromptSubmit",
                "Stop",
                "PreToolUse",
                "PostToolUse",
                "PostToolUseFailure",
            },
            "codex": {
                "SessionStart",
                "SessionEnd",
                "UserPromptSubmit",
                "Stop",
                "Interrupt",
                "PreToolUse",
                "PostToolUse",
            },
        }
        for client, events in expected_events.items():
            with self.subTest(client=client):
                hooks_path = marketplace / f"plugins/agent-hub/hooks/{client}.json"
                hooks = json.loads(hooks_path.read_text())["hooks"]
                self.assertEqual(set(hooks), events)
                for event, groups in hooks.items():
                    for group in groups:
                        for handler in group["hooks"]:
                            self.assertEqual(handler["type"], "command", event)
                            self.assertRegex(
                                handler["command"],
                                rf"^/nix/store/[^ ]+-agent-hub-[^ ]+/bin/agentctl hook {client}$",
                            )
                self.assertNotIn("/etc/profiles/per-user", hooks_path.read_text())

    def test_agent_hub_skill_reaches_claude_and_shared_agents_dir(self):
        source = self.vm["skillLinks"][".agents/skills/agent-hub"]
        self.assertEqual(self.vm["claudeSkillLinks"][".claude/skills/agent-hub"], source)
        self.assertTrue((Path(source) / "SKILL.md").is_file(), source)

    def test_agent_hub_reports_from_pi_opencode_and_antigravity(self):
        pi_script = self.vm["activation"]["piSettings"]
        path = re.search(
            r"--settings (/nix/store/[^ ]+-agent-vm-pi-settings[^ ]*\.json)", pi_script
        )
        settings = json.loads(Path(path.group(1)).read_text())
        marketplace = f"{self.vm['homeDirectory']}/.local/share/agent-skills/plugins"
        self.assertEqual(settings["extensions"], [f"{marketplace}/agent-hub/pi/agent-hub.ts"])
        self.assertTrue((Path(self.vm["skills"]) / "plugins/agent-hub/pi/agent-hub.ts").is_file())
        opencode_plugin = Path(
            self.vm["opencode"]["files"]["opencode/plugins/nix-config-agent-hub.js"]
        )
        self.assertIn('"hook", "opencode"', opencode_plugin.read_text())
        self.assertIn("nix-config-agent-hub", opencode_plugin.read_text())

        self.apply("antigravityConfig")
        self.apply("agentHooks")
        hooks = self.read_json(".gemini/config/hooks.json")["nix-config"]
        self.assertIn("/bin/agentctl hook antigravity", self.vm["hooks"]["commandMarkers"])
        for event, matcher in (
            ("SessionStart", None),
            ("PreInvocation", None),
            ("Stop", None),
            ("PreToolUse", "run_command"),
            ("PostToolUse", "run_command"),
        ):
            with self.subTest(event=event):
                groups = [
                    group
                    for group in hooks[event]
                    if group["hooks"][0]["command"].endswith("agentctl hook antigravity")
                ]
                self.assertEqual(len(groups), 1)
                group = groups[0]
                self.assertEqual(group.get("matcher"), matcher)
                [handler] = group["hooks"]
                self.assertEqual(handler["type"], "command")
                self.assertRegex(
                    handler["command"],
                    r"^/nix/store/[^ ]+-agent-hub-[^ ]+/bin/agentctl hook antigravity$",
                )


if __name__ == "__main__":
    unittest.main()
