# Agent boundaries

What limits the agent CLIs and what a change to
[`ai/`](../../nix/modules/home/programs/ai/) must keep. For daily use, see
[permissions](../agents/permissions.md).

## Layers

| Layer            | Source                                   | What it enforces                                                                                                                    |
| ---------------- | ---------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------- |
| Sandbox          | each client, `sandbox/` for Safehouse    | The boundary for commands: file reads and writes, and reachable sockets. Network egress is open.                                    |
| Filesystem rules | `permissions/filesystem-permissions.nix` | Which paths sandboxes and file tools grant or deny.                                                                                 |
| Command rules    | `permissions/command-permissions.nix`    | Ask or deny by command text. A guard against mistakes: a script gets past them.                                                     |
| Forge login      | `forge/`                                 | Agent sessions publish with an agent token over HTTPS, with SSH off in Git. Token scope and branch protection limit what it can do. |
| Hooks            | `hooks/`, `agent-hub/`                   | `pipeline-status.py` denies pipelines that hide a check's status. Agent Hub hooks report. Neither is a boundary.                    |

## Clients

| Client      | Sandbox                        | Command rules                          | Agent forge token | Hooks from Nix (Agent Hub: `agentHub`)   |
| ----------- | ------------------------------ | -------------------------------------- | ----------------- | ---------------------------------------- |
| Claude Code | Own, `$HOME` denied by default | `permissions` in `settings.json`       | Yes               | Pipeline check                           |
| Codex       | Own profiles, `:root` denied   | `nix-config.rules`                     | Yes               | Agent Hub, in `/etc/codex/config.toml`   |
| Copilot     | Own                            | `--allow-tool` and `--deny-tool` flags | No, Copilot's own | Agent Hub, through a socket              |
| Antigravity | Own terminal sandbox           | `allow`, `ask`, `deny` lists           | No                | Pipeline check, Agent Hub                |
| Pi          | Safehouse                      | `pi-permission-system`                 | Yes               | None; Agent Hub extension through socket |
| OpenCode    | Safehouse                      | `policies` and `permissions`           | Yes               | Plugins for both                         |

- Codex denies hold even for approved escalations, so `ssh` and other
  host-only commands fail there. Pi and OpenCode cannot leave Safehouse.
- Claude runs its excluded commands (Rex, `ssh`, `sudo`, `just switch` and
  others) on the host after asking. Claude and Antigravity `allow` rules run
  commands on the host without asking. Codex prefix rules miss `git -C … push`.
- Copilot gets its flags and agent environment only from the zsh `copilot`
  function. Its allow list is its own, in `allowed-commands.nix`.
- T3 Code is a host, not a seventh client. Its Codex turns use the
  `t3-workspace` profile, its Antigravity launcher writes the shared rules into
  T3's profile, and the Pi launcher turns T3's per-call prompts off.

## Shared interface

| Shared                                                             | Consumers                                            |
| ------------------------------------------------------------------ | ---------------------------------------------------- |
| `permissions`: `commands`                                          | every client adapter                                 |
| `permissions`: `t3Code`                                            | Pi, OpenCode                                         |
| `permissions`: `paths`, `caches`, `codeRoots`, `dotfiles`          | adapters and `sandbox/`; `agent-audit` (`codeRoots`) |
| `permissions`: `sandboxEnv` (sets `NIX_CONFIG_AGENT=1`)            | client environments; Antigravity only under T3       |
| `forge`: `env`                                                     | Claude, Codex, Safehouse, skill refresh              |
| `forge`: `fj`, `gh` wrappers                                       | `forgejo-cli.nix`, Safehouse `PATH`                  |
| `forge`: `mcpReads`                                                | Claude, Antigravity, OpenCode MCP allow lists        |
| `sandbox`: `mkSpec`, `mkLauncher`                                  | Pi, OpenCode                                         |
| `programs.mcp.servers`; `agentMcp.{claude,codex}OnlyServers`       | each client's MCP config                             |
| `agentMcp.gatewaySockets`, `hookSockets`                           | Safehouse, Copilot                                   |
| `agentHooks.{claude,codex,copilot,antigravity}`, `.commandMarkers` | `hooks/` installs them                               |
| `agentBrowser.clientEnv`, `socketsDir`                             | Claude, Codex                                        |

## Invariants

- The checkout's parent directory is writable, so it is never `$HOME` or `/`.
  Grant caches, never tool binaries or shims that host commands run.
- Keep live-linked `dotfiles/` and client policy files read-only to agents.
- Keep `.git/config` protected. Claude's sandbox and Safehouse block writes;
  Copilot, Antigravity and OpenCode deny it to file tools. The Codex adapter
  does not apply `gitProtected`.
- A new credential location goes in `homeSecrets`. A client that needs one at
  startup removes only that entry and keeps file tools away from it.
- Grant no sandbox the SSH agent or a host control socket such as Rex's.
  Socket grants are exact, canonical paths.
- The forge Git config loads after repository config, so a repository cannot
  supply a personal credential helper. The helper never writes the token file.
- Keep `allow` rules narrow: no general runner, and `mcpReads` lists exact
  read-only tool names.
- Codex: no recursive deny globs inside projects, worktrees or scratch; they
  block directory renames.
- Claude: a glob grant is not a subtree; write `dir/**/*`. No `gh api` ask
  rule, which would also catch plain reads.
- Copilot: keep `deniedPaths` globs small. Past 100 matches, no command runs.
- Pi and Seatbelt rules are last-match-wins. `toJSON` sorts Pi's keys, so no
  rule may sort before `*`.
- Hook install replaces only handlers that match a `commandMarkers` entry.
  Give a new handler a marker and keep the markers of retired ones.
- Hook and gateway sockets run one fixed command per connection, with no
  TCP listener and no agent name or URL from the client. The gateway token
  stays in the Keychain, out of client config and environments.
- Agents can write Git hooks, and Git commands on the host run them.
- Codex can reach loopback and private-network services, because
  `allow_local_binding` opens them along with development servers.
- Global cleanup parses and validates every file before it changes one. It
  never replaces malformed config with defaults.
