# nix-config

Declarative macOS configuration with Nix, nix-darwin and Home Manager.
Read [modules and dotfiles](docs/design/modules.md) for the layout and
[agent boundaries](docs/design/agent-boundaries.md) before you change agent
permissions, sandboxes, hooks or clients.

## Rules

- Keep program modules independently importable under
  `nix/modules/home/programs/` or `nix/modules/darwin/programs/`. Host files
  hold composition and host facts only.
- Keep real host identity, private modules and credentials outside this
  repository. See [host data](docs/design/host-data.md).
- Change `flake.lock` only for intentional input updates.
- Run private host validation, `just init-host`, `just switch` and other
  system applies only when the user asks.

## Comments and documentation

Do not add comments by default. Clear names and small functions explain the
code. Be just as critical of new documentation.

- Comment only cryptic code that a reader would otherwise break, or the
  contract of an interface that other files use. Use one or two lines in the
  present tense.
- Never write comments that restate the code, label sections, or record
  history, decisions, rejected options or past bugs.
- Delete comments and docs that your change makes wrong or redundant.
- Put background, decisions, edge cases, troubleshooting and rare procedures
  in the knowledge base (`ville/knowledge`, under `nix-config/`), not here. If
  you cannot write there, give the text to the user in your report.
- `docs/` holds only setup, everyday use, architecture, interfaces and
  boundaries. Update the existing page when your change alters one of these.
  Do not add decision records or a new page when an existing one fits.

## Validation commands (no apply)

| Change                                        | Run                                     |
| --------------------------------------------- | --------------------------------------- |
| Code or configuration                         | `just check`                            |
| Documentation only                            | `just lint repo` and `git diff --check` |
| Nix modules                                   | also `just check-fixture`               |
| Packages, dependencies, activation or builds  | also `just build-fixture`               |
| Agent permissions, sandbox or config schemas  | also `just integration`                 |
| Safehouse launcher or Neovim runtime behavior | also `just test-runtime`                |

- `just check` formats files in place and then fails if it changed any. Review
  the diff and run it again.
- Stage new files before you evaluate the flake; Git flakes ignore untracked
  files.
- The fixture recipes use [synthetic host data](nix/fixtures/host/default.nix).
  Pass `--override-input host "path:$PWD/nix/fixtures/host"` to raw `nix`
  commands.
- Run a pinned tool that is missing from `PATH` with
  `scripts/dev-shell.sh COMMAND`.
- If the Nix daemon is unavailable, run the other checks and report the
  fixture steps that remain.
- Run `just test-runtime` through the normal approval flow, with synthetic
  credentials and sockets.

[Checks and hooks](docs/checks.md) covers each check in detail.
