# Agent configuration

Claude Code, Codex, Copilot CLI, and Pi share the
[global instructions](../../nix/modules/home/programs/ai/shared/instructions.md).
Keep them applicable across projects.

[Client comparison](comparison.md) · [Permissions](permissions.md) ·
[Keybindings](keybindings.md) · [Quotas and session history](sessions.md)

## Model and effort policy

Set the role table in `agentModelsMarkdown` in your
[private host file](../design/host-data.md). Client startup defaults are set
separately in their modules.

```nix
agentModelsMarkdown = ''
  | Role | Provider | Model ID | Effort |
  | --- | --- | --- | --- |
  | Primary orchestrator | Claude | `model-id` | Medium |
'';
```

Include the roles you use for orchestration, implementation, review, and
testing. You can also load the table with `builtins.readFile ./agent-models.md`.

## Skills, plugins, and project tools

Install skills through the agent client. Register the `ville-skills`
marketplace once in Claude Code and Codex and choose the user plugins to
install. Activation refreshes the registered Git-backed `ville-skills`
marketplace in both clients. Run `just update-agent-plugins` to refresh it
manually, then start fresh sessions.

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
`dev-workflow/worker.md` there first when they can. Orchestrators use the
`orchestrated-development` skill for substantial delivery. Short versions of
the dev-workflow engineering principles are inline, so they apply without
reading the linked files.

The `agent-hub` plugin of the same marketplace registers agents with Agent
Hub and records their shell commands. Install it in Claude Code and Codex
like the other plugins; it runs the profile's `agentctl` (so enable
`agentHub` in the host data). Codex asks you to approve its hooks once and
again whenever the plugin's files change. Pi has no hooks, so
`pi-skills.nix` also lists the plugin's extension in Pi's `extensions`
setting.

A Claude PreToolUse hook,
[pipeline-status.py](../../nix/modules/home/programs/ai/hooks/pipeline-status.py),
denies pipelines such as `pytest | tail` that hide a check's exit status.

GitHits is configured at user scope for Claude Code, Codex, Pi, and GitHub
Copilot CLI. After switching, start a new session and sign in to GitHits
from each client you use. Open `/mcp` in Claude Code or Pi, run
`codex mcp login githits` from your terminal, or run `/mcp auth githits`
in Copilot CLI. You can then ask the client to use GitHits to look up
code or documentation for a public dependency.

Put project-specific MCP servers in the client's project settings, such as
`.pi/mcp.json`. The workstation registers `mcp-nixos` with Claude Desktop.

## Global cleanup

Close the agent CLIs before switching and start fresh sessions afterward.
Activation clears unmanaged global CLI MCP registrations before applying declared
settings. Project MCP settings, skills, and plugins stay in place.

```sh
just cleanup-agent-config --dry-run
just cleanup-agent-config
```

The latest backup is under `~/.local/state/nix-config/agent-config-backup/`.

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
`just check` and `just build` also run it. Test models, commands, and servers
in the client.
