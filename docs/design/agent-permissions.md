# Agent permissions

How the agent clients are restricted and why. Day-to-day behavior is in
[agent permissions](../agents/permissions.md).

## Guidelines

- Keep routine work (inspect, edit, test, commit) inside the sandbox, using
  workspace, scratch and agent-cache paths.
- Review anything beyond that as one specific operation: installs,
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
operations that ask and denied invocations. Project dependency setup uses the
same sandbox as tests and formatters. Host installs and publishing ask.

The OS sandbox provides filesystem and network isolation. Command rules match
common invocations. Rex, Kitty and Incus control host services, so the default
profiles omit their sockets. Terminal Codex offers an explicit
[`host-sockets` profile](../agents/permissions.md#terminal-and-vm-control) for
sessions that need Rex, Kitty or local networking. File denies protect known
credential paths, not exported variables or all project content, so any
allowed host can receive readable data.

## Local Git work and publishing

Agents edit, fetch, stage and commit with plain Git in their worktrees.
Commits need the per-worktree index and shared object and ref stores.
The terminal `codex-worktree` launcher grants writes to the worktree's exact
Git directory and its shared Git directory, including config and hooks.
Codex requires an explicit entry for the path resolved from the worktree's
`.git` pointer to permit writes to the index. Claude, Copilot and Pi protect
`.git/config` because Git commands such as the shell prompt's `git status`
can execute programs configured there with the user's full access. The user
pushes and opens pull requests. The direct `git push` denial is a command
guardrail, while sandbox and credential permissions govern what subprocesses
can reach.

## Writable caches

Sandboxed tools share one writable cache root with tool-specific
subdirectories. Tools run from the user's shell keep their usual caches. Keeping those
read-only prevents an agent from changing cached code those tools may use.
Approved retries from an agent can inherit its cache settings. Only the
OpenTofu subdirectory gets a plugin socket grant.

## When friction does not justify a grant

Classify a failure before changing policy: an approved retry that succeeds
proves only that the escape works. Verify a policy change by applying it and
starting a fresh session. T3 Codex's managed sandbox cannot be fixed from the
terminal profile.

| Candidate | Decision |
| --- | --- |
| GitHub hosts | Allow exact `api.github.com` and `raw.githubusercontent.com` only, accepting that readable data can be sent there |
| Normal caches and Git config | Protect from writes because later unsandboxed tools can use them to run code |
| Git hooks | Allow writes: they run only on Git actions the user starts, and protecting them blocked routine hook setup |
| Process inspection | PID-specific queries only: arguments can reveal tokens |
| SSH agent and keys | Keep current boundaries: a signing failure is not a reason for more access |
| T3 settings files | Keep denied: they can hold literal provider environment values |

Broad store searches and SQLite contention need narrower or serialized
commands, not grants. Host-daemon builds and direct forge writes require
review.
