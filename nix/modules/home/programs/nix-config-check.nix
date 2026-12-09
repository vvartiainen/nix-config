{
  lib,
  pkgs,
  repoRoot,
  ...
}:
let
  checker = import ../../../validation/repository-checks.nix { inherit pkgs; };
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
  home.packages = [ (import ../../../validation/repository-checks.nix { inherit pkgs repoRoot; }) ];

  # Only this checkout and its worktrees, which share its .git/config. Agents
  # cannot write that file, and Git then ignores the writable .git/hooks.
  home.activation.repositoryGitHooks = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    if [ -d ${lib.escapeShellArg "${repoRoot}/.git"} ]; then
      run ${lib.getExe pkgs.git} -C ${lib.escapeShellArg repoRoot} config core.hooksPath ${gitHooks}
    fi
  '';
}
