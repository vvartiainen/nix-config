{ lib, config, ... }:
let
  permissions = import ./shared/permissions.nix { inherit lib config; };
in
{
  imports = [
    ./hooks/agent-hooks.nix
    ./clients/claude/claude.nix
    ./clients/claude/claude-code.nix
    ./shared/agent-audit.nix
    ./shared/agent-hub.nix
    ./shared/agent-ssh.nix
    ./shared/cleanup-agent-config.nix
    ./shared/agent-skills.nix
    ../../../../validation/validate-agent-config.nix
    ./clients/codex/codex.nix
    ./clients/github-copilot-cli/github-copilot-cli.nix
    ./shared/mcp.nix
    ./shared/betterleaks.nix
    ./clients/pi/pi-coding-agent.nix
    ./clients/t3-code/t3-code.nix
    ../../../../validation/repository-check-hooks.nix
  ];

  # The parent cache is read-only in the sandbox. Create the writable roots,
  # the agents' tool bin directory and the provider socket directory before
  # sessions start.
  home.activation.agentCaches = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run mkdir -p ${lib.escapeShellArgs (
      permissions.caches.writePaths
      ++ [ permissions.caches.agentBin ]
      ++ permissions.caches.socketDirs
    )}
    # Agent state holds no secrets, but it outlives the session and no other user
    # needs it: create its directory private to the user.
    run mkdir -p -m 0700 ${lib.escapeShellArgs permissions.state.writePaths}
  '';
}
