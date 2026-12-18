{
  config,
  lib,
  pkgs,
  ...
}:
let
  forge = import ./ai/shared/forge { inherit config lib pkgs; };
  # Keep the upstream completions and man pages alongside the macOS launcher.
  package = pkgs.symlinkJoin {
    name = "forgejo-cli";
    paths = [
      forge.gh
      pkgs.gh
      forge.fj
      pkgs.forgejo-cli
    ];
  };
in
{
  home.packages = [ (if pkgs.stdenv.hostPlatform.isDarwin then package else pkgs.forgejo-cli) ];
}
