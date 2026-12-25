{
  config,
  lib,
  pkgs,
  ...
}:
let
  mergeConfig = import ../../../../lib/merge-config.nix { inherit lib pkgs config; };
in
{
  home = {
    packages = [ pkgs.docker-credential-helpers ];

    file = {
      ".docker/cli-plugins/docker-buildx".source =
        config.lib.file.mkOutOfStoreSymlink "/opt/homebrew/lib/docker/cli-plugins/docker-buildx";
      ".docker/cli-plugins/docker-compose".source = lib.getExe pkgs.docker-compose;
    };

    activation.dockerConfig = lib.hm.dag.entryAfter [ "linkGeneration" ] (mergeConfig {
      name = "docker";
      path = "${config.home.homeDirectory}/.docker/config.json";
      settings.credsStore = "osxkeychain";
    });
  };
}
