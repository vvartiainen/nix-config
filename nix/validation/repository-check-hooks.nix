{
  lib,
  pkgs,
  repoRoot,
  ...
}:
let
  checker = import ./repository-checks.nix { inherit pkgs; };
  hook = event: {
    type = "command";
    command = "${lib.getExe checker} --hook ${event} --repository ${lib.escapeShellArg repoRoot}";
    timeout = 60;
  };
  common = {
    UserPromptSubmit = [ { hooks = [ (hook "prompt") ]; } ];
    Stop = [ { hooks = [ (hook "stop") ]; } ];
    SessionEnd = [ { hooks = [ (hook "end") ]; } ];
  };
  copilotHook = event: (builtins.removeAttrs (hook event) [ "timeout" ]) // { timeoutSec = 60; };
  # Read-only, so agents cannot change what a commit runs.
  gitHooks = pkgs.writeTextFile {
    name = "nix-config-git-hooks";
    destination = "/pre-commit";
    executable = true;
    text = ''
      #!${pkgs.runtimeShell}
      exec ${lib.getExe checker} --git pre-commit
    '';
  };
in
{
  # Only this checkout and its worktrees, which share its .git/config. Agents
  # cannot write that file, and Git then ignores the writable .git/hooks.
  home.activation.repositoryGitHooks = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    if [ -d ${lib.escapeShellArg "${repoRoot}/.git"} ]; then
      run ${lib.getExe pkgs.git} -C ${lib.escapeShellArg repoRoot} config core.hooksPath ${gitHooks}
    fi
  '';

  agentHooks = {
    commandMarkers = [ "/bin/nix-config-check --hook " ];
    codex = common // {
      # Codex caps SessionEnd at three seconds; this only removes tracking state.
      SessionEnd = [ { hooks = [ ((hook "end") // { timeout = 3; }) ]; } ];
    };
    # Codex's PostToolUse payload carries patch text rather than a path, so
    # only Claude formats and lints each edited file.
    claude = common // {
      PostToolUse = [
        {
          matcher = "Edit|MultiEdit|Write";
          hooks = [ ((hook "edit") // { timeout = 30; }) ];
        }
      ];
    };
    copilot = {
      userPromptSubmitted = [ (copilotHook "prompt") ];
      agentStop = [ (copilotHook "stop") ];
      sessionEnd = [ (copilotHook "end") ];
    };
  };
}
