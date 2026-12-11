{ lib, pkgs, ... }:
let
  inherit (import ./developer-servers.nix { inherit lib pkgs; }) mcpServers;
in
{
  home.packages = [ pkgs.playwright-mcp ];
  programs.mcp.servers = mcpServers // {
    githits.url = "https://mcp.githits.com";
  };
}
