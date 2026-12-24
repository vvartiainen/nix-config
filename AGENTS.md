# nix-config

Declarative macOS configuration using Nix, nix-darwin and Home Manager.

## Working in this repo

- Keep program modules independently importable under
  `nix/modules/home/programs/` or `nix/modules/darwin/programs/`. Use host
  files for composition and host facts.
- Update `flake.lock` for intentional input changes. Keep real host identity,
  private modules and credentials outside this repository.
- Update the relevant page in `docs/programs/` or `docs/agents/` when setup
  or usage changes. Keep these docs to setup, everyday use and rules someone
  would otherwise break. Put background, decisions, edge cases and rare
  procedures in the knowledge base (`ville/knowledge`, under `nix-config/`).

## Validation commands (no apply)

- Documentation-only changes: review the diff and run `git diff --check`.
- Development checks load their pinned Nix tools, activate the tracked Git
  hooks and install TypeScript dependencies automatically. Run any other
  pinned tool that is missing from `PATH` with `scripts/dev-shell.sh COMMAND`.
- Run `just check` after a change: format (treefmt, which rewrites
  unformatted files and then fails), lint and the fast behavior tests.
  `just check changed` runs what the Stop hook runs. Use `just fmt [PATH]...`,
  `just lint [config|repo|FILE]...` and `just test [config|repo]...` while
  iterating. [Checks and hooks](docs/checks.md) lists every check, hook and
  heavier suite.
- For directly linked dotfiles and scripts, run targeted syntax or behavior
  checks. For Nix module changes, stage new files and run `just check-fixture`
  (Statix and system derivation evaluation). For changes to packages,
  dependencies, activation or build behavior, also run `just build-fixture`.
- Both fixture recipes use synthetic host data.
  For direct system evaluation or builds, use the
  [tracked host fixture](nix/fixtures/host/default.nix) with
  `--override-input host "path:$PWD/nix/fixtures/host"`. Run private host
  validation, `just init-host` or system applies only when the user asks.
- Follow [agent permissions](docs/agents/permissions.md) for the active
  session. If the Nix daemon is unavailable, run the checks that work without
  it and report the fixture steps that remain. Run host runtime tests
  (`just test-runtime`) through the normal approval flow, with synthetic
  test credentials and sockets.
