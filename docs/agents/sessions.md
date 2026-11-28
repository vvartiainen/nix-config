# Agent quotas, status and history

## Quotas

[Global shortcuts](../keybindings.md#global-shortcuts) open CodexBar (must be
running) or the Metrics dashboard. In Metrics, **Esc**, **Q** or **Cmd+W**
hides it, **R** refreshes and **Ctrl+D** stops it. Codex and Claude Code must
be signed in. If CodexBar keeps asking for Claude credentials, set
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
