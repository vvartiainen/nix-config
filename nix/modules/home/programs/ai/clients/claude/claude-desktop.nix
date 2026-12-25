{
  lib,
  pkgs,
  config,
  repoRoot,
  ...
}:
let
  # Dock launches have no project working directory. Scope language tools
  # to the configuration checkout instead of indexing the home directory.
  developerServers = import ../../mcp/developer-servers.nix {
    inherit lib pkgs;
    workspace = repoRoot;
  };
  mergeConfig = import ../../../../../../lib/merge-config.nix { inherit lib pkgs config; };
in
{
  # The desktop app is installed by the Darwin Homebrew module. Keep its
  # config writable so extensions and manually added MCP servers persist.
  home.activation.claudeDesktopConfig = lib.hm.dag.entryAfter [ "linkGeneration" ] (mergeConfig {
    name = "claude-desktop-config";
    path = "${config.home.homeDirectory}/Library/Application Support/Claude/claude_desktop_config.json";
    # Apps launched from the Dock get no Nix PATH, so name the store path.
    settings.mcpServers =
      lib.mapAttrs (_: server: lib.hm.mcp.transformMcpServer { inherit server; }) (
        lib.filterAttrs (_: server: server.command != null) config.programs.mcp.servers
      )
      // developerServers.mcpServers;
  });
}
