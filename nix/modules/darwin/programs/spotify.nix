{
  inputs,
  pkgs,
  userName,
  ...
}:
let
  spicePkgs = inputs.spicetify-nix.legacyPackages.${pkgs.stdenv.hostPlatform.system};
in
{
  imports = [ inputs.spicetify-nix.darwinModules.spicetify ];

  # Do not also install pkgs.spotify or the Spotify cask.
  programs.spicetify = {
    enable = true;
    theme = spicePkgs.themes.catppuccin;
    colorScheme = "mocha";
  };

  # Lock the update cache, or Spotify replaces the spiced app with an unpatched one.
  home-manager.users.${userName} = { lib, ... }: {
    home.activation.disableSpotifyUpdates = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      updateDir="$HOME/Library/Application Support/Spotify/PersistentCache/Update"
      if [[ ! -d "$updateDir" ]] || ! /usr/bin/stat -f '%Sf' "$updateDir" | grep -q uchg; then
        rm -rf "$updateDir"
        mkdir -p "$updateDir"
        /usr/bin/chflags uchg "$updateDir"
      fi
    '';
  };
}
