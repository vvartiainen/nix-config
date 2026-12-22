# Agent configuration

[Client comparison](comparison.md) · [Permissions](permissions.md) ·
[Keybindings](keybindings.md) · [Quotas and session history](sessions.md)

## Where to make changes

Edit the [AI module](../../nix/modules/home/programs/ai/) for shared settings.

- Use [clients/](../../nix/modules/home/programs/ai/clients/) for one client
  and [defaults.nix](../../nix/modules/home/programs/ai/clients/defaults.nix)
  for startup models, effort and compaction.
- Edit the [global instructions](../../nix/modules/home/programs/ai/instructions/instructions.md)
  for all six CLIs. Set delegation preferences in [host data](#model-and-effort-policy).
- Change [permissions](../design/agent-permissions.md#one-policy-one-adapter-per-client),
  [hooks](../../nix/modules/home/programs/ai/hooks/) and
  [MCP servers](../../nix/modules/home/programs/ai/mcp/) at their source.
- For GitHub and Forgejo writes, [install agent tokens](../runbooks/forge-token.md).

## Convert project hooks

Home Manager installs `convert-claude-hooks` on Apple Silicon Macs.
Run it from the target repository root. Omit `--dry-run` to write the files.

```sh
convert-claude-hooks --dry-run
```

Rerun after changing `.claude/settings.json`. It overwrites the hooks for
OpenCode, Codex, Antigravity and Pi. Two clients need care, or their hooks run
twice:

- Copilot runs `.claude/settings.json` itself. Leave `.github/hooks` empty.
- For Pi, prefer [repo-checks.ts](../../.pi/extensions/repo-checks.ts), which also
  gives the agent feedback on edits. The converter skips Pi when it exists.

[Review hook changes before use](permissions.md#files).

Write hooks that every client can run:

- Use the matcher `Edit|Write|patch`. Codex and OpenCode can edit with patches.
- Only Claude and Copilot set `CLAUDE_PROJECT_DIR`. Use
  `sh -c '[ -z "$CLAUDE_PROJECT_DIR" ] || cd "$CLAUDE_PROJECT_DIR" && just RECIPE'`.
  Just finds the repository from any directory in it.
- Avoid `${`, which Rulesync breaks for OpenCode.
- Copilot and Antigravity accept feedback only as their own JSON.
  [agent-hook-lib.sh](../../scripts/agent-hook-lib.sh) handles both.

## Model and effort policy

Set `agentModelsMarkdown` in your [private host file](../design/host-data.md).
Home Manager inserts this table into the global instructions. It guides model
selection for delegated tasks. Changing it leaves client startup defaults
unchanged.

```nix
agentModelsMarkdown = ''
  | Role | Provider | Model ID | Effort |
  | --- | --- | --- | --- |
  | Research and mapping | Pi | `opencode-go/deepseek-v4.1-flash` | High |
  | Routine implementation | Pi | `opencode-go/deepseek-v4.1-flash` | High |
  | Routine implementation (alternative) | Antigravity | `gemini-helium` | High |
  | UI implementation | Codex | `gpt-6.3-astra` | Low |
  | UI implementation (alternative) | Claude | `claude-opus-5-6` | High |
  | Complex implementation | Claude | `claude-opus-5-6` | High |
  | Complex implementation (alternative) | Antigravity | `gemini-4-neon` | Medium |
'';
```

Include the roles you use for orchestration, implementation, and
testing. You can also load the table with `builtins.readFile ./agent-models.md`.

### OpenCode Go

Pi and OpenCode default to `opencode-go/deepseek-v4.1-flash`, billed to the
[OpenCode Go](https://opencode.ai) subscription. T3 Code's Pi favorite, commit
messages and thread titles use the same model. The defaults live in
[defaults.nix](../../nix/modules/home/programs/ai/clients/defaults.nix).

Each client keeps its own copy of the key. Create a key on opencode.ai, then
sign in once in each client after `just switch`:

- Pi: run `/login opencode-go` and paste the key. Pi stores it in
  `~/.pi/agent/auth.json`.
- OpenCode: run `opencode auth login` in your shell, choose **OpenCode Go**
  and paste the key. OpenCode stores it under `~/.local/share/opencode/`.

Instead of signing in, you can export `OPENCODE_API_KEY` in the environment
that starts the client. Both launchers pass it into Safehouse. Check with
`opencode models` that `opencode-go/` models are listed, and with `/model` in
Pi that the default is selected. `deepseek/deepseek-flash` still works with
`DEEPSEEK_API_KEY`.

## Skills, plugins, and project tools

Register `ville-skills` in Claude Code and Codex and install the plugins you
want. Activation refreshes both Git marketplaces. To refresh manually, run
`just update-agent-plugins` and start fresh sessions. Activation fetches
both over HTTPS with the [agent token](../runbooks/forge-token.md),
so it needs no SSH key. The manual recipe uses your own Git login.

All six Mac CLIs can read both plugin caches and both `ville-skills` plugin
trees. You can give a worker the absolute path from either client. For a
stable path across versions, use
`~/.claude/plugins/marketplaces/ville-skills/plugins/dev-workflow/`.
[Pi](../../nix/modules/home/programs/ai/skills/pi-skills.nix) reads skills
from the Claude Code checkout. To change which skills Pi loads, edit the
[reviewed skill list](../../nix/modules/home/programs/ai/skills/marketplace-skills.nix).
Invoke a skill with `$skill-name` in Codex or `/skill-name` in Claude Code.

### Agent Hub hooks

Enable `agentHub` in your host data to report sessions and shell commands.

Install `agent-hub@ville-skills` in Claude Code only. The other five clients
report without it, so remove a duplicate from Codex with
`codex plugin remove agent-hub@ville-skills`. Pi and OpenCode load the plugin's
files from Claude Code's marketplace checkout. Antigravity sessions stay idle
until pruned.

### Project checks and settings

Use `set -o pipefail` before piping check output. Claude, Antigravity
and OpenCode block pipelines that hide failures.

Keep personal OpenCode settings in `~/.config/opencode/opencode.json`.
Activation removes unmanaged global MCP entries.

### MCP servers

Restart clients after `just switch`. To sign in to GitHits, use `/mcp` in
Claude Code or Pi, `codex mcp login githits`, `opencode mcp auth githits`,
`/mcp auth githits` in Copilot CLI, or **Authenticate** in Antigravity's `/mcp`.

With `agentHub` on, the six Mac CLIs and Claude Desktop register
`agent-hub`, the gateway at `https://mcp.lab.vartiainen.io/mcp`. It exposes
tools as `<server>__<tool>` under this Mac's gateway policy. See the
[Forgejo runbook](../runbooks/forge-token.md) for a read check.

Keep the token in 1Password. Copy it into the Keychain on setup and after
each rotation.

```sh
security add-generic-password -U -s agent-hub-gateway -a "$USER" -w
```

Activation configures hosted mode in `~/.config/agent-hub/config.json`.
Check connectivity with `agentctl hub status`. Answer questions in the web
Inbox and run requested steps on the Mac with `agentctl step run ID`.
Hook failures go to `~/.local/state/agent-hub/hook-errors.log` and leave
the session running. Use `agentctl --db PATH` for the local database and TUI.

Put project-specific MCP servers in the client's project settings, such as
`.pi/mcp.json`. T3 Code supplies its own session tools separately.

## Codex credentials

MacBook Codex stores CLI and MCP logins in Keychain.

Activation does not migrate logins. If needed, run `codex login` and
`codex mcp login <server>` from a regular terminal. Restart T3 Code, start
a fresh thread and check [CodexBar's CLI usage source](sessions.md#quotas).
After verifying the new logins, remove obsolete Mac copies of
`~/.codex/auth.json` and `~/.codex/.credentials.json`.

## Browser and language tools

All six Mac CLIs and Claude Desktop register Playwright, `nixos` and the
`lsp-nix`, `lsp-python` and `lsp-typescript` servers locally. Copilot also
keeps its native LSP integration. Desktop uses the configured nix-config
checkout as its workspace. To use GitHits in Desktop, add
`https://mcp.githits.com` as a custom connector and sign in.

Start agents in the project or worktree so language tools find its settings.

### Agent browser service

Claude and Codex use a local browser on `127.0.0.1:39217` for
[Playwright tests](permissions.md#browsers-and-playwright). The first run
may download Chromium. Serve fixtures on `127.0.0.1` because the browser
cannot read project files. Any local process can drive this browser
without authentication. Playwright MCP uses its own browser.

## Global cleanup

Close the agent CLIs before switching and start fresh sessions afterward.
Activation clears unmanaged global CLI MCP registrations and backs up the files
it changes. Project MCP settings, skills, and plugins stay in place.

```sh
just cleanup-agent-config --dry-run
just cleanup-agent-config
```

The latest backup is under `~/.local/state/nix-config/agent-config-backup/`.

## Antigravity CLI

Run `agy login` for the terminal and sign in separately in T3's Antigravity
provider settings. Activation preserves saved “always allow” rules when
merging [settings](../../nix/modules/home/programs/ai/clients/antigravity/settings.nix).
Agent Hub hooks run outside the sandbox.

## T3 Code settings

Close T3 before switching. Activation merges the
[declared settings](../../nix/modules/home/programs/ai/clients/t3-code/t3-code.nix)
with T3's settings and keybindings. Change managed values in the module
and set project-specific overrides in T3.

- New threads default to [Auto](permissions.md#t3-code-permission-modes).
  New worktrees use the selected remote branch by default.
- Link pull requests to their threads for worktree cleanup. The global
  retention for settled worktrees is one day.
- The default merge method is **Rebase and merge**.
- New worktrees are cloned from a cache in the T3 home folder.
- Press both Shift keys to attach the current window to your draft. Grant
  Screen Recording and Accessibility in **Settings → SnapShots** first.

## Configuration validation

Run `just validate-agent-config` at the repository root to check installed
settings offline. `just check-host` includes this check. `just build` only
warns when it fails, since the next switch may fix the installed files.
Test changed models, commands and servers in a fresh session.

Antigravity publishes no hook schema. Update
[ours](../../nix/validation/antigravity-hooks.schema.json) when its
[hook format](https://antigravity.google/docs/hooks) changes.
