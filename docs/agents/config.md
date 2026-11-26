# Agent configuration

## Select project tools

Nix supplies an MCP catalog; `ct agents` enables agents and MCP servers per
project and writes their (Git-ignored) project files. Review them before use.

```sh
ct agents set targets claude enable
ct agents set mcp nixos enable
ct agents sync --dry-run
ct agents sync
```

Codex and Pi load project servers after project trust. See the cli-toolbox
[agent tools guide](https://github.com/vvartiainen/cli-toolbox/blob/main/docs/agent-tools.md).

## Global instructions

Claude Code, Codex, Copilot CLI, Cursor CLI, OpenCode, and Pi share the
[global instructions](../../nix/modules/home/programs/ai/shared/instructions.md).
Keep that file applicable across projects. Forgejo, sandbox, and secret
handling procedures live in [agent permissions](permissions.md).

## Skills and plugins

Skills live in the private `agent-skills` repository and are installed with
Claude Code or Codex's marketplace commands; see its README. Nix does not
manage them. Rex's skill and hooks come with its CLI.

Codex leaves the skill catalog out of the model context. Use `$skill-name`
to invoke a skill directly. OpenCode asks before loading a skill through the
model's skill tool. Use `@skill-id` to select one explicitly. Claude Code keeps
the bundled skills listed in `skillOverrides` available through `/skill-name`
and out of its model's skill list.

For skills you maintain, set `disable-model-invocation: true` in `SKILL.md`
frontmatter for Claude Code, Copilot CLI, Cursor, OpenCode, and Pi. For Codex,
set `policy.allow_implicit_invocation: false` in the skill's
`agents/openai.yaml`.

## Cross-session memory

Nix disables Copilot Memory in Copilot CLI, Memories in Codex, and auto memory
in Claude Code. Start fresh sessions after switching to pick up the settings.

## Global cleanup

Close agent CLIs before switching and restart them afterwards. Every switch
removes global MCP registrations except the declared Rex and Herdr ones.

```sh
just cleanup-agent-config --dry-run
just cleanup-agent-config
```

Changed files are backed up under
`~/.local/state/nix-config/agent-config-backup/` (latest run only).

## T3 Code settings

Every switch merges the values declared in
[`t3-code.nix`](../../nix/modules/home/programs/ai/clients/t3-code.nix) into
`~/.t3/userdata/` settings and keybindings ([how](../design/t3-code.md)).
Declare a value in the module to keep it; changes made in the app are
overwritten. Close T3 before switching.

- Home Manager exports `T3CODE_TELEMETRY_ENABLED=false` to disable product
  usage events and relay connection tracing. T3 Code reads the variable at
  startup. [Upstream telemetry documentation](https://github.com/pingdotgg/t3code/blob/main/docs/user/telemetry.md#relay-connection-diagnostics)
- Theme: Catppuccin Mocha is the default; bump `defaultThemeSetAt` to apply it
  again.
- Nix sets the desktop interface font size to 18.
- Worktrees: link pull requests to their T3 threads for merge cleanup. In
  **Settings → Worktrees → Cleanup**, select the `nix-config` project and
  choose **Custom**. Set settled worktree retention to **3 days** and leave
  **Keep worktrees with local changes** on **Uncommitted changes**. This also covers settled
  threads whose Forgejo rebase changed the commit IDs. T3 keeps local
  branches so threads can reopen.
- Merge method: the default is **Rebase and merge**
  ([why](../design/t3-code.md#pull-request-merge-method)).

## Configuration validation

```sh
just validate-agent-config
```

Checks the installed global config files offline for structure and supported
values; `just check`, `just build` and activation also run it. It does not
check that commands, models or servers work, nor project settings or private
modules.
