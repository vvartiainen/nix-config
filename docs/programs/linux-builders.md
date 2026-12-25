# Linux builders and containers

The Rosetta builder handles everyday Linux builds and starts on demand. The
VZ linux-builder handles KVM tests when nested virtualization is enabled.
Start it for those tests and stop it when finished.

```sh
just builder-start
# Run builds or VM tests, then:
just builder-stop
```

Both builders have the same recipes, in the `linux-builder` and
`rosetta-builder` groups of `just --list`: `-start`, `-stop`, `-restart`,
`-status` and `-reset`. The VZ builder's are named `builder-*` and the
Rosetta builder's `rosetta-builder-*`. Reset stops the VM and deletes its
disk; the next start creates a fresh one. Resetting the Rosetta builder also
regenerates its SSH keys.

While the VZ builder is stopped, Nix refuses builds that need KVM, such as NixOS
VM tests, with "missing system features" and `kvm` in the message. Start the
builder, or test on a Linux host. Updating the Rosetta image needs it too.
Nested virtualization requires M3+ and macOS 15+; only aarch64 guests are
accelerated.

## Docker

Use the Homebrew `docker` CLI with Colima:

```sh
colima start --vm-type vz --vz-rosetta
docker context use colima
```

Stop it with `colima stop`.

Activation creates the Podman machine `podman-machine-default` and removes any
other Podman machine. It does not start it; use `podman machine start`.

The knowledge base covers
[running Podman beside it and which builder takes a build](https://git.lab.vartiainen.io/ville/knowledge/src/branch/main/nix-config/containers.md),
and [freeing disk space](https://git.lab.vartiainen.io/ville/knowledge/src/branch/main/nix-config/disk-cleanup.md).

## Bootstrap the Linux builders

On a fresh Mac, install and start the VZ builder to build the first Rosetta image.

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
just builder-start
just up nixpkgs-stable nix-rosetta-builder
```
