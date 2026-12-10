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
  programs = {
    mcp = {
      enable = true;
      servers.githits.url = "https://mcp.githits.com";
    };
    claude-code.enableMcpIntegration = true;
    github-copilot-cli.enableMcpIntegration = true;
  };

  home.packages = [ pkgs.mcp-nixos ];

  # Pi does not yet consume Home Manager's shared MCP registry.
  home.activation.agentMcpConfig = lib.hm.dag.entryAfter [ "linkGeneration" ] (mergeConfig {
    name = "pi-mcp";
    path = "${config.programs.pi-coding-agent.configDir}/mcp.json";
    settings.mcpServers.githits = githits;
  });
}
