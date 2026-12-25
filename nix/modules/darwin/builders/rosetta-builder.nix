{ inputs, lib, ... }:
{
  imports = [
    inputs.nix-rosetta-builder.darwinModules.default
    {
      # The module claims kvm for a VM that has no /dev/kvm. A NixOS VM test
      # then came here while the linux-builder was stopped, and qemu emulated
      # its machine for as long as it took. Without it Nix refuses such a test.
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

  # Lima VM for aarch64-linux and x86_64-linux (Rosetta) builds without
  # nested virtualization. A build starts it through its launchd socket and it
  # powers off after onDemandLingerMinutes idle. Changing the VM settings
  # recreates the VM. To uninstall, set enable = false and switch before
  # dropping the import: only that removes its user and /var/lib/rosetta-builder.
  nix-rosetta-builder = {
    onDemand = true;
    onDemandLingerMinutes = 10;
    # Held only while the VM runs; cores also sets maxJobs. About half of
    # the Mac's 11 cores and a third of its memory, so a build leaves the
    # desktop and the agent VM usable.
    cores = 6;
    memory = "12GiB";
    # Sparse, so it costs only what the store holds. 50GiB was too little for
    # the agent VM images: the builder's own GC deleted paths mid-build.
    diskSize = "100GiB";
    # Preferred over a linux-builder without nested virtualization (1).
    speedFactor = 2;
  };
}
