{
  inputs,
  pkgs,
  ...
}:
let
  # Install the store copy rather than whatever PATH finds: agents can write
  # their own tool directories such as ~/.cargo/bin, and the Agent Hub TUI
  # only runs user steps from an immutable /nix/store executable.
  agentHub = inputs.agent-hub.packages.${pkgs.stdenv.hostPlatform.system}.default;
in
{
  home.packages = [ agentHub ];

  agentHooks = {
    # Store paths change on upgrades, so identify this handler by a stable
    # command fragment; installs then replace or drop stale copies.
    commandMarkers = [ "/bin/agentctl prime --format claude-hook" ];
    # Prime every session start, resume, clear and compaction with the agent's
    # steps and open questions. `prime` reads the hook input from stdin and
    # derives the agent from its session id.
    claude.SessionStart = [
      {
        hooks = [
          {
            type = "command";
            command = "${agentHub}/bin/agentctl prime --format claude-hook";
            timeout = 10;
          }
        ];
      }
    ];
  };
}
