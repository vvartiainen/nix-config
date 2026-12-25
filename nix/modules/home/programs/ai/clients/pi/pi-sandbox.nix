{
  lib,
  pkgs,
  config,
  repoRoot,
  ...
}:
let
  safehouse = import ../../sandbox/safehouse.nix {
    inherit
      lib
      pkgs
      config
      repoRoot
      ;
  };
  inherit (safehouse) policy;
  agentDir = config.programs.pi-coding-agent.configDir;
  hookSocket = config.agentMcp.hookSockets.pi or null;
  # Pi and Codex use the agent forge token, through the keystore grant below.
  # Pi needs its own login and MCP sign-in state at startup and refreshes them
  # while running. The path rules below block file tools.
  authFiles = [
    "${agentDir}/auth.json"
    "${agentDir}/mcp-auth.json"
  ];
  permissionFile = "${agentDir}/extensions/pi-permission-system/config.json";
  commandString = cmd: builtins.unsafeDiscardStringContext (lib.concatStringsSep " " cmd);
  rules = value: commands: lib.genAttrs (map (cmd: "${commandString cmd} *") commands) (_: value);
  # Pi matches the command name as typed, so a path with spaces also needs
  # its quoted and escaped spellings, e.g. Rex's app-bundled CLI. Rules are
  # last-match-wins and toJSON sorts keys, so a key must not sort before the
  # "*" catch-all: `?` stands for either quote.
  spellings =
    exe:
    [ exe ]
    ++ lib.optionals (lib.hasInfix " " exe) [
      "?${exe}?"
      (lib.replaceStrings [ " " ] [ "\\ " ] exe)
    ];
  mkLauncher = name: spec: safehouse.mkLauncher name spec (lib.getExe pkgs.pi-coding-agent);
  permissionSettings = {
    yoloMode = false;
    permissionReviewLog = true;
    promptNotifications = [ "bell" ];
    # Safehouse is the boundary: it confines Pi, its extensions and every
    # command, and denies the secret paths. These rules only ask where a
    # command reaches past it: publishing, host control (Rex, Kitty, Incus)
    # through granted sockets, 1Password and system changes.
    permission = {
      # Built-in and extension tools run inside Safehouse like bash.
      "*" = "allow";
      external_directory = "allow";
      # The gateway filters its upstream tools. T3 injects its own server
      # directly, so keep review for its writes under both bridge spellings.
      mcp =
        let
          t3Servers = [
            "t3-code"
            "t3_code"
          ];
        in
        {
          "*" = "allow";
        }
        // lib.genAttrs (lib.concatMap (server: [
          "${server}:create_issue"
          "${server}:comment_on_issue"
          "${server}:set_issue_state"
          "${server}:pull_request_create"
          "${server}:pull_request_update"
          "${server}:pull_request_review"
          "${server}:pull_request_respond"
          "${server}:pull_request_merge"
          "${server}:t3_project_delete"
        ]) t3Servers) (_: "ask");
      # builds reach the granted daemon socket and run outside the sandbox.
      # The extension still floors `sh -c`/`eval`, indirection wrappers
      # (`sudo`, `xargs`, `find -exec`) and unparseable input to ask.
      bash = {
        "*" = "allow";
      }
      // rules "ask" (
        policy.commands.review
        ++ map (exe: [ exe ]) (lib.concatMap spellings policy.commands.hostExecutables)
      )
      // lib.genAttrs policy.commands.reviewPatterns (_: "ask")
      # GET-only `gh api` reads, sorting after the `gh api *` ask; a later
      # method flag sorts after the allow and asks again.
      // rules "allow" policy.commands.apiReads
      // lib.genAttrs (lib.concatMap (
        cmd: map (flag: "${commandString cmd} * ${flag}") policy.commands.apiMethodFlags
      ) policy.commands.apiReads) (_: "ask")
      // {
        "fj issue create --help" = "allow";
      }
      // rules "allow" policy.commands.hostInspection
      // lib.genAttrs (map commandString policy.commands.hostExact) (_: "allow")
      // rules "deny" policy.commands.denied
      // lib.genAttrs (map commandString policy.commands.deniedExact) (_: "deny")
      // lib.genAttrs policy.commands.deniedPatterns (_: "deny");
      # Safehouse denies secret files; Pi's own credentials sit in its
      # writable state, so keep model tools away from them here.
      path = {
        "*" = "allow";
      }
      // lib.genAttrs authFiles (_: "deny");
    };
  };
  # Pi reaches no host control socket such as Rex's, which also accepts
  # terminal input.
  sandboxSpec = safehouse.mkSpec "pi-safehouse.json" {
    ownSecrets = authFiles;
    hostSockets = lib.optional (hookSocket != null) hookSocket;
    writable = [ agentDir ];
    protected = [
      permissionFile
      "${agentDir}/settings.json"
      "${agentDir}/models.json"
      "${agentDir}/keybindings.json"
      "${agentDir}/agents"
      # Persisting an MCP server would run its command in later sessions.
      "${agentDir}/mcp.json"
    ];
    env = lib.optionalAttrs (hookSocket != null) {
      # The Agent Hub extension reports through the host's hook socket.
      AGENT_HUB_HOOK_SOCKET = hookSocket;
    };
    extra = {
      inherit agentDir;
      # Provider keys set in the environment instead of `/login`.
      passEnv = [
        "DEEPSEEK_API_KEY"
        "OPENCODE_API_KEY"
      ];
    };
  };
in
{
  programs.pi-coding-agent.package = mkLauncher "pi" sandboxSpec;

  home.file."${permissionFile}".text = builtins.toJSON permissionSettings;
}
