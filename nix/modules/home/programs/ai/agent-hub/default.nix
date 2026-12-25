{
  config,
  inputs,
  agentHub,
  lib,
  pkgs,
  ...
}:
let
  # Store path, not PATH: agents can write tool dirs, and user steps only run from /nix/store.
  agentctl = inputs.agent-hub.packages.${pkgs.stdenv.hostPlatform.system}.default;
  clients = import ./clients.nix;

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
  hookSockets = {
    pi = hookSocket;
    opencode = "${config.home.homeDirectory}/.agent-hub-opencode-hook.sock";
    copilot = "${config.home.homeDirectory}/.agent-hub-copilot-hook.sock";
  };
  machineUrl = "${gatewayUrl}/machine";
in
lib.mkIf agentHub {
  home.packages = [ agentctl ];

  home.file = clients.skillFiles "${inputs.agent-hub}/skills/agent-hub";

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
    # The fixed arguments allow only that harness's reports: no `--agent`, step runs or dashboard reads.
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

  xdg.configFile."agent-hub/config.json" = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
    text = builtins.toJSON {
      url = machineUrl;
      headers_helper = lib.getExe gatewayHeaders;
    };
  };

  agentHooks = {
    inherit (clients) commandMarkers;

    copilot = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin (clients.copilotHooks hookSockets.copilot);

    antigravity = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin (
      clients.antigravityHooks (lib.getExe' agentctl "agentctl")
    );
  };
}
