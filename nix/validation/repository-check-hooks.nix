{
  lib,
  pkgs,
  repoRoot,
  ...
}:
let
  checker = import ./repository-checks.nix { inherit pkgs; };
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

  # The agent hooks live in this repository's project config instead:
  # .claude/settings.json, .codex/hooks.json and .github/hooks/nix-config.json.
  # They call the installed nix-config-check, and agents cannot write them
  # (see filesystem-permissions.nix). This marker removes the hooks that
  # earlier versions installed in the global client config.
  agentHooks.commandMarkers = [ "/bin/nix-config-check --hook " ];
}
