{
  config,
  lib,
  pkgs,
  ...
}:
let
  machine = "podman-machine-default";
  podman = config.services.podman.package;
  mergeConfig = import ../../../../lib/merge-config.nix { inherit lib pkgs config; };
in
{
  # Activation removes undeclared machines; sizes apply only when a machine is created.
  services.podman = {
    enable = true;
    useDefaultMachine = false;
    machines.${machine} = {
      cpus = 4;
      memory = 4096;
      diskSize = 50;
      autoStart = false;
    };
    settings.containers.machine.provider = "libkrun";
  };

  home = {
    packages = [ pkgs.docker-compose ];

    activation.podmanDesktopSettings = lib.hm.dag.entryAfter [ "linkGeneration" ] (mergeConfig {
      name = "podman-desktop-settings";
      path = "${config.xdg.dataHome}/containers/podman-desktop/configuration/settings.json";
      settings."podman.binary.path" = lib.getExe podman;
    });
  };
}
