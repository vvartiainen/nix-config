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

## Development shell

With Git, Nix flakes and Just installed, run `just setup` in a new worktree
to load the pinned tools and verify the installed Git and agent checkers.
Home Manager installs them for the configured checkout and its worktrees.
Setup reports a missing or custom hook without changing Git configuration.
A fresh clone can run the checks below before the first system switch.

`just lint`, `just test-fast` and `just check-fixture` enter the Nix development
shell automatically and reuse it in the same worktree. The packaged suites
use `nix run` directly. Host administration recipes keep the caller's
environment. For editor integration, run `direnv allow` and start Neovim
from the checkout so Pyright can find the development dependencies.

## Repository checks

```sh
just lint                      # staged, unstaged, and untracked files
just lint --base HEAD~1        # include changes in the last commit
just lint --all                 # all owned files
just lint --format              # include formatting checks
just lint --tests               # include fast tests after code changes
just test-fast                  # synthetic behavior tests, needs Python and Node
just test                       # full suite, needs Kitty on PATH
just check-fixture              # lint and evaluate the synthetic macOS host
just build-fixture              # build the synthetic macOS host without applying
```

Lint checks local Markdown links and scans the selected files for secrets.

`nix-config-check` (`nix/validation/check-repository.py`) runs every check:
`just lint`, the Git pre-commit hook and the agent hooks. Switch installs it
in the user profile and the pre-commit hook in the Nix store, and points this
checkout's `core.hooksPath` at that hook. The hook lints the staged files and
scans the staged changes for secrets.

The agent hooks are project config in this repository:
`.claude/settings.json`, `.codex/hooks.json` and
`.github/hooks/nix-config.json`. They format and lint edits and check changes
when a turn ends. Each calls the installed checker, so an edited copy in the
checkout runs only after a switch. No client may write any project hook file
in any repository (`projectHooks` in
[filesystem-permissions.nix](../nix/modules/home/programs/ai/shared/permissions/filesystem-permissions.nix)),
because Claude and Codex run these hooks outside their sandboxes. Codex asks
to review each new or changed hook once, in `/hooks`. Hooks never run the
behavior tests, which execute files agents can edit. See
[repository instructions](../AGENTS.md#validation-commands-no-apply) for the
checks to run before submitting changes.

The macOS runtime tests need Safehouse, a disposable directory outside
`/tmp`, and an installed plugin directory containing LazyVim, mason.nvim, and
conform.nvim. Run them with synthetic data from a regular terminal.

```sh
PI_SANDBOX_TEST_ROOT=/absolute/path/to/disposable-test-root \
NVIM_TEST_PLUGINS=/absolute/path/to/existing/lazy/plugins just test-integration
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
