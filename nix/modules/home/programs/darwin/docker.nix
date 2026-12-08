{
  config,
  lib,
  pkgs,
  ...
}:
{
  home.file = {
    ".docker/cli-plugins/docker-buildx".source =
      config.lib.file.mkOutOfStoreSymlink "/opt/homebrew/lib/docker/cli-plugins/docker-buildx";
    ".docker/cli-plugins/docker-compose".source = lib.getExe pkgs.docker-compose;
  };
}
