# Agent permissions and sandboxes

Use the sandbox for routine repository work. Apply policy changes and start a
fresh session before testing them. In Copilot, run `/reset-allowed-tools` to
clear remembered approvals. See the [client comparison](comparison.md) and
[policy rationale](../design/agent-permissions.md).

## Working in the sandboxes

### Files

- Use projects, worktrees and scratch space. Edit live-linked dotfiles in a
  worktree because apps load the main checkout directly.
- Known credential paths, private host data, shell history and T3 settings
  remain blocked. Keep real secrets outside repositories. Claude, Codex, Pi
  and OpenCode can read ignored `.env` files and synthetic key fixtures.
  Agents can also read `~/.npmrc` and write shared development caches and
  macOS temporary files.
- Review project hooks and MCP settings before starting a client. Shared
  rules leave them writable. A client may protect its own files, yet another
  client can edit a hook it runs outside the sandbox.
- Git can run commands from `.git/config`. Claude, Pi and OpenCode protect it.
  Copilot protects it only in file tools and Antigravity only at the workspace
  root. Codex can edit it in repositories under the projects directory.

Review activity with [`agent-audit`](sessions.md#audit).

### Network

The CLI sandboxes permit internet access and local development traffic.
Bind a Mac-only development server to `127.0.0.1`. Readable data can leave the
sandbox, so keep credentials in protected storage.

Nix builds use the daemon. Store and profile changes need review.
Claude, terminal Codex, Pi and OpenCode allow OpenTofu provider sockets.

For test sockets, use `$TMPDIR`. Claude sessions share Claude's temporary
directory. Other Unix sockets in `/tmp` stay closed. Pi and OpenCode each
give every session a private temporary directory.

### Browsers and Playwright

- In Claude and Codex, `npx playwright test` and `playwright-cli` use the
  [agent browser service](config.md#agent-browser-service) automatically.
- In Pi and OpenCode, use `playwright-cli --browser=chromium`. Chromium runs
  inside the client sandbox with its own inner sandbox disabled.

### Routine shell commands

Use the project's pinned development shell first. Manage persistent tools
through Nix so agents and terminal sessions use the same binaries. For
one-off tools use `nix shell`, `uvx`, `npx`, or `go run`. Use a project virtual
environment for pip. Homebrew, host shell setup and publishing require review.

Use `mise exec` with existing tools. Changes to mise installs or project trust
may need approval or a regular terminal.

In agent zsh sessions, unmatched globs pass through literally.

#### Codex limits

Codex blocks `.env` and `.env.*` directly under home and throughout XDG
config, state and data. Assume other files are readable unless blocked.

#### Copilot limits

Start `copilot` from zsh to load command rules. Unknown prefixes and all
`gh api` calls ask. Use Agent Hub for Forgejo reads. Host SSH is unavailable.
Repository `.env` files are blocked. Only file tools enforce the `.pem` and
`.key` suffix restrictions.

#### Antigravity limits

`git fetch`, `git pull` and `gh pr view` can run on the host without asking.
Every `gh api` call asks. Treat nested repositories as unprotected. Root
rules for `.env` and Git config and wildcard command checks are unverified.
There are no `.pem` or `.key` suffix rules. A failed hook can let a command
through. Nix and OpenTofu may need an approved host command.

### Git and the forge

Create [agent tokens](../runbooks/forge-token.md) with the listed permissions
before publishing from Claude, Codex, Pi or OpenCode. These tokens act as you.
Git uses HTTPS even for common SSH remotes. Other Git SSH transports are
disabled. Copilot uses its own GitHub HTTPS proxy.

Run remote Git commands, `gh` and `fj` separately. Use `git push origin <branch>`.
Pushes and `gh` and `fj` writes ask first, even in Claude's auto mode.
Accepting the prompt approves that one command. The agent asks in chat when
no prompt will appear, and separately for force pushes and merges.

Prompts match command text. A script can publish without asking, and Codex
misses `git -C <dir> push`. Token permissions, repository selection and
branch protection determine what the server accepts.

- For reads, use `gh api -X GET <path>`. Claude asks for a write method,
  fields or a body. Put query parameters in the URL to avoid that prompt.
- After a first push, `unable to write upstream branch configuration` means
  the push succeeded but Git could not save the upstream locally.
- For Forgejo reads, prefer Agent Hub. Restrict its gateway to reads because
  any process in Pi, OpenCode or Copilot can call exposed tools without asking.
  Pi, OpenCode and Copilot processes can also read session context and report
  commands or end sessions for their client through its hook socket.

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

The command accepts plain host keys. It stops on marked records such as
`@revoked` and `@cert-authority` to preserve their trust semantics.
Use `--key-file` for a trusted public key or `--fingerprint` to verify a fetched
key. `--apply` also runs the switch.

## Secrets

Store personal credentials in 1Password or Keychain. Keep secrets out of
arguments and environment variables. Approved SSH commands use 1Password.

## T3 Code permission modes

New threads default to **Auto** unless the project overrides it. T3 controls
approvals. Client rules and OS sandboxes still apply. Pi sends subagent
approval requests to the parent thread. OpenCode policies and Antigravity
denials apply even in Full access.

Restart T3 and open a fresh thread after changing permissions.

## Worktrees

Create worktrees through the client before the sandbox starts so Git can
populate protected files. Keep the assigned checkout. For disposable
fixtures and clones use `mktemp -d "${TMPDIR:-/tmp}/agent.XXXXXX"` and
clean up afterward.

| Client       | Entry point                                          |
| ------------ | ---------------------------------------------------- |
| Codex in zsh | `codex --worktree` or `codex exec --worktree`        |
| Claude Code  | `claude --worktree [name]` or the EnterWorktree tool |
| Copilot      | `copilot --worktree[=name]`                          |

Start terminal Codex from zsh. In T3, attach each thread to its own
worktree. Codex can commit there without approval. Writing another
worktree's Git data may still need approval. Claude protects sibling
worktrees. Remove protected worktrees from a regular terminal.

## Pi

Start `pi` from the project root. Safehouse confines Pi, its extensions,
MCP servers and subprocesses. Check rules with `/permission-system show`.
Use a regular terminal for host operations. Pi cannot escalate.

Pi allows MCP calls by default, including in T3 subagents. Restrict tools at
the gateway and review direct servers such as those in `.pi/mcp.json`
separately. Direct servers bypass the gateway. Pi still asks before T3 issue
and pull request writes or project deletion. Confirm external writes even
when a tool runs without a prompt.

Run long commands in the foreground with a timeout. Safehouse blocks
`ps` and `nohup` may fail to detach.

Pi needs `~/.pi/agent/auth.json` and `~/.pi/agent/mcp-auth.json` to refresh
logins. Its shell commands can read them even though file tools cannot.
Pi loads every project's extensions, settings and MCP servers without asking.
Load only trusted extensions. Check that `command -v pi` prints the Nix profile's
`pi`, since another installation runs without Safehouse.

Pi protects `.pi` and OpenCode protects `.opencode`. If a Git command such as
`git worktree add` fails on those files, use T3 or a regular terminal.

## OpenCode

OpenCode uses the same Safehouse launcher as Pi in the terminal and T3.
Its shell can read its own credentials and state. File tools cannot.

Project settings and T3 modes cannot override OpenCode policies.
Commands marked for review prompt even in Full access. `opencode run`
refuses them because nobody can answer. MCP tools ask except for Agent
Hub's Forgejo reads. Run `convert-claude-hooks` from another client to
write OpenCode's protected project plugin.

## Terminal and VM control

Rex, Kitty and Incus sockets stay closed. Use Agent Hub for monitoring
and logs. Direct host control requires approval.

## Diagnose blocked commands

- For `Operation not permitted`, check whether the workspace or scratch
  provides a suitable path. For Nix fetcher lock errors in T3 Codex, check
  the active permission profile and whether T3 supplied extra roots.
- For a Chromium launch that fails on `MachPortRendezvousServer`, see
  [Browsers and Playwright](#browsers-and-playwright).
- For a Playwright connection refused on port 39217, check
  `launchctl print gui/$(id -u)/org.nix-community.home.agent-browser` and
  `~/Library/Logs/agent-browser.log`.
- For SSH agent errors or blocked macOS TLS trust services, use a reviewed
  retry through the appropriate client. Keep TLS verification enabled.
- If `curl` reports `cert already in hash table`, restore `SSL_CERT_FILE` to
  `/etc/ssl/certs/agent-ca-bundle.crt`.
- If pnpm wants to replace `node_modules`, compare `pnpm store path` in the
  same project in the agent and terminal.
- For a tty error, use the tool's non-interactive flags.
- For stalled processes, inspect a specific PID without dumping arguments
  that may contain credentials.

Change policy in the [shared rules](../design/agent-permissions.md#one-policy-one-adapter-per-client).
