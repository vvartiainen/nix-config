# Agent configuration

Claude Code, Codex, Copilot CLI, Pi, Antigravity CLI and OpenCode share the
[global instructions](../../nix/modules/home/programs/ai/shared/instructions.md).
Keep them applicable across projects.

[Client comparison](comparison.md) · [Permissions](permissions.md) ·
[Keybindings](keybindings.md) · [Quotas and session history](sessions.md)

## Convert project hooks

Home Manager installs `convert-claude-hooks` on Apple Silicon Macs.
Run it from the target repository root. Omit `--dry-run` to write the files.

```sh
convert-claude-hooks --dry-run
```

The command imports hooks from `.claude/settings.json` into a temporary
directory with [Rulesync](https://github.com/dyoshikawa/rulesync). It generates
`.pi/extensions/rulesync-hooks.ts`, `.opencode/plugins/rulesync-hooks.js`,
`.codex/hooks.json` and `.agents/hooks.json` (Antigravity CLI and IDE).
Rerun after changing Claude hooks. Review the diff for overwritten hooks and
check event payloads and blocking behavior in each client. The converter
does not port the scripts themselves or install global hooks.

## Model and effort policy

Set the role table in `agentModelsMarkdown` in your
[private host file](../design/host-data.md). Client startup defaults are set
separately in their modules.

```nix
agentModelsMarkdown = ''
  | Role | Provider | Model ID | Effort |
  | --- | --- | --- | --- |
  | Research and mapping | Pi | `opencode-go/deepseek-v4.1-flash` | High |
  | Routine implementation | Pi | `opencode-go/deepseek-v4.1-flash` | High |
  | UI and complex implementation | Claude | `claude-opus-5-5` | High |
'';
```

Include the roles you use for orchestration, implementation, and
testing. You can also load the table with `builtins.readFile ./agent-models.md`.

### OpenCode Go

Pi and OpenCode default to `opencode-go/deepseek-v4.1-flash`, billed to the
[OpenCode Go](https://opencode.ai) subscription. T3 Code's Pi favorite, commit
messages and thread titles use the same model. The defaults live in
[client-defaults.nix](../../nix/modules/home/programs/ai/shared/client-defaults.nix).
The agent VM keeps the DeepSeek API, which its proxy serves.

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
both over HTTPS with the [read-only agent token](../runbooks/forge-token.md),
so it needs no SSH key. The manual recipe uses your own Git login.

All six Mac CLIs can read both plugin caches and both `ville-skills` plugin
trees. You can give a worker the absolute path from either client. For a
stable path across versions, use
`~/.claude/plugins/marketplaces/ville-skills/plugins/dev-workflow/`.
Pi loads marketplace skills listed in
[pi-skills.nix](../../nix/modules/home/programs/ai/shared/skills/pi-skills.nix).
Invoke a skill with `$skill-name` in Codex or `/skill-name` in Claude Code.

### Agent Hub hooks

Enable `agentHub` in your host data to report sessions and shell commands.

| Client | Setup |
| --- | --- |
| Claude Code | Install `agent-hub@ville-skills`. The plugin runs the profile's `agentctl`. |
| Codex | [System hooks](../../nix/modules/darwin/programs/codex-agent-hub-hooks.nix) run without repeated trust prompts. Remove a duplicate plugin with `codex plugin remove agent-hub@ville-skills`. |
| Pi | The marketplace extension reports over `~/.agent-hub-hook.sock` via `AGENT_HUB_HOOK_SOCKET`. |
| OpenCode | The managed plugin adds session context and reports over `~/.agent-hub-opencode-hook.sock`. |
| Antigravity | Managed hooks report subagent commands on the parent session. Completed sessions stay idle until pruned because the CLI sends no end event. |

### Project checks and settings

A Claude and Antigravity PreToolUse hook,
[pipeline-status.py](../../nix/modules/home/programs/ai/hooks/pipeline-status.py),
denies pipelines such as `pytest | tail` that hide a check's exit status.
OpenCode runs the same script from a plugin in `~/.config/opencode/plugins/`,
beside your own plugins.

OpenCode keeps `~/.config/opencode/opencode.json` as your file, since it
rewrites it itself. Home Manager writes the managed MCP servers, permission
rules and policies to `home-manager.json` there, and the `opencode` launcher
loads that layer after your file. Activation removes MCP servers from your
file, as it does for the other clients.

### MCP servers

Restart clients after `just switch`. To sign in to GitHits, use `/mcp` in
Claude Code or Pi, `codex mcp login githits`, `opencode mcp auth githits`,
`/mcp auth githits` in Copilot CLI, or **Authenticate** in Antigravity's `/mcp`.

With `agentHub` on, the six Mac CLIs and Claude Desktop register
`agent-hub`, the gateway at `https://mcp.lab.vartiainen.io/mcp`. It exposes
tools as `<server>__<tool>` under this Mac's gateway policy. See the
[Forgejo runbook](../runbooks/forge-token.md) for a read check.

Claude Code and Codex run `agent-hub-gateway-headers` directly. Other clients
use a [local bridge](permissions.md#git-and-the-forge) on `~/.agent-hub-mcp.sock`.
It authenticates via the same helper and reconnects idle sessions without
giving clients the token.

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

On the MacBook, Codex stores CLI login and MCP OAuth tokens in the login
Keychain (`cli_auth_credentials_store = "keyring"` and
`mcp_oauth_credentials_store = "keyring"`). The agent VM keeps file storage
because its credential proxy writes `~/.codex/auth.json`.

Activation does not migrate logins. If needed, run `codex login` and
`codex mcp login <server>` from a regular terminal. Restart T3 Code, start
a fresh thread and check [CodexBar's CLI usage source](sessions.md#quotas).
After verifying the new logins, remove obsolete Mac copies of
`~/.codex/auth.json` and `~/.codex/.credentials.json`. Keep the VM files.

## Browser and language tools

All six Mac CLIs and Claude Desktop register Playwright, `nixos` and the
`lsp-nix`, `lsp-python` and `lsp-typescript` servers locally. Copilot also
keeps its native LSP integration. Desktop uses the configured nix-config
checkout as its workspace. To use GitHits in Desktop, add
`https://mcp.githits.com` as a custom connector and sign in.

The [agent VM](agent-vm.md#mcp-servers) runs Playwright and the language
servers in the guest and reaches `nixos` through the proxy.

The [language tool packages](../../nix/modules/home/programs/language-tools.nix)
also remain available from the shell.

Playwright uses the Chromium bundled by Nix in headless mode with a fresh
browser profile. Use `http://127.0.0.1:<port>` for a dev server running on the
same host as the agent. Start the agent from the project or worktree directory
so the language tools resolve the right files and project settings.

### Agent browser service

Claude's and Codex's sandboxes [cannot launch Chromium](permissions.md#browsers-and-playwright).
A launchd agent runs a [broker](../../nix/modules/home/programs/ai/shared/agent-browser.py)
on `127.0.0.1:39217`. A Playwright client names its version in the
connection request, and the broker redirects it to a Playwright server of
exactly that version. The first use of a version installs it and its Chromium
under `~/.local/state/agents/browser`, which is slow when the browser has
to be downloaded.

The servers and their headless Chromium run in a Safehouse sandbox that grants
no projects or home files, only that directory and Playwright's browser cache.
Use `http://127.0.0.1:<port>` for a dev server. A page cannot read project
files, so serve fixtures instead of opening `file://` URLs.

Both clients set `PW_TEST_CONNECT_WS_ENDPOINT` for Playwright Test, and
`PLAYWRIGHT_MCP_CONFIG` and `PWTEST_SOCKETS_DIR` for `playwright-cli`. The
Playwright MCP server keeps its own browser. Pi and OpenCode launch Chromium
in their own sandbox and do not use the service.

The MacBook picks up changes with `just switch`. From the MacBook checkout,
use `just agent-vm-apply` to update the guest, then start fresh agent sessions.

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

The Homebrew cask installs `agy`. Sign in with `agy login`, which keeps the
token in the Keychain. Activation merges the
[declared settings](../../nix/modules/home/programs/ai/clients/antigravity/settings.nix)
into `~/.gemini/antigravity-cli/settings.json`, the MCP servers into
`~/.gemini/config/mcp_config.json` and the managed hook entry `nix-config`
into `~/.gemini/config/hooks.json`. Rules saved from "always allow" prompts
stay. The global instructions are linked to `~/.gemini/AGENTS.md`, and the
CLI reads the shared skills from `~/.agents/skills`.

Activation also installs the Agent Hub [hooks](#agent-hub-hooks),
which run on the host outside Antigravity's sandbox.

T3 runs `agy acp` from its own profile. Its provider uses a
[launcher](../../nix/modules/home/programs/ai/clients/antigravity/t3-launcher.nix)
that links the managed hooks and adds the sandbox and permission rules to
that profile, then starts the Homebrew `agy`. Sign in from T3's Antigravity
provider settings; T3 keeps that token in its profile.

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

## Configuration validation

Run `just validate-agent-config` to check installed global settings offline.
`just check-host` and `just build` also run it. Test models, commands, and servers
in the client.
