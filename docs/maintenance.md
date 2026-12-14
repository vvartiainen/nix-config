# Maintenance and validation

## Validate and apply

```sh
just check-host <HOSTNAME> # lint, evaluate, validate installed agent config
just build <HOSTNAME>      # build and compare Nix packages with the active system
just switch <HOSTNAME>     # apply
just switch <HOSTNAME> 1   # apply without Homebrew bundle
```

After applying, [reload apps](keybindings.md) as needed and start fresh agent
sessions.

## Repository checks

With Git, Nix flakes and Just installed, the check recipes load their pinned
tools themselves. A fresh clone can run them before the first system switch.
For editor integration, run `direnv allow` and start Neovim from the
checkout so Pyright can find the development dependencies.

```sh
just setup                      # activate the tracked Git hooks
just fmt                        # format the tree in place
just lint                       # linters on every file
just test                       # fast behavior suites and hook tests
just check                      # format check, lint and unit tests
just check changed              # the same for what the branch changed
just integration                # full suite, needs Kitty on PATH
just check-fixture              # lint and evaluate the synthetic macOS host
just build-fixture              # build the synthetic macOS host without applying
```

[Checks and hooks](checks.md) lists every check, the parts the tiers take,
and the agent and Git hooks.

## Runtime tests

The macOS runtime tests need Safehouse, a disposable directory outside
`/tmp`, and an installed plugin directory containing LazyVim, mason.nvim, and
conform.nvim. Run them with synthetic data from a regular terminal.

```sh
PI_SANDBOX_TEST_ROOT=/absolute/path/to/disposable-test-root \
NVIM_TEST_PLUGINS=/absolute/path/to/existing/lazy/plugins just test-runtime
```

## Updates and rollback

```sh
just up <INPUT>...              # selected inputs, or omit names to update all the host uses
just generations
just rollback                   # previous nix-darwin system generation
just rollback-to <GENERATION>
just clean                      # delete generations older than 7 days, keep 3, then GC
```

Review `flake.lock` changes and run `just build` before switching. See the
update steps for [Rosetta](programs/linux-builders.md#update-the-rosetta-image),
[Neovim nightly](programs/neovim.md#change-or-update-nightly), and
[Rex](programs/rex.md#update).

Manage mise tools separately from Nix. See
[tool ownership](design/tool-ownership.md).

```sh
mise -C ~ install
mise prune --dry-run
```

## Homebrew app data

Activation uninstalls undeclared Homebrew packages and preserves their app
data. Back up data before using `brew uninstall --cask --zap --force CASK_NAME`.
A zap can also remove shared files.

## Backups and Spotlight

Time Machine excludes the Nix store, VM disks, the Home Manager XDG cache
directory (usually `~/.cache`), and rebuildable dependency caches such as the
Go module cache, the aube and pnpm stores, Cursor agent versions and Steam
game installs. Activation registers exclusions for paths that exist. Check
the current status with
`tmutil isexcluded /nix "${XDG_CACHE_HOME:-$HOME/.cache}"`.

Activation disables Spotlight indexing on a separately mounted `/nix` volume
if indexing is enabled. See
[agent session archives](agents/sessions.md#session-history).
