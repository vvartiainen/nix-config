{
  inputs,
  agentHub,
  lib,
  pkgs,
  ...
}:
let
  # Install the store copy rather than whatever PATH finds: agents can write
  # their own tool directories such as ~/.cargo/bin, and the Agent Hub TUI
  # only runs user steps from an immutable /nix/store executable.
  agentctl = inputs.agent-hub.packages.${pkgs.stdenv.hostPlatform.system}.default;
in
# Off unless the host data sets `agentHub = true`; see docs/design/host-data.md.
lib.mkIf agentHub {
  home.packages = [ agentctl ];

  # Codex and Pi share .agents/skills; Claude uses its own directory. The
  # skill comes from the same flake input as the binary, so it always
  # describes the installed agentctl. Pi discovers ~/.agents/skills on its own
  # (see shared/skills/pi-skills.nix for the marketplace skills it lists explicitly).
  home.file = lib.genAttrs [ ".agents/skills/agent-hub" ".claude/skills/agent-hub" ] (_: {
    source = "${inputs.agent-hub}/skills/agent-hub";
  });

  agentHooks = {
    # Store paths change on upgrades, so identify this handler by a stable
    # command fragment; installs then replace or drop stale copies.
    commandMarkers = [
      "/bin/agentctl prime --format claude-hook"
      "/bin/agentctl agent end --claude-hook"
      "/bin/agentctl agent activity working --claude-hook"
      "/bin/agentctl agent activity idle --claude-hook"
    ];
    claude = {
      # Prime every session start, resume, clear and compaction with the agent's
      # steps and open questions. `prime` reads the hook input from stdin and
      # derives the agent from its session id.
      SessionStart = [
        {
          hooks = [
            {
              type = "command";
              command = "${agentctl}/bin/agentctl prime --format claude-hook";
              timeout = 10;
            }
          ];
        }
      ];
      # Hide the agent from the dashboard once its session exits; it reappears
      # if the session is resumed. Sessions that crash are left to
      # `agentctl agent prune`.
      SessionEnd = [
        {
          hooks = [
            {
              type = "command";
              command = "${agentctl}/bin/agentctl agent end --claude-hook";
              timeout = 5;
            }
          ];
        }
      ];
      # Show the agent as working while it handles a prompt and idle once it
      # stops, and label it with the repository and branch of its working
      # directory. Stop doesn't fire on an interrupt, so an interrupted prompt
      # stays working until the next prompt.
      UserPromptSubmit = [
        {
          hooks = [
            {
              type = "command";
              command = "${agentctl}/bin/agentctl agent activity working --claude-hook";
              timeout = 5;
            }
          ];
        }
      ];
      Stop = [
        {
          hooks = [
            {
              type = "command";
              command = "${agentctl}/bin/agentctl agent activity idle --claude-hook";
              timeout = 5;
            }
          ];
        }
      ];
    };
  };
}
