{
  pkgs,
  repoRoot,
  userName,
  ...
}:
{
  fonts.packages = [ pkgs.sketchybar-app-font ];

  home-manager.users.${userName} =
    { config, lib, ... }:
    let
      inherit (import ../../../lib/link-dotfiles.nix { inherit lib config repoRoot; }) linkTree;
    in
    {
      programs.sketchybar = {
        enable = true;
        configType = "lua";
        # Backport callback cleanup for long-lived polling widgets.
        # https://github.com/FelixKratz/SbarLua/pull/67
        sbarLuaPackage = pkgs.sbarlua.overrideAttrs (old: {
          patches = (old.patches or [ ]) ++ [ ../../../../patches/sbarlua-callbacks.patch ];
        });
      };

      xdg.configFile = linkTree "sketchybar" // {
        "sketchybar/icon_map.lua".source =
          "${pkgs.sketchybar-app-font}/lib/sketchybar-app-font/icon_map.lua";
      };

      programs.zsh.shellAliases = {
        reloadsketchybar = "sketchybar --reload";
      };
    };
}
