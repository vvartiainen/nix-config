# Checks and hooks

New worktrees need no setup or direnv. The first recipe that loads the Nix
shell activates the tracked Git hooks, and `pnpm run` installs missing or
outdated TypeScript dependencies. The first install needs registry access
unless the packages are cached. `just setup` does both ahead of time, and the
start hook and T3 Code's **Set up worktree** script run it for agents.

Run any other pinned tool with `scripts/dev-shell.sh COMMAND`. It records the
shell in `~/.cache/nix-config/dev-shell`, so all worktrees share one evaluation
until the shell's Nix files change.

You need Git, Just, Nix flakes and access to the daemon. The fast checks,
hooks and `just check-fixture` load the [pinned Nix shell](../nix/dev-shell.nix).
Integration, runtime tests and fixture builds call Nix directly.
Host administration recipes use your own shell environment.

## Tiers

Run `just check` after edits. It formats the whole tree in place, including
untracked files. If formatting changes a file, review the diff and rerun.
Lint, type checking and unit tests run even if an earlier check fails.

| Command                     | What it checks                                                                                       |
| --------------------------- | ---------------------------------------------------------------------------------------------------- |
| `just fmt [PATH]...`        | Format files or directories with [treefmt](../treefmt.toml).                                         |
| `just lint [PART\|FILE]...` | Run [file linters](../scripts/lint.sh), including offline Markdown links and anchors.                |
| `just typecheck`            | Check both Vicinae extensions with `tsc --noEmit`.                                                   |
| `just test [PART]...`       | Run fast behavior tests and hook tests.                                                              |
| `just check [PART]...`      | Format the tree, lint and test selected parts offline. Type-check when `config` is included.         |
| `just check changed`        | Run the [Stop hook checks](#hooks) for this branch.                                                  |
| `just check-fixture`        | After Nix module edits, run Statix and evaluate the synthetic Mac.                                   |
| `just build-fixture`        | After package, dependency, activation or build changes, build the synthetic Mac without applying.    |
| `just integration`          | Before a PR, run the unit, schema, policy and Kitty suites with the fixture. Requires Kitty on PATH. |
| `just test-runtime`         | Run [Safehouse and Neovim tests](maintenance.md#runtime-tests) on macOS with synthetic data.         |

Omit `PART` to check both parts.

- `config` covers `dotfiles/`, `nix/`, `tests/`, `flake.nix` and `flake.lock`.
  It includes TypeScript checks and [behavior tests](../scripts/behavior-tests.py).
- `repo` covers everything else. It adds [hook tests](../scripts/test-hooks.sh),
  `git diff --check` and a betterleaks scan of branch changes, including
  untracked files. Diff diagnostics omit source lines to keep secrets out of
  agent messages.

Oxfmt formats Markdown as well as JavaScript and TypeScript. It aligns tables
and keeps your prose line breaks.

Formatting and linting skip vendored Yazi files. Linting also skips symlinks,
keys and environment files. For extensionless shell scripts, use a shebang or
a `# shellcheck shell=` directive and list the file in `treefmt.toml`.

## Hooks

| Hook       | Script                                             | Runs                                                                                                                                     |
| ---------- | -------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------- |
| start      | `scripts/agent-start-hook.sh` (`just agent-start`) | `just setup`                                                                                                                             |
| edit       | `scripts/agent-edit-hook.sh` (`just agent-edit`)   | `treefmt FILE`, then `scripts/lint.sh FILE`                                                                                              |
| Stop       | `scripts/agent-stop-hook.sh` (`just agent-stop`)   | `scripts/check.sh changed`                                                                                                               |
| pre-commit | `scripts/git-hooks/pre-commit` (`just pre-commit`) | `git diff --cached --check`, the staged betterleaks scan, and `scripts/lint.sh` and `treefmt` on the staged files in a copy of the index |

All six CLIs run the start, edit and Stop hooks. [.claude/settings.json](../.claude/settings.json)
declares them. Copilot reads that file itself. After changing it, run
[`convert-claude-hooks`](agents/config.md#convert-project-hooks) to write the
files for Codex, Pi, OpenCode and Antigravity.

- [agent-hook-lib.sh](../scripts/agent-hook-lib.sh) translates between the
  clients' JSON formats.
- Pi shows a failed edit check only to you. Its agent sees the problem when the
  Stop hook runs.
- Claude, Pi and OpenCode sessions have the pinned tools on `PATH`.

Review new or changed Codex hooks in `/hooks`. Clients can execute project
hooks on the host, and agents can [edit some of them](agents/permissions.md#files).

The Stop hook skips a previously passing worktree state. Otherwise it checks
changes since the merge base with `origin/main` (or HEAD if unavailable),
including untracked files. It always formats the tree and lints `repo`. Changes to
configuration, tests or their tooling also trigger `config` lint, type checks
and tests. See [check.sh](../scripts/check.sh) for the exact paths. Hook tests
run the Stop hook themselves, so they run only in the full or `repo` suite.
A failure gives the agent one chance to fix it. A second failure only reports.

If staged files need formatting, the pre-commit hook formats them in the
worktree and stops the commit. Review and stage the changes, then commit again.

Git resolves `scripts/git-hooks` in the committing worktree. If a custom
`core.hooksPath` is set, `just setup` reports it and stops before installing
dependencies. Check its source with `git config --show-origin --get core.hooksPath`.
If you keep it, make sure it runs `scripts/git-hooks/pre-commit` and install
dependencies with `pnpm install --frozen-lockfile`.
