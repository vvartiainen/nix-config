{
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

  # The hooks that register agents and record their commands come from the
  # `agent-hub` plugin of the ville-skills marketplace (install it in Claude
  # Code and Codex), and the Pi extension from the same checkout (see
  # shared/skills/pi-skills.nix). This marker removes the handlers that
  # earlier versions installed in the global Claude config.
  # The homelab's MCP gateway (agent-hub's docs/gateway.md), with this
  # Mac's client token in the Keychain item `agent-hub-gateway`.
  agentMcp.claudeOnlyServers = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
    agent-hub = {
      type = "http";
      url = gatewayUrl;
      headersHelper = lib.getExe gatewayHeaders;
    };
  };
  agentMcp.codexOnlyServers = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
    agent-hub = {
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

  agentHooks.commandMarkers = [
    "/bin/agentctl prime --format claude-hook"
    "/bin/agentctl agent end --claude-hook"
    "/bin/agentctl agent activity working --claude-hook"
    "/bin/agentctl agent activity idle --claude-hook"
  ];
}
