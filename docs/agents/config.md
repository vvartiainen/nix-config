# Agent configuration

## Global instructions

Claude Code, Codex, Copilot CLI, and Pi share the
[global instructions](../../nix/modules/home/programs/ai/shared/instructions.md).
Keep that file applicable across projects. It directs agents to the
[workstation permissions guide](permissions.md) for tool access, approval
rules, and Kitty or Rex socket selection.

Dictate the outcome and any hard constraints with Wispr Flow.
Agents start with useful work and verify the first working increment before
expanding it. Ask for parallel work in clients that require explicit
delegation. See [dictation setup](../programs/dictation.md).

[Agent comparison](comparison.md) · [Permissions and Forgejo](permissions.md) ·
[Keybindings](keybindings.md) · [Quotas and session history](sessions.md)

## Skills, plugins, and project tools

Install skills and plugins through the agent client. Declare MCP servers in
the project's agent configuration, such as `.pi/mcp.json` for Pi. The Nix
configuration installs `mcp-nixos` and registers it with Claude Desktop.
Rex's CLI supplies its skill and hooks.

When you run `just switch`, Home Manager refreshes the registered Git-backed
`ville-skills` marketplace and its installed user plugins in Claude Code,
then in Codex. Register the marketplace and choose which plugins to install
once in each client. Activation uses your SSH agent for SSH sources and
warns if the client reports a failure, then continues the switch. Claude Code
warnings identify the failed step. Claude Code can keep using its cached
marketplace when Git cannot reach or authenticate to the remote. To check that
Git can reach the remote, run this from a regular terminal using the default
Claude Code cache location:

```sh
git -C "$HOME/.claude/plugins/marketplaces/ville-skills" ls-remote --exit-code origin HEAD
```

Run `just update-agent-plugins` to refresh both marketplaces and update the
`dev-workflow`, `forgejo-t3`, and `workstation` user plugins in Claude Code.
Start fresh agent sessions to load the updates.

Pi loads the same `ville-skills` skills as Claude Code and Codex straight
from Claude Code's read-only marketplace checkout, so it follows the refresh
above with no extra step.
[`shared/pi-skills.nix`](../../nix/modules/home/programs/ai/shared/pi-skills.nix)
lists them per plugin, and a new marketplace skill reaches Pi only after you
add it there. The Rex skills reach the socket through `pi-rex` or an
app-hosted session, and `mac-disk-cleanup` needs a session without the
Safehouse sandbox.

Use `$skill-name` to invoke a skill in Codex. In Claude Code, the bundled
skills listed in `skillOverrides` are available through `/skill-name`.

For skills you maintain, set `disable-model-invocation: true` in `SKILL.md`
frontmatter for Claude Code, Copilot CLI, and Pi. For Codex,
set `policy.allow_implicit_invocation: false` in the skill's
`agents/openai.yaml`.

## Cross-session memory

Nix disables Memory in Copilot CLI and Codex, and auto memory in Claude Code.

## Global cleanup

Close agent CLIs before switching and start fresh sessions afterwards.
Activation clears global CLI MCP registrations before applying declared
settings and integrations. Project MCP settings, skills and plugins are kept.

```sh
just cleanup-agent-config --dry-run
just cleanup-agent-config
```

Changed files are backed up under
`~/.local/state/nix-config/agent-config-backup/` (latest run only).

If you previously used Herdr, [remove its installed hooks](../runbooks/remove-herdr-hooks.md)
before the first switch without it.

## T3 Code settings

Every switch merges the values declared in
[`t3-code.nix`](../../nix/modules/home/programs/ai/clients/t3-code/t3-code.nix) into
`~/.t3/userdata/` settings and keybindings ([how](../design/t3-code.md)).
Close T3 before switching so activation can write its settings files.
Change managed values in the module to keep them across switches.

- Zsh loads `t3` tab completions from the installed launcher the first time
  you complete a `t3` command in each shell.
- Home Manager exports `T3CODE_TELEMETRY_ENABLED=false` to disable product
  usage events and relay connection tracing. T3 Code reads the variable at
  startup. [Upstream telemetry documentation](https://github.com/pingdotgg/t3code/blob/main/docs/user/telemetry.md#relay-connection-diagnostics)
- Theme: Catppuccin Mocha is the default; bump `defaultThemeSetAt` to apply it
  again.
- Nix sets the desktop interface font size to 18.
- Thread details show **Open in editor** and the context window. Choose
  **VSCodium** there once: Nix installs a `codium` command that opens the
  thread's directory in a new Kitty window, and files in Neovim.
- New worktrees default to the selected local branch and include its unpushed
  commits. Uncommitted edits stay in the original checkout.
- Worktrees: link pull requests to their T3 threads for merge cleanup. The
  global settled worktree retention is **1 day**. The project-specific cleanup
  policy and keep-local-changes choice remain app-owned because T3 stores them
  against project IDs. T3 keeps local branches so threads can reopen.
- Merge method: the default is **Rebase and merge**
  ([why](../design/t3-code.md#pull-request-merge-method)).
- Permissions: new threads use **Auto**
  ([what each client still asks](permissions.md#t3-code-permission-modes)).

## Configuration validation

```sh
just validate-agent-config
```

Checks the structure and supported values of the installed global config
files offline. `just check`, `just build` and activation also run it.
Test commands, models and servers in the client.

The validator uses the schema from the Homebrew Codex 0.172.0 release and
SchemaStore's Claude Code schema with patches for settings supported by
Homebrew Claude Code 2.1.326. Pi schemas come from the Nix Pi package.
