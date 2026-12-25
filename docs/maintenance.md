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

Run `just check` after edits. See [Checks and hooks](checks.md) for
individual checks, fixture builds and prerequisites. For Pyright, run `direnv allow` and start Neovim from the
checkout.

## Runtime tests

The macOS runtime tests need `nvim` on `PATH`, a disposable directory outside
`/tmp`, and an installed lazy.nvim plugin directory with `lazy.nvim`,
`LazyVim`, `mason.nvim` and `conform.nvim`. Run them with synthetic data from a regular
terminal.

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

To free disk space, see [disk cleanup](https://git.lab.vartiainen.io/ville/knowledge/src/branch/main/nix-config/disk-cleanup.md).

Manage mise tools separately from Nix
([tool ownership](design/tool-ownership.md)).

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
game installs. It also excludes `~/Library/Developer`, which holds Xcode
archives. Activation registers exclusions for paths that exist. Check
the current status with
`tmutil isexcluded /nix "${XDG_CACHE_HOME:-$HOME/.cache}"`.

Activation disables Spotlight indexing on a separately mounted `/nix` volume
if indexing is enabled.
