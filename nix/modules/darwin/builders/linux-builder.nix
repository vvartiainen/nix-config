{
  lib,
  pkgs,
  hardware,
  ...
}:
{
  nix.linux-builder = {
    enable = true;
    package = pkgs.darwin.linux-builder-vz;
    systems = [
      "aarch64-linux"
      "x86_64-linux"
    ];
    ephemeral = false;
    maxJobs = 4;
    # The rosetta-builder image build requires kvm, even without nested virtualization.
    supportedFeatures = [
      "benchmark"
      "big-parallel"
      "kvm"
    ]
    ++ lib.optionals hardware.nestedVirtualization [ "nixos-test" ];
    mandatoryFeatures = lib.optionals hardware.nestedVirtualization [ "kvm" ];
    speedFactor = if hardware.nestedVirtualization then 4 else 1;
    config = {
      virtualisation = {
        vz.nestedVirtualization = hardware.nestedVirtualization;
        darwin-builder = {
          diskSize = 30 * 1024;
          memorySize = 12 * 1024;
        };
        cores = 8;
      };
    };
  };

  # Started on demand: an always-on VM can spin the host CPU after sleep.
  launchd.daemons.linux-builder.serviceConfig = {
    KeepAlive = lib.mkForce false;
    RunAtLoad = lib.mkForce false;
  };
}
