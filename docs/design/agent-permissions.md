# Agent permissions

How the agent clients are restricted and why. Day-to-day behavior is in
[agent permissions](../agents/permissions.md).

## Guidelines

- Keep routine work (inspect, edit, test, commit) inside the sandbox, using
  projects, worktrees, scratch and the normal caches.
- Prefer each client's defaults. Add a restriction only where it blocks a
  likely mistake or protects a credential, not a theoretical attack that
  already needs a malicious agent.
- Review anything beyond that as one specific operation: host installs,
  publishing, remote writes, privileged operations and host control. Avoid
  blanket runner approvals and control-socket grants.
- Keep secret-file denies, destructive-command denies and TLS verification;
  never use another tool to evade a denial.
- Shell, file-tool and MCP permissions are separate: host apps and MCP
  servers may act outside the shell sandbox. Skills grant no access.

## One policy, one adapter per client

[permissions.nix](../../nix/modules/home/programs/ai/shared/permissions/default.nix)
assembles the network policy, cache settings,
[command rules](../../nix/modules/home/programs/ai/shared/permissions/command-permissions.nix)
and [filesystem rules](../../nix/modules/home/programs/ai/shared/permissions/filesystem-permissions.nix).
Each client module renders those rules in its native format.

The command rules distinguish routine sandboxed work, specific host reads,
operations that ask and denied invocations. Package installs and tool runners
use the same sandbox as tests and formatters. Homebrew, host shell setup and
publishing ask.

The OS sandbox provides filesystem and network isolation. Command rules match
common invocations. Rex, Kitty and Incus control host services, so the default
profiles omit their sockets. Terminal Codex offers an explicit
[`host-sockets` profile](../agents/permissions.md#terminal-and-vm-control) for
sessions that need Rex or Kitty, and Pi offers a `pi-rex` launcher because it
has no escalation path. File denies protect known credential paths, not
exported variables or all project content, so any allowed host can receive
readable data.

## Projects and worktrees

Claude, Codex, Copilot and Pi may write the projects directory that holds
this checkout and the T3 and Codex worktree roots. Agents work across
repositories, and a worktree's Git metadata lives in its main checkout, so a
commit in another repository's worktree needs that checkout's `.git`.
Granting the roots once replaced launchers that discovered each thread's
sibling checkouts and granted their Git directories. The cost is that an agent can change any project,
including main checkouts and their hooks; credential, key and
environment-file denies still apply inside.

Claude still keeps the session repository's other worktrees, hooks and config
read-only, and settings cannot lift that, so parallel threads of one
repository stay apart. Codex keeps the workspace's own linked Git directory
read-only, so in zsh the `codex` wrapper adds a linked worktree's Git directory
and shared Git directory, for existing checkouts and those it creates with
`--worktree`. T3 Codex's `t3-workspace` profile grants the code roots, but
T3's per-turn sandbox drops writes outside the workspace, so the cache, Git
metadata and Agent Hub database writes fail there.

## Local Git work and publishing

Claude, Copilot and Pi protect `.git/config` because even a shell prompt's
`git status` can run programs configured there. Claude and Pi cover every
repository in the projects directory and worktree roots. Copilot has no
OS-level equivalent: its denied paths also block reads, resolve globs only
from the workspace, and its read-only paths take no globs, so only its file
tools protect the config. Terminal Codex does not protect it: its glob rules
only deny, and a denied config breaks Git.

Git hooks run with the invoking process's permissions, including during agent
commits and later host Git commands. Pushes need the user's approval. Sandbox
and credential permissions govern what subprocesses can reach beyond the
`git push` review.

## Caches and network

Sandboxed tools write the user's normal caches, so they need no per-tool
cache settings and share downloads with the shell. A poisoned cache could run
code in a later unsandboxed command, but only an agent that already acts
maliciously would plant one. Only the OpenTofu plugin directory under
`~/.cache/agents` gets a socket grant.

Install directories are different because they sit on the user's PATH ahead
of the Nix profile (mise shims and installs, `~/.cargo/bin`, `~/golang/bin`,
`~/.local/bin`). Claude runs `git fetch`, `gh`, `fj`, `rex-read` and
`rex-view` outside the sandbox without a prompt, resolving them through PATH,
so one sandboxed write of a fake `git` into any of those directories would
be an unprompted sandbox escape, with no malicious intent needed beyond an
injected instruction. No agent grant covers those directories (Cargo and Go
get only their cache subdirectories).

Installs go to `~/.local/share/agent-tools` through each tool's environment
variable. Its `bin` is last on PATH only in Pi, whose whole process is
sandboxed. Claude and Codex cannot extend PATH (Claude's shell snapshot
restores the user's), and Copilot's environment also reaches its host-run
commands, so those clients run installed tools by full path.

uv's managed Pythons move there too (`UV_PYTHON_INSTALL_DIR`):
`~/.local/share/uv` holds interpreters and tools linked from the user's PATH,
so it is read-only. Making the mise data directory read-only breaks
`mise exec` and shims through their state writes, so `MISE_STATE_DIR` moves
that state into the agents' directory; `mise install` then needs the user.

Agent Hub's database under `~/.local/share/agent-hub` is granted as state, not
as a cache: `agentctl` records steps and questions the agent reads back in a
later session, and SQLite keeps `-wal` and `-shm` sidecars beside the file.
Losing it loses work rather than downloads.

Claude, terminal Codex, Copilot and Pi reach the internet without an
allowlist. The credential denies keep secrets unreadable, and 1Password holds
the rest, so an allowlist mostly blocked routine downloads.

The same clients may listen on local ports and reach loopback and LAN
services, so agents can run and probe dev servers. A local service without its
own authentication becomes reachable from the sandbox, which matters only for
an agent that already follows injected instructions. Host control stays on
UNIX sockets, which remain closed. Copilot's network settings do not open
them: it grants a socket only through a filesystem entry.

Loopback TCP has no per-port grant, so a sandbox can't open some local
services and not others. Bind dev servers to `127.0.0.1` so the LAN can't
reach them, and give a new control service a UNIX socket or a required
token. SSH port forwards count as local services: T3 Code tunnels linked
environments through a loopback port, which stays safe because T3's server
requires a session credential on every route and the agents can't read
T3's stored secrets.

Scratch space (the session temporary directory and `/tmp`) is exempt from the
environment-file deny, because test suites create `.env` fixtures there. The
deny still covers the workspace and home, where a real secret could live, so
the exemption widens nothing an agent could not already read in `/tmp`.

## When friction does not justify a grant

Classify a failure before changing policy: an approved retry that succeeds
proves only that the escape works. Verify a policy change by applying it and
starting a fresh session. T3 Codex cannot use the terminal profile, whose
`:root` deny aborts shells under T3's per-turn sandbox overlay; its
`t3-workspace` profile extends `:workspace` instead.

| Candidate | Decision |
| --- | --- |
| Git config | Protect from writes because host Git, including the shell prompt, runs commands it names |
| Git hooks | Allow writes because protection blocked routine hook setup |
| Agent Hub database | Grant writes: it holds the agent's to-do and question tracker, so a step the user performs is recorded and read back instead of typed into their terminal |
| Process inspection | PID-specific queries only: arguments can reveal tokens |
| SSH agent and keys | Keep current boundaries: a signing failure is not a reason for more access. Claude keeps the agent socket closed and runs approved `ssh`, `scp`, `rsync` and Git remote commands on the host, so each use is a reviewed command. An agent session marker makes ssh offer the forge only the agents' own key, so host-run Git acts as the `agent` bot, which branch protection keeps off `main`. Codex keeps its profile's credential denies even for approved escalations, and Pi cannot escalate and is the cheapest model, so neither gets an SSH agent: their forge Git uses the restricted HTTPS token |
| SSH host verification | Grant read-only access to the system file of public host keys |
| Live-linked dotfiles | Keep `dotfiles/` in the main checkout read-only: Home Manager links it live, so a write changes what skhd, yabai, sketchybar, kitty, tmux, nvim and mise run on next start. Worktrees stay writable |
| Host-run `git fetch`, `pull` and `ls-remote` | Accepted risk, still unprompted: a prompt-injected agent that writes Git hooks (`fetch` runs `reference-transaction`, `pull` runs `post-merge` and `post-checkout`) or passes `--upload-pack` gets host execution, and a pull into the main checkout can update its live-linked dotfiles. Closing it needs a validating wrapper or a prompt on every fetch |
| Executed caches | Accepted risk, stay writable: a poisoned `~/.npm/_npx` entry or Cargo registry source with a build script runs when the user later uses it. Read-only caches break npx and Cargo builds in the sandbox |
| T3 settings files | Keep denied: they can hold literal provider environment values |
| Rex socket | Keep closed by default in every client, Claude and Codex included: it accepts terminal input as well as reads. Claude escalates instead, and its `rex-read` wrapper validates read-only commands while `rex-view` opens log views; both run unprompted outside the sandbox and never type into a terminal. Codex escalations stay sandboxed and Pi cannot escalate, so the `codex -p host-sockets` profile and the `pi-rex` launcher grant the socket to the whole session |

Use narrower store searches and serialize commands that contend for SQLite.

Routine Nix builds use existing daemon access, so every client's sandbox
grants the daemon socket. The macOS configuration disables Nix's build
sandbox because system builds exceed its profile size limit. The command
policy reviews `nix copy`, `nix store`, `nix profile` and direct forge
writes. `nix build` and `nix develop` can use `--profile` where the client
can write the target.

Pi grants the daemon socket and the OpenTofu plugin socket directory, and
every other host UNIX socket stays closed; `pi-rex` adds the Rex server
socket. Pi grants these paths literally and only when canonical. Seatbelt
matches the resolved path, and the plugin directory is agent-writable, so
following a symlink would let an agent point the next launch's grant at any
host socket directory. A symlinked, relative or empty path gets no grant and a
stderr warning, so it fails closed.
