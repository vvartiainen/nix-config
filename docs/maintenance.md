# Maintenance and validation

## Validate and apply

```sh
just check <HOSTNAME>      # lint, evaluate, validate installed agent config
just build <HOSTNAME>      # build and compare packages with the active system
just switch <HOSTNAME>     # apply
just switch <HOSTNAME> 1   # apply without Homebrew bundle
```

The package diff covers Nix packages. After applying, follow the reload
steps in the [keybindings guide](keybindings.md) and start fresh agent sessions
to load the validation hooks.

## Development shell

`direnv allow` loads the devShell from `.envrc`: `python3` with the libraries
the scripts and tests import, `just`, and the checker's tools, including
`betterleaks` and `lychee`. Entering it the first time sets `core.hooksPath`
to `nix/git-hooks`, which enables the pre-commit secret scan. Start Neovim from the
checkout so Pyright uses that interpreter. The shell links the pinned Kitty
sources to `.direnv/kitty-src` so Pyright resolves `kitty` and `kittens`
imports. Home Manager sets `PYTHONPYCACHEPREFIX` to keep `__pycache__` out of
source trees.

## Repository checks

```sh
just lint                      # staged, unstaged and untracked files
just lint --base HEAD~1         # also include changes in the last commit
just lint --all                 # audit all owned files
just lint --format              # also check formatting without writing files
just lint --tests               # also run fast behavior tests after code changes
just test-fast                  # all fast behavior tests, without Nix (needs python3 and node)
just test                       # full suite with pinned dependencies and Kitty on PATH
just check-fixture              # Statix and public fixture evaluation, no build
just build-fixture              # public fixture system build, no apply
```

### Test tiers

- Fast (`just test-fast`, also `just lint --tests`): unit suites with fakes and
  synthetic data, no Nix build, Kitty app or network. Runs on macOS and Linux.
- Full (`just test`): the fast suites plus schema, policy and Kitty runtime
  suites with pinned dependencies.
- Integration (`just test-integration`): macOS only, with the real Safehouse and
  Neovim runtimes.

Tests run on every platform. A test of macOS-only behavior (Seatbelt, the Rex
app, Launch Services) carries the
`@unittest.skipUnless(sys.platform == "darwin", "macOS: <feature>")` decorator
on its class or method. Portable logic gets portable tests, without hard-coded
`/bin/bash` or `/usr/bin` tool paths. The runner lists skipped tests with their
reasons after the suite output.

Formatting is opt-in while existing files have mixed styles. Missing tools
fail the check; before the first apply, run the packaged checker instead:

```sh
nix run .#check-repository --override-input host "path:$PWD/nix/fixtures/host" -- --all --tests
```

Every lint also scans for secrets with betterleaks: the history of branches,
remotes and tags (not other refs such as T3's checkpoint refs, which snapshot
untracked files and are never pushed), and the selected files as they are now.
It uses the stdlib regex engine, which works in the agent sandbox. The history
scan takes about a second here and shares the 45 second budget of the other
checks; a repository too large for it needs a narrower `--log-opts` range.

Changed Markdown files also get `lychee --offline`, which resolves local paths
and fragments without contacting any URL.

The dev shell also sets `core.hooksPath` to `nix/git-hooks` when it is unset
(it stays off where `.git/config` is read-only), which runs betterleaks on
staged changes before each commit. Outside the shell the hook starts
`nix develop` to find betterleaks.

The Stop hook blocks once on failures. After the corrective turn it checks
again; if checks still fail it does not block but returns a message telling the
agent to report the remaining failures, so a missing tool or a pre-existing
failure cannot loop. Copilot's `agentStop` honors only `decision` and `reason`
(see its [hooks reference](https://docs.github.com/en/copilot/reference/hooks-reference)),
so it has no way to show that message: after the retry, failures that remain
are not visible in Copilot. Run `just lint --tests` there.

A Stop that finds the tree unchanged since the last passing check (same HEAD,
base, branch, remote and tag tips, staged and unstaged diffs, and untracked
names and contents) returns immediately. The
stamp sits beside the hook's per-session state in the private per-user
directory under the temporary directory and is removed when the session ends.

Claude also runs `nix-config-check --hook edit` after each `Edit`, `MultiEdit`
or `Write` in this repository, including subagent edits. It formats the one
file with the repository's formatters (`nixfmt`, `ruff format`, `shfmt -i 2`,
`stylua`), then lints it with the same commands as `just lint` (without the history scan), and returns a
block decision with the output on failure. It skips files outside the
repository, ignored or vendored files and symlinks. Codex and Copilot only run
the Stop check: Codex's `PostToolUse` payload carries patch text, not a path.

macOS runtime suites run separately, outside the agent sandbox if it blocks
them:

```sh
# needs a disposable directory outside /tmp and a lazy.nvim plugin directory
# with LazyVim, mason.nvim and conform.nvim
PI_SANDBOX_TEST_ROOT=/absolute/path/to/disposable-test-root \
NVIM_TEST_PLUGINS=/absolute/path/to/existing/lazy/plugins just test-integration
```

## Updates and rollback

```sh
just up <INPUT>...             # selected inputs; omit names to update all
just generations
just rollback                  # previous nix-darwin system generation
just rollback-to <GENERATION>
just clean                     # remove generations older than 7 days (keep 3) and GC
```

Use `git diff -- flake.lock` to review updates in the checkout, then run
`just build` before switching. Some inputs have their own steps: [Rosetta image](programs/linux-builders.md#update-the-rosetta-image),
[Neovim nightly](programs/neovim.md#change-or-update-nightly) and
[Rex](programs/rex.md#update).

Nix never installs or prunes mise tools ([tool ownership](design/tool-ownership.md)).
Activation prints a reminder when mise inputs change:

```sh
mise -C ~ install
mise prune --dry-run           # review before running mise prune
```

## Homebrew app data

Activation uninstalls undeclared Homebrew packages but keeps their app data.
To delete it (back up first; zap can remove shared files):

```sh
brew uninstall --cask --zap --force CASK_NAME
```

## Backups and Spotlight

Time Machine excludes the Nix store, VM disks and rebuildable caches; check
with `tmutil isexcluded /nix`. Agent sessions are archived separately
([session history](agents/sessions.md#session-history)). Activation turns
off Spotlight indexing if `/nix` is mounted separately and indexing is enabled.
