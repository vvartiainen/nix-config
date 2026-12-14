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

  xdg.configFile = linkTree "kitty";
}
