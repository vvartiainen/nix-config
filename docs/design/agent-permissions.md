# Agent permissions

How the agent clients are restricted and why. Day-to-day behavior is in
[agent permissions](../agents/permissions.md).

## Guidelines

- Keep routine work (inspect, edit, test, commit) inside the sandbox, using
  workspace, scratch and agent-cache paths.
- Review anything beyond that as one specific operation: host installs,
  publishing, remote writes, privileged operations and host control. Avoid
  blanket runner approvals and control-socket grants.
- Keep secret-file denies, destructive-command denies and TLS verification;
  never use another tool to evade a denial.
- Shell, file-tool and MCP permissions are separate: host apps and MCP
  servers may act outside the shell sandbox. Skills grant no access.

## One policy, one adapter per client

[permissions.nix](../../nix/modules/home/programs/ai/shared/permissions.nix)
assembles the network policy, cache settings,
[command rules](../../nix/modules/home/programs/ai/shared/command-permissions.nix)
and [filesystem rules](../../nix/modules/home/programs/ai/shared/filesystem-permissions.nix).
Each client module renders those rules in its native format.

The command rules distinguish routine sandboxed work, specific host reads,
operations that ask and denied invocations. Package installs and tool runners
use the same sandbox as tests and formatters. Homebrew, host shell setup and
publishing ask.

The OS sandbox provides filesystem and network isolation. Command rules match
common invocations. Rex, Kitty and Incus control host services, so the default
profiles omit their sockets. Terminal Codex offers an explicit
[`host-sockets` profile](../agents/permissions.md#terminal-and-vm-control) for
sessions that need Rex, Kitty or local networking. File denies protect known
credential paths, not exported variables or all project content, so any
allowed host can receive readable data.

## Projects and worktrees

Claude, Codex and Pi may write the projects directory that holds this checkout
and the T3 and Codex worktree roots. Agents work across repositories, and a
worktree's Git metadata lives in its main checkout, so a commit in another
repository's worktree needs that checkout's `.git`. Granting the roots once
replaced launchers that discovered each thread's sibling checkouts and granted
their Git directories. The cost is that an agent can change any project,
including main checkouts and their hooks; credential, key and
environment-file denies still apply inside.

Claude still keeps the session repository's other worktrees, hooks and config
read-only, and settings cannot lift that, so parallel threads of one
repository stay apart. Codex keeps the workspace's own linked Git directory
read-only, so in zsh the `codex` wrapper adds a linked worktree's Git directory
and shared Git directory, for existing checkouts and those it creates with
`--worktree`. T3 Codex uses T3's managed sandbox, which these grants do not
reach.

## Local Git work and publishing

Claude, Copilot and Pi protect `.git/config` because even a shell prompt's
`git status` can run
programs configured there. Git hooks run with the invoking process's
permissions, including during agent commits and later host Git commands.
Pushes need the user's approval. Sandbox and credential permissions
govern what subprocesses can reach beyond the `git push` review.

## Writable caches

Sandboxed tools share one writable cache root with tool-specific
subdirectories. Tools run from the user's shell keep their usual caches. Keeping those
read-only prevents an agent from changing cached code those tools may use.
Approved retries from an agent can inherit its cache settings. Only the
OpenTofu subdirectory gets a plugin socket grant.

Scratch space (the session temporary directory and `/tmp`) is exempt from the
environment-file deny, because test suites create `.env` fixtures there. The
deny still covers the workspace and home, where a real secret could live, so
the exemption widens nothing an agent could not already read in `/tmp`.
User tool install directories, such as `~/.local/bin`, are writable so package
installs work in the sandbox, at the cost of letting an agent change tools the
user later runs.

## When friction does not justify a grant

Classify a failure before changing policy: an approved retry that succeeds
proves only that the escape works. Verify a policy change by applying it and
starting a fresh session. T3 Codex's managed sandbox cannot be fixed from the
terminal profile.

| Candidate | Decision |
| --- | --- |
| GitHub hosts | Allow exact API, raw-content, release download and npm package hosts from the shared policy. Readable data can be sent to those hosts. |
| Normal caches and Git config | Protect from writes because later unsandboxed tools can use them to run code |
| Git hooks | Allow writes because protection blocked routine hook setup |
| Process inspection | PID-specific queries only: arguments can reveal tokens |
| SSH agent and keys | Keep current boundaries: a signing failure is not a reason for more access |
| T3 settings files | Keep denied: they can hold literal provider environment values |

Use narrower store searches and serialize commands that contend for SQLite.
Routine Nix builds use existing daemon access, so the clients that sandbox the
whole process grant the daemon socket: Claude, Codex and Pi. Pi grants that
socket beside the SSH agent socket, and every other host socket, including
Rex and local loopback services, stays closed. The macOS configuration
disables Nix's build sandbox because system builds exceed its profile size
limit. The command policy reviews `nix copy`, `nix store`, `nix profile` and
direct forge writes. `nix build` and `nix develop` can use `--profile` where
the client can write the target.
