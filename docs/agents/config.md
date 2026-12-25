# Agent configuration

[Permissions](permissions.md) · [Keybindings](keybindings.md) ·
[Quotas and session history](sessions.md)

Logins, plugins and MCP servers are covered in more detail in the knowledge
base under [agent clients](https://git.lab.vartiainen.io/ville/knowledge/src/branch/main/nix-config/agent-clients.md).

## Where to make changes

Edit the [AI module](../../nix/modules/home/programs/ai/) for shared settings.

- Use [clients/](../../nix/modules/home/programs/ai/clients/) for one client
  and [defaults.nix](../../nix/modules/home/programs/ai/clients/defaults.nix)
  for startup models, effort and compaction.
- Edit the [global instructions](../../nix/modules/home/programs/ai/instructions/instructions.md)
  for all six CLIs. Set delegation preferences in [host data](#model-and-effort-policy).
- Change [permissions](permissions.md#change-the-policy),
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
  [agent-hooks/lib.sh](../../scripts/agent-hooks/lib.sh) handles both.

## Model and effort policy

Set `agentModelsMarkdown` in your
[private host file](../design/host-data.md#the-host-file), which has an example.
Home Manager inserts this table into the global instructions. It guides model
selection for delegated tasks. Client startup defaults are separate, in
[defaults.nix](../../nix/modules/home/programs/ai/clients/defaults.nix).

Include the roles you use for orchestration, implementation, and
testing. You can also load the table with `builtins.readFile ./agent-models.md`.

## Sign in

Sign in once per client after `just switch`.

- Pi and OpenCode use [OpenCode Go](https://opencode.ai). Create a key there,
  then run `/login opencode-go` in Pi and `opencode auth login` for OpenCode.
- Codex keeps its logins in the Keychain. Run `codex login` in a regular
  terminal.
- Antigravity needs `agy login`, and a separate sign-in in T3's provider
  settings.

## Skills and plugins

Register `ville-skills` in Claude Code and Codex and install the plugins you
want. Activation refreshes both over HTTPS with the
[agent token](../runbooks/forge-token.md). To refresh by hand, run
`just update-agent-plugins` and start fresh sessions.

Pi reads skills from the Claude Code checkout. To change which ones, edit the
[reviewed skill list](../../nix/modules/home/programs/ai/skills/marketplace-skills.nix).

Install `agent-hub@ville-skills` in Claude Code only. The other clients report
to Agent Hub without it, and a copy in Codex reports each event twice.

## MCP servers

All six Mac CLIs register Playwright, `nixos`, `githits` and the `lsp-nix`,
`lsp-python` and `lsp-typescript` servers. Claude Desktop gets the same without
`githits`, with language tools scoped to this repository. Start agents in the
project or worktree so language tools find its settings, and restart clients
after `just switch`.

With `agentHub` on, all of them also register the `agent-hub` gateway. Keep its token
in 1Password and copy it into the Keychain on setup and after each rotation.
Then check the connection with `agentctl hub status`.

```sh
security add-generic-password -U -s agent-hub-gateway -a "$USER" -w
```

Put project-specific MCP servers in the client's project settings, such as
`.pi/mcp.json`. Activation removes unmanaged global entries.

## Global cleanup

Close the agent CLIs before switching and start fresh sessions afterward.
Activation clears unmanaged global CLI MCP registrations and backs up the files
it changes. Project MCP settings, skills, and plugins stay in place.

```sh
just cleanup-agent-config --dry-run
just cleanup-agent-config
```

A manual run also removes the declared servers. Run `just switch` to restore
them.

The latest backup is under `~/.local/state/nix-config/agent-config-backup/`.

## T3 Code settings

Close T3 before switching. Activation merges the
[declared settings](../../nix/modules/home/programs/ai/clients/t3-code/default.nix)
with T3's settings and keybindings. Change managed values in the module
and set project-specific overrides in T3.

- New threads default to Auto, in a worktree from the selected remote branch.
- Link pull requests to their threads for worktree cleanup. Settled worktrees
  are kept for one day.
- The merge method is **Rebase and merge**, because the forge allows no other.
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
