# Agent comparison

| Client                                           | What affects your workflow                                                               |
| ------------------------------------------------ | ---------------------------------------------------------------------------------------- |
| Claude Code                                      | [Publishing asks](permissions.md#git-and-the-forge) even in auto mode.                   |
| Terminal Codex                                   | Start from zsh for [linked worktrees](permissions.md#worktrees).                         |
| T3 Codex                                         | Commit in the thread's own worktree without approval.                                    |
| [Copilot CLI](permissions.md#copilot-limits)     | Start from zsh. Use Agent Hub for Forgejo reads. No host SSH.                            |
| [Antigravity](permissions.md#antigravity-limits) | Some host commands run without asking. Path rules have limited coverage.                 |
| [Pi](permissions.md#pi)                          | The whole client is sandboxed. Use a regular terminal for host commands.                 |
| [OpenCode](permissions.md#opencode)              | Review rules apply even in T3 Full access. Noninteractive runs refuse reviewed commands. |

See [blocked commands](permissions.md#diagnose-blocked-commands) for troubleshooting.
