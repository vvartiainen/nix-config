# Agent comparison

| Client | When to use it | Shell permissions |
| --- | --- | --- |
| Claude Code | Routine repository work, including fetches, pulls and read-only forge views | Sandboxed Bash with a [host allowlist](permissions.md#network) and per-command approvals |
| Codex in the terminal | Repository work that needs internet access beyond the shared host allowlist | Sandboxed commands with per-command approvals. Start from zsh for [linked worktree access](permissions.md#worktrees) |
| Codex in T3 Code | T3 threads using a Codex model | [Managed per-turn sandbox](permissions.md#t3-code-permission-modes) |
| Copilot CLI | Copilot models | Sandboxed commands with prefix allow rules for [routine work](permissions.md#routine-shell-commands). Run `copilot` from zsh to load the command rules. Forge views that need host credentials may require approval |
| Pi | Work that can stay within a process-wide sandbox | Safehouse confines Pi and its extensions, MCP servers and subprocesses. Nix builds use the daemon socket; host control such as Rex stays blocked |

For commands, credentials and troubleshooting, see
[agent permissions](permissions.md).
