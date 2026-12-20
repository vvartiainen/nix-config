{
  lib,
  pkgs,
  config,
  repoRoot,
  ...
}:
let
  permissions = import ./permissions/default.nix { inherit lib config repoRoot; };
in
{
  imports = [
    ./hooks/agent-hooks.nix
    ./clients/antigravity/antigravity.nix
    ./clients/claude/claude-desktop.nix
    ./clients/claude/claude-code.nix
    ./agent-audit/default.nix
    ./agent-browser/agent-browser.nix
    ./agent-hub/agent-hub.nix
    ./config/cleanup-agent-config.nix
    ./skills/agent-skills.nix
    ./config/validate-agent-config.nix
    ./clients/codex/codex.nix
    ./clients/github-copilot-cli/github-copilot-cli.nix
    ./mcp/mcp.nix
    ./betterleaks/default.nix
    ./clients/pi/pi-coding-agent.nix
    ./clients/opencode/opencode.nix
    ./clients/t3-code/t3-code.nix
  ];

  home.packages = [ (import ../../../../packages/convert-claude-hooks.nix { inherit pkgs; }) ];

  home.activation.agentCaches = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run mkdir -p ${lib.escapeShellArgs (permissions.caches.writePaths ++ permissions.caches.socketDirs)}
  '';
}
