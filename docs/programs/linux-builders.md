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

Stopped VZ builders can cause KVM tests to fall back to slow emulation.
Nested virtualization requires M3+ and macOS 15+; only aarch64 guests are
accelerated.

## Docker and Podman

Use the Homebrew `docker` CLI with Colima for Docker projects, including local
Cloudflare Containers. Start the default Colima VM and select its Docker context.
Buildx and Compose are installed as Docker CLI plugins.

```sh
colima start --vm-type vz --vz-rosetta
docker context use colima
docker compose version
```

Start Podman separately with `podman machine start` and use `podman` or
`podman compose` for its containers. Both VMs can run at once. Each VM has its
own images, containers, and volumes. Stop them with `colima stop` or
`podman machine stop`.

Lazydocker shows one Docker API endpoint per session. Plain `lazydocker` follows
the active Docker context. Open two terminals to view both VMs side by side.

```sh
DOCKER_CONTEXT=colima lazydocker
DOCKER_CONTEXT=podman lazydocker
```

If the `podman` context is missing, create it using the socket reported by Podman.
If the socket path changes, update the existing context with `docker context update`.

```sh
docker context create podman --docker "host=unix://$(podman machine inspect --format '{{.ConnectionInfo.PodmanSocket.Path}}')"
```

If Wrangler needs an explicit target, run
`DOCKER_CONTEXT=colima pnpm exec wrangler dev` from the project directory.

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
just up nixpkgs-stable nix-rosetta-builder
```
