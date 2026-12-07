# Agent comparison

| Client | When to use it | Shell permissions |
| --- | --- | --- |
| Claude Code | Routine repository work, including fetches, pulls and read-only forge views | Sandboxed Bash with [internet access](permissions.md#network) and per-command approvals |
| Codex in the terminal | Repository work with a Codex model | Sandboxed commands with per-command approvals. Start from zsh for [linked worktree access](permissions.md#worktrees) |
| Codex in T3 Code | T3 threads using a Codex model | [Managed per-turn sandbox](permissions.md#t3-code-permission-modes) |
| Copilot CLI | Copilot models | Sandboxed commands with prefix allow rules for [routine work](permissions.md#routine-shell-commands). Run `copilot` from zsh to load the command rules. Forge views that need host credentials may require approval. It has no ask rules, so reviewed commands ask only because nothing allows them, and `rex-read`, `rex-view`, `ssh` and Forgejo are unavailable ([limits](permissions.md#copilot-limits)) |
| Pi | Work that can stay within a process-wide sandbox | Safehouse confines Pi and its extensions, MCP servers and subprocesses. Nix builds use the daemon socket; `pi-rex` adds the Rex socket for read-only Rex commands and log views, and other host control asks |

For commands, credentials and troubleshooting, see
[agent permissions](permissions.md).
