{
  lib,
  pkgs,
  config,
  repoRoot,
  ...
}:
let
  developerServers = import ../../mcp/developer-servers.nix {
    inherit lib pkgs;
    workspace = repoRoot;
  };
  mergeConfig = import ../../../../../../lib/merge-config.nix { inherit lib pkgs config; };
in
{
  home.activation.claudeDesktopConfig = lib.hm.dag.entryAfter [ "linkGeneration" ] (mergeConfig {
    name = "claude-desktop-config";
    path = "${config.home.homeDirectory}/Library/Application Support/Claude/claude_desktop_config.json";
    settings.mcpServers =
      lib.mapAttrs (_: server: lib.hm.mcp.transformMcpServer { inherit server; }) (
        lib.filterAttrs (_: server: server.command != null) config.programs.mcp.servers
      )
      // developerServers.mcpServers;
  });
}
