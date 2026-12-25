{
  lib,
  pkgs,
  config,
  repoRoot,
  ...
}:
let
  permissions = import ./permissions { inherit lib config repoRoot; };
in
{
  imports = [
    ./hooks
    ./clients/antigravity
    ./clients/claude/claude-desktop.nix
    ./clients/claude/claude-code.nix
    ./agent-audit
    ./agent-browser
    ./agent-hub
    ./config/cleanup-agent-config.nix
    ./skills/agent-skills.nix
    ./config/validate-agent-config.nix
    ./clients/codex
    ./clients/github-copilot-cli
    ./mcp
    ./betterleaks
    ./clients/pi
    ./clients/opencode
    ./clients/t3-code
  ];

  home.packages = [ (import ../../../../packages/convert-claude-hooks.nix { inherit pkgs; }) ];

  home.activation.agentCaches = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run mkdir -p ${lib.escapeShellArgs (permissions.caches.writePaths ++ permissions.caches.socketDirs)}
  '';
}
