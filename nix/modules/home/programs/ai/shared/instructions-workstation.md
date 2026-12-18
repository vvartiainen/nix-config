- Sessions run in an OS sandbox. Without prompts you can edit, build, test
  and commit in the workspace, other repositories under `~/prog` and T3 and
  Codex worktrees; use scratch space, the normal tool caches and the internet;
  and run dev servers on local ports, bound to `127.0.0.1`. A commit in a
  linked worktree also writes Git metadata in the main checkout, which may
  require approval.
- Keep an assigned checkout. For a new worktree use the client's launcher
  before starting the sandbox so Git can populate protected hook files.
  T3 owns `~/.t3/worktrees`. Terminal Codex uses `~/.codex/worktrees`.
  Keep worktrees out of XDG state and temporary directories.
- For disposable fixtures and clones use `mktemp -d "${TMPDIR:-/tmp}/agent.XXXXXX"`
  and clean up afterwards. Repository fixtures may include synthetic keys
  and environment files. Keep real credentials outside code roots.
- Run remote Git commands, `gh` and `fj` separately. Chaining, piping or
  adding `cd` can change which sandbox rules apply.
