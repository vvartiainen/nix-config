# Checks and hooks

From a Git checkout with Nix flakes available, `just fmt`, `just lint`,
`just test`, `just check` and the hook recipes run in the pinned Nix
development shell (`nix/dev-shell.nix`) and reuse an active shell for the
same worktree. Interactive `nix develop` and direnv are optional. Host
administration recipes keep the caller's environment. `just setup`
activates the tracked Git hooks and runs `pnpm install --frozen-lockfile`.
Run it once per worktree and again after dependency changes. The first
install needs registry access unless the packages are already cached.
Type checking uses the ignored root `node_modules/` and runs offline. Shell entry starts no services and applies
nothing.

## Tiers

| Tier | Command | Script | Needs | Who runs it |
| --- | --- | --- | --- | --- |
| Format | `just fmt [PATH]...` | `treefmt`, configured in `treefmt.toml` | Nothing | The edit hook, for the edited file; a person or agent |
| Lint | `just lint [PART\|FILE]...` | `scripts/lint.sh` | Nothing | The same |
| Unit tests | `just test [PART]...` | `scripts/unit.sh` | Nothing | A person or agent while iterating |
| TypeScript | `just typecheck` | `tsc --noEmit` on both Vicinae extensions with strict checks | Nothing | After TypeScript changes |
| The four above | `just check [PART]...` | `scripts/check.sh`: format, lint, type checking for `config`, unit tests; works offline in an agent sandbox | Nothing | A person or agent after an edit |
| The three above | `just check changed` | The same for the parts the branch changed (see [Hooks](#hooks)) | Nothing | The Stop hook, behind its cache; by hand in clients without hooks |
| Integration | `just integration` | `nix run .#test-repository -- --full`: the unit suites plus the schema, policy and Kitty runtime suites, with the synthetic host and the agent VM's configuration evaluated for the Mac | Nix, Kitty on PATH | A person or agent, before a pull request |
| Runtime | `just test-runtime` | `nix run .#test-repository -- --integration`: Safehouse and Neovim runtime tests (see [maintenance](maintenance.md#runtime-tests)) | macOS, Safehouse, synthetic test paths | A person, through the normal approval flow |
| Evaluation | `just check-fixture` | `statix`, then the synthetic host's system and agent VM derivations | Nix | A person or agent, after a Nix module change |
| Build | `just build-fixture` | The synthetic host's system, built without applying | Nix | The same, after a change to packages, dependencies, activation or builds |

The format tier is [treefmt](https://treefmt.com): `treefmt.toml` maps Nix
files to `nixfmt`, Python to `ruff format` (`ruff.toml`), Lua to `stylua`
(Neovim's files read `dotfiles/nvim/stylua.toml`), JavaScript and
TypeScript to `oxfmt` (`.oxfmtrc.jsonc`) and shell scripts to
`shfmt -i 2`. zsh has no formatter. A shell script without an extension is
formatted only when `treefmt.toml` names it. The vendored Yazi flavours and
plugins are excluded. treefmt takes files and directories, not parts, and
covers untracked files. It has no read-only mode: in `just check` it formats
the whole tree in place and fails if that changed a file, so the next run
passes. Its cache, under `~/.cache/treefmt`, skips files that did not
change.

For lint and unit tests a part is `config` or `repo`; without one a tier
takes both. `config` is the configuration this repository deploys and its
tests: `dotfiles/`, `nix/`, `tests/`, `flake.nix` and `flake.lock`. `repo`
is everything else: the tooling in `scripts/`, the documentation and the
repository-wide checks. Each tier runs everything it selected and then
fails, so one run shows every failure. `scripts/lib.sh` holds what they
share. A missing tool fails the part.

| Part | Lint | Unit tests |
| --- | --- | --- |
| `config` | The file linters below on the part's files | `scripts/behavior-tests.py`: the fast suites under `tests/`, with synthetic data |
| `repo` | The file linters on the part's files; `git diff --check` on what the branch changed, untracked files included; betterleaks on the changed files | `scripts/test-hooks.sh`: the Git and agent hooks |

The file linters cover tracked and untracked files, except the vendored
Yazi files, symbolic links, keys and environment files:

| Files | Linters |
| --- | --- |
| `*.nix` | `statix check`, `deadnix --fail` |
| `*.py` | `ruff check` |
| `*.lua` | `luajit -b` (syntax) |
| `*.js`, `*.mjs`, `*.cjs` | `node --check`, `oxlint --deny-warnings` |
| `*.ts`, `*.tsx`, `*.mts`, `*.cts` | `oxlint --deny-warnings` (`.oxlintrc.jsonc`, with the React plugin) |
| `*.json`, `*.toml` | Python's parsers |
| `*.yaml`, `*.yml` | `yamllint` with duplicate keys enabled |
| `*.md` | `lychee --offline`: relative links and anchors |
| zsh scripts | `zsh -n` |
| Other shell scripts | `sh -n` (or bash's), `shellcheck -x` (`.shellcheckrc` makes every caller follow `source=` directives) |

A shell script is recognised by a `# shellcheck shell=` directive or a
shebang on its first line, else by its `.sh`, `.bash` or `.zsh` extension.
`git diff --check` reports only its `file:line: problem` lines: the source
line it would echo may hold a secret, and the hooks send the output to an
agent.

## Hooks

| Hook | Script | Runs |
| --- | --- | --- |
| edit | `scripts/agent-edit-hook.sh` (`just agent-edit`) | `treefmt FILE`, then `scripts/lint.sh FILE` |
| Stop | `scripts/agent-stop-hook.sh` (`just agent-stop`) | `scripts/check.sh changed` |
| pre-commit | `scripts/git-hooks/pre-commit` (`just pre-commit`) | `git diff --cached --check`, the staged betterleaks scan, and `scripts/lint.sh` on the staged files in a copy of the index |

| `just check changed` selects | When the branch changed |
| --- | --- |
| part `config`, lint, type checking and unit tests | anything under `dotfiles/` (except the vendored Yazi files), `nix/` or `tests/`, or `flake.nix`, `flake.lock`, `justfile`, `ruff.toml`, `package.json`, `pnpm-lock.yaml`, `pnpm-workspace.yaml`, `tsconfig.json` or `scripts/behavior-tests.py` |
| part `repo`, lint only | always: it is fast, and its unit tier, the hook tests, runs the Stop hook itself |

A Stop with the same fingerprint as the last passing one skips checks; the
fingerprint is in the worktree's own Git directory. Otherwise
`scripts/check.sh changed` checks changes since the merge base with
`origin/main`, including untracked files. Without a merge base it uses
HEAD. A failure sends the output back for one corrective turn; a second
failure only reports. The hooks need Just and Nix on PATH and access to the
Nix cache and daemon.

`.claude/settings.json`, `.codex/hooks.json` and
`.github/hooks/nix-config.json` call `just agent-edit` and
`just agent-stop` from the checkout's root. Agents may not write project
hook files (`projectHooks` in
[filesystem-permissions.nix](../nix/modules/home/programs/ai/shared/permissions/filesystem-permissions.nix)),
because Claude and Codex run these hooks outside their sandboxes. Codex
asks to review each new or changed hook once, in `/hooks`.

Every worktree runs its own copy of the scripts: `just` and the hooks start
from the worktree's root, and the dev shell is entered per worktree. The dev
shell sets the clone's relative `core.hooksPath` to `scripts/git-hooks`,
which Git resolves in the worktree that commits. Another path is preserved
and reported. `scripts/test-hooks.sh` checks this with a second worktree.
Use `git config --show-origin --get core.hooksPath` to inspect conflicts.
