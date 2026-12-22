# Agent permissions

Keep routine edits, tests, and local Git work in the sandbox. Review publishing,
privileged operations, and host control as specific actions.
See [agent permissions](../agents/permissions.md) for commands and exceptions.

## What the boundary is for

The client defaults are permissive and nearly free of friction, but they
leave credentials readable and the host easy to change. The goal is to close
those gaps while staying close to the defaults' friction. An earlier, stricter
policy cost more prompts than it was worth, so a new restriction needs a
concrete risk behind it.

The sandboxes block known credential files and stop an agent from changing
the host by accident. They are not built to hold an agent that sets out to
escape, so real secrets belong in 1Password or Keychain, not in readable
files or the environment.

Accepted gaps, kept because closing them costs more friction or complexity
than they are worth under this model:

- Claude, Codex, Pi and OpenCode can read agent tokens that can publish.
  Read-only tokens meant the user ran every push and pull request by hand,
  even after approving it. Prompts now catch the usual commands, and the
  token's repositories and permissions limit what a missed one can do.
- Project hook and MCP settings have no shared protection. Clients guard
  their own files, so one client can still write a hook that another runs on
  the host. Protecting them blocked checkouts and routine edits.
- Claude's sandbox can reach the macOS trust service so `fj` and upstream Go
  binaries can verify certificates. The sandbox already allows every domain.
- Broad read grants such as `~/.config` rely on a deny list. Add a path to
  `homeSecrets` when a new tool stores a token there.
- The macOS per-user temp directory is writable, as it is for every app the
  user runs, because `mktemp` without a template writes there whatever
  `TMPDIR` says.
- Pi's and OpenCode's own credentials are readable by the commands they
  run, because the whole client runs inside its sandbox.
- OpenCode's background service is off, so a session ends with its client.
  A shared service would serve clients from the sandbox and config of
  whichever process started it.
- Project files can include synthetic credentials. Claude, Codex, Pi and
  OpenCode can also read ignored environment files in these directories.
  Keep live credentials in protected personal storage.
- Antigravity's rules take exact paths and command prefixes, not globs.
  Git config and `.env` are protected only at the workspace root. See [Antigravity
  limits](../agents/permissions.md#antigravity-limits).

## One policy, one adapter per client

The [shared policy](../../nix/modules/home/programs/ai/permissions/default.nix)
sets [command rules](../../nix/modules/home/programs/ai/permissions/command-permissions.nix)
and [filesystem rules](../../nix/modules/home/programs/ai/permissions/filesystem-permissions.nix).
Each client translates them into its own permission settings. Shell, file-tool,
and MCP access have separate boundaries. Skills grant no permissions.
OpenCode takes its denies and review list as policies, the only rules that
project config and a T3 session's rules cannot override.

## Projects and worktrees

Shared project and worktree roots support work across repositories. Linked
worktrees keep Git metadata in the main checkout, so some clients need narrower
or separately reviewed Git access. Protect live-linked dotfiles and Git config
where the client supports it. Apps load these files directly, and Git can run
commands named in its config.

## Caches and network

Share dependency caches and Nix-managed tools. Keep host executables and
shims read-only. Use temporary environments for one-off tools and give
persistent services such as Agent Hub their own writable state.

Allow ordinary downloads and local development traffic. Protect known secret
paths and keep credentials out of readable files and environment variables.
Bind local development servers to loopback. Use authenticated services or narrow
socket grants for host control.

## Host commands and sockets

The Nix daemon runs builds outside the client sandbox. Review operations that
change store or profile state separately. The macOS system configuration
disables Nix's build sandbox because the generated profile exceeds macOS limits.

A Rex, Kitty, or Incus socket can affect work outside the agent's checkout.
Keep those sockets closed by default and grant a socket only for sessions
that need it. Keep SSH keys and
personal credentials in managed storage, and use the scoped agent tokens for
sandboxed Git.
