{
  lib,
  config,
  repoRoot,
  ...
}:
let
  inherit (import ./link-dotfiles.nix { inherit lib config repoRoot; }) linkTree;
in
{
  imports = [
    ./base.nix
    ./programs
  ];

  # Preserve explicit cache overrides when Home Manager initializes zsh.
  home.sessionVariables.XDG_CACHE_HOME = lib.mkForce "\${XDG_CACHE_HOME:-${config.xdg.cacheHome}}";

  xdg.configFile = linkTree "kitty";
}
