{
  config,
  lib,
  pkgs,
  ...
}:
let
  deltaRenderer = pkgs.callPackage ../../../lazygit/lazygit-delta.nix { };
  lazygit = config.programs.lazygit.package;
  yaml = pkgs.formats.yaml { };
  lazygitConfig = yaml.generate "agent-review-lazygit.yml" (
    lib.recursiveUpdate config.programs.lazygit.settings {
      disableStartupPopups = true;
      git = {
        autoFetch = false;
        autoStageResolvedConflicts = false;
      };
      update.method = "never";
      gui.showRandomTip = false;
    }
  );
  launcher = pkgs.writeShellScriptBin "agents-review-worktree" ''
    exec ${lib.getExe pkgs.python3} -I ${./review-worktree.py} \
      ${lib.getExe pkgs.git} ${lib.getExe lazygit} ${lazygitConfig} \
      ${lib.getExe deltaRenderer} ${lib.getExe pkgs.delta} "$@"
  '';
in
{
  home.packages = [ launcher ];
  home.file =
    lib.genAttrs
      [
        ".agents/skills/review-worktree"
        ".claude/skills/review-worktree"
      ]
      (_: {
        source = ./skill;
      });
}
