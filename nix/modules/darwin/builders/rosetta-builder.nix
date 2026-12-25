{ inputs, lib, ... }:
{
  imports = [
    inputs.nix-rosetta-builder.darwinModules.default
    {
      # This VM has no /dev/kvm: claiming kvm makes VM tests run emulated instead of failing.
      options.nix.buildMachines = lib.mkOption {
        apply = map (
          machine:
          if machine.hostName == "rosetta-builder" then
            machine // { supportedFeatures = lib.remove "kvm" machine.supportedFeatures; }
          else
            machine
        );
      };
    }
  ];

  # To uninstall, switch with enable = false before dropping the import.
  nix-rosetta-builder = {
    onDemand = true;
    onDemandLingerMinutes = 10;
    cores = 6;
    memory = "12GiB";
    diskSize = "100GiB";
    speedFactor = 2;
  };
}
