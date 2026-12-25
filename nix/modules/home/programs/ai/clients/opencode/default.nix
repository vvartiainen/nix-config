{
  lib,
  pkgs,
  config,
  repoRoot,
  agentModelsMarkdown,
  ...
}:
let
  safehouse = import ../../sandbox {
    inherit
      lib
      pkgs
      config
      repoRoot
      ;
  };
  inherit (safehouse) policy forge;
  inherit (policy)
    commands
    paths
    commandString
    spellings
    t3Code
    ;
  hookSocket = config.agentMcp.hookSockets.opencode or null;
  clients = import ../../agent-hub/clients.nix;
  mergeConfig = import ../../../../../../lib/merge-config.nix { inherit lib pkgs config; };
  instructions = import ../../instructions { inherit agentModelsMarkdown; };
  piDefaults = (import ../defaults.nix).pi.settings;
  home = config.home.homeDirectory;
  configDir = "${home}/.config/opencode";

  # The shared policy denies these; the policies below keep model tools off them.
  ownSecrets = [
    "${configDir}/opencode.json"
    "${configDir}/opencode.jsonc"
    "${configDir}/service.json"
    "${home}/.local/share/opencode"
    "${home}/.local/state/opencode"
  ];
  # Loaded from any directory: plugins and permission rules for later sessions.
  projectConfig = [
    ".opencode"
    "opencode.json"
    "opencode.jsonc"
  ];

  rule = action: resource: effect: { inherit action resource effect; };
  # `*` also matches `/` and spaces, and a trailing ` *` matches the bare command.
  shell = cmd: "shell:${commandString cmd} *";
  # Paths inside the project are relative, outside absolute, so rules need both.
  anywhere = path: [
    path
    "*/${path}"
  ];
  tree = path: anywhere path ++ anywhere "${path}/*";
  t3Asks = lib.concatMap (
    server: map (tool: "${server}_${tool}:*") t3Code.irreversibleTools
  ) t3Code.servers;

  # Policies beat project config and T3's session rules; the last match wins.
  ask = effect: map (resource: rule "experimental.tool.auto" resource effect);
  deny = map (resource: rule "tool.use" resource "deny");
  policies =
    # An `experimental.tool.auto` deny asks, even when the session allows everything.
    ask "deny" (
      map shell (commands.review ++ map (exe: [ exe ]) (lib.concatMap spellings commands.hostExecutables))
      ++ map (pattern: "shell:${pattern}") commands.reviewPatterns
    )
    ++ ask "allow" (map shell commands.apiReads)
    ++ ask "deny" (
      lib.concatMap (
        cmd: map (flag: "shell:${commandString cmd} * ${flag}") commands.apiMethodFlags
      ) commands.apiReads
    )
    ++ ask "allow" (
      [ "shell:fj issue create --help" ]
      ++ map shell commands.hostInspection
      ++ map (cmd: "shell:${commandString cmd}") commands.hostExact
    )
    ++ ask "deny" t3Asks
    ++ deny (
      map shell commands.denied
      ++ map (cmd: "shell:${commandString cmd}") commands.deniedExact
      ++ map (pattern: "shell:${pattern}") commands.deniedPatterns
    )
    # Keeps file tools off OpenCode's own secrets, which the sandbox lets it read.
    ++ deny (
      lib.concatMap
        (
          action:
          map (resource: "${action}:${resource}") (
            lib.concatMap (path: [
              path
              "${path}/*"
            ]) paths.denied
            ++ paths.personalEnvPatterns
          )
        )
        [
          "read"
          "edit"
        ]
    )
    ++ deny (
      map (resource: "edit:${resource}") (
        lib.concatMap anywhere paths.gitProtected
        ++ lib.concatMap tree projectConfig
        ++ [ "${policy.dotfiles}/*" ]
      )
    );

  mcpNamespace =
    name:
    assert lib.assertMsg (
      builtins.match "[A-Za-z0-9_-]+" name != null
    ) "opencode: MCP server name ${name} would be renamed in tool actions";
    name;
  # The last match wins over OpenCode's allow-all defaults; Safehouse is the boundary.
  permissions =
    map (name: rule "${mcpNamespace name}_*" "*" "ask") (builtins.attrNames config.programs.mcp.servers)
    ++ lib.optionals (config.programs.mcp.servers ? agent-hub) (
      map (tool: rule "agent-hub_${tool}" "*" "allow") forge.mcpReads
    );

  mcpServers = import ./mcp-servers.nix { inherit lib config; };

  settings = {
    inherit permissions policies;
    model = "${piDefaults.defaultProvider}/${piDefaults.defaultModel}";
    mcp.servers = mcpServers;
  };
  # The launcher names the store file, so a session cannot swap it.
  managedConfig = config.xdg.configFile."opencode/home-manager.json".source;

  spec = safehouse.mkSpec "opencode-safehouse.json" {
    inherit ownSecrets;
    inherit hookSocket;
    writable = [
      "${home}/.local/share/opencode"
      "${home}/.local/state/opencode"
    ];
    readable = [ configDir ];
    env = {
      OPENCODE_CONFIG = "${managedConfig}";
    };
    extra = {
      name = "opencode";
      inherit projectConfig;
      passEnv = [
        "DEEPSEEK_API_KEY"
        "OPENCODE_API_KEY"
        "OPENCODE_CONFIG_CONTENT"
        "OPENCODE_PASSWORD"
        "OPENCODE_SERVER_PASSWORD"
      ];
    };
  };
  launcher = safehouse.mkLauncher "opencode" spec (lib.getExe pkgs.opencode);
in
{
  imports = [ ./pipeline-status.nix ];

  xdg.configFile = lib.mkIf (hookSocket != null) {
    "opencode/plugins/agent-hub.js".source = config.lib.file.mkOutOfStoreSymlink (
      clients.opencodePlugin (import ../../skills/pi-skills.nix { inherit config; }).root
    );
  };

  assertions = [
    {
      assertion = lib.all (path: lib.elem path paths.denied) ownSecrets;
      message = "opencode: every own secret must be one the shared policy denies";
    }
  ];

  programs.opencode = {
    enable = true;
    package = launcher // {
      inherit (pkgs.opencode) version;
      passthru = { inherit (pkgs.opencode.passthru) jsonschema; };
    };
    context = instructions.text;
    mutableSettings = true;
    inherit settings;
    validateFiles.config = true;
  };

  # A background service would serve later clients outside their sandbox.
  # The merge keeps the service password in this file.
  home.activation.opencodeService = lib.hm.dag.entryAfter [ "linkGeneration" ] (mergeConfig {
    name = "opencode-service";
    path = "${configDir}/service.json";
    settings.disabled = true;
  });
}
