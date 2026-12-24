# Agent quotas, status and history

## Quotas

A [global shortcut](../keybindings.md#global-shortcuts) opens CodexBar (must
be running). Codex and Claude Code must be signed in. Set
**Providers → Codex → Usage source → CLI**: Codex keeps its login in the
Keychain, so CodexBar's OAuth source finds no `~/.codex/auth.json` and reports
`No available fetch strategy for codex`. If CodexBar keeps asking for Claude
credentials, set **Providers → Claude → Usage source → CLI**.

## Status in the terminal

Kitty tab labels show the repository or `repository:worktree`; manual names
win. Codex, Claude Code and Copilot report working and waiting status
themselves.

## Session history

Claude, Codex, Copilot and Pi JSONL sessions, and the Antigravity CLI's
session files, are copied hourly into
`~/.local/share/agent-transcripts/<host>/`. The archive keeps files deleted
at the source. OpenCode and Antigravity keep sessions in SQLite databases;
the archive holds a snapshot of each, replaced when the database changes,
so a session deleted in the agent leaves the archive at the next change.
OpenCode's `auth.json` and Antigravity's settings are not copied.

Codex moves a session to the flat `~/.codex/archived_sessions/` when its
thread is archived, and may compress sessions older than a week to
`.jsonl.zst`. The archive keeps one plain copy of each session under
`codex/YYYY/MM/DD/`, by the date in its name, and never replaces a longer copy
with a shorter one. The log lists files with other names and files that cannot
be decompressed.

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

After [setup](../runbooks/agent-transcript-uploads.md), uploads send the
whole archive hourly, in the layout AgentsView reads for each agent. Sessions
that Antigravity runs for T3 Code under `~/.t3/userdata/providers/antigravity/`
are merged into `antigravity-cli` (session files only; settings and tokens stay
on the machine).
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

Start with **Attention** for unexplained tool installs, edits outside the
code roots, and changes to Git config or hooks. The report correlates changes
with transcripts. It cannot attribute a change to a specific process and
does not cover Copilot sessions.
