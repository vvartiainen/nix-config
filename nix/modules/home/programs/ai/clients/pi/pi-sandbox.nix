{
  lib,
  pkgs,
  config,
  repoRoot,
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
  inherit (safehouse) policy;
  inherit (policy) commandString spellings t3Code;
  agentDir = config.programs.pi-coding-agent.configDir;
  # Pi needs these while running; the path rules below keep file tools off them.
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
    # Safehouse is the boundary; these rules only ask where a command reaches past it.
    permission = {
      "*" = "allow";
      external_directory = "allow";
      mcp = {
        "*" = "allow";
      }
      // lib.genAttrs (lib.concatMap (
        server: map (tool: "${server}:${tool}") t3Code.irreversibleTools
      ) t3Code.servers) (_: "ask");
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
      path = {
        "*" = "allow";
      }
      // lib.genAttrs authFiles (_: "deny");
    };
  };
  # No host control socket: Rex's also accepts terminal input.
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
