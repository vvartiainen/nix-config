# Modules and dotfiles

Compose the machine in `nix/hosts/mbp/` using
[private host data](host-data.md). Put reusable Home Manager program modules
under `nix/modules/home/programs/`, macOS-only Home Manager modules in its
`darwin/` subdirectory, and nix-darwin modules in `nix/modules/darwin/`.
Keep individual program modules importable.

Declare Homebrew packages in the [bundle](../../nix/modules/darwin/homebrew.nix)
or the program's module. Keep local upstream patches in
[`patches/`](../../patches/README.md).

## Dotfiles

Edit existing live-linked config files in `dotfiles/` and reload the app.
Stage new files and switch to create their links. Neovim nightly's config is
built into the store. See [Neovim](../programs/neovim.md).
