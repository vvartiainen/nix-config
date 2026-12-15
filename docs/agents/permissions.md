# Agent permissions and sandboxes

Use the sandbox for routine repository work. Apply policy changes and start a
fresh session before testing them. In Copilot, run `/reset-allowed-tools` to
clear remembered approvals. See the [client comparison](comparison.md) and
[policy rationale](../design/agent-permissions.md).

## Working in the sandboxes

### Files

- Agents can work in the projects and worktree roots, scratch space, and their
  usual caches. Credential files, keys, shell history, private host data, and
  T3 settings and state are protected. The deny list includes uv's credential
  directory. Scratch space can hold synthetic environment-file fixtures.
- Projects and worktrees can use `.pem` and `.key` fixtures. Those suffixes
  are protected directly under the home directory and throughout the XDG
  config and state directories. The `.env` and `.env.*` restrictions also
  apply inside worktrees.
- Project hook config is read-only in every repository: `.claude/settings*.json`,
  `.codex/config.toml`, `.codex/hooks.json`, `.github/hooks/`,
  `.agents/hooks.json`, `.agents/mcp_config.json` and `.agents/plugins/`.
  Claude, Codex and Antigravity run those hooks, and Antigravity those MCP
  servers and plugins, outside their sandboxes. OpenCode also cannot write
  its own project config, `.opencode/` and `opencode.json(c)`. Pi and
  OpenCode can write these files in scratch space, as the pre-commit hook's
  index snapshot and tests with fake homes do.
- Bare `mktemp`, `mktemp -t` and `xcrun` write in the macOS per-user temp
  directory (`getconf DARWIN_USER_TEMP_DIR`) before they read `TMPDIR`, so
  it is scratch space too. Claude grants it with a `/var/folders/*/*/T/**/*`
  pattern and the Pi and OpenCode launcher at start. Codex and Copilot grant
  the inherited `TMPDIR`, which is that directory when they start from a
  shell or T3. Every app shares it, so agents can read and replace other
  apps' temporary files there. Its `C` and `0` siblings stay closed.
- Edit live-linked dotfiles in a worktree. The sandbox protects the main
  checkout's dotfiles because running apps read them directly.
- Tool install directories on the user's PATH stay read-only. Agent Hub state
  stays writable so agents can record steps and questions across sessions
  where the sandbox grants that path.
- Package caches include pnpm's store under `~/.local/share/pnpm/store`,
  which pnpm uses when `XDG_DATA_HOME` is set. Pi can also read the Agent Hub
  config, which holds no token, and direnv's allow list.
- T3 Codex shares the normal development caches with terminal Codex on
  default Auto and Auto-accept edits turns. See [T3 modes](#t3-code-permission-modes).

Use [`agent-audit`](sessions.md#audit) to review agent activity.

### Network

The CLI sandboxes permit internet access and local development traffic.
Bind a Mac-only development server to `127.0.0.1`. Readable data can leave the
sandbox, so keep credentials in protected storage.

Routine Nix builds use the daemon socket. Nix store and profile operations
are reviewed separately. Claude, terminal Codex, Pi and OpenCode also grant
the OpenTofu provider socket directory. For Pi and OpenCode, use canonical
paths for socket grants.

Pi and OpenCode run each session with a private `TMPDIR`, which the launcher
removes when the session ends. Commands can bind and connect to UNIX sockets
beneath it, as test servers do, but not elsewhere in `/tmp` or the inherited
`TMPDIR`, where host daemons keep theirs.

### Routine shell commands

Use the project's pinned development shell first. Manage persistent tools
through Nix so agents and terminal sessions use the same binaries. For
one-off tools use `nix shell`, `uvx`, `npx`, or `go run`. Use a project virtual
environment for pip. Homebrew, host shell setup and publishing require review.

Use `mise exec` with existing tools. Changes to mise installs or project trust
may need approval or a regular terminal.

Agent shells that run zsh pass an unmatched glob through unchanged, as bash
does, instead of failing with "no matches found". `.zshenv` turns off
`nomatch` when `NIX_CONFIG_AGENT` is set, so it reaches `zsh -c` and
`zsh -lc` too, and your own shells keep it.

#### Copilot limits

Run Copilot from zsh to load the command rules. Commands outside the allowed
prefixes ask. Every `gh api` call asks. Copilot proxies HTTP(S) and does not
provide host SSH, direct Forgejo credentials, or Rex, Kitty, and Incus socket
access. Use Agent Hub's Forgejo MCP tools for repository reads. Filesystem
and file-tool rules differ, so a restriction in one tool may not apply to
another. The `.pem` and `.key` suffix rules apply to Copilot's file tools
only. Its sandboxed commands are kept out of the named credential paths.

#### Antigravity limits

Antigravity runs commands in its Seatbelt sandbox and asks before running one
outside it, unless a rule covers the command. Host reads such as `gh pr view`,
`git fetch` and `git pull` run outside without a prompt; every `gh api` call
asks. Its rules have no globs, so:

- `.git/config`, the project hook files and `.env` are protected only at the
  workspace root, and the sandbox may ignore those relative rules. Nested
  repositories and other checkouts under the projects and worktree roots are
  not covered. The sandbox's own defaults block `.env` files.
- The `.pem` and `.key` suffix rules are not applied.
- The shared command patterns with `*`, such as `git reset * --hard`, are
  translated to `regex:` rules that are unverified against the CLI.
- No rule grants the Nix daemon or OpenTofu sockets, so sandboxed `nix build`
  may need an approved run outside the sandbox.
- No rule grants the per-user temp directory, whose path differs per user.
  Whether bare `mktemp` works depends on the sandbox's own temp grants,
  which are unverified.
- PreToolUse hooks fail open: a crashing hook does not block the command.

In T3, the launcher applies the same rules in T3's profile; T3 sets the mode
per session. Verify a launcher change with a fresh T3 Antigravity thread.

### Git and the forge

- Run Git fetch, pull, ls-remote and push, `gh` and `fj` as standalone
  commands. Claude, Codex and Pi share the agent Forgejo login for `fj` and
  Git reads over HTTPS. The [owner runbook](../runbooks/forge-token.md)
  covers every `ville` repository and the two read scopes. New private repos
  need a grant. Your checkout keeps its original remote URLs.
- Claude runs standalone remote Git and forge commands on the host. Pushes
  to SSH remotes still use SSH. Codex and Pi push over HTTPS if the agent
  token allows it. Copilot uses its GitHub HTTPS proxy.
- With `agentHub` enabled, Claude Code and Pi allow the listed Forgejo MCP
  reads without prompting. Pi asks for other gateway operations. Copilot
  and Pi grant the gateway socket to the whole sandbox. Any process with
  access can invoke tools allowed by the gateway, bypassing client prompts.
  Limit the gateway's Forgejo upstream to reads. The socket exposes no
  machine endpoint or general HTTP proxy. The isolated VM keeps its own
  network and credential policy.
- Pi and OpenCode also get their Agent Hub hook sockets, which run only
  `agentctl hook pi` and `agentctl hook opencode`. Any process in the
  sandbox can report or end `pi-*` or `opencode-*` sessions and commands on
  the matching socket, and read that session's start context. It cannot name
  other agents, run steps or read the token.
- Use `gh api -X GET <path>` for GitHub API reads. For Forgejo, prefer
  Agent Hub's MCP reads where they cover the request and use `fj` for the
  rest. MCP reads do not refresh local Git refs.
- Confirm each external write, including pushes, comments, reviews, issues
  and pull requests. Shared command rules request review for common forge
  writes, workflow reruns, package uploads, container pushes and stack
  deployments. Pi also requests review for T3 issue and pull request writes.
  Client approval modes can automate these decisions. The rules alone
  cannot guarantee a human prompt while agents hold write credentials.
- A Git operation that updates protected config, hooks, or client settings
  may require a host terminal or an approved retry. Check the worktree state
  before retrying an operation that stopped partway.

### Forgejo repository discovery

With several remotes and no upstream, pass the host and repository explicitly.

```sh
fj pr search -r '<forge-host>/<owner>/<repo>'
fj issue search -r '<forge-host>/<owner>/<repo>'
fj pr view '<forge-host>/<owner>/<repo>#28'
```

### SSH host verification

Run the following from the workstation checkout. Use the port in the Git
remote and verify any new host-key fingerprint with the administrator.

```sh
just known-host git.example.test --port 2222
just check-host
just switch
ssh-keygen -F '[git.example.test]:2222' -f /etc/ssh/ssh_known_hosts
```

The recipe saves host keys in the private host directory's
`ssh-known-hosts.json`. The Darwin module reads its `hosts` object directly
when building `/etc/ssh/ssh_known_hosts`. On hosts that used the old writer,
keep the JSON, remove the generated `./ssh-known-hosts.nix` entry from
`darwinModules`, then remove the generated file. Move any hand-written
settings from that file into a private module first.

The command accepts plain host keys. It stops on marked records such as
`@revoked` and `@cert-authority` to preserve their trust semantics.
Use `--key-file` for a trusted public key or `--fingerprint` to verify a fetched
key. `--apply` also runs the switch.

## Secrets

Keep personal credentials in 1Password or Keychain. Use a
[restricted Forgejo token](../runbooks/forge-token.md) for agent HTTPS access
and the [agent SSH identity](../runbooks/agent-ssh-key.md) for approved host
SSH operations. Use a reviewed host command when a tool needs access to a
personal credential. Keep secrets out of environment variables, arguments,
and readable project files.

## T3 Code permission modes

New threads default to **Auto** unless the project overrides it. T3's mode
controls tool approvals. Claude's rules, Pi's permission extension, and the
client's OS sandbox still apply. Pi uses the same permission extension as a
terminal session, and a Pi subagent's approval requests go to its T3 parent.
OpenCode's policies hold in every mode, so its denies and review prompts
apply in Full access too.

Antigravity maps Supervised, Auto-accept edits, Auto and Full access to its
own modes. Its deny rules apply in every mode.

T3 sends a sandbox policy on each Codex turn. Its default `workspaceWrite`
policy drops the configured cache grants. For Auto and Auto-accept edits,
the launcher replaces that bare policy with the named `t3-workspace` profile
on every turn, including after a mode switch. This restores the profile's
cache, agent state, project and worktree writes, network rules and credential
denies. T3 still selects the approval reviewer.

Supervised and Full access pass through unchanged. So do explicit policies
such as extra writable roots, which can still leave caches read-only.
On macOS, the terminal profile's default read denial stops the sandbox
helper from starting on Supervised and extra-root turns.
T3 therefore keeps a separate read policy with explicit credential and
personal data exclusions. After applying a launcher change, restart T3 and
start a fresh thread.

## Worktrees

| Client | Entry point |
| --- | --- |
| Codex in zsh | `codex --worktree` or `codex exec --worktree` |
| Claude Code | `claude --worktree [name]` or the EnterWorktree tool |
| Copilot | `copilot --worktree[=name]` |

In T3, attach each thread to its own worktree. Claude protects sibling
worktrees in the session repository. In terminal Codex, start from zsh so
the wrapper can grant the linked checkout's Git directories. T3 Codex may
need an approved Git write when the metadata lives outside the checkout.
Remove worktrees from your regular terminal when metadata is protected.

## Pi

Other sandboxed clients block `~/.pi/agent/auth.json` and
`~/.pi/agent/mcp-auth.json`. Pi needs them to sign in, refresh its login and
keep its MCP OAuth tokens current. Pi's file tools deny access, but its shell
commands can still read them.

Start `pi` from the project root. Safehouse confines Pi, its extensions,
MCP servers, and child commands. Use `/permission-system show` for its
command rules. Pi has no host escalation, so use a regular terminal or
an appropriate client for host operations. Load trusted extensions only.

`git worktree add` fails in Pi when the new checkout contains project hook
files, because the worktree roots keep them read-only. Create worktrees from
T3 or a regular terminal.

## OpenCode

`opencode` runs OpenCode inside Safehouse with Pi's launcher, in a terminal
and as T3 Code's OpenCode provider. Other sandboxed clients block its
settings, credential database and state. OpenCode reads them, and its
policies keep its file tools away, but its shell commands can still read
them.

Its denied commands and paths and the review list are OpenCode policies,
which project config and T3's session rules cannot lift. A reviewed command
asks even in T3 Full access, and `opencode run` refuses it because nobody can
answer. MCP tools ask, except Agent Hub's Forgejo reads. Run
`convert-claude-hooks` for OpenCode's project plugin from another client.

Activation disables OpenCode's background service in
`~/.config/opencode/service.json`. Each process then runs a private server in
its own sandbox and never attaches to a server another process started.
`opencode service start` still starts one, inside the launcher's sandbox.
Agent Hub records OpenCode sessions and shell commands through the `agent-hub`
plugin, which reports over `~/.agent-hub-opencode-hook.sock`; subagent
commands are recorded on the root session. The plugin needs an `agent-hub`
input whose `agentctl` has the `opencode` harness.

## Terminal and VM control

Rex, Kitty, and Incus sockets can affect host sessions, so the default profiles
keep them closed. Use Agent Hub for agent monitoring and log views.
For Rex or Kitty in terminal Codex, start `codex -p host-sockets`.
For Rex in Pi, start `pi-rex` while the Rex app is running. These launchers
grant their sockets for the session.

For Kitty remote control with the socket-enabled profile, select the intended
`rc-<pid>` socket under `~/.local/state/kitty` and pass it with
`kitten @ --to "unix:/absolute/path/to/rc-<pid>"`. Direct host control remains
subject to command approval.

## Diagnose blocked commands

- For `Operation not permitted`, check whether the workspace or scratch
  provides a suitable path. For Nix fetcher lock errors in T3 Codex, check
  the active permission profile and whether T3 supplied extra roots.
- For SSH agent errors or blocked macOS TLS trust services, use a reviewed
  retry through the appropriate client. Keep TLS verification enabled.
- For a tty error, use the tool's non-interactive flags.
- For stalled processes, inspect a specific PID without dumping arguments
  that may contain credentials.

Change policy in the [shared rules](../design/agent-permissions.md#one-policy-one-adapter-per-client).
