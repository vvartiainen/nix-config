{
  lib,
  pkgs,
  config,
  ...
}:
let
  mergeConfig = import ../../../merge-config.nix { inherit lib pkgs config; };
  githits = lib.hm.mcp.transformMcpServer {
    server = config.programs.mcp.servers.githits;
    extraTransforms = [ lib.hm.mcp.addType ];
  };
in
{
  programs.mcp = {
    enable = true;
    servers.githits.url = "https://mcp.githits.com";
  };

  home.packages = [ pkgs.mcp-nixos ];

  # Apply the shared registry to the clients' writable configuration files.
  home.activation.agentMcpConfig = lib.hm.dag.entryAfter [ "linkGeneration" "claudeCodeState" ] (
    mergeConfig {
      name = "claude-code-mcp";
      path = "${config.programs.claude-code.configDir}/.claude.json";
      settings.mcpServers.githits = githits;
    }
    + mergeConfig {
      name = "pi-mcp";
      path = "${config.programs.pi-coding-agent.configDir}/mcp.json";
      settings.mcpServers.githits = githits;
    }
    + mergeConfig {
      name = "github-copilot-cli-mcp";
      path = "${config.programs.github-copilot-cli.configDir}/mcp-config.json";
      settings.mcpServers.githits = githits // {
        tools = [ "*" ];
      };
    }
  );
}
