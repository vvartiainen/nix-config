{
  config,
  inputs,
  agentHub,
  lib,
  pkgs,
  ...
}:
let
  # Install the store copy rather than whatever PATH finds: agents can write
  # their own tool directories such as ~/.cargo/bin, and the Agent Hub TUI
  # only runs user steps from an immutable /nix/store executable.
  agentctl = inputs.agent-hub.packages.${pkgs.stdenv.hostPlatform.system}.default;

  # Prints the MCP gateway's Authorization header from the login Keychain,
  # for Claude Code and Codex. The clients run it when they connect, so the
  # token stays out of their config and environment.
  gatewayHeaders = pkgs.writeShellApplication {
    name = "agent-hub-gateway-headers";
    runtimeInputs = [ pkgs.jq ];
    text = ''
      /usr/bin/security find-generic-password -s agent-hub-gateway -w |
        jq -R '{Authorization: ("Bearer " + .)}'
    '';
  };
  gatewayUrl = "https://mcp.lab.vartiainen.io/mcp";
  gatewaySocket = "${config.home.homeDirectory}/.agent-hub-mcp.sock";
  hookSocket = "${config.home.homeDirectory}/.agent-hub-hook.sock";
  hubConfig = "${config.xdg.configHome}/agent-hub/config.json";
  python = pkgs.python3.withPackages (ps: [ ps.mcp_1 ]);
  bridge = pkgs.replaceVars ./gateway.py {
    helper = lib.getExe gatewayHeaders;
    url = gatewayUrl;
  };
  # Sandboxed clients whose Agent Hub plugin reports through a host socket,
  # with the socket each one is granted.
  hookSockets = {
    pi = hookSocket;
    opencode = "${config.home.homeDirectory}/.agent-hub-opencode-hook.sock";
  };
  # Antigravity runs its hooks on the host, outside its sandbox, with the
  # profile's agentctl. Only shell commands are recorded.
  antigravityHook = timeout: {
    hooks = [
      {
        type = "command";
        command = "${lib.getExe' agentctl "agentctl"} hook antigravity";
        inherit timeout;
      }
    ];
  };
  antigravityCommand = timeout: antigravityHook timeout // { matcher = "run_command"; };
  # The hosted hub's endpoint for this machine's agentctl: its hooks and
  # `agentctl step run`. Agents use the hub__ tools on gatewayUrl instead.
  machineUrl = "${gatewayUrl}/machine";
in
# Off unless the host data sets `agentHub = true`; see docs/design/host-data.md.
lib.mkIf agentHub {
  home.packages = [ agentctl ];

  # Codex and Pi share .agents/skills; Claude uses its own directory. The
  # skill comes from the same flake input as the binary, so it always
  # describes the installed agentctl. Pi discovers ~/.agents/skills on its own
  # (see shared/skills/pi-skills.nix for the marketplace skills it lists explicitly).
  home.file = lib.genAttrs [ ".agents/skills/agent-hub" ".claude/skills/agent-hub" ] (_: {
    source = "${inputs.agent-hub}/skills/agent-hub";
  });

  # launchd hands each connection to a separate stdio session. Only this
  # host process needs the Keychain. No TCP listener or client-supplied URL.
  launchd.agents = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin (
    {
      agent-hub-mcp = {
        enable = true;
        config = {
          ProgramArguments = [
            "${python}/bin/python3"
            "-I"
            "${bridge}"
          ];
          inetdCompatibility.Wait = false;
          Sockets.listener = {
            SockPathName = gatewaySocket;
            SockPathMode = 384; # 0600
          };
          StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/agent-hub-mcp.log";
        };
      };
    }
    # Pi's extension and OpenCode's plugin run inside Safehouse, which hides
    # the Keychain that the headers helper reads. Each sends its events to
    # its own socket instead, and launchd runs one `agentctl hook <harness>`
    # per connection with the event on stdin. The fixed arguments allow only
    # that harness's session, activity and command reports: no `--agent`,
    # step runs or dashboard reads.
    // lib.mapAttrs' (
      harness: socket:
      lib.nameValuePair "agent-hub-${harness}-hook" {
        enable = true;
        config = {
          ProgramArguments = [
            (lib.getExe' agentctl "agentctl")
            "hook"
            harness
          ];
          EnvironmentVariables.AGENT_HUB_CONFIG = hubConfig;
          inetdCompatibility.Wait = false;
          Sockets.listener = {
            SockPathName = socket;
            SockPathMode = 384; # 0600
          };
          StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/agent-hub-${harness}-hook.log";
        };
      }
    ) hookSockets
  );
  programs.mcp.servers.agent-hub = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
    command = "/usr/bin/nc";
    args = [
      "-U"
      gatewaySocket
    ];
  };

  agentMcp = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
    gatewaySockets = [ gatewaySocket ];
    inherit hookSockets;
    claudeOnlyServers.agent-hub = {
      type = "http";
      url = gatewayUrl;
      headersHelper = lib.getExe gatewayHeaders;
    };
    codexOnlyServers.agent-hub = {
      url = gatewayUrl;
      http_headers_helper = lib.getExe gatewayHeaders;
    };
  };

  # With this file agentctl acts on the hosted hub instead of the local
  # database (agent-hub's docs/hub.md): the hooks report sessions and shell
  # commands there, and `agentctl step run ID` runs the steps its Inbox
  # shows. The hooks run outside the sandbox, so they can use the Keychain
  # helper; agents' shells cannot, and need no credential. `--db` or
  # AGENT_HUB_DB still selects a local database.
  xdg.configFile."agent-hub/config.json" = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
    text = builtins.toJSON {
      url = machineUrl;
      headers_helper = lib.getExe gatewayHeaders;
    };
  };

  # The hooks that register agents and record their commands come from the
  # `agent-hub` plugin of the ville-skills marketplace (install it in Claude
  # Code and Codex), and the Pi extension from the same checkout (see
  # shared/skills/pi-skills.nix). This marker removes the handlers that
  # earlier versions installed in the global Claude config.
  agentHooks.commandMarkers = [
    "/bin/agentctl prime --format claude-hook"
    "/bin/agentctl agent end --claude-hook"
    "/bin/agentctl agent activity working --claude-hook"
    "/bin/agentctl agent activity idle --claude-hook"
    # Antigravity's hooks, below.
    "/bin/agentctl hook antigravity"
  ];

  # Antigravity has no plugin to carry these hooks, and no session end event:
  # its sessions end when the hub prunes them.
  agentHooks.antigravity = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
    SessionStart = [ (antigravityHook 5) ];
    PreInvocation = [ (antigravityHook 3) ];
    Stop = [ (antigravityHook 3) ];
    PreToolUse = [ (antigravityCommand 3) ];
    PostToolUse = [ (antigravityCommand 3) ];
  };
}
