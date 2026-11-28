# Linux builders and containers

The Rosetta builder handles everyday Linux builds and starts on demand. The
VZ linux-builder handles KVM tests when nested virtualization is enabled.
It stays off at boot because an idle VM can spin the CPU after sleep/wake:

```sh
just builder-start
# Run builds or VM tests, then:
just builder-stop
podman machine start
podman machine stop
```

Stopped VZ builders can cause KVM tests to fall back to slow emulation.
Nested virtualization requires M3+ and macOS 15+; only aarch64 guests are
accelerated.
Podman is also manual-start; `docker` invokes Podman.

## Bootstrap the Linux builders

The first Rosetta image build needs a Linux builder. On a fresh Mac, install
and start the VZ builder first.

1. In `~/.config/nix-config-host/default.nix`, add this temporary module to
   `darwinModules`, keeping any existing entries. It disables the Rosetta
   builder, uses the stock VZ image and lets the VZ builder accept Linux
   builds without a `kvm` requirement.

   ```nix
   ({ lib, ... }: {
     nix-rosetta-builder.enable = false;
     nix.linux-builder.config = lib.mkForce { };
     nix.linux-builder.mandatoryFeatures = lib.mkForce [ ];
   })
   ```

2. In the checkout, run the first activation and start the VZ builder.
   Replace `my-mac` with the `hostName` in your host file. Once the VM has
   booted, the last command should report the remote store as trusted.

   ```sh
   just bootstrap my-mac
   just builder-start
   sudo nix store info --store ssh-ng://builder@linux-builder
   ```

3. With the VZ builder running, remove the temporary module and run
   `just switch my-mac` to build and activate the normal builder configuration.

## Update the Rosetta image

The Rosetta VM image uses `nixpkgs-stable` rather than the main unstable
`nixpkgs`. Update it intentionally:

```sh
just up nixpkgs-stable nix-rosetta-builder
```
