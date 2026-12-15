{
  lib,
  pkgs,
  workspace ? ".",
}:
let
  lspServers = {
    nix = {
      command = lib.getExe pkgs.nil;
      args = [ ];
      fileExtensions.".nix" = "nix";
    };
    python = {
      command = lib.getExe' pkgs.pyright "pyright-langserver";
      args = [ "--stdio" ];
      fileExtensions = {
        ".py" = "python";
        ".pyi" = "python";
      };
    };
    typescript = {
      command = lib.getExe pkgs.typescript-language-server;
      args = [ "--stdio" ];
      fileExtensions = {
        ".ts" = "typescript";
        ".tsx" = "typescriptreact";
        ".js" = "javascript";
        ".jsx" = "javascriptreact";
        ".mjs" = "javascript";
        ".cjs" = "javascript";
        ".mts" = "typescript";
        ".cts" = "typescript";
      };
    };
  };
in
{
  inherit lspServers;

  mcpServers = {
    playwright = {
      command = lib.getExe pkgs.playwright-mcp;
      args = [
        "--headless"
        "--isolated"
      ];
    };
  }
  // lib.mapAttrs' (
    name: server:
    lib.nameValuePair "lsp-${name}" {
      command = lib.getExe pkgs.mcp-language-server;
      # Use the session's project directory, including linked worktrees.
      args = [
        "--workspace"
        workspace
        "--lsp"
        server.command
      ]
      ++ lib.optionals (server.args != [ ]) ([ "--" ] ++ server.args);
    }
  ) lspServers;
}
