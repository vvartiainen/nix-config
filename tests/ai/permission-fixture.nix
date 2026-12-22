# Apply to the fixture darwinConfiguration; all identity and paths are synthetic.
darwin:
let
  inherit (darwin) pkgs;
  config = darwin.config.home-manager.users.agent;
  policy = import ../../nix/modules/home/programs/ai/permissions/default.nix {
    inherit config;
    inherit (darwin.pkgs) lib;
    inherit (import ../../nix/fixtures/host) repoRoot;
  };
  piPolicy =
    config.home.file."/Users/agent/.pi/agent/extensions/pi-permission-system/config.json".text;
  # Match the configured extension pin; a version update must review the hash
  # and rerun the native loader/schema/policy checks, not just our hook tests.
  extension = pkgs.fetchurl {
    url = "https://registry.npmjs.org/@gotgenes/pi-permission-system/-/pi-permission-system-52.1.0.tgz";
    hash = "sha256-qhPYbWuk2nUOSxWBNU6IE5P1S/wYePsgnhDh5FIhYKs=";
  };
  # The extension's runtime dependency that Pi does not ship itself.
  jsoncParser = pkgs.fetchurl {
    url = "https://registry.npmjs.org/jsonc-parser/-/jsonc-parser-3.3.1.tgz";
    hash = "sha512-HUgH65KyejrUFPvHFPbqOY0rsFip3Bo5wb4ngvdi1EpCYWUQDC5V+Y7mZws+DLkr4M//zQJoanu1SP+87Dv1oQ==";
  };
  piDir = "${pkgs.pi-coding-agent}/lib/node_modules/pi-monorepo";
  piCheck =
    assert builtins.elem "npm:@gotgenes/pi-permission-system@52.1.0"
      config.programs.pi-coding-agent.settings.packages;
    pkgs.runCommand "pi-permission-policy-check" { } ''
      tar -xzf ${extension}
      mkdir -p package/node_modules/jsonc-parser
      ln -s ${piDir}/node_modules/* package/node_modules/
      tar -xzf ${jsoncParser} -C package/node_modules/jsonc-parser --strip-components=1
      export HOME="$TMPDIR"
      ${pkgs.nodejs}/bin/node ${./test_pi_permissions.mjs} ${piDir} "$PWD/package" ${pkgs.writeText "pi-permissions.json" piPolicy}
      touch "$out"
    '';
  opencodeConfig = config.xdg.configFile."opencode/home-manager.json".source;
  # Load the generated layer with the pinned OpenCode release, in a synthetic
  # home: the schema check does not prove that OpenCode's loader accepts it.
  # The check starts OpenCode's private server on loopback.
  opencodeCheck = pkgs.runCommand "opencode-config-check" { __darwinAllowLocalNetworking = true; } ''
    export HOME="$TMPDIR/home" XDG_CONFIG_HOME="$TMPDIR/home/.config"
    mkdir -p "$HOME/project" "$XDG_CONFIG_HOME/opencode"
    echo '{"disabled": true}' > "$XDG_CONFIG_HOME/opencode/service.json"
    cd "$HOME/project"
    OPENCODE_CONFIG=${opencodeConfig} ${pkgs.lib.getExe pkgs.opencode} debug config > config.json
    ${pkgs.jq}/bin/jq -e --slurpfile layer ${opencodeConfig} '
      map(select(.path == "${opencodeConfig}")) | length == 1 and
      (.[0].info.policies | length) == ($layer[0].policies | length)
    ' config.json
    touch "$out"
  '';
in
{
  inherit (policy) commands agentSessionMarker;
  # The Copilot-only allow lists, which live beside its module.
  copilotAllowed =
    import ../../nix/modules/home/programs/ai/clients/github-copilot-cli/allowed-commands.nix
      {
        inherit (darwin.pkgs) lib;
      };
  # Export the path data the tests use. The policy also defines path builders.
  paths = {
    inherit (policy.paths)
      caBundle
      denied
      knownHosts
      nixDaemonSocket
      personalKeyPatterns
      readable
      tmp
      personalEnvPatterns
      ;
  };
  socketDirs = policy.caches.socketDirs;
  caBundles = {
    system = darwin.config.environment.etc."ssl/certs/ca-certificates.crt".source;
    agent = darwin.config.environment.etc."ssl/certs/agent-ca-bundle.crt".source;
  };
  pnpmConfigs = {
    ".config/pnpm/config.yaml" = config.xdg.configFile."pnpm/config.yaml".source;
    "Library/Preferences/pnpm/config.yaml" =
      config.home.file."Library/Preferences/pnpm/config.yaml".source;
  };

  # Every global skill link, so a test can assert each client reads the skill
  # that ships with the binary.
  skillLinks = builtins.filter (name: pkgs.lib.hasInfix "/skills/" name) (
    builtins.attrNames config.home.file
  );
  piExtensions = config.programs.pi-coding-agent.settings.extensions;
  piKeybindings = builtins.fromJSON (
    builtins.readFile
      config.home.file."${config.programs.pi-coding-agent.configDir}/keybindings.json".source
  );
  piTheme = builtins.fromJSON (
    builtins.readFile config.home.file.".pi/agent/themes/catppuccin-mocha.json".source
  );
  marketplacePlugins =
    (import ../../nix/modules/home/programs/ai/skills/marketplace-skills.nix).plugins;
  piSettings = {
    inherit (config.programs.pi-coding-agent.settings) defaultProvider defaultModel theme;
    models = builtins.attrNames config.programs.pi-coding-agent.settings.compaction.modelOverrides;
    skills = map baseNameOf config.programs.pi-coding-agent.settings.skills;
  };
  inherit (import ../../nix/fixtures/host) agentModelsMarkdown;
  agentCachesActivation = config.home.activation.agentCaches.data;
  cargoConfig = config.home.activation.cargoCredentialProviders.data;
  dockerConfig = config.home.activation.dockerConfig.data;
  dockerHelper = "${config.home.path}/bin/docker-credential-osxkeychain";
  gh = "${config.home.path}/bin/gh";
  fj = "${config.home.path}/bin/fj";
  pi = builtins.fromJSON piPolicy;
  # The Safehouse launcher, which names Pi's generated sandbox spec.
  piLauncher = pkgs.lib.getExe config.programs.pi-coding-agent.package;
  # Referencing this output makes the packaged full runner build the native
  # extension loader/schema/policy check before it can run the Python suites.
  piCheckResult = piCheck;
  opencode = {
    inherit (config.programs.opencode.settings) permissions policies;
    inherit (config.programs.opencode.settings.mcp) servers;
    launcher = pkgs.lib.getExe config.programs.opencode.package;
    config = "${opencodeConfig}";
    plugin = config.xdg.configFile."opencode/plugins/agent-hub.js".source;
    service = config.home.activation.opencodeService.data;
    mcpServers = builtins.attrNames config.programs.mcp.servers;
    checkResult = opencodeCheck;
  };
  hooks = config.agentHooks;
  launch = config.programs.zsh.initContent;
  codex = config.home.activation.codexMutableConfig.data;
  claude = config.home.activation.claudeCodeConfig.data;
  claudeFiles = {
    theme = "${config.home.file."${config.programs.claude-code.configDir}/themes/catppuccin-mocha.json".source
    }";
    keybindings = "${config.home.file."${config.programs.claude-code.configDir}/keybindings.json".source
    }";
  };
  mcp = config.home.activation.developerMcp.data;
  gateway = config.launchd.agents.agent-hub-mcp.config;
  agentBrowser = config.launchd.agents.agent-browser.config;
  piHook = config.launchd.agents.agent-hub-pi-hook.config;
  opencodeHook = config.launchd.agents.agent-hub-opencode-hook.config;
  copilotHook = config.launchd.agents.agent-hub-copilot-hook.config;
  codexSystemConfig = "${darwin.config.environment.etc."codex/config.toml".source}";
  desktop = config.home.activation.claudeDesktopConfig.data;
  copilot = config.home.activation.githubCopilotCliSettings.data;
  antigravity = config.home.activation.antigravityConfig.data;
  t3 = config.home.activation.t3CodeConfig.data;
}
