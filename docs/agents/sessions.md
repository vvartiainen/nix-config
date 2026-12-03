# Agent quotas, status and history

## Quotas

A [global shortcut](../keybindings.md#global-shortcuts) opens CodexBar (must
be running). Codex and Claude Code must be signed in. If CodexBar keeps asking for Claude credentials, set
**Providers → Claude → Usage source → CLI**.

## Status in the terminal

Kitty tab labels show the repository or `repository:worktree`; manual names
win. Codex, Claude Code and Copilot report working and waiting status
themselves.

## Session history

Claude, Codex, Copilot and Pi JSONL sessions are copied hourly into
`~/.local/share/agent-transcripts/<host>/`. The archive keeps files deleted
at the source.

```sh
agent-transcripts-archive              # sync now
agent-transcripts-upload --dry-run     # preview the homelab upload
agent-transcripts-upload               # upload now
agentsview serve                       # local search and analytics
```

Open the URL printed by `agentsview serve` (by default, `http://127.0.0.1:8080`).
To include archived copies in local search, add the archive directory to the
provider's `dirs` in `~/.agentsview/config.toml`. Keep the live directories
in the list because `dirs` replaces the defaults. For example, for Codex,
replace `your-user` and `my-mac` with your user name and the archive's host
directory name.

```toml
[agents.codex]
dirs = [
  "/Users/your-user/.codex/sessions",
  "/Users/your-user/.codex/archived_sessions",
  "/Users/your-user/.local/share/agent-transcripts/my-mac/codex",
]
```

Restart the server to pick up the change. Other providers use the same
`dirs` setting under their own table.
[AgentsView session discovery](https://www.agentsview.io/docs/configuration/#multiple-directories)

After [setup](../runbooks/agent-transcript-uploads.md), uploads send Claude,
Codex and Pi sessions hourly. Copilot sessions stay in the local archive.
Uploads preserve remote files and skip unreachable servers. Check
`~/Library/Logs/agent-transcripts-archive.log` and
`~/Library/Logs/agent-transcripts-upload.log` for errors.

## Audit

`agent-audit` writes a Markdown report of what Claude, Codex and Pi changed.
It reads the live session transcripts and scans `~/prog`, the T3 and Codex
worktrees and the user tool install directories. It reads files only.

```sh
agent-audit                        # last day, to stdout
agent-audit --since 12h            # also 30m, 2w or an ISO time
agent-audit --details -o audit.md  # with commands run outside the sandbox
```

**Attention** lists what to check first: new entries in install directories
that no transcript command explains, edits outside the code roots and scratch
space, Git config keys that run programs, and changed Git hooks. The other
sections list packages installed or run, Claude commands with the sandbox
disabled and Codex escalation requests (not routine host forge and fetch runs),
commits, uncommitted changes and dependency file changes per repository, and
each session's activity.

The report matches changes to what agents asked to run; it can't tell which
process made a change. It misses Copilot sessions and changes in directories
it doesn't scan.
