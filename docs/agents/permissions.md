# Agent permissions and sandboxes

Day-to-day sandbox behavior. What each client may do is in the
[agent comparison](comparison.md); the reasoning is in
[design/agent-permissions](../design/agent-permissions.md).

Running sessions keep the policy they started with: apply configuration
changes manually and start fresh sessions. In Copilot, run
`/reset-allowed-tools` before testing changed rules.

## Working in the sandboxes

### Files

- The workspace, scratch space, your normal caches (`~/.cache`,
  `~/Library/Caches`, `~/golang/pkg`, `~/.cargo/registry`, `~/.cargo/git`,
  Cargo's lock files, `~/.npm`, the pnpm store) and
  the agents' tool directory `~/.local/share/agent-tools`
  ([routine commands](#routine-shell-commands)) are writable, so tools use
  their default cache locations. Agent Hub's
  `~/.local/share/agent-hub` is writable as state, so `agentctl` records
  steps and questions in its database. `agentctl` itself comes from Nix and
  runs from `/nix/store`, so the step runner only launches an immutable
  executable.
  Its `agent-hub` skill is likewise installed from the same flake input, at
  `~/.agents/skills/agent-hub` for Codex and Pi and `~/.claude/skills/agent-hub`
  for Claude, so the user-step guidance matches that binary.
- Your install directories, which sit on your PATH ahead of the Nix profile,
  are read-only: `~/.local/bin`, `~/.cargo/bin`, `~/golang/bin` and the mise
  data directory (`~/.local/share/mise`, including its shims). Host-run
  commands such as `git fetch`, `gh` and `rex-read` resolve through PATH, so
  a planted binary there would escape the sandbox. No grant covers them:
  Cargo and Go get only the cache subdirectories above.
- Dotfiles that Home Manager links live from this checkout (`dotfiles/`) are
  read-only too, because skhd, yabai, sketchybar, kitty, tmux, nvim and mise
  run them on their next start. Edit dotfiles in a worktree. A merge or commit
  in the main checkout that writes them needs an approved run outside the
  sandbox, or you.
- T3 Codex writes only the workspace and temporary directories: T3's
  per-turn sandbox drops the profile's other writes
  ([T3 Code permission modes](#t3-code-permission-modes)). Cache writes,
  `agentctl` writes and Nix `fetcher-locks/*.lock` fail there; use a reviewed
  retry or a terminal session.
- The policy blocks known credential paths, shell history, browser profiles,
  private host data, project keys and environment files, and T3's settings,
  database and secrets. Use the declared T3 module to inspect configuration.
- Claude, Codex, Copilot and Pi can write the projects directory that holds
  this checkout (`~/prog`) and the T3 and Codex worktree roots, so an agent
  can edit and commit in any repository's worktree. Credential, key and `.env`
  denies still apply there, and Claude and Pi keep `.git/config` read-only.
  Copilot's file tools refuse to write it, but its shell can: see
  [Copilot limits](#copilot-limits).
  Add a project kept elsewhere to a Claude session with `/add-dir` or
  `--add-dir`.

Approved host commands and daemons can reach beyond the sandbox. To review
what agents changed, run [`agent-audit`](sessions.md#audit).

### Network

- Claude, terminal Codex, Copilot and Pi: ordinary internet access.
  Credential denies keep secrets unreadable, but readable data can reach any
  host. T3 Codex: the same through its `t3-workspace` profile.
- They can also listen on local ports and reach loopback services, so dev
  servers and their smoke tests work. Bind dev servers to `127.0.0.1` when
  they are only needed on this Mac.
- `nix build`, `nix flake check`, `nix develop`, `nix run` and `nix shell`
  use the client's existing sandbox and daemon access without a command
  prompt. The daemon runs builds outside the agent's sandbox. `nix copy`,
  `nix profile` and `nix store` still ask.
- In Claude, Pi and default terminal Codex sessions, the Nix daemon and
  `~/.cache/agents/tofu` are the socket grants. The latter lets OpenTofu
  contact providers in sandboxed commands such as `tofu validate`, and lets
  those providers bind their own sockets in that directory. Pi grants only
  these canonical paths: a socket path or directory that is a symlink gets
  no grant, and the launcher warns on stderr.

### Routine shell commands

Package installs and temporary tool runners run in the sandbox. Use a
project virtual environment for `pip install`. `cargo install`, `go install`,
`uv tool install`, `pipx install` and `npm install -g` write
`~/.local/share/agent-tools` instead of your install directories: every
client's environment sets `CARGO_INSTALL_ROOT`, `GOBIN`, `UV_TOOL_DIR`,
`UV_TOOL_BIN_DIR`, `UV_PYTHON_BIN_DIR`, `UV_PYTHON_INSTALL_DIR`, `PIPX_HOME`, `PIPX_BIN_DIR` and
`NPM_CONFIG_PREFIX` there, and `UV_PYTHON_INSTALL_DIR` puts uv's managed
Pythons there too (`~/.local/share/uv` is read-only). Pi adds its `bin`
directory to the end of PATH. Claude and Codex cannot extend PATH (Claude's
shell snapshot restores yours), and Copilot's PATH would also reach its
host-run commands, so run installed tools by full path or with
`PATH="$HOME/.local/share/agent-tools/bin:$PATH"`. Install a tool you want
yourself outside the sandbox. `mise install` and `mise use` write the
read-only mise data directory, so they ask in Claude and Codex and fail in
Pi and Copilot. Shims and `mise exec` keep working: `MISE_STATE_DIR` points
mise's state at the agents' directory. Configs you trusted are untrusted for
agents until `mise trust` (which asks). Homebrew, commands that
change host shell setup and publishing commands such as `npm publish` still
ask.

Copilot has no ask rule that overrides a broad allow, so it allows the
shared routine command prefixes in its sandbox. Commands outside those
prefixes, such as shell wrappers and interpreters, ask.

#### Copilot limits

Copilot's sandbox settings cannot match the others in these places:

- **Git config:** `deniedPaths` globs resolve from the session workspace only
  and also block reads, and `readonlyPaths` takes no globs. Copilot therefore
  protects `.git/config` only in its file tools (`write(**/.git/config)`), and
  its shell can write it in every repository it can write. Likewise, `.env` and
  key denies cover the workspace in the OS sandbox and other repositories only
  in the file tools.
- **Host commands:** Copilot's sandbox keeps the Rex, Kitty and Incus sockets
  closed, so `rex-read`, `rex-view` and `rex ls` fail there. `ssh`, `scp` and
  `rsync` also fail: the sandbox only proxies HTTP(S). There is no Forgejo
  access.
- **`gh api`:** a prefix rule cannot see a later `-X` flag, so every `gh api`
  call asks.
- **Loopback:** `auth.git` runs Copilot's credential proxy. On macOS that lets
  a command listen on a local port, but direct TCP connections to it may
  fail. HTTP clients that use the proxy reach it. A raw-socket smoke test needs
  Claude, Codex or Pi. Not verified in a live session.

`nix fmt`, `nix flake lock` and `nix flake update` also run in the sandbox.

### Git and the forge

Use plain Git to edit, stage and commit inside the assigned worktree. Let T3
manage its worktrees. Hand off the branch and commit ID unless asked to push
or open a PR. `git push` asks in every client.

- Fetch with `git fetch origin` or `git fetch --prune origin`. Use
  `git pull --ff-only` to update from a configured upstream.
- Claude and Codex run fetches, pulls and `git ls-remote` on the host with
  the SSH agent, without a prompt. Once the
  [agent SSH key](../runbooks/agent-ssh-key.md) is set up, they offer only
  that key to the forge and authenticate as the `agent` bot, which can't push
  `main`. Only a standalone command matches:
  a chained fetch or `git -C <path> fetch` stays in the sandbox, where SSH
  authentication fails. Claude does run a compound command on the host when
  every segment matches an excluded command, such as `git fetch && git pull`. In Claude, approved pushes also run on the host.
  Pi and Copilot fetch, pull and push inside their sandboxes, Pi over
  HTTPS: its Git config sends forge remotes through the agent token and
  GitHub remotes to public HTTPS.
- `ssh`, `scp` and `rsync` ask in Claude and Codex. Claude runs an
  approved call on the host; Codex needs the escalation requested with the
  call, since its sandbox has no SSH agent. Pi has no SSH agent or key, so
  leave SSH work to Claude or Codex.
- Copilot's sandbox only proxies HTTP(S), so its sessions send GitHub SSH
  remotes over HTTPS. Copilot's proxy adds the GitHub token, which commands
  never see. `git remote get-url` shows the HTTPS URL there.
- Run `gh` and `fj` views standalone in Claude and Codex to use their
  read-only host grants. Other forge commands need an approved host run
  there. Pi's restricted token lets it open and comment on issues and pull
  requests without a prompt. Merges, releases, repository and login changes,
  `gh api` and workflow runs ask in every client.
- Claude runs read-only `gh api` calls without a prompt when the method
  comes first: `gh api -X GET <path>` (`--method GET` also works). Pi's
  rules allow the same calls, but Safehouse denies `gh`'s configuration, so
  use `fj` there.
  With GET, `-f`/`-F` fields become query parameters. A later method flag,
  GraphQL and every other `gh api` call ask, and in Codex and Copilot every
  `gh api` call asks.
- Terminal Codex allows writes to Git config and hooks in writable
  repositories. Claude, Copilot and Pi protect Git config, so under the
  projects directory and worktree roots `git init`, `git clone`,
  `git remote add` and `git config` fail in the sandbox, and a failed
  `git init` leaves a partial `.git`. Clones in scratch space still work. In Claude, run them once with
  an approved retry outside the sandbox; in Pi, ask the user.
- Claude also protects `.claude/settings.json`, `.claude/settings.local.json`,
  `.claude/hooks` and `.claude/skills` in its session repositories. A
  checkout, merge or rebase that writes them stops partway and leaves the
  checkout dirty. Run it with an approved retry outside the sandbox, or hand
  it to the user, instead of retrying in the sandbox.
- Follow the repository's branch-base rule with
  `git switch --no-track -c <branch> <base>`. In nix-config, use local `main`
  ([changes and reviews](../../AGENTS.md#changes-and-reviews)).

### Forgejo repository discovery

With several remotes and no upstream, name the repository with its host:

```sh
fj pr search -r '<forge-host>/<owner>/<repo>'
fj issue search -r '<forge-host>/<owner>/<repo>'
fj pr view '<forge-host>/<owner>/<repo>#28'
fj pr status '<forge-host>/<owner>/<repo>#28'
fj issue view '<forge-host>/<owner>/<repo>#1'
fj repo view '<forge-host>/<owner>/<repo>'
```

These match the read-only rules; writes still ask. `fj auth list` and
`fj auth --help` also run without approval, while the subcommands that change
a login ask. In Pi the host can be omitted (`fj pr view owner/repo#28`).

### SSH host verification

OpenSSH uses `/etc/ssh/ssh_known_hosts` to verify the Forgejo server before
authenticating the client. A matching entry avoids an interactive host-trust
prompt. Push approvals and SSH agent access follow the existing client rules.

Add the server's public host key to the private host directory. Pass the
port the Git remote uses: OpenSSH matches a non-default port only through the
bracketed `[host]:port` entry, and the forge's SSH server usually has a
different key from the host's own on port 22.

```sh
just known-host git.example.test --port 2222
```

The recipe runs `nix/scripts/known-host.py`. It reuses the key that
`~/.ssh/known_hosts` already trusts when there is one, and otherwise takes
`ssh-keyscan`'s key and asks before trusting it. A key copied from the server
console or a fingerprint from its administrators passes as `--key-file` and
`--fingerprint SHA256:...`. `--port` covers a non-default port, `--yes` an
unattended run and `--force` the replacement of a different existing key.

The recipe keeps `ssh-known-hosts.json` (the entries) and `ssh-known-hosts.nix`
(generated from it) in `~/.config/nix-config-host/`, adds
`./ssh-known-hosts.nix` to `darwinModules`, and prints the apply command. Edit
the JSON, not the generated module, and rerun the recipe. Run it on each Mac.
Then apply from the workstation's nix-config checkout and verify the entry:

```sh
just check
just switch
ssh-keygen -F "[git.example.test]:2222" -f /etc/ssh/ssh_known_hosts
```

`just known-host <host> --apply` runs `just switch` as part of the recipe.

| Client | How the file is reached |
| --- | --- |
| Pi | Safehouse grants the system file and its symlink paths read-only |
| Codex, terminal | `workspace-only` denies `:root`, so the file is an explicit read grant |
| Codex, T3 Code | The managed sandbox needs read access to `/etc/ssh/ssh_known_hosts`. The repository's `t3-workspace` profile already permits this |
| Claude | Its sandbox allows reads under `/etc` |
| Copilot | GitHub SSH remotes use the HTTPS proxy |

The read grants live in
[filesystem-permissions.nix](../../nix/modules/home/programs/ai/shared/filesystem-permissions.nix).

## Secrets

Personal credentials belong in 1Password, Keychain or a protected credential
path. Host tools can use those credentials after approval or through the
specific forge read grants below. Pi's dedicated Forgejo token is readable
inside its sandbox and has access only to selected repositories.

| Need | How |
| --- | --- |
| `gh`, Git over SSH | Keychain token or SSH agent. Forge writes and pushes ask. |
| `fj` and forge HTTPS | Agent token in `~/.local/share/agent-forge`, limited to selected repositories ([runbook](../runbooks/forge-token.md)) |
| Provider or cloud credentials, such as `tofu apply` | Approved retry outside the sandbox; 1Password supplies the credential |
| Store a new credential | Create the item directly in the 1Password app |

`op read`, `op run`, `op inject`, `op item get` and keychain lookups are denied.
Keep secrets out of exported variables and readable project files such as
`*.tfvars`.

## T3 Code permission modes

New threads use this environment's default, **Auto**, apart from projects that
override it. T3 injects a bridge into Pi sessions that, outside Full access,
asks before each tool call, and subagents cannot run in a broader mode than
their parent. The `pi` launcher therefore switches that bridge off in every
mode, so Pi threads and subagents behave as in a terminal session. The
permission extension still asks before T3 pull request merges and project
deletes.

T3's modes govern tool calls. What applies regardless:

| Layer | Still in force |
| --- | --- |
| Claude | Its own ask rules prompt in every mode, and deny rules always block. A sandbox escape can still ask |
| Pi | The permission extension's `ask` rules prompt for publishing and host-affecting commands, and its `deny` rules refuse hard resets, forced cleans and credential reads; every push asks |
| Codex | T3 launches it with `default_permissions="t3-workspace"`, so the workspace sandbox stays. In Auto, T3 decides on Codex's prompts and escalation requests itself; a read-only `rex ls` escalation ran outside the sandbox without a prompt. Use a stricter mode to review them |
| Every client | The OS sandbox: Claude's Bash sandbox and protected paths, Pi's Safehouse, Codex's workspace sandbox |

T3's permissions govern tool calls, not the OS sandbox, so Full access does not
widen what a command can reach. Deny rules and the sandboxes remain the
boundary.

A Pi thread prompts only where the permission extension decides `ask`, so
fewer ask rules in
[pi-sandbox.nix](../../nix/modules/home/programs/ai/clients/pi/pi-sandbox.nix)
mean fewer prompts. The extension's wrapper floor (`nohup`, `xargs`, `sh -c`)
always asks, and explicit `deny` rules never prompt. A Pi subagent's prompts
reach its T3 parent as questions, which the parent agent can answer.

Existing threads and project overrides keep their modes; subagents use their
parent's mode. T3 sends a legacy workspace-write sandbox policy with every
Codex turn, which aborts macOS shells under a profile that denies `:root`
([T3 #16458](https://github.com/pingdotgg/t3code/issues/16458)). T3 Codex
therefore uses `t3-workspace`: the built-in `:workspace` with whole-disk reads,
plus the terminal profile's network, cache, project and worktree writes and
its credential and secret-file denies. A Codex subagent smoke test confirmed
the network grant and the credential denies (`~/.config/gh` is unreadable).
T3's overlay drops the extra writes, so cache writes, `agentctl` writes and
Git writes to a linked worktree's metadata in the main checkout still fail:
Codex subagents edit and test, and the parent commits. Rerun the smoke test
after changing the profile or updating T3. See
[T3 permission modes](https://github.com/pingdotgg/t3code/blob/main/docs/user/permission-modes.md).

## Worktrees

| Client | Managed worktrees |
| --- | --- |
| Codex in zsh | `codex --worktree` or `codex exec --worktree` |
| Claude Code | `claude --worktree [name]` |
| Copilot | `copilot --worktree[=name]` |

To create a worktree during a session, ask the agent. Other agents run
`git worktree add`, which the command rules allow, with the checkout in a
writable location such as session scratch. Pass `mktemp` an explicit
template: on macOS, `mktemp -d` and `mktemp -t` ignore `TMPDIR` and use
the per-user `/var/folders/.../T/` directory, which sandboxes deny.

```sh
checkout=$(mktemp -d "${TMPDIR:-/tmp}/nix-config.XXXXXX")
git worktree add --detach "$checkout" HEAD
```

Remove worktrees from your own terminal, where Git can delete their metadata
directories.

Claude Code makes the repository's `.git/worktrees` read-only to sandboxed
commands except for the session's own worktrees. This stops a sandboxed command
from planting per-worktree Git config that Git outside the sandbox would trust,
and settings cannot lift it. Claude therefore creates worktrees with its
[`EnterWorktree` tool](https://code.claude.com/docs/en/worktrees#ask-claude-to-create-a-worktree),
which checks out a new branch from the current `HEAD` (`worktree.baseRef`)
under `.claude/worktrees/` and grants sandboxed Git writes to it. A plain
`git worktree add` needs an approved run outside the sandbox; entering the
result with `EnterWorktree` and its `path` then grants the same writes, so
later `git switch`, `add` and `commit` run sandboxed. Without that step,
each Git write in the checkout needs approval.

That limit covers only the session's own repository. Other repositories'
metadata lives under the writable projects directory, so commits in their
worktrees stay in the sandbox, as in a T3 thread that spans several
repositories. Commit in the thread's own worktree of the session's repository.

In zsh, run `codex` from an existing linked checkout to get write access to
both Git directories automatically. Use `codex --worktree` or
`codex exec --worktree` to create a detached checkout from `HEAD`.

In T3, attach each thread to its own worktree. Its managed Codex sandbox can
require an approved retry when `git add` or `git commit` reaches a Git directory
outside the checkout.

## Pi

Launch `pi` from the project root. Safehouse confines Pi, its extensions, MCP
servers and child commands, and no approval can leave it; run blocked work
manually or in Claude/Codex, never through `pi-unsandboxed`. Start `pi-rex`
instead when the session works with Rex.

- **Files**: writes only to the project, the projects directory and worktree
  roots, scratch, Pi state, normal caches, the agents' tool directory and
  Agent Hub's `~/.local/share/agent-hub`.
  `.env` and key files stay denied, except in scratch space, where test
  fixtures may create them. `.pi` directories other than Pi's own state stay
  read-only everywhere, including scratch. Safehouse is the file boundary;
  the permission extension only keeps model tools from Pi's own login.
- **Forge**: Git and `fj` use the [agent token](#secrets) over HTTPS.
  Fetches, pulls, pushes and local commits run inside Safehouse.
- **SSH**: none. Pi is the cheapest model and has no escalation path, so
  the launcher keeps the SSH agent socket, `SSH_AUTH_SOCK` and `~/.ssh`
  out of Safehouse; SSH work goes to Claude or Codex. A Pi subagent's
  prompts go to its T3 parent agent, which decides them.
- **Nix**: evaluation, builds and flake checks reach the daemon socket, which
  runs them outside the sandbox. The store stays read-only to Pi, and
  `nix copy`, `nix profile` and `nix store` still ask.
- **Network**: internet, local ports and LAN hosts without an allowlist. Host
  UNIX sockets are blocked except DNS, the Nix daemon and
  `~/.cache/agents/tofu`. The `pi-rex` launcher adds the local Rex server
  socket.
- **Commands**: `/permission-system show` lists the rules. Commands and
  tools run in Safehouse without prompts. Publishing, merges, Homebrew, host
  shell setup, host control (Rex, Kitty, Incus), `op` and MCP servers other
  than T3's ask. Read-only Rex commands such as `rex ls`, `rex-read` and
  `rex-view` skip the prompt, but need a `pi-rex` session to reach the
  server.
- **Activity view**: the launchers place the `agent-activity` pane before
  Safehouse and close it after Pi exits, then hand its session id in for the
  workstation plugin's extension to report commands and turn state under.
  Plain `pi` therefore shows its commands in Rex without a socket grant;
  management commands such as `pi list` get no pane.
- **Extensions**: load only trusted ones; they share Pi's login.

## Terminal and VM control

Claude and Codex run `rex-read` outside the sandbox without a prompt, and Pi
runs it in Safehouse when started as `pi-rex`. The wrapper accepts only `ls`,
`whoami`, `capture`, `wait`, `client ls`, `window ls`, `block ls`,
`block inspect`, `session inspect` and `block call process|modes`, with their
usual arguments. It refuses `-S`,
`-C` and `--`, drops the `REX_SERVER`, `REX_CLIENT` and related variables, and
never autostarts a server, so it reads only the local server. Run it as a
standalone command: Claude matches the whole command, and a pipeline or
`$(...)` asks. `capture` returns terminal scrollback, which can include
anything the user's terminals have shown; treat it like other readable data.

`rex-view` opens views for the user the same way, without a prompt:

| Command | Effect |
| --- | --- |
| `rex-view open SESSION LABEL FILE` | Create session `SESSION` with pane `LABEL` following `FILE`, or add the pane, then show the session in the Rex app (`--show no` skips showing it). A session left with no pane is replaced |
| `rex-view follow SESSION LABEL FILE [--split right\|below\|above\|left] [--of LABEL] [--ratio 10-90]` | Add pane `LABEL` following `FILE`; `--ratio` gives it that percent of the split |
| `rex-view save SESSION OUT_DIR [--format text\|html]` | Write each pane's capture to `OUT_DIR/<label>.txt` or `.html` |
| `rex-view close SESSION [LABEL]` | Close the pane or the session |

Sessions must be labelled `agent-*`. The prefix marks a session as
`rex-view`'s, so don't use it for your own sessions. Log files and `OUT_DIR`
live in one spool directory, `/private/tmp/agent-rex-view-$UID`: `FILE` is a
file directly in it and `OUT_DIR` a directory directly in it, given by name or
full path. `rex-view` creates the spool with mode 0700 and refuses it if it is
a symlink, another user's or open to others. Every agent sandbox, including
T3's Codex `t3-workspace`, can write `/private/tmp`, and the spool holds
nothing else, so a pane can show only what an agent could already read.
`rex-view` prints the log's full path for the agent to write to. Each pane
runs only a
follower, started without a shell, that prints the last 500 lines and follows
the file like `tail -F`. Rex runs it outside the sandbox, and `rex-read
capture` can read its pane, so it opens the file without following symlinks
and stops if the file becomes a symlink, a hard link or another user's file:
otherwise an agent could swap its log for a link to a file the sandbox hides,
such as an SSH key. The only client action is `session.select` on an app
client from `rex client ls`. `rex-view` never runs `send`, `send-key`, `run`,
another `do` action or `-S`, and passes no caller arguments through to `rex`.

Claude runs both wrappers without a prompt in every permission mode. Codex
runs them through an escalation that its allow rule approves without asking;
in T3's Auto mode, T3 decides Codex escalations itself regardless of these
rules. Pi runs them in Safehouse when started as `pi-rex`.

Every other Rex command still asks, including `rex ls`, so `new`, `run`,
`split`, `send`, `send-key`, `kill`, `do` and `-C <client>` stay reviewed:
workspace panes that run commands (`rex-workspace`) and remote servers
(`--host`, `-S`).
A step that only the user can perform goes through Agent Hub instead:
`agentctl step` records it and the agent reads the outcome back, so no
sandboxed command types into the user's terminals.
Claude and Codex keep the Rex socket out of every sandbox: Rex serves reads
and terminal input on the same socket, so granting it would let any sandboxed
command type into the user's terminals without a prompt. Their grant covers
only the top-level command, so a script that calls `rex`, `rex-read` or
`rex-view` internally still needs an approved run outside the sandbox. Skills
call the wrappers directly and process their output in a separate sandboxed
command.

Pi has no escalation, so the socket is a launcher decision: plain `pi` keeps
it closed and its allowed Rex commands fail to connect, while `pi-rex` grants
it to the whole Safehouse session. The permission rules still ask for every
Rex command but the read-only ones, the wrappers and `--help`, so a script
that calls `rex` itself skips that prompt in a `pi-rex` session. Start plain
`pi` when the terminals must stay untouched. The grant also appears only
while the Rex app runs.

Codex runs Rex, Kitty and Incus commands through an escalation request: the
default profile blocks their sockets, so the agent asks to run the command
outside the sandbox, as Claude does after approval. The shared agent
instructions tell Codex to request it up front. In T3's Auto mode, T3 decides
on Codex escalation requests without a prompt; choose a stricter mode to
review them yourself ([T3 Code permission modes](#t3-code-permission-modes)).

For a session that uses Rex or Kitty throughout, start terminal Codex with
`codex -p host-sockets` instead.
Use plain `codex` for the default profile, or
`codex --worktree -p host-sockets` for a new worktree with these grants.
This startup option is for the terminal CLI. T3 uses its own managed sandbox.
Home Manager keeps the CLI profile writable so Codex can save project trust
decisions made while using it.

The profile adds Rex's local server socket and the sockets in
`~/.local/state/kitty`, where Kitty creates a separate `rc-<pid>` socket per
process. In Rex, the CLI can use the local server as usual. For Kitty from
another terminal, list the sockets in that directory and pass the intended
one to `kitten @ --to "unix:/absolute/path/to/rc-<pid>" ls`.

Direct Rex (other than `rex-read` and `rex-view`), Kitty and Incus commands still prompt
for manual approval.
Selecting `host-sockets` also makes the granted sockets reachable by other
programs for the full session. Rex and Kitty can control terminals that run
outside Codex's sandbox.

To add another service, add its absolute socket path with the value
`"allow"` to the existing `[permissions.host-sockets.network.unix_sockets]`
table in `~/.codex/config.toml`, then start a new session with the profile.
Home Manager preserves extra keys in that table.

## Diagnose blocked commands

| Error | Action |
| --- | --- |
| `Operation not permitted` | Check the path and grants; use workspace or temp paths |
| `curl: (6) Could not resolve host` | DNS or sandbox network policy |
| Nix `fetcher-locks/*.lock` denied | Check writable roots, especially in T3 Codex |
| SSH `communication with agent failed` | Retry once; persistent failures are for the user to diagnose |
| Go `x509: OSStatus -26276` | macOS trust service blocked; ask for an approved retry |
| `device not configured` on `/dev/tty` | Use non-interactive flags |

Retry a confirmed sandbox failure once with escalation; Pi cannot escalate.
Do not loop through variants, move credentials or disable TLS verification.
Inspect stalled processes by PID (`ps -p <pid> -o pid=,etime=,stat=,comm=`),
not with full argument dumps, which can expose tokens.

To change the policy, edit the
[shared policy](../design/agent-permissions.md#one-policy-one-adapter-per-client).
