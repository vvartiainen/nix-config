# Agent comparison

| Client | When to use it | Shell permissions |
| --- | --- | --- |
| Claude Code | Routine repository work, including fetches, pulls and read-only forge views | Sandboxed Bash with [internet access](permissions.md#network) and per-command approvals |
| Codex in the terminal | Repository work with a Codex model | Sandboxed commands with per-command approvals. Start from zsh for [linked worktree access](permissions.md#worktrees) |
| Codex in T3 Code | T3 threads using a Codex model | [Managed per-turn sandbox](permissions.md#t3-code-permission-modes) |
| Copilot CLI | Copilot models | Sandboxed commands with prefix allow rules for [routine work](permissions.md#routine-shell-commands). Run `copilot` from zsh to load the command rules. Forge views that need host credentials may require approval. Use Agent Hub for Forgejo reads. Host terminal access and SSH are unavailable ([limits](permissions.md#copilot-limits)) |
| Antigravity CLI | Gemini models, in the terminal or T3 Code | Seatbelt sandbox with internet access; reviewed and host commands ask. Some path rules cover only the workspace root ([limits](permissions.md#antigravity-limits)). Agent Hub records sessions and commands, without a session end |
| Pi | Work that can stay within a process-wide sandbox | Safehouse confines Pi and its extensions, MCP servers and subprocesses. Nix builds use the daemon socket. `pi-rex` adds the Rex socket for sessions that need it |
| OpenCode | OpenCode models, in a terminal or T3 Code | Safehouse confines OpenCode as it does Pi. [Policies](permissions.md#opencode) deny and review commands in every T3 mode |

For commands, credentials and troubleshooting, see
[agent permissions](permissions.md).
