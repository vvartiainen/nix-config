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
  inherit (policy) commandString spellings t3Code;
  agentDir = config.programs.pi-coding-agent.configDir;
  # Pi and Codex use the agent forge token, through the keystore grant below.
  # Pi needs its own login and MCP sign-in state at startup and refreshes them
  # while running. The path rules below block file tools.
  authFiles = [
    "${agentDir}/auth.json"
    "${agentDir}/mcp-auth.json"
  ];
  permissionFile = "${agentDir}/extensions/pi-permission-system/config.json";
  rules = value: commands: lib.genAttrs (map (cmd: "${commandString cmd} *") commands) (_: value);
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
      mcp = {
        "*" = "allow";
      }
      // lib.genAttrs (lib.concatMap (
        server: map (tool: "${server}:${tool}") t3Code.irreversibleTools
      ) t3Code.servers) (_: "ask");
      # builds reach the granted daemon socket and run outside the sandbox.
      # The extension still floors `sh -c`/`eval`, indirection wrappers
      # (`sudo`, `xargs`, `find -exec`) and unparseable input to ask.
      bash = {
        "*" = "allow";
      }
      # Rules are last-match-wins and toJSON sorts keys, so a spelling key
      # must not sort before the "*" catch-all.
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
    hookSocket = config.agentMcp.hookSockets.pi or null;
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
