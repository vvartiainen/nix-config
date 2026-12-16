{
  lib,
  pkgs,
  config,
  repoRoot,
  ...
}:
let
  safehouse = import ./safehouse.nix {
    inherit
      lib
      pkgs
      config
      repoRoot
      ;
  };
  inherit (safehouse) policy forge;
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
      # Outside T3, allow only named gateway reads. Unknown MCP tools ask.
      # T3 Code injects its own server over its loopback endpoint; both
      # spellings come from the bridge's public and hidden tool names. The
      # launcher turns off T3's per-call bridge, so keep a review for its
      # irreversible tools. Keys sort after the allows above, and the last
      # matching rule wins.
      mcp =
        let
          t3Servers = [
            "t3-code"
            "t3_code"
          ];
        in
        {
          "*" = "ask";
        }
        // lib.optionalAttrs (config.programs.mcp.servers ? agent-hub) (
          lib.genAttrs (lib.concatMap (tool: [
            "agent-hub:${tool}"
            "agent_hub:${tool}"
          ]) forge.mcpReads) (_: "allow")
        )
        // lib.genAttrs t3Servers (_: "allow")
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
      // lib.genAttrs policy.commands.deniedPatterns (_: "deny");
      # Safehouse denies secret files; Pi's own credentials sit in its
      # writable state, so keep model tools away from them here.
      path = {
        "*" = "allow";
      }
      // lib.genAttrs authFiles (_: "deny");
    };
  };
  # One launcher per socket set: the plain `pi` reaches no host control
  # socket, and `pi-rex` adds the local Rex server for sessions that read
  # terminals or open views. Rex also accepts terminal input, so the grant is
  # a session-long decision rather than every session's default.
  sandboxSpec =
    name: hostSockets:
    safehouse.mkSpec name {
      ownSecrets = authFiles;
      hostSockets = lib.optional (hookSocket != null) hookSocket ++ hostSockets;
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
  programs.pi-coding-agent.package = mkLauncher "pi" (sandboxSpec "pi-safehouse.json" [ ]);

  home = {
    packages = [
      # A session that works with Rex. The socket is granted to the whole
      # Safehouse session, so a script that calls `rex` itself skips the
      # prompt the rules ask for. See docs/agents/permissions.md.
      (mkLauncher "pi-rex" (sandboxSpec "pi-rex-safehouse.json" [ policy.paths.rexSocket ]))
    ];

    file."${permissionFile}".text = builtins.toJSON permissionSettings;
  };
}
