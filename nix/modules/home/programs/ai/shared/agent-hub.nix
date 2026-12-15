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
  launchd.agents.agent-hub-mcp = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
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
  # Pi's Agent Hub extension runs inside Safehouse, which hides the Keychain
  # that the headers helper reads. It sends each event to this socket instead, and
  # launchd runs one `agentctl hook pi` per connection with the event on
  # stdin. The fixed arguments allow only Pi's session, activity and command
  # reports: no `--agent`, step runs or dashboard reads.
  launchd.agents.agent-hub-pi-hook = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
    enable = true;
    config = {
      ProgramArguments = [
        (lib.getExe' agentctl "agentctl")
        "hook"
        "pi"
      ];
      EnvironmentVariables.AGENT_HUB_CONFIG = hubConfig;
      inetdCompatibility.Wait = false;
      Sockets.listener = {
        SockPathName = hookSocket;
        SockPathMode = 384; # 0600
      };
      StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/agent-hub-pi-hook.log";
    };
  };
  programs.mcp.servers.agent-hub = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
    command = "/usr/bin/nc";
    args = [
      "-U"
      gatewaySocket
    ];
  };

  agentMcp = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
    gatewaySockets = [ gatewaySocket ];
    piHookSocket = hookSocket;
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
  ];
}
