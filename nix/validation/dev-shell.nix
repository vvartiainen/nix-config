{ pkgs }:
let
  checker = import ./repository-checks.nix { inherit pkgs; };
in
pkgs.mkShellNoCC {
  # The checker's bare python3 would otherwise shadow the one with libraries.
  packages = [ (import ./python.nix { inherit pkgs; }) ] ++ pkgs.lib.remove pkgs.python3 checker.tools;
  # Kitty sources for Pyright (see pyrightconfig.json); the Homebrew app only
  # ships compiled modules.
  shellHook = ''
    mkdir -p .direnv
    ln -sfn ${pkgs.kitty.src} .direnv/kitty-src
  '';
}
