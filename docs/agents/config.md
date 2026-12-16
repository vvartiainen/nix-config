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

Install skills through the agent client. Register the `ville-skills`
marketplace once in Claude Code and Codex and choose the user plugins to
install. Activation refreshes the registered Git-backed `ville-skills`
marketplace in both clients. Run `just update-agent-plugins` to refresh it
manually, then start fresh sessions. Both pull Claude Code's checkout with
your own Git login, because `claude` commands use the agents' Forgejo login
from Claude Code's settings.

Pi uses the Claude Code marketplace checkout,
`~/.claude/plugins/marketplaces/ville-skills/plugins`. Add its skills in
[`pi-skills.nix`](../../nix/modules/home/programs/ai/shared/skills/pi-skills.nix).
The list is an allow-list, so a new marketplace skill reaches Pi only after
review there. Invoke a skill as `$skill-name` in Codex or `/skill-name` in
Claude Code.

Claude, Codex, and Pi can all read that checkout, so it is the stable path
for dev-workflow files an orchestrator hands to a worker in another client.
The global instructions treat every session as the orchestrator unless its
assignment marks it a worker, with a `Role: worker` line or a harness
sub-agent prefix. Workers follow short inline rules and read
`dev-workflow/worker.md` there first when they can. Users can invoke
`orchestrated-development` to route delivery through its playbooks. Short versions of
the dev-workflow engineering principles are inline, so they apply without
reading the linked files.

The `agent-hub` plugin of the same marketplace registers agents with Agent
Hub and records their shell commands. Install it in Claude Code like the
other plugins; it runs the profile's `agentctl` (so enable `agentHub` in the
host data). Codex takes the same hooks from the system config
`/etc/codex/config.toml` instead, which
[codex-agent-hub-hooks.nix](../../nix/modules/darwin/programs/codex-agent-hub-hooks.nix)
writes. Codex runs those managed hooks without asking you to trust them,
while plugin hooks ask again after every plugin change. Uninstall the plugin
from Codex on this Mac (`codex plugin remove agent-hub@ville-skills`), or
each event is reported twice. It stays in the marketplace for other machines
and for Claude Code. Pi has no hooks, so
`pi-skills.nix` also lists the plugin's extension in Pi's `extensions`
setting. The extension runs inside Safehouse, where the hub's headers
helper cannot read the Keychain. Pi's launchers grant it
`~/.agent-hub-hook.sock` and name it in `AGENT_HUB_HOOK_SOCKET`. A user
launchd job runs `agentctl hook pi` on the host for each connection. The
extension needs a version of the plugin that reads `AGENT_HUB_HOOK_SOCKET`;
without one, Pi sessions are not reported.

OpenCode has no hook commands either, so with `agentHub` on its launcher also
loads an `agent-hub` plugin that `opencode.nix` installs. It reports through
its own socket, `~/.agent-hub-opencode-hook.sock`, which a user launchd job
answers with `agentctl hook opencode`, and it adds the session context to the
system prompt. Antigravity CLI runs the host `agentctl hook antigravity` from
the managed hooks activation writes into its `hooks.json`; its subagents
report their commands on the top-level session. Antigravity has no session
end event, so a finished session stays idle in the hub until it is pruned.
These harnesses need an `agent-hub` input whose `agentctl` has them; update
the lock before the hooks reach a running client.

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

After running `just switch` on the MacBook, restart your clients. Sign in to
GitHits with `/mcp` in Claude Code or Pi, `codex mcp login githits` or
`opencode mcp auth githits` in your shell, `/mcp auth githits` in Copilot CLI,
or **Authenticate** in Antigravity's `/mcp`.

With `agentHub` on, the six Mac CLIs and Claude Desktop register
`agent-hub`, the gateway at `https://mcp.lab.vartiainen.io/mcp`. It exposes
tools as `<server>__<tool>` under this Mac's gateway policy. See the
[Forgejo runbook](../runbooks/forge-token.md) for a read check.

Claude Code and Codex run `agent-hub-gateway-headers` directly. Pi can run
a command for one header value, but its process lives inside Safehouse and
the helper needs the login Keychain. Pi, OpenCode, Copilot CLI, Antigravity and Claude
Desktop instead run macOS `nc` over `~/.agent-hub-mcp.sock`. A user launchd job
starts a Python MCP bridge on demand. It calls the same helper and forwards
MCP messages only to the configured endpoint. The clients receive no token.
When the gateway drops an idle session, the bridge opens a new one, replays
the client's handshake and resends the request, so the client keeps working.
See [socket access](permissions.md#git-and-the-forge) for the trust boundary.

Keep the token in 1Password. Copy it into the Keychain on setup and after
each rotation.

```sh
security add-generic-password -U -s agent-hub-gateway -a "$USER" -w
```

The same switch writes `~/.config/agent-hub/config.json`, which puts this
Mac's `agentctl` in hosted mode: its hooks report sessions and shell commands
to the hub at `https://mcp.lab.vartiainen.io/mcp/machine`, using the same
Keychain helper, and agents keep their to-dos, questions and user steps
there with the `hub__` tools. Answer and follow them in the hub's web UI;
run a step it shows with `agentctl step run ID` in a terminal on this Mac.
`agentctl hub status` checks the connection, and a hook that cannot reach
the hub logs to `~/.local/state/agent-hub/hook-errors.log` without blocking
the session. The local database and TUI remain available with
`agentctl --db PATH`. This needs an `agent-hub` input with hosted mode and
the homelab's `/mcp/machine` route; an older `agentctl` ignores the file.

Put project-specific MCP servers in the client's project settings, such as
`.pi/mcp.json`. T3 Code supplies its own session tools separately.

## Codex credentials

On the MacBook, Codex stores CLI login and MCP OAuth tokens in the login
Keychain (`cli_auth_credentials_store = "keyring"` and
`mcp_oauth_credentials_store = "keyring"`). The agent VM keeps file storage
because its credential proxy writes `~/.codex/auth.json`.

Activation does not migrate credentials. Keyring mode requires Keychain
access. After switching, run `codex login` from a regular terminal if needed
and sign in to each OAuth server again with `codex mcp login githits` or
the corresponding server name.

Restart T3 Code, start a fresh Codex thread, and check the account and
quota in CodexBar. CodexBar must use the CLI usage source for Codex, because
its OAuth source reads only `auth.json` (see [Quotas](sessions.md#quotas)).
Once all logins work, remove any obsolete copies of `~/.codex/auth.json`
and `~/.codex/.credentials.json` that remain. Keep the VM's files intact.

## Browser and language tools

On the MacBook and in the [agent VM](agent-vm.md), Claude Code, Codex, Pi,
Antigravity CLI and OpenCode register `playwright` and the `lsp-nix`,
`lsp-python` and `lsp-typescript` MCP servers. On the MacBook, Copilot CLI and
Claude Desktop register the same local servers. All seven clients also register `nixos` locally. Copilot keeps
its native LSP integration. Desktop starts from the Dock, so its language
servers use the configured nix-config checkout as their workspace. For
GitHits in Desktop, add `https://mcp.githits.com` as a custom connector and
sign in.

The [language tool packages](../../nix/modules/home/programs/language-tools.nix)
also remain available from the shell.

Playwright uses the Chromium bundled by Nix in headless mode with a fresh
browser profile. Use `http://127.0.0.1:<port>` for a dev server running on the
same host as the agent. Start the agent from the project or worktree directory
so the language tools resolve the right files and project settings.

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

Activation also installs the Agent Hub hooks described [above](#skills-plugins-and-project-tools),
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
