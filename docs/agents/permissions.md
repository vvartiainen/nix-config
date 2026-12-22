# Agent permissions and sandboxes

Use the sandbox for routine repository work. Apply policy changes and start a
fresh session before testing them. In Copilot, run `/reset-allowed-tools` to
clear remembered approvals. See the [client comparison](comparison.md) and
[policy rationale](../design/agent-permissions.md).

## Working in the sandboxes

### Files

- Work in project directories, worktrees and scratch space. Use a worktree
  for live-linked dotfiles because apps load the main checkout directly.
- Keep secrets out of readable files. The policy protects known credentials,
  private host data, shell history and T3 settings. Projects can use `.pem`
  and `.key` fixtures, but the policy restricts these suffixes directly under
  home and throughout XDG config and state. Claude, Codex, Pi and OpenCode
  allow repository `.env` and `.env.*` fixtures, including ignored files.
  **Keep real secrets outside repositories.** A local file excluded by Git
  is still readable. See [Codex](#codex-limits), [Copilot](#copilot-limits)
  and [Antigravity](#antigravity-limits) for client limits.
- The [shared rules](../../nix/modules/home/programs/ai/permissions/filesystem-permissions.nix)
  protect `.git/config`, which can run code on the host. They leave project
  hook and MCP settings such as `.claude/settings.json` to each client's own
  protection, which covers only that client's files. Review changes to them
  before starting a session. OpenCode protects `.opencode/` and
  `opencode.json(c)`, and Pi protects `.pi/`, except for scratch copies.
- Agents can read [shared plugins](config.md#skills-plugins-and-project-tools)
  and write development caches. Tool installation directories stay read-only.
  Pi can read the Agent Hub configuration and direnv's allow list.
- Agents can read `~/.npmrc`. Home Manager links both the XDG and macOS
  pnpm settings to [one config](../../dotfiles/pnpm/config.yaml) so terminals
  and agents share `~/.local/share/pnpm/store`. If pnpm wants to replace
  `node_modules`, compare `pnpm store path` in the same project in each
  session. An older install may need one rebuild after the switch.
- macOS tools such as `mktemp` and `xcrun` use the per-user temp directory
  (`getconf DARWIN_USER_TEMP_DIR`). Apps share this directory, so agents
  with access can read and replace other apps' temporary files.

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

### Browsers and Playwright

Chromium registers a Mach service named after its bundle and process ID so
its child processes can find it. A sandbox that refuses the registration
stops the browser at launch with
`bootstrap_check_in ...MachPortRendezvousServer.<pid>: Permission denied`.

- **Pi and OpenCode** run Playwright's Chromium inside the sandbox, as a
  normal multiprocess browser. The launcher grants the rendezvous service of
  Playwright's two builds (`org.chromium.Chromium` and
  `com.google.chrome.for.testing`) and the full build's `SingletonSocket` in
  the per-user temp directory. `playwright-cli` keeps its sockets in the
  session's private `TMPDIR` through `PWTEST_SOCKETS_DIR`, also inside a Nix
  shell, so parallel sessions have separate daemons. Chrome's own inner
  sandbox is off there (`PLAYWRIGHT_MCP_SANDBOX=false`) because it cannot
  start inside another Seatbelt sandbox, which still confines the browser.
  Pass `--browser=chromium` to `playwright-cli`; its default is an installed
  Google Chrome.
- **Claude and Codex** cannot run Chromium in their sandbox: neither has a
  rule or setting for Mach registration, and Codex keeps approved retries
  sandboxed. Do not persist `--single-process`. Their sessions use the
  [agent browser service](config.md#agent-browser-service) instead:
  `npx playwright test` and `playwright-cli` connect to it without extra
  flags. `playwright-cli` keeps its daemon sockets in
  `~/.cache/agents/playwright`, which both sandboxes allow. The service is
  unauthenticated on loopback, so any local process can drive its browser.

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

#### Codex limits

Codex protects `.env` and `.env.*` directly under home and recursively in
XDG config, state and data. Its T3 profile can read other locations unless
explicitly denied. Recursive denies inside projects would also prevent
directory renames during builds.

#### Copilot limits

Run Copilot from zsh to load the command rules. Commands outside the allowed
prefixes ask. Every `gh api` call asks. Copilot still denies repository `.env` and `.env.*` files. Copilot proxies HTTP(S) and does not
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

- `.git/config` and `.env` are protected only at the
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

- Run remote Git commands, `gh` and `fj` separately. Use `gh api -X GET <path>`
  for GitHub reads. For Forgejo, use Agent Hub where available and `fj`
  otherwise. MCP reads leave local Git refs unchanged.
- Claude, Codex, Pi and OpenCode publish with [agent tokens](../runbooks/forge-token.md)
  for GitHub and Forgejo, which act as you. Git rewrites common SSH URLs to
  HTTPS for fetch and push without changing stored remotes. Other Git SSH
  transports are disabled in these sessions. Direct SSH is separate. Copilot
  keeps its GitHub HTTPS proxy.
- Pushes and forge writes ask first in every permission mode, including
  Claude's auto mode. The prompts match the command as written, so they are
  a checkpoint, not a boundary. A script or an unusual spelling can publish
  without one, because sandboxed commands can read the agent tokens. Codex
  matches only the start of a command and misses `git -C <dir> push`.
- Claude asks for `gh api` calls that name a write method, or that send
  fields or a body. Put query parameters in the URL to read without a prompt.
- `.git/config` is protected, so a first push prints `unable to write upstream
  branch configuration`. The push has still succeeded.
- Hosted Agent Hub uses the gateway and hooks. Agent sandboxes receive no
  extra write grant for the local tracker database. Run local database
  maintenance from a regular terminal.
- Home Manager provides `gh` on macOS. Agent sessions use a dedicated
  mode-0600 login file because sandboxed commands cannot rely on Keychain
  access. The launcher rejects missing or malformed agent logins. Regular
  terminals retain their own GitHub CLI configuration.
- Restrict Forgejo to reads at the gateway. Pi, OpenCode and Copilot grant
  the gateway socket to the whole sandbox. Any process there can call exposed
  tools without a client prompt. The socket exposes neither a machine
  endpoint nor a general HTTP proxy.
- Pi and OpenCode have separate [hook sockets](config.md#agent-hub-hooks).
  Processes in each sandbox can read session start context, report commands
  and end sessions for that client. They cannot run steps or read the token
  through these sockets.
- Confirm each external write, including pushes, comments, reviews, issues
  and pull requests. The prompt for the exact command counts as approval.
- If protected Git config, hooks or client settings interrupt an operation,
  check the worktree for partial changes. Use an approved retry or a regular
  terminal for any remaining steps.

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
[scoped forge token](../runbooks/forge-token.md) for agent HTTPS access.
An approved `ssh` uses your own keys through 1Password. Use a reviewed host command when a tool needs access to a
personal credential. Keep secrets out of environment variables, arguments,
and readable project files.

## T3 Code permission modes

New threads default to **Auto** unless the project overrides it. T3 controls
approvals. Client rules and OS sandboxes still apply. Pi sends subagent
approval requests to the parent thread. OpenCode policies and Antigravity
denials apply even in Full access.

For Codex, T3 sends a sandbox policy on each turn. In Auto and Auto-accept
edits, the launcher replaces the default `workspaceWrite` policy with
`t3-workspace` to restore cache, state and worktree access. Supervised,
Full access and explicit policies pass through unchanged. Extra writable
roots can leave caches read-only.

T3 uses explicit credential and personal-data exclusions because terminal
Codex's default read denial can prevent the macOS sandbox helper from
starting. Restart T3 and open a fresh thread after changing the launcher.

## Worktrees

Create the checkout before the sandbox starts. This lets Git populate
tracked files that a client protects, such as its own project settings.
Keep the checkout the client assigns. T3 uses `~/.t3/worktrees`, terminal
Codex uses `~/.codex/worktrees` and Claude uses the repository's own
worktree directory. Existing Codex checkouts in XDG state stay in place.
Finish work there or use a fresh checkout for key and certificate fixtures.

For disposable test data and clones, use
`mktemp -d "${TMPDIR:-/tmp}/agent.XXXXXX"` and clean up after use.
An explicit template respects the session directory on macOS, including
Pi and OpenCode's private socket grants. Keep persistent worktrees outside
scratch space.

| Client       | Entry point                                          |
| ------------ | ---------------------------------------------------- |
| Codex in zsh | `codex --worktree` or `codex exec --worktree`        |
| Claude Code  | `claude --worktree [name]` or the EnterWorktree tool |
| Copilot      | `copilot --worktree[=name]`                          |

In T3, attach each thread to its own worktree. Claude protects sibling
worktrees in the session repository. In terminal Codex, start from zsh so
the wrapper can grant the linked checkout's Git directories. T3 Codex may
need an approved Git write when the metadata lives outside the checkout.
Remove worktrees from your regular terminal when metadata is protected.

## Pi

Start `pi` from the project root. Safehouse confines Pi, its extensions,
MCP servers and subprocesses. Check rules with `/permission-system show`.
Use a regular terminal for host operations. Pi cannot escalate.

Pi allows MCP calls by default, including in T3 subagents. Restrict tools at
the gateway and review direct servers such as those in `.pi/mcp.json`
separately. Direct servers bypass the gateway. Pi still asks before T3 issue
and pull request writes or project deletion. Confirm external writes even
when a tool runs without a prompt.

Run long commands in the foreground with a timeout. Safehouse blocks `ps`,
and `nohup` can fail to detach even after approval. Login shells can read
`/etc/profile`. Tests can copy `.pi` into scratch space. Repository copies
remain read-only.

Pi needs `~/.pi/agent/auth.json` and `~/.pi/agent/mcp-auth.json` to refresh
logins. Its shell commands can read them even though file tools cannot.
Load only trusted extensions.

`git worktree add` fails in Pi when the new checkout contains a tracked
`.pi` directory because worktree roots keep it read-only. Create such
worktrees from T3 or a regular terminal.

## OpenCode

OpenCode uses the same Safehouse launcher as Pi in the terminal and T3.
Its shell can read its own credentials and state. File tools cannot.

Project settings and T3 modes cannot override OpenCode policies.
Commands marked for review prompt even in Full access. `opencode run`
refuses them because nobody can answer. MCP tools ask except for Agent
Hub's Forgejo reads. Run `convert-claude-hooks` from another client to
write OpenCode's protected project plugin.

Activation disables the background service so each process starts a private
server in its own sandbox. A manual `opencode service start` also runs
inside Safehouse. [Agent Hub](config.md#agent-hub-hooks) records subagent
commands on the root session.

## Terminal and VM control

Rex, Kitty, and Incus sockets can affect host sessions, so the default profiles
keep them closed, and no launcher or profile opens them. Use Agent Hub for
agent monitoring and log views. Direct host control remains subject to
command approval.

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
- For `cert already in hash table` from `curl`, check that `SSL_CERT_FILE` names
  `/etc/ssl/certs/agent-ca-bundle.crt`. The system bundle repeats each root in
  a form macOS's `curl` rejects.
- For a tty error, use the tool's non-interactive flags.
- For stalled processes, inspect a specific PID without dumping arguments
  that may contain credentials.

Change policy in the [shared rules](../design/agent-permissions.md#one-policy-one-adapter-per-client).
