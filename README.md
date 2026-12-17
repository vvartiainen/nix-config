# nix-config

My macOS setup managed with Nix flakes, nix-darwin, and Home Manager.
It targets Apple Silicon and is tailored to my machines; feel free to borrow parts.

## Setup

Follow the [new Mac setup](docs/runbooks/new-mac.md). Machine identity and
private modules live outside the repo in `~/.config/nix-config-host/`
([host data](docs/design/host-data.md)).

## Everyday commands

```sh
just setup                 # activate Git hooks and install TypeScript dependencies
just check                 # format check, lint and fast tests
just check-host <HOSTNAME> # lint, evaluate, validate installed agent config
just build <HOSTNAME>      # build and show package changes
just switch <HOSTNAME>     # apply
just up                   # update all flake inputs; pass names for a subset
just rollback             # return to the previous generation
```

`<HOSTNAME>` defaults to the exported `HOST` value or the machine's hostname.
See [maintenance](docs/maintenance.md) for checks, updates and backups.
Agents follow [AGENTS.md](AGENTS.md).

## Repository layout

- `flake.nix` / `flake.lock`: entrypoint and pinned inputs
- `nix/hosts/`: host identity and composition roots
- `scripts/`: format, lint and test tiers, agent and Git hooks (see
  [checks](docs/checks.md))
- `nix/validation/`: the packaged test runner and the agent config validator
- `nix/modules/home/`: Home Manager and CLI program modules; AI tools group clients, agent tools, hooks, and shared tooling
- `nix/modules/darwin/`: nix-darwin system and program modules, explicitly imported by hosts
- `nix/modules/home/programs/darwin/`: macOS-only Home Manager program modules
- `dotfiles/`: app configs, generally linked live with `mkOutOfStoreSymlink`
- [`patches/`](patches/README.md) contains local upstream patches and when to remove them.
- `tests/`: behavior checks grouped by program or subsystem

Other flakes can import individual Home Manager modules directly, for example
`${inputs.nix-config}/nix/modules/home/programs/lazygit.nix`, without importing
the workstation configuration.

## Documentation

- [Maintenance](docs/maintenance.md) covers validation, updates, rollback and
  backups.
- [Keybindings](docs/keybindings.md) covers desktop, browser and terminal
  shortcuts.
- [Program guides](docs/programs/) cover setup and everyday use.
- [Agent configuration](docs/agents/config.md) covers CLI and T3 Code settings
  and links to permissions, shortcuts and session history.
- [Agent VM](docs/agents/agent-vm.md) covers the Linux VM where agents run
  without permission prompts; [on a Windows PC](docs/agents/agent-vm-wsl.md)
  it is a WSL 2 distribution.
- [Runbooks](docs/runbooks/) cover new Macs, the Forgejo token, the agents'
  SSH key, transcript uploads and disk cleanup.
- [Design notes](docs/design/) explain host data, modules and policy choices.
