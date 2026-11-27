{
  pkgs,
  repoRoot,
  userName,
  ...
}:
{
  # App icons for the spaces and front app items.
  fonts.packages = [ pkgs.sketchybar-app-font ];

  home-manager.users.${userName} =
    { config, lib, ... }:
    let
      inherit (import ../../home/link-dotfiles.nix { inherit lib config repoRoot; }) linkTree;
    in
    {
      # Runs ~/.config/sketchybar/sketchybarrc from the linked dotfiles.
      programs.sketchybar = {
        enable = true;
        configType = "lua";
        # Backport callback cleanup for long-lived polling widgets.
        # https://github.com/FelixKratz/SbarLua/pull/67
        sbarLuaPackage = pkgs.sbarlua.overrideAttrs (old: {
          patches = (old.patches or [ ]) ++ [ ./sbarlua-callbacks.patch ];
        });
        # The skhd mode helper reads the focused window title from yabai.
        extraPackages = [ pkgs.jq ];
      };

      xdg.configFile = linkTree "sketchybar" // {
        "sketchybar/icon_map.lua".source = "${pkgs.sketchybar-app-font}/lib/sketchybar-app-font/icon_map.lua";
      };

      programs.zsh.shellAliases = {
        reloadsketchybar = "sketchybar --reload";
      };
    };
}
