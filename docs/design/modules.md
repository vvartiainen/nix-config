# Modules and dotfiles

Compose the machine in `nix/hosts/mbp/` using
[private host data](host-data.md). It lists every nix-darwin module.

| Directory                          | Holds                                                                                                                                      |
| ---------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------ |
| `nix/modules/darwin/`              | System modules; one program each in `programs/`                                                                                            |
| `nix/modules/home/programs/`       | Home Manager program modules; macOS-only ones in `darwin/`                                                                                 |
| `nix/modules/home/programs/ai/`    | Agent [clients](../../nix/modules/home/programs/ai/clients/) and what they share: permissions, sandbox, forge login, hooks, MCP and skills |
| `nix/lib/`                         | Helpers that both module trees use                                                                                                         |
| `nix/packages/`, `nix/validation/` | Packages the flake exports; the config validator and test runner                                                                           |

- Keep individual program modules importable: import helpers explicitly.
- Read [agent boundaries](agent-boundaries.md) before changing what `ai/`
  modules share.
- A program is `name.nix`, with its own files in `name/`. Under `ai/`, a
  directory's entry is `default.nix`, unless it holds several modules, as
  `clients/claude/` and `config/` do.
- What several agent clients use belongs beside `clients/`, not in one of them.

Declare Homebrew packages in the [bundle](../../nix/modules/darwin/homebrew.nix)
or the program's module. Keep local upstream patches in
[`patches/`](../../patches/README.md).

## Dotfiles

Edit existing live-linked config files in `dotfiles/` and reload the app.
Stage new files and switch to create their links. Neovim nightly's config is
built into the store. See [Neovim](../programs/neovim.md).
