# nix-config

Declarative macOS configuration using Nix, nix-darwin and Home Manager.

## Working in this repo

- Keep program modules independently importable under
  `nix/modules/home/programs/` or `nix/modules/darwin/programs/`. Use host
  files for composition and host facts.
- Update `flake.lock` for intentional input changes. Keep real host identity,
  private modules and credentials outside this repository.
- Update the relevant page in `docs/programs/` or `docs/agents/` when setup
  or usage changes. Use `docs/design/` for rationale and `docs/runbooks/`
  for infrequent procedures.

## Validation commands (no apply)

- Documentation-only changes: review the diff and run `git diff --check`.
- Development checks load their pinned Nix tools automatically. `just setup`
  verifies the installed hooks without applying the system.
- Run `just lint` for changed files and `just lint --tests` for code changes.
  Use `just lint --base <revision>` to include committed changes. Formatting
  checks are opt-in with `--format`. The agent hooks and the Git pre-commit
  hook lint and scan for secrets but never run tests. See
  [maintenance](docs/maintenance.md#repository-checks) for larger suites.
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
  (`just test-integration`) through the normal approval flow, with synthetic
  test credentials and sockets.
