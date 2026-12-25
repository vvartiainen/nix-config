# Agent quotas, status and history

## Quotas

A [global shortcut](../keybindings.md#global-shortcuts) opens CodexBar (must
be running). Codex and Claude Code must be signed in. Set
**Providers → Codex → Usage source → CLI**, because Codex keeps its login in
the Keychain. If CodexBar keeps asking for Claude credentials, set
**Providers → Claude → Usage source → CLI**.

## Status in the terminal

Kitty tab labels show the repository or `repository:worktree`; manual names
win. Codex, Claude Code and Copilot report working and waiting status
themselves.

## Session history

Sessions of all six CLIs are copied hourly into
`~/.local/share/agent-transcripts/<host>/`. Uploads to the homelab start once
`~/.config/agent-transcripts/upload-host` names the host. They sign in with the
SSH key `~/.ssh/agent-transcripts`.

```sh
agent-transcripts-archive              # sync now
agent-transcripts-upload --dry-run     # preview the homelab upload
agent-transcripts-upload               # upload now
agentsview serve                       # local search and analytics
```

Errors are in `~/Library/Logs/agent-transcripts-archive.log` and
`agent-transcripts-upload.log`. The knowledge base covers
[upload setup, what is kept and local search of the archive](https://git.lab.vartiainen.io/ville/knowledge/src/branch/main/nix-config/agent-transcripts.md).

## Audit

`agent-audit` writes a Markdown report of what Claude, Codex and Pi changed. It
only reads files. Start with its **Attention** section.

```sh
agent-audit                        # last day, to stdout
agent-audit --since 12h            # also 30m, 2w or an ISO time
agent-audit --details -o audit.md  # with commands run outside the sandbox
```
