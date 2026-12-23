{
  lib,
  pkgs,
  config,
  repoRoot,
  agentModelsMarkdown,
  ...
}:
let
  safehouse = import ../pi/safehouse.nix {
    inherit
      lib
      pkgs
      config
      repoRoot
      ;
  };
  inherit (safehouse) policy forge;
  inherit (policy) commands paths;
  # The Agent Hub plugin reports through the host's hook socket, as Pi's
  # extension does; null when Agent Hub is off.
  hookSocket = config.agentMcp.hookSockets.opencode or null;
  clients = import ../../agent-hub/agent-hub-clients.nix;
  mergeConfig = import ../../../../merge-config.nix { inherit lib pkgs config; };
  instructions = import ../../instructions/instructions.nix { inherit agentModelsMarkdown; };
  piDefaults = (import ../defaults.nix).pi.settings;
  home = config.home.homeDirectory;
  # OpenCode ignores XDG variables that Safehouse does not pass, so these are
  # the paths it uses inside the sandbox.
  configDir = "${home}/.config/opencode";

  # OpenCode reads its global settings, credential database and state at
  # startup and writes the last two while running. The shared policy denies
  # them to every client; this one needs them, and its policies below keep
  # model tools away from them.
  ownSecrets = [
    "${configDir}/opencode.json"
    "${configDir}/opencode.jsonc"
    # Read to learn that the background service is disabled (see below).
    "${configDir}/service.json"
    "${home}/.local/share/opencode"
    "${home}/.local/state/opencode"
  ];
  # Project config it loads from any directory: plugins, MCP servers and
  # permission rules that would apply to later sessions.
  projectConfig = [
    ".opencode"
    "opencode.json"
    "opencode.jsonc"
  ];

  commandString = cmd: builtins.unsafeDiscardStringContext (lib.concatStringsSep " " cmd);
  rule = action: resource: effect: { inherit action resource effect; };
  # A shell resource is one simple command as written; `*` also matches `/`
  # and spaces, and a trailing ` *` matches the bare command too.
  shell = cmd: "shell:${commandString cmd} *";
  # A path inside the session's project is named relative to it, one outside
  # absolutely, so a file rule needs both spellings.
  anywhere = path: [
    path
    "*/${path}"
  ];
  tree = path: anywhere path ++ anywhere "${path}/*";
  # Commands named by a path with spaces, e.g. Rex's app-bundled CLI, also
  # appear quoted or escaped; `?` stands for either quote.
  spellings =
    exe:
    [ exe ]
    ++ lib.optionals (lib.hasInfix " " exe) [
      "?${exe}?"
      (lib.replaceStrings [ " " ] [ "\\ " ] exe)
    ];
  # T3 Code's irreversible tools, which ask as they do for Pi. T3 names the
  # server it injects; both spellings are covered.
  t3Asks =
    lib.concatMap
      (server: [
        "${server}_create_issue:*"
        "${server}_comment_on_issue:*"
        "${server}_set_issue_state:*"
        "${server}_pull_request_create:*"
        "${server}_pull_request_update:*"
        "${server}_pull_request_review:*"
        "${server}_pull_request_respond:*"
        "${server}_pull_request_merge:*"
        "${server}_t3_project_delete:*"
      ])
      [
        "t3-code"
        "t3_code"
      ];

  # Policies hold against project config and against the rules a T3 session
  # adds, which come later and win over `permissions`; the earliest-loaded
  # policy wins, and this layer loads before every project file. Within it the
  # last matching statement decides.
  ask = effect: map (resource: rule "experimental.tool.auto" resource effect);
  deny = map (resource: rule "tool.use" resource "deny");
  policies =
    # An `experimental.tool.auto` deny asks before the call even when the
    # session allows everything; with nobody present it denies.
    ask "deny" (
      map shell (commands.review ++ map (exe: [ exe ]) (lib.concatMap spellings commands.hostExecutables))
      ++ map (pattern: "shell:${pattern}") commands.reviewPatterns
    )
    # GET-only `gh api` reads, after the `gh api *` ask; a later method flag
    # asks again.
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
    # Safehouse denies these to every command; this keeps the file tools off
    # OpenCode's own secrets, which the sandbox lets it read. Key files outside
    # scratch space are denied by the sandbox alone.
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

  # A tool's action is `<server>_<tool>`; OpenCode keeps a server name made of
  # letters, digits, `_` and `-` as written.
  mcpNamespace =
    name:
    assert lib.assertMsg (
      builtins.match "[A-Za-z0-9_-]+" name != null
    ) "opencode: MCP server name ${name} would be renamed in tool actions";
    name;
  # Rules apply in order after OpenCode's agent defaults, which allow every
  # tool; the last match wins. Safehouse is the boundary, as for Pi, so only
  # MCP tools ask, apart from Agent Hub's forge reads. T3 Code's session
  # rules come later and win over these.
  permissions =
    map (name: rule "${mcpNamespace name}_*" "*" "ask") (builtins.attrNames config.programs.mcp.servers)
    ++ lib.optionals (config.programs.mcp.servers ? agent-hub) (
      map (tool: rule "agent-hub_${tool}" "*" "allow") forge.mcpReads
    );

  mcpServers = import ./mcp-servers.nix { inherit lib config; };

  settings = {
    inherit permissions policies;
    # Pi's default, which both clients reach through the OpenCode Go login.
    model = "${piDefaults.defaultProvider}/${piDefaults.defaultModel}";
    mcp.servers = mcpServers;
  };
  # Home Manager writes the settings as a store file and links it beside the
  # user's own config; the launcher names the store file, so a session cannot
  # swap it.
  managedConfig = config.xdg.configFile."opencode/home-manager.json".source;

  spec = safehouse.mkSpec "opencode-safehouse.json" {
    inherit ownSecrets;
    hostSockets = lib.optional (hookSocket != null) hookSocket;
    writable = [
      "${home}/.local/share/opencode"
      "${home}/.local/state/opencode"
    ];
    # The user's settings, plugins and Home Manager's instructions; the
    # sandbox cannot write them.
    readable = [ configDir ];
    env = {
      OPENCODE_CONFIG = "${managedConfig}";
    }
    // lib.optionalAttrs (hookSocket != null) {
      # The Agent Hub plugin reports through the host's hook socket.
      AGENT_HUB_HOOK_SOCKET = hookSocket;
    };
    extra = {
      name = "opencode";
      inherit projectConfig;
      # T3 Code starts `opencode serve` with its server password and its own
      # config layer.
      passEnv = [
        "DEEPSEEK_API_KEY"
        # OpenCode Go and Zen, when set instead of `opencode auth login`.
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

  # OpenCode loads plugins from this directory beside the user's own. The
  # Agent Hub plugin comes from the marketplace checkout, as Pi's extension
  # does, and is installed only when the launcher grants its socket.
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
    # Home Manager reads the version and schema from the package.
    package = launcher // {
      inherit (pkgs.opencode) version;
      passthru = { inherit (pkgs.opencode.passthru) jsonschema; };
    };
    context = instructions.text;
    # OpenCode rewrites opencode.json itself (`opencode mcp add`, settings
    # changes), so it stays the user's file. These settings load after it
    # through OPENCODE_CONFIG.
    mutableSettings = true;
    inherit settings;
    validateFiles.config = true;
  };

  # The first OpenCode process starts a background service that later ones
  # attach to, whatever sandbox or config they run with. With the service
  # disabled every client runs its own server, inside its own sandbox. The
  # file also holds the service password, which the merge keeps.
  home.activation.opencodeService = lib.hm.dag.entryAfter [ "linkGeneration" ] (mergeConfig {
    name = "opencode-service";
    path = "${configDir}/service.json";
    settings.disabled = true;
  });
}
