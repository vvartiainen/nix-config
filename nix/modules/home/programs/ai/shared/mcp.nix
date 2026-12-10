{ lib, pkgs, config, ... }:
let
  mergeConfig = import ../../../merge-config.nix { inherit lib pkgs config; };
  githits = {
    type = "http";
    url = "https://mcp.githits.com";
  };
in
{
  home.packages = [ pkgs.mcp-nixos ];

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
      settings.mcpServers.githits = githits // { tools = [ "*" ]; };
    }
  );
}
