{
  config,
  lib,
  pkgs,
  ...
}:
let
  mergeConfig = import ../../../merge-config.nix { inherit lib config pkgs; };
  typedMcpServers = lib.mapAttrs (
    _: server:
    lib.hm.mcp.transformMcpServer {
      inherit server;
      extraTransforms = [ lib.hm.mcp.addType ];
    }
  ) config.programs.mcp.servers;
in
{
  imports = [ ./mcp-servers.nix ];

  home.packages = [ pkgs.mcp-nixos ];

  # Claude and Pi update their own MCP files. Restore the declared servers
  # after the workstation's global cleanup and Claude state migration.
  home.activation.developerMcp = lib.hm.dag.entryAfter [ "linkGeneration" ] (
    mergeConfig {
      name = "claude-code-mcp";
      path = "${config.programs.claude-code.configDir}/.claude.json";
      settings.mcpServers = typedMcpServers;
    }
    + mergeConfig {
      name = "pi-mcp";
      path = "${config.programs.pi-coding-agent.configDir}/mcp.json";
      settings.mcpServers = typedMcpServers;
    }
  );
}
