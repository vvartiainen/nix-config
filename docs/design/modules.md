# Modules and dotfiles

## Composition

`nix/hosts/mbp/` imports the Darwin modules used by this setup and sets host
facts from [host data](host-data.md). Program configuration
lives under `nix/modules/home/programs/` or `nix/modules/darwin/programs/`.
The MacBook host opts into `nix/modules/home/programs/darwin/` for macOS-only
Home Manager configuration. Existing imports from `nix/modules/darwin/programs/`
still resolve for modules moved to Home Manager.
Homebrew packages and casks live in
[homebrew.nix](../../nix/modules/darwin/homebrew.nix) or the program module.
AI tools are grouped under `nix/modules/home/programs/ai/` into clients,
agent tools, hooks and shared tooling. Under `ai/shared/`, the permission
policy, skill configuration, and tools with runtime files each have their
own directories.

Scripts and package definitions that belong to one module live in a
sibling directory named after it, such as `skhd/` next to `skhd.nix`. The
module itself stays at `<name>.nix`, so imports by path keep working.
Local upstream patches live in [`patches/`](../../patches/README.md).

Keep each program module importable on its own. Other flakes, such as private
workstations or agent sandboxes, import single modules instead of the whole
workstation configuration; the [README](../../README.md#repository-layout) has
an example.

## Dotfiles

App configs live in `dotfiles/` and are linked per file with
`mkOutOfStoreSymlink` to the checkout at `repoRoot`, so edits apply without a
rebuild and `~/.config/<app>` stays writable. A new dotfile needs `git add`
and a rebuild before it gets a link; gitignored files are skipped.

Neovim nightly is the exception: its configuration and plugins are built into
the store, while the default editor uses the live links; see
[Neovim](../programs/neovim.md).
