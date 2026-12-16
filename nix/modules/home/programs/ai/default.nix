{
  lib,
  pkgs,
  config,
  repoRoot,
  ...
}:
let
  permissions = import ./shared/permissions/default.nix { inherit lib config repoRoot; };
in
{
  imports = [
    ./hooks/agent-hooks.nix
    ./clients/antigravity/antigravity.nix
    ./clients/claude/claude-desktop.nix
    ./clients/claude/claude-code.nix
    ./shared/agent-audit/default.nix
    ./shared/agent-browser.nix
    ./shared/agent-hub.nix
    ./shared/agent-ssh.nix
    ./shared/cleanup-agent-config.nix
    ./shared/skills/agent-skills.nix
    ./shared/validate-agent-config.nix
    ./clients/codex/codex.nix
    ./clients/github-copilot-cli/github-copilot-cli.nix
    ./shared/mcp.nix
    ./shared/betterleaks/default.nix
    ./clients/pi/pi-coding-agent.nix
    ./clients/opencode/opencode.nix
    ./clients/t3-code/t3-code.nix
  ];

  home.packages = [ (import ../../../../packages/convert-claude-hooks.nix { inherit pkgs; }) ];

  home.activation.agentCaches = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run mkdir -p ${lib.escapeShellArgs (permissions.caches.writePaths ++ permissions.caches.socketDirs)}
    # Agent state holds no secrets, but it outlives the session and no other user
    # needs it: create its directory private to the user.
    run mkdir -p -m 0700 ${lib.escapeShellArgs permissions.state.writePaths}
  '';
}
