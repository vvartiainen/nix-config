# The pipeline-status PreToolUse hook for Claude Code and Antigravity CLI.
{ pkgs, ... }:
let
  hook = client: flags: matcher: {
    inherit matcher;
    hooks = [
      {
        type = "command";
        command = "${pkgs.writeShellScript "nix-config-pipeline-status-${client}" ''
          exec ${pkgs.python3}/bin/python3 -I ${./pipeline-status.py}${flags}
        ''}";
        timeout = 5;
      }
    ];
  };
in
{
  agentHooks = {
    commandMarkers = [
      "nix-config-pipeline-status-claude"
      "nix-config-pipeline-status-antigravity"
    ];
    claude.PreToolUse = [ (hook "claude" "" "Bash") ];
    antigravity.PreToolUse = [ (hook "antigravity" " --antigravity" "run_command") ];
  };
}
